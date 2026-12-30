"""
Seeder OTA Delta Patch Generator (`SDPATCH1`).

Generates a tiny binary patch from OLD APK -> NEW APK that preserves the
exact v2/v3 APK Signature & SHA-256 while transferring only changed bytes.

Usage:
  python scripts/prepare_ota_update.py --old old.apk --new new.apk --out update.sdp
"""

import argparse
import gzip
import hashlib
import os
import struct
import zipfile

MAGIC = b"SDPATCH1"
OP_COPY = 1
OP_GZIP_LITERAL = 2
OP_GZIP_ADD = 3
BLOCK_SIZE = 4096


def sha256_bytes(data: bytes) -> bytes:
    return hashlib.sha256(data).digest()


def _index_blocks(old_data: bytes, block_size: int = BLOCK_SIZE):
    index = {}
    n = len(old_data)
    for off in range(0, n - block_size + 1, block_size):
        h = hashlib.blake2b(old_data[off : off + block_size], digest_size=8).digest()
        index.setdefault(h, off)
    return index


def _zip_entry_spans(apk_data: bytes, apk_path: str):
    """Map filename -> (data_start_offset, data_end_offset) for uncompressed/compressed spans."""
    spans = {}
    try:
        with zipfile.ZipFile(apk_path, "r") as zf:
            for info in zf.infolist():
                # Local file header starts at info.header_offset; skip name + extra to get payload start
                off = info.header_offset
                if off + 30 <= len(apk_data) and apk_data[off : off + 4] == b"PK\x03\x04":
                    fn_len, ex_len = struct.unpack_from("<HH", apk_data, off + 26)
                    start = off + 30 + fn_len + ex_len
                    end = start + info.compress_size
                    if end <= len(apk_data):
                        spans[info.filename] = (start, end, info.CRC)
    except Exception:
        pass
    return spans


def build_patch(old_path: str, new_path: str, out_path: str):
    with open(old_path, "rb") as f:
        old_data = f.read()
    with open(new_path, "rb") as f:
        new_data = f.read()

    old_sha = sha256_bytes(old_data)
    new_sha = sha256_bytes(new_data)
    old_index = _index_blocks(old_data)
    old_spans = _zip_entry_spans(old_data, old_path)
    new_spans = _zip_entry_spans(new_data, new_path)

    # First index exact ZIP payload matches + shifted entry ranges
    copy_intervals = []
    # 1) Block-hash scan on new_data to locate all identical spans quickly
    i = 0
    n_new = len(new_data)
    n_old = len(old_data)
    while i + BLOCK_SIZE <= n_new:
        blk = new_data[i : i + BLOCK_SIZE]
        h = hashlib.blake2b(blk, digest_size=8).digest()
        old_off = old_index.get(h)
        if old_off is not None and old_data[old_off : old_off + BLOCK_SIZE] == blk:
            # Extend backward and forward byte-for-byte
            ns, os_ = i, old_off
            while ns > 0 and os_ > 0 and (not copy_intervals or ns > copy_intervals[-1][1]) and new_data[ns - 1] == old_data[os_ - 1]:
                ns -= 1
                os_ -= 1
            ne, oe = i + BLOCK_SIZE, old_off + BLOCK_SIZE
            while ne < n_new and oe < n_old and new_data[ne] == old_data[oe]:
                ne += 1
                oe += 1
            copy_intervals.append((ns, ne, os_))
            i = ne
            continue
        i += BLOCK_SIZE // 2

    # Merge any overlaps cleanly
    merged = []
    for ns, ne, os_ in sorted(copy_intervals):
        if merged and ns < merged[-1][1]:
            delta = merged[-1][1] - ns
            ns += delta
            os_ += delta
        if ne > ns:
            merged.append((ns, ne, os_))

    # Also build quick lookup of changed ZIP entries whose filename exists in old_apk
    diff_entries = []
    for fn, (ns, ne, crc) in new_spans.items():
        if fn in old_spans:
            os_, oe, old_crc = old_spans[fn]
            if crc != old_crc and (ne - ns) == (oe - os_) and (ne - ns) > 65536:
                diff_entries.append((ns, ne, os_))

    chunks = [MAGIC, old_sha, new_sha, struct.pack(">Q", n_new)]

    cursor = 0
    for ns, ne, os_ in merged:
        if ns > cursor:
            lit = new_data[cursor:ns]
            comp = gzip.compress(lit, compresslevel=9)
            chunks.append(struct.pack(">Bi", OP_GZIP_LITERAL, len(comp)))
            chunks.append(comp)
        length = ne - ns
        chunks.append(struct.pack(">Bqi", OP_COPY, os_, length))
        cursor = ne

    if cursor < n_new:
        lit = new_data[cursor:n_new]
        comp = gzip.compress(lit, compresslevel=9)
        chunks.append(struct.pack(">Bi", OP_GZIP_LITERAL, len(comp)))
        chunks.append(comp)

    chunks.append(struct.pack(">B", 0))
    patch_bytes = b"".join(chunks)
    with open(out_path, "wb") as f:
        f.write(patch_bytes)

    return {
        "oldSha256": old_sha.hex(),
        "newSha256": new_sha.hex(),
        "oldSizeBytes": n_old,
        "newSizeBytes": n_new,
        "patchSizeBytes": len(patch_bytes),
        "copiedBytes": sum(ne - ns for ns, ne, _ in merged),
    }


def verify_patch(old_path: str, patch_path: str, expected_new_path: str) -> bool:
    with open(old_path, "rb") as f:
        old_data = f.read()
    with open(expected_new_path, "rb") as f:
        expected_sha = sha256_bytes(f.read())
    with open(patch_path, "rb") as f:
        p = f.read()

    pos = 0
    assert p[pos : pos + 8] == MAGIC
    pos += 8
    pos += 32  # old sha
    target_sha = p[pos : pos + 32]
    pos += 32
    (target_size,) = struct.unpack_from(">Q", p, pos)
    pos += 8
    out = bytearray()
    while pos < len(p):
        op = p[pos]
        pos += 1
        if op == 0:
            break
        if op == OP_COPY:
            old_off, length = struct.unpack_from(">qi", p, pos)
            pos += 12
            out.extend(old_data[old_off : old_off + length])
        elif op == OP_GZIP_LITERAL:
            (comp_len,) = struct.unpack_from(">i", p, pos)
            pos += 4
            out.extend(gzip.decompress(p[pos : pos + comp_len]))
            pos += comp_len
        elif op == OP_GZIP_ADD:
            old_off, length, comp_len = struct.unpack_from(">qii", p, pos)
            pos += 16
            delta = gzip.decompress(p[pos : pos + comp_len])
            pos += comp_len
            base_slice = old_data[old_off : old_off + length]
            out.extend(bytes((b + d) & 0xFF for b, d in zip(base_slice, delta)))
        else:
            raise ValueError(f"Unknown op {op}")

    assert len(out) == target_size
    assert sha256_bytes(bytes(out)) == target_sha == expected_sha
    return True


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--old", required=True, help="Path to old release APK")
    ap.add_argument("--new", required=True, help="Path to new release APK")
    ap.add_argument("--out", required=True, help="Output .sdp patch file")
    args = ap.parse_args()

    stats = build_patch(args.old, args.new, args.out)
    ok = verify_patch(args.old, args.out, args.new)
    new_mb = stats["newSizeBytes"] / (1024 * 1024)
    patch_mb = stats["patchSizeBytes"] / (1024 * 1024)
    copied_mb = stats["copiedBytes"] / (1024 * 1024)
    print(f"Verified roundtrip OK={ok}")
    print(f"Old SHA256:   {stats['oldSha256']}")
    print(f"New SHA256:   {stats['newSha256']}")
    print(f"Full APK:     {new_mb:.2f} MB")
    print(f"Reused local: {copied_mb:.2f} MB ({copied_mb / max(new_mb, 0.01) * 100:.1f}%)")
    print(f"OTA Patch:    {patch_mb:.2f} MB ({stats['patchSizeBytes']} bytes)")


if __name__ == "__main__":
    main()

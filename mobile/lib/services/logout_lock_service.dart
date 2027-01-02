import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'cloud_sync_service.dart';
import 'device_session_service.dart';

/// Stores a per-account logout protection key (4+ chars: PIN, name, or word)
/// using iterated SHA-256 (`v2:` prefix) so nobody can sign out of the phone
/// without the owner's key. Legacy 64-bit hashes are migrated automatically on verify.
class LogoutLockService {
  static final LogoutLockService _instance = LogoutLockService._internal();
  factory LogoutLockService() => _instance;
  LogoutLockService._internal();

  static const String _keyPrefix = 'seeder_logout_lock_hash_v1_';
  static const int _iterations = 4096;

  final ValueNotifier<bool> hasKeyNotifier = ValueNotifier<bool>(false);
  String? _activeUserId;

  String _generateSaltHex([int byteCount = 16]) {
    final rng = Random.secure();
    final bytes = List<int>.generate(byteCount, (_) => rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  String _saltedHashKey(String userId, String raw, String saltHex) {
    final payload = utf8.encode('seeder_v3::$saltHex::$userId::${raw.trim().toLowerCase()}');
    Uint8List digest = _sha256(Uint8List.fromList(payload));
    for (var i = 1; i < _iterations; i++) {
      final roundInput = Uint8List(digest.length + payload.length);
      roundInput.setAll(0, digest);
      roundInput.setAll(digest.length, payload);
      digest = _sha256(roundInput);
    }
    final hex = digest.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return 'v3:$saltHex:$hex';
  }

  String _legacyHashKey(String userId, String raw) {
    final normalized = 'seeder::$userId::${raw.trim().toLowerCase()}';
    var h1 = 0x811c9dc5;
    var h2 = 0x01000193;
    for (final unit in normalized.codeUnits) {
      h1 ^= unit;
      h1 = (h1 * 0x01000193) & 0xffffffff;
      h2 ^= (unit + 31);
      h2 = (h2 * 0x85ebca6b) & 0xffffffff;
    }
    return '${h1.toRadixString(16).padLeft(8, '0')}_${h2.toRadixString(16).padLeft(8, '0')}';
  }

  String _strongHashKey(String userId, String raw) {
    final payload = utf8.encode('seeder_v2::$userId::${raw.trim().toLowerCase()}');
    Uint8List digest = _sha256(Uint8List.fromList(payload));
    for (var i = 1; i < _iterations; i++) {
      final roundInput = Uint8List(digest.length + payload.length);
      roundInput.setAll(0, digest);
      roundInput.setAll(digest.length, payload);
      digest = _sha256(roundInput);
    }
    final hex = digest.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return 'v2:$hex';
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  Future<void> syncForUser(String? userId) async {
    _activeUserId = userId;
    if (userId == null || userId.isEmpty) {
      hasKeyNotifier.value = false;
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('$_keyPrefix$userId');
    hasKeyNotifier.value = stored != null && stored.isNotEmpty;
  }

  Future<bool> hasLogoutKey(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('$_keyPrefix$userId');
    final exists = stored != null && stored.isNotEmpty;
    if (_activeUserId == userId) {
      hasKeyNotifier.value = exists;
    }
    return exists;
  }

  Future<String?> getStoredHash(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('$_keyPrefix$userId');
    return (stored != null && stored.isNotEmpty) ? stored : null;
  }

  Future<void> restoreHash(String userId, String hash) async {
    if (hash.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_keyPrefix$userId', hash);
    _activeUserId = userId;
    hasKeyNotifier.value = true;
  }

  Future<void> setLogoutKey(String userId, String rawKey) async {
    final salt = _generateSaltHex();
    final hash = _saltedHashKey(userId, rawKey, salt);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_keyPrefix$userId', hash);
    _activeUserId = userId;
    hasKeyNotifier.value = true;
    final currentUser = CloudSyncService().userNotifier.value;
    if (currentUser != null && currentUser.id == userId) {
      DeviceSessionService().savePersistentDeviceBinding(
        currentUser,
        logoutKeyHash: hash,
      );
    }
  }

  Future<bool> verifyLogoutKey(String userId, String rawKey) async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('$_keyPrefix$userId');
    if (stored == null || stored.isEmpty) return true;
    if (stored.startsWith('v3:')) {
      final parts = stored.split(':');
      if (parts.length != 3) return false;
      return _constantTimeEquals(stored, _saltedHashKey(userId, rawKey, parts[1]));
    }
    if (stored.startsWith('v2:')) {
      final ok = _constantTimeEquals(stored, _strongHashKey(userId, rawKey));
      if (ok) {
        await setLogoutKey(userId, rawKey);
      }
      return ok;
    }
    final ok = _constantTimeEquals(stored, _legacyHashKey(userId, rawKey));
    if (ok) {
      // Automatically upgrade legacy hash to salted iterated SHA-256
      await setLogoutKey(userId, rawKey);
    }
    return ok;
  }

  static final List<int> _k = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];

  static int _rotr(int x, int n) => ((x & 0xffffffff) >>> n) | ((x << (32 - n)) & 0xffffffff);

  static Uint8List _sha256(Uint8List data) {
    var h0 = 0x6a09e667;
    var h1 = 0xbb67ae85;
    var h2 = 0x3c6ef372;
    var h3 = 0xa54ff53a;
    var h4 = 0x510e527f;
    var h5 = 0x9b05688c;
    var h6 = 0x1f83d9ab;
    var h7 = 0x5be0cd19;

    final bitLen = data.length * 8;
    final padLen = ((56 - (data.length + 1) % 64) + 64) % 64;
    final padded = Uint8List(data.length + 1 + padLen + 8);
    padded.setAll(0, data);
    padded[data.length] = 0x80;
    final bd = ByteData.sublistView(padded);
    bd.setUint32(padded.length - 8, (bitLen ~/ 0x100000000) & 0xffffffff);
    bd.setUint32(padded.length - 4, bitLen & 0xffffffff);

    final w = List<int>.filled(64, 0);
    for (var offset = 0; offset < padded.length; offset += 64) {
      for (var i = 0; i < 16; i++) {
        w[i] = bd.getUint32(offset + i * 4);
      }
      for (var i = 16; i < 64; i++) {
        final s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        final s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
      }

      var a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7;
      for (var i = 0; i < 64; i++) {
        final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
        final ch = (e & f) ^ ((~e & 0xffffffff) & g);
        final temp1 = (h + s1 + ch + _k[i] + w[i]) & 0xffffffff;
        final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xffffffff;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xffffffff;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xffffffff;
      }

      h0 = (h0 + a) & 0xffffffff;
      h1 = (h1 + b) & 0xffffffff;
      h2 = (h2 + c) & 0xffffffff;
      h3 = (h3 + d) & 0xffffffff;
      h4 = (h4 + e) & 0xffffffff;
      h5 = (h5 + f) & 0xffffffff;
      h6 = (h6 + g) & 0xffffffff;
      h7 = (h7 + h) & 0xffffffff;
    }

    final out = Uint8List(32);
    final outBd = ByteData.sublistView(out);
    outBd.setUint32(0, h0);
    outBd.setUint32(4, h1);
    outBd.setUint32(8, h2);
    outBd.setUint32(12, h3);
    outBd.setUint32(16, h4);
    outBd.setUint32(20, h5);
    outBd.setUint32(24, h6);
    outBd.setUint32(28, h7);
    return out;
  }
}

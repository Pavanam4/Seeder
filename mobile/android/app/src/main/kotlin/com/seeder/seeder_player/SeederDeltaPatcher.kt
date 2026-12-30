package com.seeder.seeder_player

import android.content.Context
import android.os.Build
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.DataInputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.security.MessageDigest
import java.util.zip.GZIPInputStream

/**
 * Applies binary APK delta patches (`SDPATCH1`) directly against the currently
 * installed `applicationInfo.sourceDir` (`base.apk`) so small OTA updates only
 * download changed bytes while preserving the byte-for-bit v2/v3 APK signature.
 */
object SeederDeltaPatcher {
    private val MAGIC = byteArrayOf(
        'S'.code.toByte(),
        'D'.code.toByte(),
        'P'.code.toByte(),
        'A'.code.toByte(),
        'T'.code.toByte(),
        'C'.code.toByte(),
        'H'.code.toByte(),
        '1'.code.toByte()
    )
    private const val OP_COPY: Int = 1
    private const val OP_GZIP_LITERAL: Int = 2
    private const val OP_GZIP_ADD: Int = 3
    private const val PREF_APK_SHA_PATH = "installed_apk_sha_path"
    private const val PREF_APK_SHA_MTIME = "installed_apk_sha_mtime"
    private const val PREF_APK_SHA_VAL = "installed_apk_sha_val"

    fun primaryAbi(): String {
        return Build.SUPPORTED_ABIS.firstOrNull()?.trim()?.takeIf { it.isNotEmpty() } ?: "arm64-v8a"
    }

    fun getInstalledBuildNumber(context: Context): Int {
        return try {
            val info = context.packageManager.getPackageInfo(context.packageName, 0)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode.toInt()
            } else {
                @Suppress("DEPRECATION")
                info.versionCode
            }
        } catch (_: Exception) {
            0
        }
    }

    fun getInstalledApkSha256(context: Context): String {
        val sourcePath = context.applicationInfo.sourceDir ?: return ""
        val file = File(sourcePath)
        if (!file.exists()) return ""
        val mtime = file.lastModified()
        val prefs = context.getSharedPreferences("seeder_updater_cache", Context.MODE_PRIVATE)
        if (prefs.getString(PREF_APK_SHA_PATH, null) == sourcePath &&
            prefs.getLong(PREF_APK_SHA_MTIME, -1L) == mtime
        ) {
            val cached = prefs.getString(PREF_APK_SHA_VAL, null)
            if (!cached.isNullOrEmpty()) return cached
        }
        val sha = sha256Hex(file)
        prefs.edit()
            .putString(PREF_APK_SHA_PATH, sourcePath)
            .putLong(PREF_APK_SHA_MTIME, mtime)
            .putString(PREF_APK_SHA_VAL, sha)
            .apply()
        return sha
    }

    fun sha256Hex(file: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        val buf = ByteArray(65536)
        FileInputStream(file).use { fis ->
            while (true) {
                val n = fis.read(buf)
                if (n <= 0) break
                md.update(buf, 0, n)
            }
        }
        return md.digest().joinToString("") { "%02x".format(it) }
    }

    /**
     * Reconstructs [outputApkPath] from installed `sourceDir` + [patchPath].
     * Throws `IllegalStateException("BASE_MISMATCH")` if installed APK does not match patch base,
     * or `IllegalStateException("TARGET_HASH_MISMATCH")` if verification fails.
     */
    fun applyPatch(context: Context, patchPath: String, outputApkPath: String) {
        val sourcePath = context.applicationInfo.sourceDir
            ?: throw IllegalStateException("NO_SOURCE_APK")
        val sourceFile = File(sourcePath)
        if (!sourceFile.exists()) throw IllegalStateException("NO_SOURCE_APK")

        val installedSha = getInstalledApkSha256(context)
        val tmpFile = File("$outputApkPath.patching")
        if (tmpFile.exists()) tmpFile.delete()

        DataInputStream(BufferedInputStream(FileInputStream(patchPath), 65536)).use { dis ->
            val magicBuf = ByteArray(8)
            dis.readFully(magicBuf)
            if (!magicBuf.contentEquals(MAGIC)) {
                throw IllegalStateException("BAD_PATCH_MAGIC")
            }
            val oldHashBytes = ByteArray(32)
            dis.readFully(oldHashBytes)
            val expectedOldSha = oldHashBytes.joinToString("") { "%02x".format(it) }
            if (installedSha.isNotEmpty() && !expectedOldSha.equals(installedSha, ignoreCase = true)) {
                throw IllegalStateException("BASE_MISMATCH")
            }

            val newHashBytes = ByteArray(32)
            dis.readFully(newHashBytes)
            val expectedNewSha = newHashBytes.joinToString("") { "%02x".format(it) }
            val expectedNewSize = dis.readLong()
            if (expectedNewSize <= 0L || expectedNewSize > 512L * 1024L * 1024L) {
                throw IllegalStateException("CORRUPT_PATCH_BOUNDS")
            }

            val outMd = MessageDigest.getInstance("SHA-256")
            var writtenBytes = 0L

            RandomAccessFile(sourceFile, "r").use { baseRaf ->
                BufferedOutputStream(FileOutputStream(tmpFile), 65536).use { out ->
                    val copyBuf = ByteArray(65536)
                    val deltaBuf = ByteArray(65536)
                    while (true) {
                        val op = dis.read()
                        if (op == -1 || op == 0) break

                        when (op) {
                            OP_COPY -> {
                                val oldOff = dis.readLong()
                                var rem = dis.readInt()
                                if (oldOff < 0L || rem <= 0 || rem > 256 * 1024 * 1024) {
                                    throw IllegalStateException("CORRUPT_PATCH_BOUNDS")
                                }
                                baseRaf.seek(oldOff)
                                while (rem > 0) {
                                    val chunk = minOf(rem, copyBuf.size)
                                    baseRaf.readFully(copyBuf, 0, chunk)
                                    out.write(copyBuf, 0, chunk)
                                    outMd.update(copyBuf, 0, chunk)
                                    writtenBytes += chunk
                                    rem -= chunk
                                }
                            }
                            OP_GZIP_LITERAL -> {
                                val compLen = dis.readInt()
                                if (compLen <= 0 || compLen > 32 * 1024 * 1024) {
                                    throw IllegalStateException("CORRUPT_PATCH_BOUNDS")
                                }
                                val compBytes = ByteArray(compLen)
                                dis.readFully(compBytes)
                                GZIPInputStream(compBytes.inputStream()).use { gz ->
                                    while (true) {
                                        val n = gz.read(copyBuf)
                                        if (n <= 0) break
                                        out.write(copyBuf, 0, n)
                                        outMd.update(copyBuf, 0, n)
                                        writtenBytes += n
                                    }
                                }
                            }
                            OP_GZIP_ADD -> {
                                val oldOff = dis.readLong()
                                var rem = dis.readInt()
                                val compLen = dis.readInt()
                                if (oldOff < 0L || rem <= 0 || compLen <= 0 || compLen > 32 * 1024 * 1024) {
                                    throw IllegalStateException("CORRUPT_PATCH_BOUNDS")
                                }
                                val compBytes = ByteArray(compLen)
                                dis.readFully(compBytes)
                                baseRaf.seek(oldOff)
                                GZIPInputStream(compBytes.inputStream()).use { gz ->
                                    while (rem > 0) {
                                        val chunk = minOf(rem, deltaBuf.size)
                                        readExact(gz, deltaBuf, chunk)
                                        baseRaf.readFully(copyBuf, 0, chunk)
                                        for (i in 0 until chunk) {
                                            copyBuf[i] = ((copyBuf[i].toInt() + deltaBuf[i].toInt()) and 0xFF).toByte()
                                        }
                                        out.write(copyBuf, 0, chunk)
                                        outMd.update(copyBuf, 0, chunk)
                                        writtenBytes += chunk
                                        rem -= chunk
                                    }
                                }
                            }
                            else -> throw IllegalStateException("UNKNOWN_OP_$op")
                        }
                    }
                    out.flush()
                }
            }

            val actualNewSha = outMd.digest().joinToString("") { "%02x".format(it) }
            if (writtenBytes != expectedNewSize || !actualNewSha.equals(expectedNewSha, ignoreCase = true)) {
                tmpFile.delete()
                throw IllegalStateException("TARGET_HASH_MISMATCH")
            }
        }

        val finalOut = File(outputApkPath)
        if (finalOut.exists()) finalOut.delete()
        if (!tmpFile.renameTo(finalOut)) {
            tmpFile.copyTo(finalOut, overwrite = true)
            tmpFile.delete()
        }
    }

    private fun readExact(stream: GZIPInputStream, buf: ByteArray, len: Int) {
        var off = 0
        while (off < len) {
            val n = stream.read(buf, off, len - off)
            if (n <= 0) throw IllegalStateException("TRUNCATED_GZIP_STREAM")
            off += n
        }
    }
}

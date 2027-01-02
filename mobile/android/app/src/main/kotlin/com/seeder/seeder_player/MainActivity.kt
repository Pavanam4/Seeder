package com.seeder.seeder_player

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaRecorder
import android.media.audiofx.BassBoost
import android.media.audiofx.Equalizer
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.google.firebase.messaging.FirebaseMessaging
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.math.log10
import kotlin.math.sqrt

class MainActivity : AudioServiceActivity() {
    companion object {
        private const val PICK_BACKUP_REQ = 4812
        private const val PICK_COVER_REQ = 4813
        private const val RECORD_AUDIO_REQ = 4814
        private const val BLUETOOTH_CONNECT_REQ = 4815
    }

    private var _updaterChannel: MethodChannel? = null
    private var _micChannel: MethodChannel? = null
    private var _audioDeviceChannel: MethodChannel? = null
    private var _pendingNotifTrackJson: String? = null
    private var _pendingChallengeId: String? = null
    private var _pendingPickResult: MethodChannel.Result? = null
    private var _pendingCoverResult: MethodChannel.Result? = null
    private var _pendingMicPermResult: MethodChannel.Result? = null
    private var _pendingMicAction: String? = null
    private var _pendingBtPermResult: MethodChannel.Result? = null
    private var _speechRecognizer: SpeechRecognizer? = null
    private var _tuneAudioRecord: AudioRecord? = null
    @Volatile
    private var _isTuneCapturing: Boolean = false
    private var _tuneThread: Thread? = null

    private var _audioDeviceCallback: AudioDeviceCallback? = null
    private var _audioDeviceReceiver: BroadcastReceiver? = null
    private val _btBatteryCache = mutableMapOf<String, Int>()
    private var _fxSessionId: Int = -1
    private var _equalizer: Equalizer? = null
    private var _bassBoost: BassBoost? = null
    private var _currentSoundMode: String = "normal"
    private var _currentBassStrength: Int = 550

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "com.seeder.seeder_player/native_video",
            SeederVideoViewFactory(flutterEngine.dartExecutor.binaryMessenger)
        )
        setupAudioDeviceChannel(flutterEngine)
        val micChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.seeder.seeder_player/mic_finder")
        _micChannel = micChannel
        micChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "startTuneCapture" -> {
                    if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO)
                        != PackageManager.PERMISSION_GRANTED
                    ) {
                        _pendingMicPermResult = result
                        _pendingMicAction = "tune"
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(Manifest.permission.RECORD_AUDIO),
                            RECORD_AUDIO_REQ
                        )
                        return@setMethodCallHandler
                    }
                    beginTuneCapture(result)
                }
                "stopTuneCapture" -> {
                    stopTuneCaptureInternal()
                    result.success(true)
                }
                "startMicSongListen" -> {
                    if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO)
                        != PackageManager.PERMISSION_GRANTED
                    ) {
                        _pendingMicPermResult = result
                        _pendingMicAction = "speech"
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(Manifest.permission.RECORD_AUDIO),
                            RECORD_AUDIO_REQ
                        )
                        return@setMethodCallHandler
                    }
                    beginSpeechListen(result)
                }
                "stopMicSongListen" -> {
                    runOnUiThread {
                        try {
                            _speechRecognizer?.stopListening()
                        } catch (_: Exception) {}
                    }
                    result.success(true)
                }
                "cancelMicSongListen" -> {
                    stopTuneCaptureInternal()
                    runOnUiThread {
                        try {
                            _speechRecognizer?.cancel()
                            _speechRecognizer?.destroy()
                            _speechRecognizer = null
                        } catch (_: Exception) {}
                    }
                    result.success(true)
                }
                "isGoogleMusicFindAvailable" -> {
                    val intent = Intent("com.google.android.googlequicksearchbox.MUSIC_SEARCH").apply {
                        setPackage("com.google.android.googlequicksearchbox")
                    }
                    val resolved = packageManager.resolveActivity(intent, 0) != null
                    result.success(resolved)
                }
                "launchGoogleMusicFind" -> {
                    try {
                        val intent = Intent("com.google.android.googlequicksearchbox.MUSIC_SEARCH").apply {
                            setPackage("com.google.android.googlequicksearchbox")
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        if (packageManager.resolveActivity(intent, 0) != null) {
                            startActivity(intent)
                            result.success(true)
                        } else {
                            val fallback = Intent("com.google.android.googlequicksearchbox.MUSIC_SEARCH").apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            if (packageManager.resolveActivity(fallback, 0) != null) {
                                startActivity(fallback)
                                result.success(true)
                            } else {
                                result.success(false)
                            }
                        }
                    } catch (e: Exception) {
                        result.error("GOOGLE_MUSIC_FIND_FAILED", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.seeder.seeder_player/updater")
        _updaterChannel = channel
        channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (!path.isNullOrBlank()) {
                            try {
                                val file = File(path).canonicalFile
                                val allowedFilesBase = filesDir.canonicalFile.path
                                val allowedCacheBase = cacheDir.canonicalFile.path
                                val insidePrivateStorage =
                                    file.path.startsWith("$allowedFilesBase${File.separator}") ||
                                        file.path.startsWith("$allowedCacheBase${File.separator}")
                                if (!insidePrivateStorage || !file.exists() || !file.name.endsWith(".apk", ignoreCase = true)) {
                                    result.error("UNSAFE_PATH", "Installer blocked untrusted APK path", null)
                                    return@setMethodCallHandler
                                }
                                val uri = FileProvider.getUriForFile(
                                    this,
                                    "$packageName.fileprovider",
                                    file
                                )
                                val intent = Intent(Intent.ACTION_VIEW).apply {
                                    setDataAndType(uri, "application/vnd.android.package-archive")
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                }
                                startActivity(intent)
                                result.success(true)
                            } catch (e: Exception) {
                                result.error("INSTALL_FAILED", e.message, null)
                            }
                        } else {
                            result.error("INVALID_PATH", "APK path is empty", null)
                        }
                    }
                    "getInstalledApkInfo" -> {
                        Thread {
                            try {
                                val abi = SeederDeltaPatcher.primaryAbi()
                                val sha = SeederDeltaPatcher.getInstalledApkSha256(this)
                                val buildNo = SeederDeltaPatcher.getInstalledBuildNumber(this)
                                runOnUiThread {
                                    result.success(
                                        mapOf(
                                            "abi" to abi,
                                            "sha256" to sha,
                                            "buildNumber" to buildNo
                                        )
                                    )
                                }
                            } catch (e: Exception) {
                                runOnUiThread {
                                    result.success(
                                        mapOf(
                                            "abi" to SeederDeltaPatcher.primaryAbi(),
                                            "sha256" to "",
                                            "buildNumber" to 0
                                        )
                                    )
                                }
                            }
                        }.start()
                    }
                    "applyDeltaPatch" -> {
                        val patchPath = call.argument<String>("patchPath")
                        val outputApkPath = call.argument<String>("outputApkPath")
                        if (patchPath.isNullOrBlank() || outputApkPath.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "patchPath and outputApkPath required", null)
                        } else {
                            Thread {
                                try {
                                    SeederDeltaPatcher.applyPatch(this, patchPath, outputApkPath)
                                    runOnUiThread { result.success(true) }
                                } catch (e: Exception) {
                                    runOnUiThread {
                                        result.error("PATCH_FAILED", e.message ?: "Patch failed", null)
                                    }
                                }
                            }.start()
                        }
                    }
                    "openUrl" -> {
                        val url = call.argument<String>("url")?.trim()
                        if (!url.isNullOrBlank()) {
                            try {
                                val parsed = Uri.parse(url)
                                val scheme = parsed.scheme?.lowercase()
                                if ((scheme != "https" && scheme != "http") || parsed.host.isNullOrBlank()) {
                                    result.error("UNSAFE_URL", "Only http/https URLs are permitted", null)
                                    return@setMethodCallHandler
                                }
                                val intent = Intent(Intent.ACTION_VIEW, parsed).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                                result.success(true)
                            } catch (e: Exception) {
                                result.error("OPEN_FAILED", e.message, null)
                            }
                        } else {
                            result.error("INVALID_URL", "URL is empty", null)
                        }
                    }
                    "openEmailApp" -> {
                        try {
                            val intent = Intent.makeMainSelectorActivity(
                                Intent.ACTION_MAIN,
                                Intent.CATEGORY_APP_EMAIL
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            try {
                                val fallback = Intent(Intent.ACTION_MAIN).apply {
                                    addCategory(Intent.CATEGORY_APP_EMAIL)
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(Intent.createChooser(fallback, "Open email app").apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                })
                                result.success(true)
                            } catch (e2: Exception) {
                                result.error("NO_EMAIL_APP", e2.message, null)
                            }
                        }
                    }
                    "showNotification" -> {
                        val id = call.argument<Int>("id") ?: 5001
                        val title = call.argument<String>("title") ?: "Seeder"
                        val body = call.argument<String>("body") ?: ""
                        val channelKey = call.argument<String>("channel") ?: "alerts"
                        val trackJson = call.argument<String>("trackJson")
                        val channelId = if (channelKey == "picks") {
                            SeederBackgroundCheckService.CHANNEL_PICKS_ID
                        } else {
                            SeederBackgroundCheckService.CHANNEL_ID
                        }
                        if (body.isNotBlank()) {
                            SeederBackgroundCheckService.showNotification(
                                this,
                                id,
                                title,
                                body,
                                channelId,
                                trackJson
                            )
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    }
                    "consumePendingNotificationTrack" -> {
                        val pending = _pendingNotifTrackJson
                        _pendingNotifTrackJson = null
                        result.success(pending)
                    }
                    "consumePendingChallengeId" -> {
                        val pending = _pendingChallengeId
                        _pendingChallengeId = null
                        result.success(pending)
                    }
                    "showSecurityCodeNotification" -> {
                        val docId = call.argument<String>("docId") ?: ""
                        val code = call.argument<String>("code") ?: ""
                        val deviceName = call.argument<String>("deviceName") ?: "Web Browser"
                        val fromPoll = call.argument<Boolean>("fromPoll") ?: true
                        if (docId.isNotBlank() && code.isNotBlank()) {
                            SeederBackgroundCheckService.showSecurityCodeNotification(
                                this,
                                docId = docId,
                                code = code,
                                deviceName = deviceName,
                                fromPoll = fromPoll
                            )
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    }
                    "dismissSecurityCodeNotification" -> {
                        val docId = call.argument<String>("docId") ?: ""
                        val markHandled = call.argument<Boolean>("markHandled") ?: true
                        SeederBackgroundCheckService.dismissSecurityCodeNotification(
                            this,
                            docId = docId,
                            markHandled = markHandled
                        )
                        result.success(true)
                    }
                    "syncAuthUserKey" -> {
                        val userKey = call.argument<String>("userKey")?.trim() ?: ""
                        val idToken = call.argument<String>("idToken")?.trim() ?: ""
                        val prefs = getSharedPreferences(
                            SeederBackgroundCheckService.PREFS_NAME,
                            android.content.Context.MODE_PRIVATE
                        )
                        val ed = prefs.edit()
                        if (userKey.isEmpty()) {
                            ed.remove("active_auth_user_key")
                            ed.remove("active_id_token")
                        } else {
                            ed.putString("active_auth_user_key", userKey)
                            if (idToken.isNotEmpty()) {
                                ed.putString("active_id_token", idToken)
                            }
                        }
                        ed.apply()
                        XmasNotificationReceiver.scheduleSecurityCheckAlarm(this)
                        result.success(true)
                    }
                    "syncAuthToken" -> {
                        val idToken = call.argument<String>("idToken")?.trim() ?: ""
                        val prefs = getSharedPreferences(
                            SeederBackgroundCheckService.PREFS_NAME,
                            android.content.Context.MODE_PRIVATE
                        )
                        if (idToken.isEmpty()) {
                            prefs.edit().remove("active_id_token").apply()
                        } else {
                            prefs.edit().putString("active_id_token", idToken).apply()
                        }
                        result.success(true)
                    }
                    "getFcmToken" -> {
                        val prefs = getSharedPreferences(
                            SeederBackgroundCheckService.PREFS_NAME,
                            android.content.Context.MODE_PRIVATE
                        )
                        val cached = prefs.getString("fcm_token", null)
                        try {
                            FirebaseMessaging.getInstance().token
                                .addOnSuccessListener { token ->
                                    if (!token.isNullOrBlank()) {
                                        prefs.edit().putString("fcm_token", token).apply()
                                        result.success(token)
                                    } else {
                                        result.success(cached ?: "")
                                    }
                                }
                                .addOnFailureListener {
                                    result.success(cached ?: "")
                                }
                        } catch (_: Exception) {
                            result.success(cached ?: "")
                        }
                    }
                    "saveBackupJsonToDownloads" -> {
                        val rawName = call.argument<String>("filename") ?: "seeder_music_backup.json"
                        val filename = File(rawName).name
                            .replace(Regex("[^A-Za-z0-9._-]"), "_")
                            .takeIf { it.isNotBlank() && it != "." && it != ".." }
                            ?: "seeder_music_backup.json"
                        val content = call.argument<String>("content") ?: ""
                        if (content.isBlank()) {
                            result.error("EMPTY_BACKUP", "Backup content is empty", null)
                            return@setMethodCallHandler
                        }
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                val values = ContentValues().apply {
                                    put(MediaStore.MediaColumns.DISPLAY_NAME, filename)
                                    put(MediaStore.MediaColumns.MIME_TYPE, "application/json")
                                    put(
                                        MediaStore.MediaColumns.RELATIVE_PATH,
                                        "${Environment.DIRECTORY_DOWNLOADS}/Seeder"
                                    )
                                }
                                val uri = contentResolver.insert(
                                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                                    values
                                ) ?: throw IllegalStateException("Could not create Downloads file")
                                contentResolver.openOutputStream(uri)?.use { out ->
                                    out.write(content.toByteArray(Charsets.UTF_8))
                                } ?: throw IllegalStateException("Could not open Downloads stream")
                                result.success("Downloads/Seeder/$filename")
                            } else {
                                @Suppress("DEPRECATION")
                                val dir = File(
                                    Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                                    "Seeder"
                                )
                                if (!dir.exists()) dir.mkdirs()
                                val outFile = File(dir, filename)
                                outFile.writeText(content, Charsets.UTF_8)
                                result.success(outFile.absolutePath)
                            }
                        } catch (e: Exception) {
                            result.error("EXPORT_FAILED", e.message, null)
                        }
                    }
                    "pickBackupJsonFile" -> {
                        if (_pendingPickResult != null) {
                            result.error("BUSY", "File picker already open", null)
                            return@setMethodCallHandler
                        }
                        _pendingPickResult = result
                        try {
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                                putExtra(
                                    Intent.EXTRA_MIME_TYPES,
                                    arrayOf("application/json", "text/plain", "application/octet-stream")
                                )
                            }
                            startActivityForResult(intent, PICK_BACKUP_REQ)
                        } catch (e: Exception) {
                            _pendingPickResult = null
                            result.error("PICK_FAILED", e.message, null)
                        }
                    }
                    "syncNotificationProfile" -> {
                        try {
                            val prefs = getSharedPreferences(
                                SeederBackgroundCheckService.PREFS_NAME,
                                android.content.Context.MODE_PRIVATE
                            )
                            val searches = call.argument<String>("searches") ?: "[]"
                            val artists = call.argument<String>("artists") ?: "[]"
                            val recentIds = call.argument<String>("recentIds") ?: "[]"
                            val language = call.argument<String>("language") ?: "all"
                            val smartEnabled = call.argument<Boolean>("smartEnabled") ?: true
                            prefs.edit()
                                .putString("user_searches", searches)
                                .putString("user_artists", artists)
                                .putString("user_recent_ids", recentIds)
                                .putString("user_language", language)
                                .putBoolean("smart_notifs_enabled", smartEnabled)
                                .apply()
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "markSmartNotifSent" -> {
                        try {
                            val prefs = getSharedPreferences(
                                SeederBackgroundCheckService.PREFS_NAME,
                                android.content.Context.MODE_PRIVATE
                            )
                            val trackId = call.argument<String>("trackId") ?: ""
                            val titleKey = call.argument<String>("titleKey") ?: ""
                            val nowMs = System.currentTimeMillis()
                            val todayStr = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US)
                                .format(java.util.Date(nowMs))
                            val prevDate = prefs.getString("smart_notif_date", "")
                            val prevCount = if (prevDate == todayStr) prefs.getInt("smart_notif_count_today", 0) else 0

                            val prevIds = org.json.JSONArray(prefs.getString("notified_track_ids", "[]") ?: "[]")
                            val newIds = org.json.JSONArray().apply {
                                if (trackId.isNotBlank()) put(trackId)
                                for (i in 0 until prevIds.length().coerceAtMost(29)) put(prevIds.optString(i))
                            }
                            val prevKeys = org.json.JSONArray(prefs.getString("notified_title_keys", "[]") ?: "[]")
                            val newKeys = org.json.JSONArray().apply {
                                if (titleKey.isNotBlank()) put(titleKey)
                                for (i in 0 until prevKeys.length().coerceAtMost(29)) put(prevKeys.optString(i))
                            }

                            prefs.edit()
                                .putLong("last_smart_notif_ms", nowMs)
                                .putLong("last_any_notif_ms", nowMs)
                                .putString("smart_notif_date", todayStr)
                                .putInt("smart_notif_count_today", prevCount + 1)
                                .putString("notified_track_ids", newIds.toString())
                                .putString("notified_title_keys", newKeys.toString())
                                .apply()
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "rescheduleXmasAlarm" -> {
                        val date = call.argument<String>("date")
                        val time = call.argument<String>("time")
                        XmasNotificationReceiver.scheduleMidnightAlarm(this, date, time)
                        result.success(true)
                    }
                    "rescheduleBackgroundServices" -> {
                        SeederBackgroundCheckService.schedule(this)
                        XmasNotificationReceiver.schedulePeriodicBgAlarm(this, forceReschedule = true)
                        XmasNotificationReceiver.scheduleSecurityCheckAlarm(this)
                        triggerImmediateAlertCheck(force = true)
                        result.success(true)
                    }
                    "runBackgroundCheckNow" -> {
                        triggerImmediateAlertCheck(force = false)
                        result.success(true)
                    }
                    "updateWidget" -> {
                        val title = call.argument<String>("title") ?: "Seeder Music"
                        val artist = call.argument<String>("artist") ?: "Tap to open player"
                        val isPlaying = call.argument<Boolean>("isPlaying") ?: false
                        val artUrl = call.argument<String>("artUrl")
                        SeederPlayerWidgetProvider.updateState(this, title, artist, isPlaying, artUrl)
                        result.success(true)
                    }
                    "hasNotificationPermission" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            val granted = ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.POST_NOTIFICATIONS
                            ) == PackageManager.PERMISSION_GRANTED
                            result.success(granted)
                        } else {
                            result.success(true)
                        }
                    }
                    "requestNotificationPermission" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                1001
                            )
                        }
                        result.success(true)
                    }
                    "isBatteryOptimizationIgnored" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            try {
                                val pm = getSystemService(android.content.Context.POWER_SERVICE) as android.os.PowerManager
                                result.success(pm.isIgnoringBatteryOptimizations(packageName))
                            } catch (_: Exception) {
                                result.success(true)
                            }
                        } else {
                            result.success(true)
                        }
                    }
                    "requestIgnoreBatteryOptimizations" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            try {
                                val intent = Intent(
                                    android.provider.Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                                    Uri.parse("package:$packageName")
                                ).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                                result.success(true)
                            } catch (_: Exception) {
                                try {
                                    val fallback = Intent(
                                        android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                        Uri.parse("package:$packageName")
                                    ).apply {
                                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                    startActivity(fallback)
                                    result.success(true)
                                } catch (e: Exception) {
                                    result.error("BATTERY_SETTINGS_FAILED", e.message, null)
                                }
                            }
                        } else {
                            result.success(true)
                        }
                    }
                    "getAndroidId" -> {
                        try {
                            val androidId = android.provider.Settings.Secure.getString(
                                contentResolver,
                                android.provider.Settings.Secure.ANDROID_ID
                            )
                            result.success(androidId ?: "")
                        } catch (_: Exception) {
                            result.success("")
                        }
                    }
                    "getDeviceTelemetry" -> {
                        try {
                            val androidId = android.provider.Settings.Secure.getString(
                                contentResolver,
                                android.provider.Settings.Secure.ANDROID_ID
                            ) ?: ""
                            val pInfo = packageManager.getPackageInfo(packageName, 0)
                            val verCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                pInfo.longVersionCode.toInt()
                            } else {
                                @Suppress("DEPRECATION")
                                pInfo.versionCode
                            }
                            result.success(
                                mapOf(
                                    "androidId" to androidId,
                                    "manufacturer" to (Build.MANUFACTURER ?: ""),
                                    "brand" to (Build.BRAND ?: ""),
                                    "model" to (Build.MODEL ?: ""),
                                    "device" to (Build.DEVICE ?: ""),
                                    "androidVersion" to (Build.VERSION.RELEASE ?: ""),
                                    "sdkInt" to Build.VERSION.SDK_INT,
                                    "appVersion" to (pInfo.versionName ?: ""),
                                    "buildNumber" to verCode
                                )
                            )
                        } catch (_: Exception) {
                            result.success(emptyMap<String, Any>())
                        }
                    }
                    "pickPlaylistCoverImage" -> {
                        if (_pendingCoverResult != null) {
                            result.error("BUSY", "Image picker already open", null)
                            return@setMethodCallHandler
                        }
                        _pendingCoverResult = result
                        try {
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "image/*"
                            }
                            startActivityForResult(intent, PICK_COVER_REQ)
                        } catch (e: Exception) {
                            _pendingCoverResult = null
                            result.error("PICK_COVER_FAILED", e.message, null)
                        }
                    }
                    "openNotificationSettings" -> {
                        try {
                            val intent = Intent().apply {
                                action = android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS
                                putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, packageName)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SETTINGS_FAILED", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun beginTuneCapture(result: MethodChannel.Result) {
        stopTuneCaptureInternal()
        runOnUiThread {
            try {
                _speechRecognizer?.cancel()
                _speechRecognizer?.destroy()
                _speechRecognizer = null
            } catch (_: Exception) {}
        }

        try {
            val sampleRate = 16000
            val minBuf = AudioRecord.getMinBufferSize(
                sampleRate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT
            ).coerceAtLeast(3200)
            val recorder = AudioRecord(
                MediaRecorder.AudioSource.MIC,
                sampleRate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                minBuf * 2
            )
            if (recorder.state != AudioRecord.STATE_INITIALIZED) {
                recorder.release()
                result.error("MIC_INIT_FAILED", "Could not initialize microphone recorder", null)
                return
            }

            _tuneAudioRecord = recorder
            _isTuneCapturing = true
            recorder.startRecording()

            val chunkBytes = 1600 // 800 samples = 50ms at 16kHz
            _tuneThread = Thread {
                val buf = ByteArray(chunkBytes)
                while (_isTuneCapturing) {
                    val read = try {
                        recorder.read(buf, 0, buf.size)
                    } catch (_: Exception) {
                        -1
                    }
                    if (read <= 0) {
                        if (!_isTuneCapturing) break
                        continue
                    }

                    // Compute normalized RMS dB level (mapped cleanly to [-2..10] scale)
                    var sumSq = 0.0
                    val sampleCount = read / 2
                    for (i in 0 until sampleCount) {
                        val lo = buf[i * 2].toInt() and 0xFF
                        val hi = buf[i * 2 + 1].toInt()
                        val sample = ((hi shl 8) or lo).toShort().toDouble()
                        sumSq += sample * sample
                    }
                    val rms = if (sampleCount > 0) sqrt(sumSq / sampleCount) else 0.0
                    val db = if (rms > 1.0) 20.0 * log10(rms / 32768.0) else -60.0
                    val mappedRms = (((db + 52.0) / 42.0) * 12.0 - 2.0).coerceIn(-2.0, 10.0)

                    val copy = buf.copyOf(read)
                    runOnUiThread {
                        if (_isTuneCapturing) {
                            _micChannel?.invokeMethod("onMicRms", mappedRms)
                            _micChannel?.invokeMethod("onTunePcm", copy)
                        }
                    }
                }
            }.apply {
                isDaemon = true
                start()
            }

            result.success(true)
        } catch (e: Exception) {
            stopTuneCaptureInternal()
            result.error("TUNE_CAPTURE_FAILED", e.message, null)
        }
    }

    private fun stopTuneCaptureInternal() {
        _isTuneCapturing = false
        try {
            _tuneAudioRecord?.stop()
        } catch (_: Exception) {}
        try {
            _tuneAudioRecord?.release()
        } catch (_: Exception) {}
        _tuneAudioRecord = null
        _tuneThread = null
    }

    override fun onDestroy() {
        stopTuneCaptureInternal()
        releaseAudioEffects()
        try {
            val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && _audioDeviceCallback != null) {
                am?.unregisterAudioDeviceCallback(_audioDeviceCallback)
            }
        } catch (_: Exception) {}
        _audioDeviceCallback = null
        try {
            if (_audioDeviceReceiver != null) {
                unregisterReceiver(_audioDeviceReceiver)
            }
        } catch (_: Exception) {}
        _audioDeviceReceiver = null
        try {
            _speechRecognizer?.destroy()
        } catch (_: Exception) {}
        _speechRecognizer = null
        super.onDestroy()
    }

    private fun beginSpeechListen(result: MethodChannel.Result) {
        stopTuneCaptureInternal()
        runOnUiThread {
            if (!SpeechRecognizer.isRecognitionAvailable(this)) {
                result.error("NO_SPEECH_SERVICE", "Voice recognition is unavailable on this device.", null)
                return@runOnUiThread
            }
            try {
                _speechRecognizer?.destroy()
                val recognizer = SpeechRecognizer.createSpeechRecognizer(this)
                _speechRecognizer = recognizer
                recognizer.setRecognitionListener(object : RecognitionListener {
                    override fun onReadyForSpeech(params: Bundle?) {
                        _micChannel?.invokeMethod("onMicReady", true)
                    }
                    override fun onBeginningOfSpeech() {}
                    override fun onRmsChanged(rmsdB: Float) {
                        _micChannel?.invokeMethod("onMicRms", rmsdB.toDouble())
                    }
                    override fun onBufferReceived(buffer: ByteArray?) {}
                    override fun onEndOfSpeech() {
                        _micChannel?.invokeMethod("onMicEnd", true)
                    }
                    override fun onError(error: Int) {
                        _micChannel?.invokeMethod("onMicError", error)
                    }
                    override fun onResults(results: Bundle?) {
                        val matches = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        val text = matches?.firstOrNull() ?: ""
                        _micChannel?.invokeMethod("onMicFinal", text)
                    }
                    override fun onPartialResults(partialResults: Bundle?) {
                        val matches = partialResults?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        val text = matches?.firstOrNull() ?: ""
                        if (text.isNotBlank()) {
                            _micChannel?.invokeMethod("onMicPartial", text)
                        }
                    }
                    override fun onEvent(eventType: Int, params: Bundle?) {}
                })
                val recIntent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                    putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 3)
                }
                recognizer.startListening(recIntent)
                result.success(true)
            } catch (e: Exception) {
                result.error("MIC_FAILED", e.message, null)
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == RECORD_AUDIO_REQ) {
            val pending = _pendingMicPermResult
            val action = _pendingMicAction
            _pendingMicPermResult = null
            _pendingMicAction = null
            if (pending != null) {
                if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                    if (action == "tune") {
                        beginTuneCapture(pending)
                    } else {
                        beginSpeechListen(pending)
                    }
                } else {
                    pending.error("MIC_PERMISSION_DENIED", "Microphone permission denied", null)
                }
            }
        } else if (requestCode == BLUETOOTH_CONNECT_REQ) {
            val pending = _pendingBtPermResult
            _pendingBtPermResult = null
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            pending?.success(granted)
            pushAudioDeviceSnapshot()
        }
    }

    private fun setupAudioDeviceChannel(flutterEngine: FlutterEngine) {
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.seeder.seeder_player/audio_devices")
        _audioDeviceChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getConnectedDeviceInfo" -> result.success(queryConnectedAudioDeviceInfo())
                "requestBluetoothPermission" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
                        result.success(true)
                        return@setMethodCallHandler
                    }
                    if (ContextCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT)
                        == PackageManager.PERMISSION_GRANTED
                    ) {
                        result.success(true)
                        pushAudioDeviceSnapshot()
                        return@setMethodCallHandler
                    }
                    _pendingBtPermResult = result
                    ActivityCompat.requestPermissions(
                        this,
                        arrayOf(Manifest.permission.BLUETOOTH_CONNECT),
                        BLUETOOTH_CONNECT_REQ
                    )
                }
                "setMediaVolume" -> {
                    val vol = call.argument<Int>("volume") ?: 0
                    try {
                        val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        val maxVol = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                        val clamped = vol.coerceIn(0, maxVol)
                        audioManager.setStreamVolume(AudioManager.STREAM_MUSIC, clamped, 0)
                        result.success(queryConnectedAudioDeviceInfo())
                    } catch (e: Exception) {
                        result.error("VOL_ERROR", e.message, null)
                    }
                }
                "setSoundProfile" -> {
                    val sessionId = call.argument<Int>("sessionId") ?: 0
                    val mode = call.argument<String>("mode") ?: "normal"
                    val bass = call.argument<Int>("bassStrength") ?: _currentBassStrength
                    applyEarbudsSoundProfile(sessionId, mode, bass)
                    result.success(queryConnectedAudioDeviceInfo())
                }
                "openBluetoothSettings" -> {
                    try {
                        val intent = Intent(Settings.ACTION_BLUETOOTH_SETTINGS).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("OPEN_BT_FAILED", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
        registerAudioDeviceListeners()
    }

    private fun hasBtConnectPermission(): Boolean {
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            ContextCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED
    }

    private fun registerAudioDeviceListeners() {
        val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && _audioDeviceCallback == null) {
            val cb = object : AudioDeviceCallback() {
                override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>?) {
                    pushAudioDeviceSnapshot()
                }
                override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>?) {
                    pushAudioDeviceSnapshot()
                }
            }
            _audioDeviceCallback = cb
            audioManager.registerAudioDeviceCallback(cb, Handler(Looper.getMainLooper()))
        }
        if (_audioDeviceReceiver == null) {
            val receiver = object : BroadcastReceiver() {
                override fun onReceive(ctx: Context?, intent: Intent?) {
                    val action = intent?.action ?: return
                    if (action == "android.bluetooth.device.action.BATTERY_LEVEL_CHANGED") {
                        val dev = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
                        } else {
                            @Suppress("DEPRECATION")
                            intent.getParcelableExtra<BluetoothDevice>(BluetoothDevice.EXTRA_DEVICE)
                        }
                        val level = intent.getIntExtra("android.bluetooth.device.extra.BATTERY_LEVEL", -1)
                        if (dev != null && level in 0..100) {
                            _btBatteryCache[dev.address] = level
                        }
                    }
                    pushAudioDeviceSnapshot()
                }
            }
            _audioDeviceReceiver = receiver
            val filter = IntentFilter().apply {
                addAction("android.bluetooth.device.action.BATTERY_LEVEL_CHANGED")
                addAction(BluetoothAdapter.ACTION_CONNECTION_STATE_CHANGED)
                addAction(BluetoothDevice.ACTION_ACL_CONNECTED)
                addAction(BluetoothDevice.ACTION_ACL_DISCONNECTED)
                addAction(AudioManager.ACTION_HEADSET_PLUG)
                addAction("android.media.VOLUME_CHANGED_ACTION")
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
            } else {
                registerReceiver(receiver, filter)
            }
        }
    }

    private fun pushAudioDeviceSnapshot() {
        runOnUiThread {
            try {
                _audioDeviceChannel?.invokeMethod("onAudioDeviceChanged", queryConnectedAudioDeviceInfo())
            } catch (_: Exception) {}
        }
    }

    @SuppressLint("MissingPermission")
    private fun queryConnectedAudioDeviceInfo(): Map<String, Any?> {
        val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val currentVol = audioManager.getStreamVolume(AudioManager.STREAM_MUSIC)
        val maxVol = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
        val hasPerm = hasBtConnectPermission()

        var connected = false
        var deviceName = ""
        var deviceAddress = ""
        var transport = "speaker"
        var batteryLevel = -1

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val outputs = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
            // Prioritize Bluetooth A2DP / BLE headset over wired/USB
            val btDeviceInfo = outputs.firstOrNull {
                it.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                    (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && it.type == AudioDeviceInfo.TYPE_BLE_HEADSET) ||
                    (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && it.type == AudioDeviceInfo.TYPE_BLE_SPEAKER) ||
                    it.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO
            }
            val wiredInfo = outputs.firstOrNull {
                it.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                    it.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
                    (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && it.type == AudioDeviceInfo.TYPE_USB_HEADSET)
            }
            val chosen = btDeviceInfo ?: wiredInfo
            if (chosen != null) {
                connected = true
                val prodName = chosen.productName?.toString()?.trim() ?: ""
                if (prodName.isNotEmpty() && !prodName.equals("Android", ignoreCase = true)) {
                    deviceName = prodName
                }
                transport = when {
                    btDeviceInfo != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                        (chosen.type == AudioDeviceInfo.TYPE_BLE_HEADSET || chosen.type == AudioDeviceInfo.TYPE_BLE_SPEAKER) -> "ble"
                    btDeviceInfo != null -> "bluetooth"
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && chosen.type == AudioDeviceInfo.TYPE_USB_HEADSET -> "usb"
                    else -> "wired"
                }
            }
        }

        if (hasPerm) {
            try {
                val btManager = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
                val bonded = btManager?.adapter?.bondedDevices
                if (bonded != null) {
                    val isConnectedMethod = BluetoothDevice::class.java.getMethod("isConnected")
                    val batteryMethod = BluetoothDevice::class.java.getMethod("getBatteryLevel")
                    for (dev in bonded) {
                        val devConnected = (isConnectedMethod.invoke(dev) as? Boolean) == true
                        if (devConnected) {
                            val btName = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                                (dev.alias ?: dev.name ?: "").trim()
                            } else {
                                (dev.name ?: "").trim()
                            }
                            // Only treat audio/headset or matching device as audio earbuds
                            val majorClass = dev.bluetoothClass?.majorDeviceClass
                            val isAudioBt = majorClass == android.bluetooth.BluetoothClass.Device.Major.AUDIO_VIDEO ||
                                transport == "bluetooth" || transport == "ble" ||
                                (deviceName.isNotEmpty() && btName.equals(deviceName, ignoreCase = true))
                            if (!isAudioBt) continue

                            connected = true
                            if (transport == "speaker") transport = "bluetooth"
                            if (btName.isNotEmpty()) deviceName = btName
                            deviceAddress = dev.address ?: ""
                            val reported = (batteryMethod.invoke(dev) as? Int) ?: -1
                            if (reported in 0..100) {
                                batteryLevel = reported
                                _btBatteryCache[deviceAddress] = reported
                            } else {
                                batteryLevel = _btBatteryCache[deviceAddress] ?: -1
                            }
                            break
                        }
                    }
                }
            } catch (_: Exception) {}
        }

        if (connected && deviceName.isEmpty()) {
            deviceName = when (transport) {
                "bluetooth", "ble" -> "Bluetooth Audio"
                "usb" -> "USB Headset"
                "wired" -> "Wired Earphones"
                else -> "Audio Device"
            }
        }

        return mapOf(
            "connected" to connected,
            "name" to deviceName,
            "address" to deviceAddress,
            "transport" to transport,
            "batteryLevel" to batteryLevel,
            "hasBluetoothPermission" to hasPerm,
            "volume" to currentVol,
            "maxVolume" to maxVol,
            "soundMode" to _currentSoundMode,
            "bassStrength" to _currentBassStrength
        )
    }

    private fun releaseAudioEffects() {
        try {
            _equalizer?.release()
        } catch (_: Exception) {}
        try {
            _bassBoost?.release()
        } catch (_: Exception) {}
        _equalizer = null
        _bassBoost = null
        _fxSessionId = -1
    }

    private fun applyEarbudsSoundProfile(sessionId: Int, mode: String, bassStrength: Int) {
        _currentSoundMode = mode
        _currentBassStrength = bassStrength.coerceIn(0, 1000)
        val effectiveSession = if (sessionId > 0) sessionId else 0
        try {
            if (_fxSessionId != effectiveSession) {
                releaseAudioEffects()
                _fxSessionId = effectiveSession
                _equalizer = Equalizer(0, effectiveSession)
                _bassBoost = BassBoost(0, effectiveSession)
            }
            val eq = _equalizer
            val bass = _bassBoost
            if (mode == "normal") {
                eq?.enabled = false
                bass?.enabled = false
                return
            }
            if (bass != null) {
                val str = when (mode) {
                    "bass" -> _currentBassStrength.coerceAtLeast(450)
                    "spatial" -> (_currentBassStrength * 0.65).toInt().coerceIn(200, 750)
                    else -> 120
                }
                if (bass.strengthSupported) {
                    bass.setStrength(str.toShort())
                }
                bass.enabled = mode == "bass" || mode == "spatial"
            }
            if (eq != null) {
                val numBands = eq.numberOfBands.toInt().coerceAtLeast(1)
                val range = eq.bandLevelRange
                val minLvl = range[0].toInt()
                val maxLvl = range[1].toInt()
                for (band in 0 until numBands) {
                    val centerHz = eq.getCenterFreq(band.toShort()) / 1000
                    val target = when (mode) {
                        "bass" -> when {
                            centerHz < 200 -> (maxLvl * 0.68).toInt()
                            centerHz < 600 -> (maxLvl * 0.25).toInt()
                            centerHz > 4000 -> (maxLvl * 0.20).toInt()
                            else -> 0
                        }
                        "vocal" -> when {
                            centerHz in 700..4000 -> (maxLvl * 0.58).toInt()
                            centerHz < 180 -> (minLvl * 0.20).toInt()
                            else -> (maxLvl * 0.15).toInt()
                        }
                        "spatial" -> when {
                            centerHz < 180 -> (maxLvl * 0.45).toInt()
                            centerHz > 3500 -> (maxLvl * 0.62).toInt()
                            centerHz in 400..1500 -> (minLvl * 0.15).toInt()
                            else -> 0
                        }
                        else -> 0
                    }.coerceIn(minLvl, maxLvl)
                    eq.setBandLevel(band.toShort(), target.toShort())
                }
                eq.enabled = true
            }
        } catch (_: Exception) {
            releaseAudioEffects()
        }
    }

    private fun captureNotificationIntent(intent: Intent?, dispatchNow: Boolean) {
        val trackJson = intent?.getStringExtra("seeder_notif_track")
        if (!trackJson.isNullOrBlank()) {
            intent.removeExtra("seeder_notif_track")
            if (dispatchNow && _updaterChannel != null) {
                _updaterChannel?.invokeMethod("onNotificationTrackTap", trackJson)
            } else {
                _pendingNotifTrackJson = trackJson
            }
        }
        val challengeId = intent?.getStringExtra("seeder_login_challenge_id")
        if (!challengeId.isNullOrBlank()) {
            intent.removeExtra("seeder_login_challenge_id")
            if (dispatchNow && _updaterChannel != null) {
                _updaterChannel?.invokeMethod("onLoginChallengeTap", challengeId)
            } else {
                _pendingChallengeId = challengeId
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureNotificationIntent(intent, dispatchNow = true)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == PICK_BACKUP_REQ) {
            val pending = _pendingPickResult
            _pendingPickResult = null
            if (pending == null) return
            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                pending.success(null)
                return
            }
            try {
                val uri = data.data!!
                val content = contentResolver.openInputStream(uri)?.bufferedReader(Charsets.UTF_8)?.use {
                    it.readText()
                }
                pending.success(content)
            } catch (e: Exception) {
                pending.error("READ_FAILED", e.message, null)
            }
        } else if (requestCode == PICK_COVER_REQ) {
            val pending = _pendingCoverResult
            _pendingCoverResult = null
            if (pending == null) return
            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                pending.success(null)
                return
            }
            try {
                val uri = data.data!!
                val dir = File(filesDir, "playlist_covers")
                if (!dir.exists()) dir.mkdirs()
                val outFile = File(dir, "cover_${System.currentTimeMillis()}.jpg")
                contentResolver.openInputStream(uri)?.use { input ->
                    outFile.outputStream().use { output ->
                        input.copyTo(output)
                    }
                }
                pending.success(outFile.absolutePath)
            } catch (e: Exception) {
                pending.error("COPY_COVER_FAILED", e.message, null)
            }
        }
    }

    private var lastBgCheckTriggeredAtMs: Long = 0L

    private fun triggerImmediateAlertCheck(force: Boolean = false) {
        val nowMs = System.currentTimeMillis()
        if (!force && nowMs - lastBgCheckTriggeredAtMs < 15_000L) return
        lastBgCheckTriggeredAtMs = nowMs
        val appCtx = applicationContext
        Thread {
            try {
                SeederBackgroundCheckService.runBackgroundCheckSync(appCtx)
            } catch (_: Exception) {}
        }.start()
    }

    override fun onResume() {
        super.onResume()
        triggerImmediateAlertCheck(force = false)
    }

    override fun onStop() {
        super.onStop()
        SeederBackgroundCheckService.schedule(this)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        captureNotificationIntent(intent, dispatchNow = false)
        SeederBackgroundCheckService.ensureChannel(this)
        SeederBackgroundCheckService.schedule(this)
        XmasNotificationReceiver.scheduleMidnightAlarm(this)
        triggerImmediateAlertCheck(force = true)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS)
                != PackageManager.PERMISSION_GRANTED
            ) {
                ActivityCompat.requestPermissions(
                    this,
                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                    1001
                )
            }
        }
    }
}

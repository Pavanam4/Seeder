package com.seeder.seeder_player

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import androidx.core.app.NotificationCompat
import org.json.JSONArray
import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.time.Instant
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone

class SeederBackgroundCheckService : JobService() {
    companion object {
        const val JOB_ID = 4201
        const val CHANNEL_ID = "seeder_alerts_v2"
        const val CHANNEL_PICKS_ID = "seeder_picks_v2"
        const val CHANNEL_SECURITY_ID = "seeder_security_v1"
        const val SECURITY_NOTIF_ID = 6100
        const val PREFS_NAME = "seeder_bg_alerts"
        private const val FS_BASE =
            "https://firestore.googleapis.com/v1/projects/playmusic-1bcca/databases/(default)/documents"
        private const val VERSION_URL = "https://seeder-07.vercel.app/version.json"
        private const val SMART_COOLDOWN_MS = 10L * 60L * 60L * 1000L // 10 hours min gap
        private const val ANY_ALERT_COOLDOWN_MS = 2L * 60L * 60L * 1000L // 2 hours min gap

        fun schedule(context: Context) {
            val appCtx = context.applicationContext
            val scheduler = appCtx.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler
            val existing = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                scheduler.getPendingJob(JOB_ID)
            } else {
                scheduler.allPendingJobs.firstOrNull { it.id == JOB_ID }
            }
            if (existing == null) {
                val component = ComponentName(appCtx, SeederBackgroundCheckService::class.java)
                val info = JobInfo.Builder(JOB_ID, component)
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setPeriodic(15 * 60 * 1000L) // Android minimum: every 15 minutes
                    .setPersisted(true)
                    .build()
                scheduler.schedule(info)
            }
            // Backup AlarmManager Doze wakeup so updates & notifications arrive even when app is closed
            XmasNotificationReceiver.schedulePeriodicBgAlarm(appCtx)
        }

        fun runBackgroundCheckSync(context: Context) {
            SeederBackgroundCheckServiceRunner(context.applicationContext).checkForUpdateAndAlerts()
        }

        fun runSecurityChallengeCheckSync(context: Context) {
            SeederBackgroundCheckServiceRunner(context.applicationContext).checkPendingSecurityChallenges()
        }

        fun markChallengeHandled(context: Context, docId: String) {
            if (docId.isBlank()) return
            val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val arr = try {
                JSONArray(prefs.getString("handled_challenge_ids", "[]") ?: "[]")
            } catch (_: Exception) {
                JSONArray()
            }
            val next = JSONArray().apply {
                put(docId)
                for (i in 0 until arr.length().coerceAtMost(24)) {
                    val v = arr.optString(i)
                    if (v.isNotBlank() && v != docId) put(v)
                }
            }
            prefs.edit().putString("handled_challenge_ids", next.toString()).apply()
        }

        private fun hasChallengeBeenNotified(prefs: SharedPreferences, docId: String): Boolean {
            if (docId.isBlank()) return true
            val handledArr = try {
                JSONArray(prefs.getString("handled_challenge_ids", "[]") ?: "[]")
            } catch (_: Exception) {
                JSONArray()
            }
            for (i in 0 until handledArr.length()) {
                if (handledArr.optString(i) == docId) return true
            }
            val notifiedArr = try {
                JSONArray(prefs.getString("notified_challenge_ids", "[]") ?: "[]")
            } catch (_: Exception) {
                JSONArray()
            }
            for (i in 0 until notifiedArr.length()) {
                if (notifiedArr.optString(i) == docId) return true
            }
            return false
        }

        private fun recordChallengeNotified(prefs: SharedPreferences, docId: String) {
            val arr = try {
                JSONArray(prefs.getString("notified_challenge_ids", "[]") ?: "[]")
            } catch (_: Exception) {
                JSONArray()
            }
            val next = JSONArray().apply {
                put(docId)
                for (i in 0 until arr.length().coerceAtMost(24)) {
                    val v = arr.optString(i)
                    if (v.isNotBlank() && v != docId) put(v)
                }
            }
            prefs.edit()
                .putString("notified_challenge_ids", next.toString())
                .putString("active_security_challenge_id", docId)
                .apply()
        }

        fun showSecurityCodeNotification(
            context: Context,
            docId: String,
            code: String,
            deviceName: String,
            fromPoll: Boolean = false
        ) {
            val appCtx = context.applicationContext
            val prefs = appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            if (fromPoll && hasChallengeBeenNotified(prefs, docId)) {
                return
            }

            ensureChannel(appCtx)
            recordChallengeNotified(prefs, docId)

            val cleanCode = code.trim()
            val formattedCode = if (cleanCode.length == 6) {
                "${cleanCode.substring(0, 3)} ${cleanCode.substring(3)}"
            } else {
                cleanCode
            }
            val device = if (deviceName.isBlank()) "Web Browser" else deviceName.trim()
            val title = "Seeder Security Code: $formattedCode"
            val body = "$device is signing in with Google. Enter this code on web or tap Approve."

            val openIntent = appCtx.packageManager.getLaunchIntentForPackage(appCtx.packageName)?.apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
                putExtra("seeder_login_challenge_id", docId)
            }
            val openPending = if (openIntent != null) {
                PendingIntent.getActivity(
                    appCtx,
                    SECURITY_NOTIF_ID,
                    openIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
            } else null

            val approveIntent = Intent(appCtx, LoginChallengeActionReceiver::class.java).apply {
                action = LoginChallengeActionReceiver.ACTION_APPROVE
                putExtra(LoginChallengeActionReceiver.EXTRA_DOC_ID, docId)
                putExtra(LoginChallengeActionReceiver.EXTRA_NOTIF_ID, SECURITY_NOTIF_ID)
            }
            val approvePending = PendingIntent.getBroadcast(
                appCtx,
                SECURITY_NOTIF_ID + 1,
                approveIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val denyIntent = Intent(appCtx, LoginChallengeActionReceiver::class.java).apply {
                action = LoginChallengeActionReceiver.ACTION_DENY
                putExtra(LoginChallengeActionReceiver.EXTRA_DOC_ID, docId)
                putExtra(LoginChallengeActionReceiver.EXTRA_NOTIF_ID, SECURITY_NOTIF_ID)
            }
            val denyPending = PendingIntent.getBroadcast(
                appCtx,
                SECURITY_NOTIF_ID + 2,
                denyIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val builder = NotificationCompat.Builder(appCtx, CHANNEL_SECURITY_ID)
                .setSmallIcon(R.drawable.ic_stat_music_note)
                .setContentTitle(title)
                .setContentText("$device • Tap Approve or enter $formattedCode")
                .setStyle(
                    NotificationCompat.BigTextStyle()
                        .setBigContentTitle(title)
                        .bigText(body)
                )
                .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                .setPriority(NotificationCompat.PRIORITY_MAX)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setDefaults(NotificationCompat.DEFAULT_SOUND or NotificationCompat.DEFAULT_LIGHTS)
                .setVibrate(longArrayOf(0L, 280L, 120L, 280L))
                .setAutoCancel(true)
                .setOnlyAlertOnce(false)
                .setTimeoutAfter(5L * 60L * 1000L)
                .addAction(0, "Approve", approvePending)
                .addAction(0, "Deny", denyPending)

            if (openPending != null) {
                builder.setContentIntent(openPending)
            }

            val manager = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.notify(SECURITY_NOTIF_ID, builder.build())
        }

        fun dismissSecurityCodeNotification(context: Context, docId: String, markHandled: Boolean = true) {
            val appCtx = context.applicationContext
            if (markHandled && docId.isNotBlank()) {
                markChallengeHandled(appCtx, docId)
            }
            val manager = appCtx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.cancel(SECURITY_NOTIF_ID)
        }

        fun ensureChannel(context: Context) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                if (manager.getNotificationChannel(CHANNEL_ID) == null) {
                    val channel = NotificationChannel(
                        CHANNEL_ID,
                        "Updates & Announcements",
                        NotificationManager.IMPORTANCE_HIGH
                    ).apply {
                        description = "Notifications for new Seeder app updates and messages"
                        enableVibration(true)
                    }
                    manager.createNotificationChannel(channel)
                }
                if (manager.getNotificationChannel(CHANNEL_PICKS_ID) == null) {
                    val picksChannel = NotificationChannel(
                        CHANNEL_PICKS_ID,
                        "Music Picks & Holiday Greetings",
                        NotificationManager.IMPORTANCE_HIGH
                    ).apply {
                        description = "Occasional personalized song picks based on your taste and special holiday wishes"
                        enableVibration(true)
                    }
                    manager.createNotificationChannel(picksChannel)
                }
                if (manager.getNotificationChannel(CHANNEL_SECURITY_ID) == null) {
                    val secChannel = NotificationChannel(
                        CHANNEL_SECURITY_ID,
                        "Google Login Security Codes",
                        NotificationManager.IMPORTANCE_HIGH
                    ).apply {
                        description = "Instant high-priority 6-digit login verification codes and one-tap approval alerts"
                        enableVibration(true)
                        vibrationPattern = longArrayOf(0L, 280L, 120L, 280L)
                        enableLights(true)
                        lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                    }
                    manager.createNotificationChannel(secChannel)
                }
            }
        }

        fun showNotification(
            context: Context,
            id: Int,
            title: String,
            body: String,
            channelId: String = CHANNEL_ID,
            trackJson: String? = null
        ) {
            ensureChannel(context)
            val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)?.apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
                if (!trackJson.isNullOrBlank()) {
                    putExtra("seeder_notif_track", trackJson)
                }
            }
            val pendingIntent = if (launchIntent != null) {
                PendingIntent.getActivity(
                    context,
                    id,
                    launchIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
            } else null

            val smallIconRes = R.drawable.ic_stat_music_note
            val builder = NotificationCompat.Builder(context, channelId)
                .setSmallIcon(smallIconRes)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setAutoCancel(true)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setDefaults(NotificationCompat.DEFAULT_ALL)
            if (pendingIntent != null) {
                builder.setContentIntent(pendingIntent)
            }
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.notify(id, builder.build())
        }
    }

    override fun onStartJob(params: JobParameters?): Boolean {
        Thread {
            try {
                SeederBackgroundCheckServiceRunner(applicationContext).checkForUpdateAndAlerts()
            } catch (_: Exception) {
            } finally {
                jobFinished(params, false)
            }
        }.start()
        return true
    }

    override fun onStopJob(params: JobParameters?): Boolean = true
}

private class SeederBackgroundCheckServiceRunner(private val context: Context) {
    companion object {
        private const val FS_BASE =
            "https://firestore.googleapis.com/v1/projects/playmusic-1bcca/databases/(default)/documents"
        private const val VERSION_URL = "https://seeder-07.vercel.app/version.json"
        private const val SMART_COOLDOWN_MS = 10L * 60L * 60L * 1000L
        private const val ANY_ALERT_COOLDOWN_MS = 2L * 60L * 60L * 1000L
    }

    private val packageName: String get() = context.packageName
    private val packageManager get() = context.packageManager

    private fun getSharedPreferences(name: String, mode: Int): SharedPreferences =
        context.getSharedPreferences(name, mode)

    private fun showNotification(
        ctx: Context,
        id: Int,
        title: String,
        body: String,
        channelId: String = SeederBackgroundCheckService.CHANNEL_ID,
        trackJson: String? = null
    ) = SeederBackgroundCheckService.showNotification(ctx, id, title, body, channelId, trackJson)

    private fun httpGet(urlStr: String): String? {
        var conn: HttpURLConnection? = null
        return try {
            conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                connectTimeout = 6000
                readTimeout = 6000
                requestMethod = "GET"
            }
            if (conn.responseCode in 200..299) {
                conn.inputStream.bufferedReader().use { it.readText() }
            } else null
        } catch (_: Exception) {
            null
        } finally {
            conn?.disconnect()
        }
    }

    private data class NotifTrackCandidate(
        val id: String,
        val title: String,
        val artist: String,
        val duration: String,
        val durationSeconds: Int,
        val thumbnailUrl: String,
        val titleKey: String
    ) {
        fun toTrackJson(): String {
            return JSONObject().apply {
                put("id", id)
                put("title", title)
                put("artist", artist)
                put("album", "Recommended")
                put("duration", duration)
                put("durationSeconds", durationSeconds)
                put("thumbnailUrl", thumbnailUrl)
                put("youtubeUrl", "https://www.youtube.com/watch?v=$id")
                put("isEmbeddableCandidate", true)
                put("source", "smart_notif")
            }.toString()
        }
    }

    private fun innertubeSearchFirstFresh(
        query: String,
        excludedIds: Set<String>,
        excludedKeys: Set<String>
    ): NotifTrackCandidate? {
        var conn: HttpURLConnection? = null
        try {
            conn = (URL("https://www.youtube.com/youtubei/v1/search?prettyPrint=false").openConnection() as HttpURLConnection).apply {
                connectTimeout = 6000
                readTimeout = 6000
                requestMethod = "POST"
                doOutput = true
                setRequestProperty("Content-Type", "application/json")
                setRequestProperty(
                    "User-Agent",
                    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36"
                )
            }
            val payload = JSONObject().apply {
                put(
                    "context",
                    JSONObject().put(
                        "client",
                        JSONObject()
                            .put("clientName", "WEB")
                            .put("clientVersion", "2.20240101.01.00")
                            .put("hl", "en")
                            .put("gl", "US")
                    )
                )
                put("query", query)
            }
            OutputStreamWriter(conn.outputStream).use { it.write(payload.toString()) }
            if (conn.responseCode !in 200..299) return null
            val body = conn.inputStream.bufferedReader().use { it.readText() }
            val data = JSONObject(body)
            val sections = data.optJSONObject("contents")
                ?.optJSONObject("twoColumnSearchResultsRenderer")
                ?.optJSONObject("primaryContents")
                ?.optJSONObject("sectionListRenderer")
                ?.optJSONArray("contents") ?: return null

            for (s in 0 until sections.length()) {
                val items = sections.optJSONObject(s)
                    ?.optJSONObject("itemSectionRenderer")
                    ?.optJSONArray("contents") ?: continue
                for (i in 0 until items.length()) {
                    val v = items.optJSONObject(i)?.optJSONObject("videoRenderer") ?: continue
                    val vid = v.optString("videoId", "")
                    if (vid.length != 11 || excludedIds.contains(vid)) continue
                    val title = v.optJSONObject("title")
                        ?.optJSONArray("runs")
                        ?.optJSONObject(0)
                        ?.optString("text", "")
                        ?.trim() ?: ""
                    if (title.isEmpty()) continue
                    val artist = v.optJSONObject("ownerText")
                        ?.optJSONArray("runs")
                        ?.optJSONObject(0)
                        ?.optString("text", "Artist")
                        ?.trim() ?: "Artist"
                    val key = normalizeKey(title)
                    if (key.isNotEmpty() && excludedKeys.contains(key)) continue
                    val lenText = v.optJSONObject("lengthText")?.optString("simpleText", "3:30") ?: "3:30"
                    val secs = parseDurationSeconds(lenText)
                    if (secs < 90 || secs > 600) continue
                    val thumbs = v.optJSONObject("thumbnail")?.optJSONArray("thumbnails")
                    var thumbUrl = "https://i.ytimg.com/vi/$vid/hqdefault.jpg"
                    if (thumbs != null && thumbs.length() > 0) {
                        val candidateUrl = thumbs.optJSONObject(thumbs.length() - 1)?.optString("url", "")
                        if (!candidateUrl.isNullOrBlank()) {
                            thumbUrl = if (candidateUrl.startsWith("//")) "https:$candidateUrl" else candidateUrl
                        }
                    }
                    return NotifTrackCandidate(
                        id = vid,
                        title = title,
                        artist = artist,
                        duration = lenText,
                        durationSeconds = secs,
                        thumbnailUrl = thumbUrl,
                        titleKey = key
                    )
                }
            }
        } catch (_: Exception) {
        } finally {
            conn?.disconnect()
        }
        return null
    }

    private fun parseDurationSeconds(durationStr: String): Int {
        val parts = durationStr.split(":").mapNotNull { it.toIntOrNull() }
        return when (parts.size) {
            2 -> parts[0] * 60 + parts[1]
            3 -> parts[0] * 3600 + parts[1] * 60 + parts[2]
            else -> 180
        }
    }

    private fun normalizeKey(raw: String): String {
        return raw.lowercase(Locale.ROOT)
            .replace(Regex("\\([^)]*\\)|\\[[^\\]]*\\]"), " ")
            .replace(Regex("[^a-z0-9\\s]"), " ")
            .replace(Regex("\\s+"), " ")
            .trim()
    }

    private fun getInstalledBuildNumber(): Int {
        return try {
            val pInfo = packageManager.getPackageInfo(packageName, 0)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                pInfo.longVersionCode.toInt()
            } else {
                @Suppress("DEPRECATION")
                pInfo.versionCode
            }
        } catch (_: Exception) {
            0
        }
    }

    private fun parseIsoUtcMillis(raw: String): Long {
        if (raw.isBlank()) return 0L
        val patterns = arrayOf(
            "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'",
            "yyyy-MM-dd'T'HH:mm:ss'Z'"
        )
        for (p in patterns) {
            try {
                val sdf = SimpleDateFormat(p, Locale.US).apply {
                    timeZone = TimeZone.getTimeZone("UTC")
                }
                val parsed = sdf.parse(raw.trim())
                if (parsed != null) return parsed.time
            } catch (_: Exception) {}
        }
        return 0L
    }

    fun checkPendingSecurityChallenges() {
        val prefs = getSharedPreferences(SeederBackgroundCheckService.PREFS_NAME, Context.MODE_PRIVATE)
        val userKey = prefs.getString("active_auth_user_key", "")?.trim() ?: ""
        if (userKey.isEmpty()) return

        val nowMs = System.currentTimeMillis()
        var latestDocId = ""
        var latestCode = ""
        var latestDevice = "Web Browser"
        var latestCreatedMs = Long.MIN_VALUE

        // 1. Primary: Query Supabase via authenticated /api/data proxy (when ID token is cached)
        val idToken = prefs.getString("active_id_token", "")?.trim() ?: ""
        if (idToken.isNotEmpty()) {
            var proxyConn: HttpURLConnection? = null
            try {
                val url = "https://seeder-07.vercel.app/api/data?action=fetchPendingLoginChallenges&userId=${java.net.URLEncoder.encode(userKey, "UTF-8")}"
                proxyConn = (URL(url).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 6000
                    readTimeout = 6000
                    requestMethod = "GET"
                    setRequestProperty("Authorization", "Bearer $idToken")
                }
                if (proxyConn.responseCode in 200..299) {
                    val body = proxyConn.inputStream.bufferedReader().use { it.readText() }
                    val root = JSONObject(body)
                    val arr = root.optJSONArray("data")
                    if (arr != null) {
                        for (i in 0 until arr.length()) {
                            val row = arr.optJSONObject(i) ?: continue
                            if (row.optString("status") != "pending") continue
                            val expiresMs = parseIsoMillis(row.optString("expires_at"))
                            if (expiresMs > 0L && nowMs > expiresMs) continue
                            val docId = row.optString("id")
                            val code = row.optString("code")
                            val deviceName = row.optString("device_name").ifBlank { "Web Browser" }
                            val createdMs = parseIsoMillis(row.optString("created_at"))
                            if (docId.isNotBlank() && code.isNotBlank() && createdMs >= latestCreatedMs) {
                                latestCreatedMs = createdMs
                                latestDocId = docId
                                latestCode = code
                                latestDevice = deviceName
                            }
                        }
                    }
                }
            } catch (_: Exception) {
            } finally {
                proxyConn?.disconnect()
            }
        }

        // 2. Fallback: Legacy Firestore query if proxy returned no pending challenge
        if (latestDocId.isEmpty()) {
            var conn: HttpURLConnection? = null
            try {
                val payload = JSONObject().put(
                    "structuredQuery",
                    JSONObject()
                        .put("from", JSONArray().put(JSONObject().put("collectionId", "seeder_login_challenges")))
                        .put(
                            "where",
                            JSONObject().put(
                                "fieldFilter",
                                JSONObject()
                                    .put("field", JSONObject().put("fieldPath", "userId"))
                                    .put("op", "EQUAL")
                                    .put("value", JSONObject().put("stringValue", userKey))
                            )
                        )
                ).toString()

                conn = (URL("$FS_BASE:runQuery").openConnection() as HttpURLConnection).apply {
                    connectTimeout = 6000
                    readTimeout = 6000
                    requestMethod = "POST"
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json")
                }
                OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { it.write(payload) }
                if (conn.responseCode in 200..299) {
                    val body = conn.inputStream.bufferedReader().use { it.readText() }
                    val rows = JSONArray(body)
                    for (i in 0 until rows.length()) {
                        val doc = rows.optJSONObject(i)?.optJSONObject("document") ?: continue
                        val fields = doc.optJSONObject("fields") ?: continue
                        val status = fields.optJSONObject("status")?.optString("stringValue") ?: ""
                        if (status != "pending") continue

                        val expiresStr = fields.optJSONObject("expiresAt")?.optString("stringValue") ?: ""
                        val expiresMs = parseIsoUtcMillis(expiresStr)
                        if (expiresMs > 0L && nowMs > expiresMs) continue

                        val docId = doc.optString("name", "").substringAfterLast("/")
                        val code = fields.optJSONObject("code")?.optString("stringValue") ?: ""
                        val deviceName = fields.optJSONObject("deviceName")?.optString("stringValue") ?: "Web Browser"
                        val createdStr = fields.optJSONObject("createdAt")?.optString("stringValue") ?: ""
                        val createdMs = parseIsoUtcMillis(createdStr)
                        if (docId.isNotBlank() && code.isNotBlank() && createdMs >= latestCreatedMs) {
                            latestCreatedMs = createdMs
                            latestDocId = docId
                            latestCode = code
                            latestDevice = deviceName
                        }
                    }
                }
            } catch (_: Exception) {
            } finally {
                conn?.disconnect()
            }
        }

        if (latestDocId.isNotBlank()) {
            SeederBackgroundCheckService.showSecurityCodeNotification(
                context,
                docId = latestDocId,
                code = latestCode,
                deviceName = latestDevice,
                fromPoll = true
            )
        } else {
            val prevId = prefs.getString("active_security_challenge_id", "") ?: ""
            if (prevId.isNotEmpty()) {
                SeederBackgroundCheckService.dismissSecurityCodeNotification(context, prevId, markHandled = false)
                prefs.edit().remove("active_security_challenge_id").apply()
            }
        }
    }

    private fun pingInstalledHeartbeat(prefs: SharedPreferences, installedBuild: Int) {
        val nowMs = System.currentTimeMillis()
        val lastPing = prefs.getLong("last_bg_install_ping_ms", 0L)
        if (nowMs - lastPing < 4L * 60L * 60L * 1000L) return

        var conn: HttpURLConnection? = null
        try {
            val androidId = android.provider.Settings.Secure.getString(
                context.contentResolver,
                android.provider.Settings.Secure.ANDROID_ID
            )?.trim() ?: ""
            if (androidId.isEmpty()) return

            val deviceId = "hw_$androidId".replace(Regex("[^a-zA-Z0-9_-]"), "_")
            val pInfo = packageManager.getPackageInfo(packageName, 0)
            val appVer = pInfo.versionName ?: ""
            val manufacturer = Build.MANUFACTURER ?: ""
            val model = Build.MODEL ?: ""
            val displayModel = listOf(manufacturer, model).filter { it.isNotBlank() }.joinToString(" ").trim()
            val sdf = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US).apply {
                timeZone = TimeZone.getTimeZone("UTC")
            }
            val nowIso = sdf.format(Date(nowMs))

            val payload = JSONObject()
                .put("deviceId", deviceId)
                .put("platform", "android")
                .put("installState", "installed")
                .put("deviceLabel", displayModel.ifEmpty { "Android Phone" })
                .put("manufacturer", manufacturer)
                .put("model", model)
                .put("androidVersion", Build.VERSION.RELEASE ?: "")
                .put("appVersion", appVer)
                .put("buildNumber", installedBuild)
                .put("lastBackgroundAliveAt", nowIso)

            val rtdbUrl = "https://playmusic-1bcca-default-rtdb.asia-southeast1.firebasedatabase.app/seeder_analytics/app_devices/$deviceId.json"
            conn = (URL(rtdbUrl).openConnection() as HttpURLConnection).apply {
                connectTimeout = 6000
                readTimeout = 6000
                requestMethod = "POST"
                doOutput = true
                setRequestProperty("X-HTTP-Method-Override", "PATCH")
                setRequestProperty("Content-Type", "application/json")
            }
            OutputStreamWriter(conn.outputStream).use {
                it.write(payload.toString())
            }
            if (conn.responseCode in 200..299) {
                prefs.edit().putLong("last_bg_install_ping_ms", nowMs).apply()
            }
        } catch (_: Exception) {
        } finally {
            conn?.disconnect()
        }
    }

    fun checkForUpdateAndAlerts() {
        checkPendingSecurityChallenges()
        val prefs = getSharedPreferences(SeederBackgroundCheckService.PREFS_NAME, Context.MODE_PRIVATE)
        val installedBuild = getInstalledBuildNumber()
        pingInstalledHeartbeat(prefs, installedBuild)

        // 1. Check for App Updates (both Firestore & version.json, picking highest build)
        var remoteVersion = ""
        var remoteBuild = 0
        var remoteSize = ""

        val fsUpdateBody = httpGet("$FS_BASE/seeder_config/update")
        if (fsUpdateBody != null) {
            try {
                val fields = JSONObject(fsUpdateBody).optJSONObject("fields")
                if (fields != null) {
                    remoteVersion = fields.optJSONObject("version")?.optString("stringValue") ?: ""
                    remoteBuild = fields.optJSONObject("buildNumber")?.optString("integerValue")?.toIntOrNull() ?: 0
                    remoteSize = fields.optJSONObject("sizeMB")?.optString("stringValue") ?: ""
                    val abi = SeederDeltaPatcher.primaryAbi()
                    val flatPatchFrom = fields.optJSONObject("patchFromBuild")?.optString("integerValue")?.toIntOrNull() ?: 0
                    val flatPatchSize = fields.optJSONObject("patchSizeMB")?.optString("stringValue") ?: ""
                    if (flatPatchFrom == installedBuild && flatPatchSize.isNotEmpty()) {
                        remoteSize = flatPatchSize
                    } else {
                        val patchesJson = fields.optJSONObject("patchesJson")?.optString("stringValue") ?: ""
                        if (patchesJson.isNotEmpty()) {
                            val arr = JSONArray(patchesJson)
                            for (i in 0 until arr.length()) {
                                val p = arr.optJSONObject(i) ?: continue
                                val pAbi = p.optString("abi", "")
                                if ((pAbi.isEmpty() || pAbi == abi) && p.optInt("fromBuild", 0) == installedBuild) {
                                    val pSize = p.optString("sizeMB", p.optString("patchSizeMB", ""))
                                    if (pSize.isNotEmpty()) {
                                        remoteSize = pSize
                                        break
                                    }
                                }
                            }
                        }
                    }
                }
            } catch (_: Exception) {}
        }

        val jsonBody = httpGet("$VERSION_URL?t=${System.currentTimeMillis()}")
        if (jsonBody != null) {
            try {
                val obj = JSONObject(jsonBody)
                val vVer = obj.optString("version", "")
                val vBuild = obj.optInt("buildNumber", 0)
                var vSize = obj.optString("sizeMB", "")
                val abi = SeederDeltaPatcher.primaryAbi()
                val patches = obj.optJSONArray("patches")
                if (patches != null) {
                    for (i in 0 until patches.length()) {
                        val p = patches.optJSONObject(i) ?: continue
                        val pAbi = p.optString("abi", "")
                        if ((pAbi.isEmpty() || pAbi == abi) && p.optInt("fromBuild", 0) == installedBuild) {
                            val pSize = p.optString("sizeMB", p.optString("patchSizeMB", ""))
                            if (pSize.isNotEmpty()) {
                                vSize = pSize
                                break
                            }
                        }
                    }
                } else if (obj.optInt("patchFromBuild", 0) == installedBuild) {
                    val ps = obj.optString("patchSizeMB", "")
                    if (ps.isNotEmpty()) vSize = ps
                } else {
                    val abiSizes = obj.optJSONObject("abiSizes")
                    val asize = abiSizes?.optString(abi, "") ?: ""
                    if (asize.isNotEmpty()) vSize = asize
                }
                if (vBuild > remoteBuild) {
                    remoteVersion = vVer
                    remoteBuild = vBuild
                    remoteSize = vSize
                }
            } catch (_: Exception) {}
        }

        val lastNotifiedBuild = prefs.getInt("last_notified_build", 0)
        val lastUpdateNotifMs = prefs.getLong("last_update_notif_ms", 0L)
        val nowMs = System.currentTimeMillis()
        val updateReminderDue = (nowMs - lastUpdateNotifMs) >= 24L * 60L * 60L * 1000L
        if (remoteBuild > installedBuild && (remoteBuild > lastNotifiedBuild || updateReminderDue) && remoteVersion.isNotEmpty()) {
            val missedCount = (remoteBuild - installedBuild).coerceAtLeast(1)
            val sizeText = if (remoteSize.isNotEmpty()) " ($remoteSize)" else ""
            val title = if (missedCount > 1) {
                "You missed $missedCount Seeder updates • v$remoteVersion"
            } else {
                "Seeder Update Available • v$remoteVersion"
            }
            showNotification(
                context,
                5001,
                title,
                "Tap to open Seeder and install the latest update$sizeText."
            )
            prefs.edit()
                .putInt("last_notified_build", remoteBuild)
                .putLong("last_update_notif_ms", nowMs)
                .putLong("last_any_notif_ms", nowMs)
                .apply()
        }

        // 2. Check Admin Push Notifications in Firestore (seeder_notifications + seeder_scheduled_notifications)
        val notifsBody = httpGet("$FS_BASE/seeder_notifications?pageSize=100")
        val schedBody = httpGet("$FS_BASE/seeder_scheduled_notifications?pageSize=50")
        val allDocs = ArrayList<JSONObject>()
        if (notifsBody != null) {
            val arr = JSONObject(notifsBody).optJSONArray("documents")
            if (arr != null) {
                for (i in 0 until arr.length()) arr.optJSONObject(i)?.let { allDocs.add(it) }
            }
        }
        if (schedBody != null) {
            val arr = JSONObject(schedBody).optJSONArray("documents")
            if (arr != null) {
                for (i in 0 until arr.length()) arr.optJSONObject(i)?.let { allDocs.add(it) }
            }
        }
        if (allDocs.isNotEmpty()) {
            val nowMs = System.currentTimeMillis()
            val lastNotifId = prefs.getString("last_notif_id", "") ?: ""
            val seenArr = try {
                JSONArray(prefs.getString("notified_admin_notif_ids", "[]") ?: "[]")
            } catch (_: Exception) {
                JSONArray()
            }
            val seenSet = HashSet<String>().apply {
                if (lastNotifId.isNotEmpty()) add(lastNotifId)
                for (i in 0 until seenArr.length()) {
                    val v = seenArr.optString(i)
                    if (v.isNotEmpty()) add(v)
                }
            }
            val hadSeenBefore = seenSet.isNotEmpty()

            var bestDueId = ""
            var bestDueAtMs = 0L
            var bestDueTitle = ""
            var bestDueMsg = ""
            var nearestFutureMs = Long.MAX_VALUE
            val newlySeen = ArrayList<String>()

            for (doc in allDocs) {
                val id = doc.optString("name", "").substringAfterLast("/")
                if (id.isEmpty() || seenSet.contains(id)) continue
                val fields = doc.optJSONObject("fields") ?: continue
                val msg = fields.optJSONObject("body")?.optString("stringValue") ?: ""
                if (msg.isBlank()) continue
                val title = fields.optJSONObject("title")?.optString("stringValue") ?: "Seeder"
                val createdAt = fields.optJSONObject("createdAt")?.optString("stringValue") ?: ""
                val scheduledAt = fields.optJSONObject("scheduledAt")?.optString("stringValue") ?: ""
                val createdMs = parseIsoMillis(createdAt)
                val scheduledMs = parseIsoMillis(scheduledAt)

                if (scheduledMs > nowMs) {
                    if (scheduledMs < nearestFutureMs) {
                        nearestFutureMs = scheduledMs
                    }
                    continue
                }

                val deliverAtMs = if (scheduledMs > 0L) scheduledMs else createdMs
                val isStale = deliverAtMs > 0L && (nowMs - deliverAtMs) > (48L * 3600L * 1000L)
                if (!hadSeenBefore && deliverAtMs > 0L && (nowMs - deliverAtMs) > (30L * 60L * 1000L)) {
                    newlySeen.add(id)
                    continue
                }
                if (isStale) {
                    newlySeen.add(id)
                    continue
                }

                newlySeen.add(id)
                if (deliverAtMs >= bestDueAtMs) {
                    bestDueAtMs = deliverAtMs
                    bestDueId = id
                    bestDueTitle = title
                    bestDueMsg = msg
                }
            }

            if (nearestFutureMs < Long.MAX_VALUE) {
                XmasNotificationReceiver.scheduleNotificationCheckAt(context, nearestFutureMs + 1500L)
            }

            if (bestDueId.isNotEmpty() && bestDueMsg.isNotEmpty()) {
                val notifId = 5002 + ((bestDueId.hashCode() and 0x7FFFFFFF) % 200)
                showNotification(context, notifId, bestDueTitle, bestDueMsg)
                prefs.edit()
                    .putString("last_notif_id", bestDueId)
                    .putLong("last_any_notif_ms", nowMs)
                    .apply()
            }

            if (newlySeen.isNotEmpty()) {
                val merged = JSONArray()
                for (id in newlySeen) merged.put(id)
                for (i in 0 until seenArr.length()) {
                    if (merged.length() >= 50) break
                    val existing = seenArr.optString(i)
                    if (existing.isNotEmpty() && !newlySeen.contains(existing)) {
                        merged.put(existing)
                    }
                }
                prefs.edit().putString("notified_admin_notif_ids", merged.toString()).apply()
            }
        }

        // 3. Check Seasonal Theme Config + Scheduled Holiday Message
        var xmasEnabled = true
        var smartNotifsAdminEnabled = true
        var xmasTitle = "🎄 Happy Xmas from Seeder!"
        var xmasBody = "Wishing you a warm & joyful Christmas! Tap to play your favorite songs & festive mixes."
        val now = Calendar.getInstance()
        var schedDate = "${now.get(Calendar.YEAR)}-12-25"
        var schedTime = "00:00"

        val themeBody = httpGet("$FS_BASE/seeder_config/theme")
        if (themeBody != null) {
            val fields = JSONObject(themeBody).optJSONObject("fields")
            if (fields != null) {
                val xmasObj = fields.optJSONObject("christmasEnabled")
                if (xmasObj != null && xmasObj.has("booleanValue")) {
                    xmasEnabled = xmasObj.optBoolean("booleanValue", true)
                }
                val smartObj = fields.optJSONObject("smartNotifsEnabled")
                if (smartObj != null && smartObj.has("booleanValue")) {
                    smartNotifsAdminEnabled = smartObj.optBoolean("booleanValue", true)
                }
                val t = fields.optJSONObject("xmasTitle")?.optString("stringValue")
                val b = fields.optJSONObject("xmasBody")?.optString("stringValue")
                val d = fields.optJSONObject("xmasScheduleDate")?.optString("stringValue")
                val tm = fields.optJSONObject("xmasScheduleTime")?.optString("stringValue")
                if (!t.isNullOrBlank()) xmasTitle = t
                if (!b.isNullOrBlank()) xmasBody = b
                if (!d.isNullOrBlank()) schedDate = d.trim()
                if (!tm.isNullOrBlank()) schedTime = tm.trim()
            }
        }

        XmasNotificationReceiver.scheduleMidnightAlarm(context, schedDate, schedTime)

        val dParts = schedDate.split("-")
        val tParts = schedTime.split(":")
        val targetCal = Calendar.getInstance().apply {
            set(Calendar.YEAR, dParts.getOrNull(0)?.toIntOrNull() ?: now.get(Calendar.YEAR))
            set(Calendar.MONTH, ((dParts.getOrNull(1)?.toIntOrNull() ?: 12) - 1).coerceIn(0, 11))
            set(Calendar.DAY_OF_MONTH, (dParts.getOrNull(2)?.toIntOrNull() ?: 25).coerceIn(1, 31))
            set(Calendar.HOUR_OF_DAY, (tParts.getOrNull(0)?.toIntOrNull() ?: 0).coerceIn(0, 23))
            set(Calendar.MINUTE, (tParts.getOrNull(1)?.toIntOrNull() ?: 0).coerceIn(0, 59))
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        val diffMs = now.timeInMillis - targetCal.timeInMillis
        val sentKey = "xmas_sent_${schedDate}_${schedTime}"
        if (xmasEnabled && diffMs in 0L..(30 * 60 * 1000L) && !prefs.getBoolean(sentKey, false)) {
            showNotification(
                context,
                5010,
                xmasTitle,
                xmasBody,
                SeederBackgroundCheckService.CHANNEL_PICKS_ID
            )
            prefs.edit()
                .putBoolean(sentKey, true)
                .putLong("last_any_notif_ms", System.currentTimeMillis())
                .apply()
            return
        }

        val isDec25 = now.get(Calendar.MONTH) == Calendar.DECEMBER &&
            now.get(Calendar.DAY_OF_MONTH) == 25

        // 4. Dynamic Personalized Background Recommendations (Strict Anti-Spam)
        if (smartNotifsAdminEnabled && prefs.getBoolean("smart_notifs_enabled", true)) {
            maybeSendSmartRecommendation(prefs, xmasEnabled && isDec25)
        }
    }

    private fun maybeSendSmartRecommendation(prefs: SharedPreferences, isChristmasDay: Boolean) {
        val nowCal = Calendar.getInstance()
        val minutesOfDay = nowCal.get(Calendar.HOUR_OF_DAY) * 60 + nowCal.get(Calendar.MINUTE)
        // Strict quiet hours: never disturb between 10:30 PM (1350) and 8:30 AM (510)
        if (minutesOfDay >= 22 * 60 + 30 || minutesOfDay < 8 * 60 + 30) return

        val nowMs = System.currentTimeMillis()
        val lastSmartMs = prefs.getLong("last_smart_notif_ms", 0L)
        if (nowMs - lastSmartMs < SMART_COOLDOWN_MS) return

        val lastAnyMs = prefs.getLong("last_any_notif_ms", 0L)
        if (nowMs - lastAnyMs < ANY_ALERT_COOLDOWN_MS) return

        val todayStr = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date(nowMs))
        val savedDate = prefs.getString("smart_notif_date", "")
        val countToday = if (savedDate == todayStr) prefs.getInt("smart_notif_count_today", 0) else 0
        if (countToday >= 1) return

        val searchesArr = JSONArray(prefs.getString("user_searches", "[]") ?: "[]")
        val artistsArr = JSONArray(prefs.getString("user_artists", "[]") ?: "[]")
        val recentIdsArr = JSONArray(prefs.getString("user_recent_ids", "[]") ?: "[]")
        val notifiedIdsArr = JSONArray(prefs.getString("notified_track_ids", "[]") ?: "[]")
        val notifiedKeysArr = JSONArray(prefs.getString("notified_title_keys", "[]") ?: "[]")
        val lang = prefs.getString("user_language", "all") ?: "all"

        val excludedIds = HashSet<String>()
        for (i in 0 until recentIdsArr.length()) excludedIds.add(recentIdsArr.optString(i))
        for (i in 0 until notifiedIdsArr.length()) excludedIds.add(notifiedIdsArr.optString(i))

        val excludedKeys = HashSet<String>()
        for (i in 0 until notifiedKeysArr.length()) excludedKeys.add(notifiedKeysArr.optString(i))

        val seedList = ArrayList<Pair<String, String>>()
        for (i in 0 until searchesArr.length().coerceAtMost(2)) {
            val q = searchesArr.optString(i).trim()
            if (q.isNotEmpty()) seedList.add(Pair("search:$q", "$q songs"))
        }
        for (i in 0 until artistsArr.length().coerceAtMost(3)) {
            val a = artistsArr.optString(i).trim()
            if (a.isNotEmpty()) seedList.add(Pair("artist:$a", "$a top hits songs"))
        }
        if (seedList.isEmpty()) {
            val langLabel = if (lang == "all") "trending" else lang
            val baseQuery = if (isChristmasDay) "christmas cozy $langLabel songs" else "$langLabel top music hits"
            seedList.add(Pair("lang:$langLabel", baseQuery))
        }

        val rotateIndex = ((prefs.getInt("smart_rotate_idx", 0)) % seedList.size)
        val chosen = seedList[rotateIndex]
        val match = innertubeSearchFirstFresh(chosen.second, excludedIds, excludedKeys) ?: return

        val vid = match.id
        val title = match.title
        val artist = match.artist
        val key = match.titleKey

        val labelParts = chosen.first.split(":", limit = 2)
        val kind = labelParts.firstOrNull() ?: "taste"
        val label = labelParts.getOrNull(1) ?: ""

        val notifTitle = when (kind) {
            "search" -> "Picked from your \"$label\" search 🎵"
            "artist" -> "Fresh $label vibe for you ✨"
            else -> if (isChristmasDay) "🎄 Cozy Holiday Pick" else "Recommended for You 🎧"
        }
        val notifBody = "$title • $artist — Tap to play on Seeder."

        showNotification(
            context,
            5003,
            notifTitle,
            notifBody,
            SeederBackgroundCheckService.CHANNEL_PICKS_ID,
            trackJson = match.toTrackJson()
        )

        val updatedIds = JSONArray().apply {
            put(vid)
            for (i in 0 until notifiedIdsArr.length().coerceAtMost(29)) {
                put(notifiedIdsArr.optString(i))
            }
        }
        val updatedKeys = JSONArray().apply {
            if (key.isNotEmpty()) put(key)
            for (i in 0 until notifiedKeysArr.length().coerceAtMost(29)) {
                put(notifiedKeysArr.optString(i))
            }
        }

        prefs.edit()
            .putLong("last_smart_notif_ms", nowMs)
            .putLong("last_any_notif_ms", nowMs)
            .putString("smart_notif_date", todayStr)
            .putInt("smart_notif_count_today", countToday + 1)
            .putInt("smart_rotate_idx", rotateIndex + 1)
            .putString("notified_track_ids", updatedIds.toString())
            .putString("notified_title_keys", updatedKeys.toString())
            .apply()
    }

    private fun parseIsoMillis(raw: String): Long {
        val clean = raw.trim()
        if (clean.isEmpty()) return 0L
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                return Instant.parse(clean).toEpochMilli()
            } catch (_: Exception) {}
        }
        val patterns = arrayOf(
            "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'",
            "yyyy-MM-dd'T'HH:mm:ss'Z'"
        )
        for (p in patterns) {
            try {
                val fmt = SimpleDateFormat(p, Locale.US).apply {
                    timeZone = TimeZone.getTimeZone("UTC")
                }
                val d = fmt.parse(clean)
                if (d != null) return d.time
            } catch (_: Exception) {}
        }
        return 0L
    }
}

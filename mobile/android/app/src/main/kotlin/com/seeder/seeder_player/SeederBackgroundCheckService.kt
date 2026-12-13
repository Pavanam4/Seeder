package com.seeder.seeder_player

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
import android.os.Build
import androidx.core.app.NotificationCompat
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

class SeederBackgroundCheckService : JobService() {
    companion object {
        const val JOB_ID = 4201
        const val CHANNEL_ID = "seeder_alerts"
        const val PREFS_NAME = "seeder_bg_alerts"
        private const val FS_BASE =
            "https://firestore.googleapis.com/v1/projects/playmusic-1bcca/databases/(default)/documents"
        private const val VERSION_URL = "https://seeder-07.vercel.app/version.json"

        fun schedule(context: Context) {
            val scheduler = context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler
            val component = ComponentName(context, SeederBackgroundCheckService::class.java)
            val info = JobInfo.Builder(JOB_ID, component)
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPeriodic(15 * 60 * 1000L) // Android minimum: every 15 minutes
                .setPersisted(true)
                .build()
            scheduler.schedule(info)
        }

        fun ensureChannel(context: Context) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                if (manager.getNotificationChannel(CHANNEL_ID) == null) {
                    val channel = NotificationChannel(
                        CHANNEL_ID,
                        "Updates & Announcements",
                        NotificationManager.IMPORTANCE_DEFAULT
                    ).apply {
                        description = "Notifications for new Seeder app updates and messages"
                    }
                    manager.createNotificationChannel(channel)
                }
            }
        }

        fun showNotification(context: Context, id: Int, title: String, body: String) {
            ensureChannel(context)
            val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)?.apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pendingIntent = if (launchIntent != null) {
                PendingIntent.getActivity(
                    context,
                    id,
                    launchIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
            } else null

            val builder = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.stat_sys_download_done)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setAutoCancel(true)
                .setPriority(NotificationCompat.PRIORITY_DEFAULT)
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
                checkForUpdateAndAlerts()
            } catch (_: Exception) {
            } finally {
                jobFinished(params, false)
            }
        }.start()
        return true
    }

    override fun onStopJob(params: JobParameters?): Boolean = false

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

    private fun checkForUpdateAndAlerts() {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val installedBuild = getInstalledBuildNumber()

        // 1. Check for App Updates (Firestore first, then version.json)
        var remoteVersion = ""
        var remoteBuild = 0
        var remoteSize = ""

        val fsUpdateBody = httpGet("$FS_BASE/seeder_config/update")
        if (fsUpdateBody != null) {
            val fields = JSONObject(fsUpdateBody).optJSONObject("fields")
            if (fields != null) {
                remoteVersion = fields.optJSONObject("version")?.optString("stringValue") ?: ""
                remoteBuild = fields.optJSONObject("buildNumber")?.optString("integerValue")?.toIntOrNull() ?: 0
                remoteSize = fields.optJSONObject("sizeMB")?.optString("stringValue") ?: ""
            }
        }
        if (remoteBuild == 0) {
            val jsonBody = httpGet("$VERSION_URL?t=${System.currentTimeMillis()}")
            if (jsonBody != null) {
                val obj = JSONObject(jsonBody)
                remoteVersion = obj.optString("version", "")
                remoteBuild = obj.optInt("buildNumber", 0)
                remoteSize = obj.optString("sizeMB", "")
            }
        }

        val lastNotifiedBuild = prefs.getInt("last_notified_build", 0)
        if (remoteBuild > installedBuild && remoteBuild > lastNotifiedBuild && remoteVersion.isNotEmpty()) {
            val sizeText = if (remoteSize.isNotEmpty()) " ($remoteSize)" else ""
            showNotification(
                this,
                5001,
                "Seeder Update Available • v$remoteVersion",
                "Tap to open Seeder and install the new update$sizeText."
            )
            prefs.edit().putInt("last_notified_build", remoteBuild).apply()
        }

        // 2. Check Admin Push Notifications in Firestore
        val notifsBody = httpGet("$FS_BASE/seeder_notifications?pageSize=5")
        if (notifsBody != null) {
            val docs = JSONObject(notifsBody).optJSONArray("documents")
            if (docs != null && docs.length() > 0) {
                var newestId = ""
                var newestTime = ""
                var newestTitle = ""
                var newestMsg = ""
                for (i in 0 until docs.length()) {
                    val doc = docs.optJSONObject(i) ?: continue
                    val id = doc.optString("name", "").substringAfterLast("/")
                    val fields = doc.optJSONObject("fields") ?: continue
                    val created = fields.optJSONObject("createdAt")?.optString("stringValue") ?: ""
                    if (created > newestTime) {
                        newestTime = created
                        newestId = id
                        newestTitle = fields.optJSONObject("title")?.optString("stringValue") ?: "Seeder"
                        newestMsg = fields.optJSONObject("body")?.optString("stringValue") ?: ""
                    }
                }
                val lastNotifId = prefs.getString("last_notif_id", "")
                if (newestId.isNotEmpty() && newestId != lastNotifId && newestMsg.isNotEmpty()) {
                    showNotification(this, 5002, newestTitle, newestMsg)
                    prefs.edit().putString("last_notif_id", newestId).apply()
                }
            }
        }
    }
}

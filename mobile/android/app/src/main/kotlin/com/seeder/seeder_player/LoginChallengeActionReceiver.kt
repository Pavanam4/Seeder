package com.seeder.seeder_player

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.PowerManager
import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

class LoginChallengeActionReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_APPROVE = "com.seeder.seeder_player.ACTION_CHALLENGE_APPROVE"
        const val ACTION_DENY = "com.seeder.seeder_player.ACTION_CHALLENGE_DENY"
        const val EXTRA_DOC_ID = "doc_id"
        const val EXTRA_NOTIF_ID = "notif_id"
        private const val FS_CHALLENGES_BASE =
            "https://firestore.googleapis.com/v1/projects/playmusic-1bcca/databases/(default)/documents/seeder_login_challenges"
    }

    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        if (action != ACTION_APPROVE && action != ACTION_DENY) return
        val docId = intent.getStringExtra(EXTRA_DOC_ID)?.trim() ?: return
        if (!docId.matches(Regex("^[A-Za-z0-9_-]{4,128}$"))) return
        val notifId = intent.getIntExtra(EXTRA_NOTIF_ID, SeederBackgroundCheckService.SECURITY_NOTIF_ID)
        val approve = action == ACTION_APPROVE

        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.cancel(notifId)
        SeederBackgroundCheckService.markChallengeHandled(context, docId)

        val pendingResult = goAsync()
        val pm = context.applicationContext.getSystemService(Context.POWER_SERVICE) as PowerManager
        val wl = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Seeder:ChallengeActionWakeLock").apply {
            setReferenceCounted(false)
            acquire(12_000L)
        }

        Thread {
            var conn: HttpURLConnection? = null
            try {
                val urlStr =
                    "$FS_CHALLENGES_BASE/$docId?updateMask.fieldPaths=status&updateMask.fieldPaths=respondedAt"
                val isoFmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US).apply {
                    timeZone = TimeZone.getTimeZone("UTC")
                }
                val body = JSONObject().apply {
                    put(
                        "fields",
                        JSONObject()
                            .put("status", JSONObject().put("stringValue", if (approve) "approved" else "denied"))
                            .put("respondedAt", JSONObject().put("stringValue", isoFmt.format(Date())))
                    )
                }.toString()

                conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    setRequestProperty("X-HTTP-Method-Override", "PATCH")
                    setRequestProperty("Content-Type", "application/json")
                    connectTimeout = 8000
                    readTimeout = 8000
                    doOutput = true
                }
                OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { it.write(body) }
                conn.responseCode
            } catch (_: Exception) {
            } finally {
                conn?.disconnect()
                try {
                    if (wl.isHeld) wl.release()
                } catch (_: Exception) {}
                pendingResult.finish()
            }
        }.start()
    }
}

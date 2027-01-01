package com.seeder.seeder_player

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.PowerManager
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.Calendar

class XmasNotificationReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_XMAS_MIDNIGHT = "com.seeder.seeder_player.ACTION_XMAS_MIDNIGHT"
        const val ACTION_BG_CHECK = "com.seeder.seeder_player.ACTION_BG_CHECK"
        const val ACTION_SECURITY_CHECK = "com.seeder.seeder_player.ACTION_SECURITY_CHECK"
        private const val REQUEST_CODE = 2512
        private const val BG_CHECK_REQUEST_CODE = 4209
        private const val SECURITY_CHECK_REQUEST_CODE = 4215
        private const val SCHEDULED_NOTIF_REQUEST_CODE = 4219
        private const val BG_CHECK_INTERVAL_MS = 3L * 60L * 1000L
        private const val SECURITY_CHECK_INTERVAL_MS = 20L * 1000L
        private const val NOTIF_ID = 5010
        private const val FS_THEME_URL =
            "https://firestore.googleapis.com/v1/projects/playmusic-1bcca/databases/(default)/documents/seeder_config/theme"

        private const val KEY_SCHED_DATE = "xmas_schedule_date"
        private const val KEY_SCHED_TIME = "xmas_schedule_time"

        fun scheduleNotificationCheckAt(context: Context, triggerAtMs: Long) {
            if (triggerAtMs <= System.currentTimeMillis()) return
            val appCtx = context.applicationContext
            val alarmManager = appCtx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = Intent(appCtx, XmasNotificationReceiver::class.java).apply {
                action = ACTION_BG_CHECK
            }
            val pendingIntent = PendingIntent.getBroadcast(
                appCtx,
                SCHEDULED_NOTIF_REQUEST_CODE,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMs,
                        pendingIntent
                    )
                } else {
                    alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pendingIntent)
                }
            } catch (_: Exception) {}
        }

        fun schedulePeriodicBgAlarm(context: Context, forceReschedule: Boolean = false) {
            val appCtx = context.applicationContext
            val alarmManager = appCtx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = Intent(appCtx, XmasNotificationReceiver::class.java).apply {
                action = ACTION_BG_CHECK
            }
            if (!forceReschedule) {
                val existing = PendingIntent.getBroadcast(
                    appCtx,
                    BG_CHECK_REQUEST_CODE,
                    intent,
                    PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
                )
                if (existing != null) return
            }
            val pendingIntent = PendingIntent.getBroadcast(
                appCtx,
                BG_CHECK_REQUEST_CODE,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            // When user grants unrestricted Background Activity, check updates & normal alerts every 2 mins
            val intervalMs = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val pm = appCtx.getSystemService(Context.POWER_SERVICE) as PowerManager
                if (pm.isIgnoringBatteryOptimizations(appCtx.packageName)) {
                    2L * 60L * 1000L
                } else {
                    BG_CHECK_INTERVAL_MS
                }
            } else {
                BG_CHECK_INTERVAL_MS
            }
            val triggerAtMs = System.currentTimeMillis() + intervalMs
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMs,
                        pendingIntent
                    )
                } else {
                    alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pendingIntent)
                }
            } catch (_: Exception) {}
        }

        fun scheduleSecurityCheckAlarm(context: Context) {
            val appCtx = context.applicationContext
            val prefs = appCtx.getSharedPreferences(
                SeederBackgroundCheckService.PREFS_NAME,
                Context.MODE_PRIVATE
            )
            val activeUser = prefs.getString("active_auth_user_key", "")?.trim() ?: ""
            val alarmManager = appCtx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = Intent(appCtx, XmasNotificationReceiver::class.java).apply {
                action = ACTION_SECURITY_CHECK
            }
            val pendingIntent = PendingIntent.getBroadcast(
                appCtx,
                SECURITY_CHECK_REQUEST_CODE,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            if (activeUser.isEmpty()) {
                alarmManager.cancel(pendingIntent)
                return
            }
            val triggerAtMs = System.currentTimeMillis() + SECURITY_CHECK_INTERVAL_MS
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMs,
                        pendingIntent
                    )
                } else {
                    alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pendingIntent)
                }
            } catch (_: Exception) {}
        }

        fun scheduleMidnightAlarm(
            context: Context,
            customDate: String? = null,
            customTime: String? = null
        ) {
            val prefs = context.getSharedPreferences(
                SeederBackgroundCheckService.PREFS_NAME,
                Context.MODE_PRIVATE
            )
            if (!customDate.isNullOrBlank()) {
                prefs.edit().putString(KEY_SCHED_DATE, customDate.trim()).apply()
            }
            if (!customTime.isNullOrBlank()) {
                prefs.edit().putString(KEY_SCHED_TIME, customTime.trim()).apply()
            }

            val now = Calendar.getInstance()
            val defaultDate = "${now.get(Calendar.YEAR)}-12-25"
            val dateStr = prefs.getString(KEY_SCHED_DATE, defaultDate) ?: defaultDate
            val timeStr = prefs.getString(KEY_SCHED_TIME, "00:00") ?: "00:00"

            val dateParts = dateStr.split("-")
            val timeParts = timeStr.split(":")
            val yr = dateParts.getOrNull(0)?.toIntOrNull() ?: now.get(Calendar.YEAR)
            val mo = ((dateParts.getOrNull(1)?.toIntOrNull() ?: 12) - 1).coerceIn(0, 11)
            val dy = (dateParts.getOrNull(2)?.toIntOrNull() ?: 25).coerceIn(1, 31)
            val hr = (timeParts.getOrNull(0)?.toIntOrNull() ?: 0).coerceIn(0, 23)
            val mn = (timeParts.getOrNull(1)?.toIntOrNull() ?: 0).coerceIn(0, 59)

            val target = Calendar.getInstance().apply {
                set(Calendar.YEAR, yr)
                set(Calendar.MONTH, mo)
                set(Calendar.DAY_OF_MONTH, dy)
                set(Calendar.HOUR_OF_DAY, hr)
                set(Calendar.MINUTE, mn)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }

            val sentKey = "xmas_sent_${dateStr}_${timeStr}"
            val alreadySent = prefs.getBoolean(sentKey, false)
            val diffMs = now.timeInMillis - target.timeInMillis

            val triggerAtMs: Long = if (target.timeInMillis > now.timeInMillis) {
                target.timeInMillis
            } else if (!alreadySent && diffMs in 0L..(15 * 60 * 1000L)) {
                now.timeInMillis + 2500L
            } else {
                // Past window or already sent: keep next year's Dec 25 fallback
                Calendar.getInstance().apply {
                    set(Calendar.YEAR, now.get(Calendar.YEAR) + 1)
                    set(Calendar.MONTH, Calendar.DECEMBER)
                    set(Calendar.DAY_OF_MONTH, 25)
                    set(Calendar.HOUR_OF_DAY, 0)
                    set(Calendar.MINUTE, 0)
                    set(Calendar.SECOND, 0)
                    set(Calendar.MILLISECOND, 0)
                }.timeInMillis
            }

            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = Intent(context, XmasNotificationReceiver::class.java).apply {
                action = ACTION_XMAS_MIDNIGHT
            }
            val pendingIntent = PendingIntent.getBroadcast(
                context,
                REQUEST_CODE,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMs,
                        pendingIntent
                    )
                } else {
                    alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAtMs, pendingIntent)
                }
            } catch (_: Exception) {}
        }
    }

    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        if (action == ACTION_SECURITY_CHECK) {
            val pendingResult = goAsync()
            val pm = context.applicationContext.getSystemService(Context.POWER_SERVICE) as PowerManager
            val wl = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Seeder:SecCheckWakeLock").apply {
                setReferenceCounted(false)
                acquire(10_000L)
            }
            Thread {
                try {
                    SeederBackgroundCheckService.runSecurityChallengeCheckSync(context)
                } catch (_: Exception) {
                } finally {
                    scheduleSecurityCheckAlarm(context)
                    try {
                        if (wl.isHeld) wl.release()
                    } catch (_: Exception) {}
                    pendingResult.finish()
                }
            }.start()
            return
        }
        if (action == Intent.ACTION_BOOT_COMPLETED ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED ||
            action == ACTION_BG_CHECK
        ) {
            SeederBackgroundCheckService.schedule(context)
            scheduleMidnightAlarm(context)
            scheduleSecurityCheckAlarm(context)
            val pendingResult = goAsync()
            val pm = context.applicationContext.getSystemService(Context.POWER_SERVICE) as PowerManager
            val wl = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Seeder:BgCheckWakeLock").apply {
                setReferenceCounted(false)
                acquire(15_000L)
            }
            Thread {
                try {
                    SeederBackgroundCheckService.runBackgroundCheckSync(context)
                } catch (_: Exception) {
                } finally {
                    schedulePeriodicBgAlarm(context, forceReschedule = true)
                    try {
                        if (wl.isHeld) wl.release()
                    } catch (_: Exception) {}
                    pendingResult.finish()
                }
            }.start()
            return
        }

        if (action != ACTION_XMAS_MIDNIGHT) return

        val pendingResult = goAsync()
        Thread {
            try {
                val prefs = context.getSharedPreferences(
                    SeederBackgroundCheckService.PREFS_NAME,
                    Context.MODE_PRIVATE
                )
                val dateStr = prefs.getString(KEY_SCHED_DATE, "${Calendar.getInstance().get(Calendar.YEAR)}-12-25") ?: ""
                val timeStr = prefs.getString(KEY_SCHED_TIME, "00:00") ?: "00:00"
                val sentKey = "xmas_sent_${dateStr}_${timeStr}"
                if (prefs.getBoolean(sentKey, false)) {
                    scheduleMidnightAlarm(context)
                    return@Thread
                }

                var enabled = true
                var title = "🎄 Happy Xmas from Seeder!"
                var body =
                    "Wishing you a warm & joyful Christmas! Tap to play your favorite songs & festive mixes."

                var conn: HttpURLConnection? = null
                try {
                    conn = (URL(FS_THEME_URL).openConnection() as HttpURLConnection).apply {
                        connectTimeout = 5000
                        readTimeout = 5000
                        requestMethod = "GET"
                    }
                    if (conn.responseCode in 200..299) {
                        val raw = conn.inputStream.bufferedReader().use { it.readText() }
                        val fields = JSONObject(raw).optJSONObject("fields")
                        if (fields != null) {
                            val xmasObj = fields.optJSONObject("christmasEnabled")
                            if (xmasObj != null && xmasObj.has("booleanValue")) {
                                enabled = xmasObj.optBoolean("booleanValue", true)
                            }
                            val customTitle = fields.optJSONObject("xmasTitle")?.optString("stringValue")
                            val customBody = fields.optJSONObject("xmasBody")?.optString("stringValue")
                            if (!customTitle.isNullOrBlank()) title = customTitle
                            if (!customBody.isNullOrBlank()) body = customBody
                        }
                    }
                } catch (_: Exception) {
                } finally {
                    conn?.disconnect()
                }

                if (enabled) {
                    SeederBackgroundCheckService.showNotification(
                        context,
                        NOTIF_ID,
                        title,
                        body,
                        channelId = SeederBackgroundCheckService.CHANNEL_PICKS_ID
                    )
                    prefs.edit().putBoolean(sentKey, true).apply()
                }

                scheduleMidnightAlarm(context)
            } catch (_: Exception) {
            } finally {
                pendingResult.finish()
            }
        }.start()
    }
}

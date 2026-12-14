package com.seeder.seeder_player

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.view.KeyEvent
import android.widget.RemoteViews
import com.ryanheise.audioservice.MediaButtonReceiver
import java.net.HttpURLConnection
import java.net.URL

class SeederPlayerWidgetProvider : AppWidgetProvider() {
    companion object {
        private const val PREFS = "seeder_home_widget"
        private const val ACTION_PREV = "com.seeder.seeder_player.WIDGET_PREV"
        private const val ACTION_PLAY = "com.seeder.seeder_player.WIDGET_PLAY"
        private const val ACTION_NEXT = "com.seeder.seeder_player.WIDGET_NEXT"

        @Volatile
        private var cachedArtUrl: String? = null
        @Volatile
        private var cachedBitmap: Bitmap? = null

        fun updateState(
            context: Context,
            title: String,
            artist: String,
            isPlaying: Boolean,
            artUrl: String?
        ) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            prefs.edit()
                .putString("title", title)
                .putString("artist", artist)
                .putBoolean("isPlaying", isPlaying)
                .putString("artUrl", artUrl ?: "")
                .apply()

            pushUpdate(context)

            if (!artUrl.isNullOrBlank() && artUrl != cachedArtUrl) {
                Thread {
                    val bmp = downloadBitmap(artUrl)
                    if (bmp != null) {
                        cachedArtUrl = artUrl
                        cachedBitmap = bmp
                        pushUpdate(context)
                    }
                }.start()
            }
        }

        private fun downloadBitmap(urlStr: String): Bitmap? {
            var conn: HttpURLConnection? = null
            return try {
                conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 5000
                    readTimeout = 5000
                }
                if (conn.responseCode in 200..299) {
                    BitmapFactory.decodeStream(conn.inputStream)
                } else null
            } catch (_: Exception) {
                null
            } finally {
                conn?.disconnect()
            }
        }

        fun pushUpdate(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, SeederPlayerWidgetProvider::class.java)
            )
            if (ids.isEmpty()) return

            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val title = prefs.getString("title", "Seeder Music") ?: "Seeder Music"
            val artist = prefs.getString("artist", "Tap to open player") ?: "Tap to open player"
            val isPlaying = prefs.getBoolean("isPlaying", false)

            for (id in ids) {
                val views = RemoteViews(context.packageName, R.layout.seeder_player_widget)
                views.setTextViewText(R.id.widget_title, title)
                views.setTextViewText(R.id.widget_artist, artist)
                views.setImageViewResource(
                    R.id.widget_btn_play,
                    if (isPlaying) R.drawable.ic_widget_pause else R.drawable.ic_widget_play
                )
                val bmp = cachedBitmap
                if (bmp != null) {
                    views.setImageViewBitmap(R.id.widget_art, bmp)
                } else {
                    views.setImageViewResource(R.id.widget_art, R.mipmap.ic_launcher)
                }

                // Launch app when tapping artwork or title
                val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
                if (launchIntent != null) {
                    val launchPending = PendingIntent.getActivity(
                        context,
                        0,
                        launchIntent,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                    )
                    views.setOnClickPendingIntent(R.id.widget_art, launchPending)
                    views.setOnClickPendingIntent(R.id.widget_info, launchPending)
                }

                // Transport buttons
                views.setOnClickPendingIntent(R.id.widget_btn_prev, actionPendingIntent(context, ACTION_PREV, 1))
                views.setOnClickPendingIntent(R.id.widget_btn_play, actionPendingIntent(context, ACTION_PLAY, 2))
                views.setOnClickPendingIntent(R.id.widget_btn_next, actionPendingIntent(context, ACTION_NEXT, 3))

                manager.updateAppWidget(id, views)
            }
        }

        private fun actionPendingIntent(context: Context, action: String, reqCode: Int): PendingIntent {
            val intent = Intent(context, SeederPlayerWidgetProvider::class.java).apply {
                this.action = action
            }
            return PendingIntent.getBroadcast(
                context,
                reqCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        private fun dispatchMediaKey(context: Context, keyCode: Int) {
            val intent = Intent(Intent.ACTION_MEDIA_BUTTON).apply {
                component = ComponentName(context, MediaButtonReceiver::class.java)
                putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(KeyEvent.ACTION_DOWN, keyCode))
            }
            context.sendBroadcast(intent)
            val upIntent = Intent(Intent.ACTION_MEDIA_BUTTON).apply {
                component = ComponentName(context, MediaButtonReceiver::class.java)
                putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(KeyEvent.ACTION_UP, keyCode))
            }
            context.sendBroadcast(upIntent)
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        pushUpdate(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            ACTION_PREV -> dispatchMediaKey(context, KeyEvent.KEYCODE_MEDIA_PREVIOUS)
            ACTION_PLAY -> dispatchMediaKey(context, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE)
            ACTION_NEXT -> dispatchMediaKey(context, KeyEvent.KEYCODE_MEDIA_NEXT)
        }
    }
}

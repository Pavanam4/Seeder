package com.seeder.seeder_player

import android.content.Context
import android.content.Intent
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

class SeederFirebaseMessagingService : FirebaseMessagingService() {
    companion object {
        const val ACTION_FCM_TOKEN_REFRESHED = "com.seeder.seeder_player.ACTION_FCM_TOKEN_REFRESHED"
        const val EXTRA_FCM_TOKEN = "fcm_token"
    }

    override fun onNewToken(token: String) {
        super.onNewToken(token)
        if (token.isBlank()) return
        val prefs = applicationContext.getSharedPreferences(
            SeederBackgroundCheckService.PREFS_NAME,
            Context.MODE_PRIVATE
        )
        prefs.edit().putString("fcm_token", token).apply()

        val broadcast = Intent(ACTION_FCM_TOKEN_REFRESHED).apply {
            setPackage(applicationContext.packageName)
            putExtra(EXTRA_FCM_TOKEN, token)
        }
        applicationContext.sendBroadcast(broadcast)
    }

    override fun onMessageReceived(remoteMessage: RemoteMessage) {
        super.onMessageReceived(remoteMessage)
        val data = remoteMessage.data
        if (data["type"] == "login_challenge") {
            val docId = data["challengeId"] ?: data["docId"] ?: ""
            val code = data["code"] ?: ""
            val deviceName = data["deviceName"] ?: "Web Browser"
            if (docId.isNotBlank() && code.isNotBlank()) {
                SeederBackgroundCheckService.showSecurityCodeNotification(
                    applicationContext,
                    docId = docId,
                    code = code,
                    deviceName = deviceName,
                    fromPoll = false
                )
            }
            return
        }

        val title = remoteMessage.notification?.title ?: data["title"]
        val body = remoteMessage.notification?.body ?: data["body"]
        if (!title.isNullOrBlank() && !body.isNullOrBlank()) {
            SeederBackgroundCheckService.showNotification(
                applicationContext,
                5020,
                title,
                body
            )
        }
    }
}

package com.orbyteza.uvilo

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity: FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createReminderChannel()
        hideFromRecentApps()
    }

    /**
     * Keeps patient details out of the recent-apps preview (Android 13+;
     * OWASP MASVS-PLATFORM-3). Staff can still take a screenshot on purpose.
     */
    private fun hideFromRecentApps() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(false)
        }
    }

    /** The channel app-notification reminders arrive on (Android 8+). */
    private fun createReminderChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            "reminders",
            getString(R.string.reminder_channel_name),
            NotificationManager.IMPORTANCE_HIGH,
        ).apply { description = getString(R.string.reminder_channel_description) }
        getSystemService(NotificationManager::class.java)?.createNotificationChannel(channel)
    }
}

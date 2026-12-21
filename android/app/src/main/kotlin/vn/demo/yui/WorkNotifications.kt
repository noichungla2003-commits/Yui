package vn.demo.yui

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

// No event log or notification callbacks. Take a snapshot only on explicit request.
class WorkNotifications : NotificationListenerService() {
    companion object {
        private var connected: WorkNotifications? = null

        fun previews(source: String): List<Map<String, Any>>? {
            val service = connected ?: return null
            val pkg = when (source) {
                "Quo" -> "com.openphone"
                "Google Chat" -> "com.google.android.apps.dynamite"
                else -> return emptyList()
            }
            return service.activeNotifications.orEmpty().asSequence()
                .filter { it.packageName == pkg && !it.isOngoing }
                .filter { it.notification.flags and Notification.FLAG_GROUP_SUMMARY == 0 }
                .sortedByDescending { it.postTime }
                .mapNotNull { preview(it) }
                .take(30).toList()
        }

        private fun preview(item: StatusBarNotification): Map<String, Any>? {
            val extras = item.notification.extras
            fun text(key: String) = extras.getCharSequence(key)?.toString()?.trim().orEmpty()
            val body = text(Notification.EXTRA_BIG_TEXT).ifBlank { text(Notification.EXTRA_TEXT) }
            if (body.isBlank() || body.length > 6000) return null
            return mapOf("title" to text(Notification.EXTRA_TITLE).take(150),
                "body" to body, "posted_ms" to item.postTime)
        }
    }

    override fun onListenerConnected() { connected = this }
    override fun onListenerDisconnected() { if (connected === this) connected = null }
    override fun onDestroy() {
        if (connected === this) connected = null
        super.onDestroy()
    }
}

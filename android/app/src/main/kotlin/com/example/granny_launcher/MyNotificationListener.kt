package com.example.granny_launcher

import android.app.Notification
import android.app.RemoteInput
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import androidx.core.app.NotificationCompat

class MyNotificationListener : NotificationListenerService() {
    companion object {
        @Volatile var instance: MyNotificationListener? = null
            private set
        var changed: (() -> Unit)? = null
    }

    override fun onListenerConnected() {
        instance = this
        activeNotifications?.forEach { remember(it) }
        changed?.invoke()
    }

    override fun onListenerDisconnected() {
        instance = null
        changed?.invoke()
    }

    override fun onDestroy() {
        if (instance === this) instance = null
        super.onDestroy()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        remember(sbn)
        changed?.invoke()
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification) {
        changed?.invoke()
    }

    private fun remember(sbn: StatusBarNotification) {
        if (sbn.user == android.os.Process.myUserHandle() && sbn.isMessage()) InboxStore.capture(applicationContext, sbn)
    }

    fun perform(
        key: String,
        time: Long,
        operation: String,
        text: String?,
    ): Boolean {
        // Never deliver a reply to a replacement notification using the same key.
        val item = activeNotifications?.firstOrNull { it.key == key && it.postTime == time } ?: return false
        when (operation) {
            "dismiss" -> {
                if (item.isClearable) cancelNotification(item.key) else return false
            }

            "open" -> {
                (item.notification.contentIntent ?: return false).send()
            }

            "reply" -> {
                if (text.isNullOrBlank() || !item.isMessage()) return false
                val action = item.notification.replyAction() ?: return false
                val input = action.remoteInputs.first { it.allowFreeFormInput }
                val intent = Intent()
                RemoteInput.addResultsToIntent(arrayOf(input), intent, Bundle().apply { putCharSequence(input.resultKey, text) })
                action.actionIntent.send(this, 0, intent)
            }

            else -> {
                return false
            }
        }
        return true
    }
}

internal fun Notification.replyAction() =
    actions?.firstOrNull { action ->
        action.actionIntent != null && action.remoteInputs?.any { it.allowFreeFormInput } == true &&
            (
                Build.VERSION.SDK_INT < 28 || action.semanticAction == Notification.Action.SEMANTIC_ACTION_REPLY ||
                    action.semanticAction == Notification.Action.SEMANTIC_ACTION_NONE
            )
    }

internal fun StatusBarNotification.summary() = notification.flags and Notification.FLAG_GROUP_SUMMARY != 0

internal fun StatusBarNotification.isMessage(): Boolean {
    if (summary() || isOngoing) return false
    val n = notification
    return n.category == Notification.CATEGORY_MESSAGE || n.category == "missed_call" ||
        n.extras.containsKey(Notification.EXTRA_MESSAGES) ||
        (n.category == null && n.replyAction() != null)
}

internal fun StatusBarNotification.thread(): String {
    val shortcut = if (Build.VERSION.SDK_INT >= 26) notification.shortcutId else null
    return if (shortcut.isNullOrBlank()) key else "$user:$packageName:$shortcut"
}

internal fun StatusBarNotification.senderNumber(): String? {
    if (Build.VERSION.SDK_INT < 28 || notification.extras.getBoolean(Notification.EXTRA_IS_GROUP_CONVERSATION) ||
        notification.extras.containsKey(Notification.EXTRA_CONVERSATION_TITLE)
    ) {
        return null
    }
    val style = NotificationCompat.MessagingStyle.extractMessagingStyleFromNotification(notification) ?: return null
    val uri =
        style.messages
            .lastOrNull()
            ?.person
            ?.uri
            ?.let { Uri.parse(it) } ?: return null
    return uri.schemeSpecificPart.takeIf { uri.scheme == "tel" }
}

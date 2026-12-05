package app.mmogo.autoread

import android.app.KeyguardManager
import android.app.Notification
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import app.mmogo.R

/**
 * 0.2.3 H2: the Android side of the "Recorded ... Undo" alert (words and decisions: [RecordedAlert], pure). Same
 * notification id as every alert of the entry ([NotifierPure.notificationId]), so it REPLACES the "Queued. It will be
 * added when mmogo opens." alert: never two alerts for one entry. The lock-screen (public) version is always generic.
 *  - [postRecorded]: title/text per "What alerts show" and the lock state, one button (Undo, needs an unlocked phone on
 *    Android 12+), the body tap opens mmogo like the other alerts. Auto-record pops up (a no-tap write must be noticed);
 *    a write from the person's own Yes or category tap stays quiet. The alert goes after the same "Hide details after"
 *    time as the others.
 *  - [postFollowUp]: what replaces it after Undo: removed, already removed, or "open mmogo". No button, no data in it.
 * Posts nothing when notifications are not allowed. Never throws. No logging; no code, phone number or message text.
 */
internal object RecordedNotifier {
    fun postRecorded(ctx: Context, heldId: String, n: RecordedAlert.Notice): Boolean =
        try {
            val nm = ParseNotifier.manager(ctx, heldId)
            if (nm == null || !n.isValid()) {
                false
            } else {
                val shown = RecordedAlert.recordedText(n, AutoReadSwitch.alertDetails(ctx), isLocked(ctx))
                val b = build(ctx, nm, heldId, shown.title, shown.text, popup = n.automatic)
                b.addAction(undoAction(ctx, heldId, n.rowId))
                if (Build.VERSION.SDK_INT >= 26) b.setTimeoutAfter(RecordedAlert.timeoutMs(shown, AutoReadSwitch.alertMinutes(ctx)))
                nm.notify(NotifierPure.notificationId(heldId), b.build())
                true
            }
        } catch (_: Throwable) {
            false
        }

    fun postFollowUp(ctx: Context, heldId: String, f: RecordedAlert.FollowUp): Boolean =
        try {
            val nm = ParseNotifier.manager(ctx, heldId)
            if (nm == null) {
                false
            } else {
                val b = build(ctx, nm, heldId, RecordedAlert.followUpTitle(f), RecordedAlert.followUpText(f), popup = false)
                if (Build.VERSION.SDK_INT >= 26) b.setTimeoutAfter(ParsePolicy.shadeTimeoutMs(false, AutoReadSwitch.alertMinutes(ctx)))
                nm.notify(NotifierPure.notificationId(heldId), b.build())
                true
            }
        } catch (_: Throwable) {
            false
        }

    private fun build(
        ctx: Context, nm: android.app.NotificationManager, heldId: String, title: String, text: String, popup: Boolean,
    ): Notification.Builder {
        // The shared builder gives the channel, the icon, auto-cancel and the generic public version; the words are ours.
        val b = ParseNotifier.builder(ctx, nm, text, popup = popup)
        b.setContentTitle(title)
        b.setContentIntent(ParseNotifier.openApp(ctx, heldId, null))
        // The lock-screen version must not say "An M-Pesa message is waiting. Tap to parse it." (not true here).
        val pub: Notification.Builder =
            if (Build.VERSION.SDK_INT >= 26) Notification.Builder(ctx, if (popup) Notifier.POPUP_CHANNEL_ID else Notifier.CHANNEL_ID)
            else @Suppress("DEPRECATION") Notification.Builder(ctx)
        pub.setSmallIcon(R.mipmap.ic_launcher_monochrome).setContentTitle(RecordedAlert.TITLE_GENERIC).setContentText(RecordedAlert.TEXT_UNDO_HINT)
        b.setPublicVersion(pub.build())
        return b
    }

    /** Explicit, immutable, our own non-exported receiver; extras: the held id and the row number (numbers only). */
    private fun undoAction(ctx: Context, heldId: String, rowId: Long): Notification.Action {
        val i = Intent(ctx, ParseActionReceiver::class.java).apply {
            action = RecordedAlert.ACTION_UNDO
            data = Uri.parse("mmogo-autoread://${RecordedAlert.ACTION_UNDO}/$heldId")
            putExtra(Notifier.EXTRA_HELD_ID, heldId)
            putExtra(RecordedAlert.EXTRA_ROW_ID, rowId)
        }
        val pi = PendingIntent.getBroadcast(
            ctx, NotifierPure.notificationId(heldId), i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        @Suppress("DEPRECATION")
        val a = Notification.Action.Builder(0, RecordedAlert.LABEL_UNDO, pi)
        if (Build.VERSION.SDK_INT >= 31) a.setAuthenticationRequired(true)
        return a.build()
    }

    private fun isLocked(ctx: Context): Boolean =
        try {
            (ctx.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager)?.isKeyguardLocked == true
        } catch (_: Throwable) {
            true // unknown: be generic
        }
}

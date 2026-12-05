package app.mmogo.autoread

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.SystemClock
import android.provider.Telephony

/**
 * §AUTOREAD.RECEIVER. Fixed order: action, switch, sender (address only), body, size, store, notify
 * (notify only when the body is a recognised outgoing kind; see SmsReceiverLogic.trackedKind).
 * Short synchronous file work; no logging; never throws.
 */
class SmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != "android.provider.Telephony.SMS_RECEIVED") return
        // 0.2.3 F1c: the start of the broadcast budget (elapsed-realtime), read first.
        val receivedAt = SystemClock.elapsedRealtime()
        try {
            // Switch on, CURRENT consent version (held on this side) and SMS permission, all
            // checked here: nothing is stored or posted without them.
            if (!CaptureGuard.mayCapture(context)) return
            val parts = Telephony.Sms.Intents.getMessagesFromIntent(intent)
            if (parts == null || parts.isEmpty()) return
            if (!SmsReceiverLogic.senderAllowed(parts[0]?.originatingAddress)) return
            val sb = StringBuilder()
            for (p in parts) {
                if (p != null && SmsReceiverLogic.senderAllowed(p.originatingAddress)) {
                    sb.append(p.messageBody ?: "")
                }
            }
            val body = sb.toString()
            if (!SmsReceiverLogic.bodyAcceptable(body)) return
            // Known non-transaction notice (the Safaricom recharge notice): dropped, not held, not listed.
            if (SmsReceiverLogic.isNonTransactionNotice(body)) return
            // The one process-wide store (a Parse in flight is claimed there, so it is never evicted).
            val id = AutoReadStores.held(context).put(body, parts[0].timestampMillis) ?: return
            // Only a recognised outgoing kind interrupts the user; the rest stay held, silently.
            // The held message is already saved; only the heads-up is late (SmsReceiverLogic.ALERT_DELAY_MS),
            // so M-Pesa's own notification does not push it off the screen. Until then the silent safety alert holds
            // its place (0.2.3 F1c).
            if (SmsReceiverLogic.trackedKind(body)) {
                // 0.2.3 F1c: the SAFETY alert first (Tap Parse, quiet and silenced, the message's own id), BEFORE any
                // wait or peek, so a kill at any later moment still leaves an actionable alert. Everything below
                // replaces it under the same id, or clears it when the case ends with no alert (ArrivalSafety).
                Notifier.postSafety(context, id)
                val pending = goAsync()
                if (pending == null) {
                    Notifier.postOrClear(context, id)
                } else {
                    val app = context.applicationContext ?: context
                    // The broadcast is finished once, at the latest ArrivalSafety.BROADCAST_DEADLINE_MS after onReceive,
                    // by the timer thread (never the main thread), whatever the parse is doing.
                    val hold = WatchdogThread.hold(pending, ArrivalSafety.deadlineDelayMs(receivedAt, SystemClock.elapsedRealtime()))
                    // Ask first (0.2.1): with such a rule stored, the Parse starts by itself after the
                    // "ready" alert, so the item is labelled before the user looks. Decided here, once.
                    val parseNow = ArrivalParser.wanted(app, true)
                    val t = Thread {
                        // True once the runner owns the broadcast (it finishes it); then this thread must not.
                        var handedOver = false
                        try {
                            try {
                                Thread.sleep(SmsReceiverLogic.ALERT_DELAY_MS)
                            } catch (_: InterruptedException) {
                                // Carry on: the held check below decides.
                            }
                            // Still held (not parsed or removed meanwhile): go on; else stay as is (whoever took it,
                            // a Parse tap or the app, has replaced or cleared the alert itself). Judge F1c N1: while a
                            // Parse tap holds the claim, its own result goes up under this id; no Tap Parse over it.
                            if (ArrivalSafety.receiverMayPost(AutoReadStores.held(app).peek(id) != null, AutoReadStores.held(app).isClaimed(id))) {
                                // A parse due on arrival (an Ask first rule): no "Tap to parse" pop-up first. The runner
                                // posts the question (or the plain Parsed line) as the first pop-up. 0.2.3 F1: Dart peeks
                                // first; for anyone who is not Ask first / Auto-record (and on any failure or rate limit)
                                // the runner posts the "ready" alert itself, plus its one repeat (ParseRunner.postReady).
                                if (SmsReceiverLogic.readyAlertFirst(parseNow)) {
                                    Notifier.postOrClear(app, id)
                                } else {
                                    handedOver = ArrivalParser.start(app, id, hold, receivedAt)
                                    if (handedOver) return@Thread
                                    Notifier.postOrClear(app, id)
                                }
                            }
                            try {
                                Thread.sleep(SmsReceiverLogic.ALERT_REPEAT_AFTER_MS)
                            } catch (_: InterruptedException) {
                                // Carry on: the checks below decide.
                            }
                            // Repeat once (same id, so it updates and pops up again) only if the message is
                            // still held AND our notification is still shown: a dismissed or tapped one stays gone.
                            // Judge F1c N1: not while a Parse tap holds the claim (its result replaces this alert).
                            if (ArrivalSafety.receiverMayPost(AutoReadStores.held(app).peek(id) != null, AutoReadStores.held(app).isClaimed(id)) && Notifier.isActive(app, id)) {
                                Notifier.postOrClear(app, id)
                            }
                        } catch (_: Throwable) {
                            // Never crash on the late post.
                        } finally {
                            if (!handedOver) hold.finish()
                        }
                    }
                    t.isDaemon = true
                    t.start()
                }
            }
        } catch (_: Throwable) {
            // A receiver must never crash on a hostile message.
        }
    }
}

package app.mmogo.autoread

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Base64
import java.io.File

/**
 * 0.2.3 H1, DEBUG VARIANT ONLY (src/autoreadDebug): the test hook of tool/line_test/run.py. Made-up data only.
 *
 *   --es op seed     --es id <32 hex> --es item <base64 of the waiting-item JSON>   stores the item and the Yes mark
 *   --es op fire     --es id <32 hex>                                                calls SharedLine.queuedSignal (the call the
 *                                                                                    queued alerts make), holding the broadcast
 *   --es op seedfire (both, in that order)
 *   --es op state                                                                    writes the gate state to files/line_log.txt
 *   --es op fireq    --es id <32 hex>                                                like fire, but through the real "Queued" alert (AskNotifier.postQueued)
 *   --es op details  --es v on|off                                                   sets "What alerts show"
 *   --es op undo     --es id <32 hex> --el row <row id>                              calls SharedLine.undoRecorded (what the Undo button does)
 *   --es op alerts                                                                   writes our active alerts (made-up words) to files/line_log.txt
 *   --es op seedair  --es id <32 hex> --el cents <amount> --es item <base64>        H3: stores a parsed AIRTIME item (no mark), turns the "For myself"
 *                                                                                    switch ON and the pause OFF (made-up data, emulator only)
 *   --es op fireair  --es id <32 hex> --el cents <amount>                           H3: what the end of a phone Parse of airtime does: the "queued
 *                                                                                    for recording" alert, then SharedLine.queuedSignal(requireMark = false)
 *
 * Every op turns the words-only line log on (files/line_debug). The item JSON is built by the script (the same codec shape
 * as lib/autoread/data/pending_items_store.dart; a Dart test pins that the codec reads it).
 */
class LineTestReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val ctx = context.applicationContext ?: context
        try {
            File(ctx.filesDir, "line_debug").writeText("1")
            val op = intent.getStringExtra("op") ?: return
            val id = intent.getStringExtra("id") ?: ""
            if (op == "seed" || op == "seedfire") {
                val json = String(Base64.decode(intent.getStringExtra("item") ?: "", Base64.DEFAULT), Charsets.UTF_8)
                val p = ctx.getSharedPreferences(AskStore.FLUTTER_PREFS, Context.MODE_PRIVATE)
                val stored = HeldId.isValid(id) && p.edit().putString(AskStore.PENDING_PREFIX + id, json).commit()
                val marked = stored && AskFirstPrefs.writeYes(ctx, id, System.currentTimeMillis())
                SharedLine.log(ctx, "TEST seed stored=$stored marked=$marked")
            }
            if (op == "seedair") {
                val json = String(Base64.decode(intent.getStringExtra("item") ?: "", Base64.DEFAULT), Charsets.UTF_8)
                val p = ctx.getSharedPreferences(AskStore.FLUTTER_PREFS, Context.MODE_PRIVATE)
                val stored = HeldId.isValid(id) && p.edit()
                    .putString(AskStore.PENDING_PREFIX + id, json)
                    .putBoolean("flutter.autoread_airtime_auto_record", true)
                    .remove("flutter.autoread_hard_paused")
                    .commit()
                SharedLine.log(ctx, "TEST seedair stored=$stored")
            }
            if (op == "fireair") {
                val pending = try { goAsync() } catch (_: Throwable) { null }
                val hold = pending?.let { WatchdogThread.hold(it, 7_000L) }
                SharedLine.currentHold = hold
                try {
                    ParseNotifier.postParsed(ctx, id, 0, intent.getLongExtra("cents", 1L))
                    SharedLine.queuedSignal(ctx, id, requireMark = false)
                } finally {
                    SharedLine.currentHold = null
                    if (!SharedLine.takeHoldOf(id)) hold?.finish()
                }
            }
            if (op == "fire" || op == "seedfire" || op == "fireq") {
                val pending = try { goAsync() } catch (_: Throwable) { null }
                val hold = pending?.let { WatchdogThread.hold(it, 7_000L) }
                SharedLine.currentHold = hold
                try {
                    // fireq: the real "Queued" alert (AskNotifier.postQueued also makes the call), so the Recorded alert has one to replace.
                    if (op == "fireq") AskNotifier.postQueued(ctx, id) else SharedLine.queuedSignal(ctx, id)
                } finally {
                    SharedLine.currentHold = null
                    if (!SharedLine.takeHoldOf(id)) hold?.finish()
                }
            }
            if (op == "details") {
                AutoReadSwitch.setAlertDetails(ctx, intent.getStringExtra("v") == "on")
                SharedLine.log(ctx, "TEST details=${AutoReadSwitch.alertDetails(ctx)}")
            }
            if (op == "undo") {
                val pending = try { goAsync() } catch (_: Throwable) { null }
                val hold = pending?.let { WatchdogThread.hold(it, 7_000L) }
                SharedLine.currentHold = hold
                try {
                    SharedLine.undoRecorded(ctx, id, intent.getLongExtra("row", -1L))
                } finally {
                    SharedLine.currentHold = null
                    if (!SharedLine.takeHoldOf(id)) hold?.finish()
                }
            }
            if (op == "alerts") {
                val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
                val mine = nm.activeNotifications.filter { it.packageName == ctx.packageName }
                SharedLine.log(ctx, "TEST alerts n=${mine.size}")
                for (a in mine) {
                    val ex = a.notification.extras
                    SharedLine.log(ctx, "TEST alert id=${a.id} actions=${a.notification.actions?.size ?: 0} title=${ex.getCharSequence(android.app.Notification.EXTRA_TITLE)} text=${ex.getCharSequence(android.app.Notification.EXTRA_TEXT)}")
                }
            }
            if (op == "state") {
                val g = SharedLine.gate
                SharedLine.log(ctx, "TEST state appOpen=${g.appLineOpen} bgHeld=${g.bgHeld} reachable=${g.appReachable} violations=${g.violations}")
            }
        } catch (t: Throwable) {
            SharedLine.log(ctx, "TEST error=${t.javaClass.simpleName}")
        }
    }
}

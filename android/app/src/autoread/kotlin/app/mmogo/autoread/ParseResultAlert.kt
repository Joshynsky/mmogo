package app.mmogo.autoread

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock

/**
 * The alert a finished background parse leaves, by effect ([ParsePolicy.Effect]). Moved out of [ParseRunner]
 * unchanged (0.2.3 F1c, Judge N7): the runner keeps the engine, the scheduling and the broadcast; this file maps a
 * result to its alert. Every function returns whether an alert was posted and never throws past its own guards
 * (the runner's finish still catches). Runs on the main thread, like the runner. Nothing is logged.
 */
internal object ParseResultAlert {
    private val main = Handler(Looper.getMainLooper())

    /**
     * SHOW_PARSED: a stored result. [code] is the outcome code ([ParsePolicy.Outcome.PARSED] for a fresh parse).
     * True when an alert was posted.
     */
    fun showParsed(
        ctx: Context, id: String, code: String, waiting: Int, queuedCents: Long?, dartAskCategoryId: Long?,
        chipIds: List<Long>, arrival: Boolean,
    ): Boolean {
        val parsed = code == ParsePolicy.Outcome.PARSED.code
        // 0.2.2 (B2c): an Auto-record person is decided again HERE from the stored values (fail closed,
        // only behind HardRuleLogic.AUTO_RECORD_LIVE): record = the automatic mark and the queued alert.
        if (parsed && HardRuleArrival.queueIfAuto(ctx, id, System.currentTimeMillis())) {
            // 0.2.2 (I2b): a resume ingest between the mark and the alert records it and clears the
            // alert before it exists; the "Queued" line would then stay. Post only while the automatic
            // mark is still stored, and clear it again if the mark went during the post (the app removes
            // the mark BEFORE it cancels, so one of the two always wins).
            if (autoMarkHeld(ctx, id)) {
                val posted = HardRuleArrival.postQueued(ctx, id)
                if (!autoMarkHeld(ctx, id)) Notifier.cancel(ctx, id)
                return posted
            }
            return false // the app already took it (and clears the alert); nothing to show
        }
        // An `auto` item Kotlin did not record asks like an Ask first one (its own hint category).
        val askCategoryId = dartAskCategoryId ?: if (parsed) HardRuleArrival.autoHintCategory(ctx, id) else null
        // A freshly parsed item whose person is Ask first: ask the question; anything else: the plain Parsed line.
        // 0.2.3 F1b: a Suggested person with history (Dart sent chip ids): [Top] | Change category | Later.
        val top = if (parsed) PickLogic.topChip(chipIds) else null
        return if (askCategoryId != null && code == ParsePolicy.Outcome.PARSED.code) AskNotifier.postAsk(ctx, id, askCategoryId)
        else if (top == null || !ParseNotifier.postSuggested(ctx, id, top)) {
            ParseNotifier.postParsed(ctx, id, waiting, queuedCents, arrival = arrival)
        } else {
            true
        }
    }

    /**
     * LEAVE: a parse that ends quietly must not leave the user with no alert at all: a message that arrived with
     * no "ready" alert (parse on arrival) and is still held gets the "ready" alert now.
     */
    fun leave(ctx: Context, id: String) {
        if (AutoReadStores.held(ctx).peek(id) != null && !Notifier.isActive(ctx, id)) Notifier.post(ctx, id)
    }

    /**
     * 0.2.3 F1: the normal Tap Parse alert for an arrival that was not stored (the message is still held), then ONE
     * repeat about 7 s after arrival when there is still time inside the receiver budget, only while the message is
     * still held and the alert is still shown (a dismissed or tapped one stays gone). Notifier.post itself checks
     * the Read switch and consent (Read off mid-peek: nothing, and 0.2.3 F1c: the safety alert is cleared). [pending]
     * is finished after the repeat (or now; the timer thread finishes it at the deadline in any case). True when the
     * Tap Parse alert was posted. Never throws.
     */
    fun postReady(ctx: Context, id: String, arrivedAtMs: Long, pending: OnceFinish?): Boolean {
        var handedOver = false
        var posted = false
        try {
            if (AutoReadStores.held(ctx).peek(id) != null) {
                posted = Notifier.postOrClear(ctx, id)
                val delay = if (posted) ParsePolicy.arrivalRepeatDelayMs(arrivedAtMs, SystemClock.elapsedRealtime()) else null
                if (delay != null) {
                    main.postDelayed({
                        try {
                            if (AutoReadStores.held(ctx).peek(id) != null && Notifier.isActive(ctx, id)) Notifier.post(ctx, id)
                        } catch (_: Throwable) {
                        } finally {
                            pending?.finish()
                        }
                    }, delay)
                    handedOver = true
                }
            }
        } catch (_: Throwable) {
        } finally {
            if (!handedOver) pending?.finish()
        }
        return posted
    }

    /**
     * Judge F1c B1: the waiting item of [id] is stored (Dart wrote it before it acked). Read only for an arrival whose
     * own ack went through and whose `done` never came. Unreadable: true, so the user still gets an alert (never
     * silent); the alert then is the plain Parsed line.
     */
    fun itemStored(ctx: Context, id: String): Boolean =
        try {
            ctx.getSharedPreferences(AskStore.FLUTTER_PREFS, Context.MODE_PRIVATE).contains(AskStore.PENDING_PREFIX + id)
        } catch (_: Throwable) {
            true
        }

    /** The automatic mark of [id] is still stored (the app has not imported it yet). Unreadable: false (no alert). */
    private fun autoMarkHeld(ctx: Context, id: String): Boolean =
        try {
            HardRuleLogic.isAutoMark(ctx.getSharedPreferences(AskStore.FLUTTER_PREFS, Context.MODE_PRIVATE).all[AskStore.yesKey(id)])
        } catch (_: Throwable) {
            false
        }
}

package app.mmogo.autoread

import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.atomic.AtomicInteger

private typealias Fx = ParsePolicy.Effect
private typealias Ox = ParsePolicy.Outcome

/**
 * Plain-JVM check of 0.2.3 F1c ("never silent on arrival"), run by tool/kotlin_selfcheck/run.ps1. Not part of the
 * app. Pure parts: the time budget, the once-only broadcast finish, which arrival ends keep or clear the alert.
 * Source pins (the Android files cannot run here, so their ORDER is read from the text): the safety alert is posted
 * right after the held file is written and before any wait or peek, every later alert uses the same id, a case
 * with no alert clears it, and the watchdogs run on their own thread, not the main thread.
 */
internal object ArrivalSafetySelfCheck {
    fun runAll(srcDir: String?): List<String> {
        val fails = ArrayList<String>()
        fun check(name: String, ok: Boolean) {
            if (!ok) fails.add(name)
        }

        // --- the time budget (the 01-12 walk: 3 s + 6 s = 9 s held, ANR-killed under memory pressure)
        val delay = SmsReceiverLogic.ALERT_DELAY_MS
        val deadline = ArrivalSafety.BROADCAST_DEADLINE_MS
        val budget = ArrivalSafety.RECEIVER_BUDGET_MS
        check("budget is Android's 10 s", budget == 10_000L)
        check("deadline leaves at least the margin", budget - deadline >= ArrivalSafety.MIN_MARGIN_MS)
        check("margin at least 2 s", ArrivalSafety.MIN_MARGIN_MS >= 2_000L)
        check("pinned sum: alert delay + arrival watchdog = 7 s", delay + ParsePolicy.ARRIVAL_WATCHDOG_MS == 7_000L)
        check("arrival parse ends before the deadline", delay + ParsePolicy.ARRIVAL_WATCHDOG_MS < deadline)
        check("receiver repeat before the deadline", delay + SmsReceiverLogic.ALERT_REPEAT_AFTER_MS < deadline)
        check("runner repeat before the deadline", ParsePolicy.ARRIVAL_REPEAT_LATEST_MS < deadline)
        check("tap watchdog under the budget with the margin", ParsePolicy.WATCHDOG_MS <= budget - ArrivalSafety.MIN_MARGIN_MS)
        check("deadline delay at onReceive", ArrivalSafety.deadlineDelayMs(1_000L, 1_000L) == deadline)
        check("deadline delay counts from onReceive", ArrivalSafety.deadlineDelayMs(1_000L, 3_000L) == deadline - 2_000L)
        check("deadline delay never negative", ArrivalSafety.deadlineDelayMs(0L, 60_000L) == 0L)

        // --- the broadcast is finished exactly once, whoever gets there first
        run {
            val n = AtomicInteger(0)
            val h = OnceFinish { n.incrementAndGet() }
            check("not finished at first", !h.finished)
            check("first finish runs", h.finish())
            check("second finish does nothing", !h.finish())
            check("finisher ran once", n.get() == 1 && h.finished)
        }
        run {
            val h = OnceFinish { throw IllegalStateException("Broadcast already finished") }
            check("a throwing finisher does not escape", h.finish() && !h.finish())
        }
        run {
            val n = AtomicInteger(0)
            val h = OnceFinish { n.incrementAndGet() }
            val go = CountDownLatch(1)
            val threads = (1..8).map { Thread { go.await(); h.finish() } }
            threads.forEach { it.start() }
            go.countDown()
            threads.forEach { it.join() }
            check("eight threads, one finish", n.get() == 1)
        }

        // --- which arrival ends keep the alert and which clear the safety alert (no own ack: as before B1)
        run {
            check("result posted: kept (replaced)", ArrivalSafety.keepsAlert(Fx.SHOW_PARSED, true, false))
            check("Tap Parse posted: kept (replaced)", ArrivalSafety.keepsAlert(Fx.SHOW_READY, true, false))
            check("could not read posted: kept", ArrivalSafety.keepsAlert(Fx.SHOW_COULD_NOT_READ, true, false))
            for (a in listOf(false, true)) {
                check("cancel always clears (ownAck=$a)", !ArrivalSafety.keepsAlert(Fx.CANCEL, true, a) && !ArrivalSafety.keepsAlert(Fx.CANCEL, false, a))
            }
            for (e in Fx.values()) check("refused post clears without own ack: $e", !ArrivalSafety.keepsAlert(e, false, false))
            // A6/A7: repeat of an undone code (duplicate), item gone, stale: no alert.
            for (o in listOf(Ox.DUPLICATE, Ox.GONE, Ox.STALE)) {
                check("arrival ${o.code} clears the safety alert", !ArrivalSafety.keepsAlert(ParsePolicy.arrivalEffect(o), true, false))
            }
            for (o in listOf(Ox.PARSED, Ox.SUGGESTED, Ox.UNREADABLE, Ox.NOT_SAVED, Ox.FULL, Ox.ERROR, Ox.WATCHDOG)) {
                check("arrival ${o.code} keeps an alert when posted", ArrivalSafety.keepsAlert(ParsePolicy.arrivalEffect(o), true, false))
            }
        }

        // --- Judge F1c B1: an arrival whose OWN ack went through, then the watchdog or a Dart error before `done`
        run {
            val stored = { true }
            val none = { false }
            for (o in listOf(Ox.WATCHDOG, Ox.ERROR)) {
                val end = ArrivalSafety.endOutcome(o, arrival = true, ownAck = true, itemStored = stored)
                check("B1: own ack + ${o.code} + item stored -> a stored result (parsed)", end == Ox.PARSED)
                check("B1: own ack + ${o.code} -> SHOW_PARSED, not a cancel", ParsePolicy.arrivalEffect(end) == Fx.SHOW_PARSED)
                check("B1: own ack + ${o.code} + nothing stored (undone repeat / notice) -> no alert",
                    ParsePolicy.arrivalEffect(ArrivalSafety.endOutcome(o, true, true, none)) == Fx.CANCEL)
                // Someone else took it (no own ack): unchanged, and with nothing posted the alert is cleared.
                check("B1: no own ack + ${o.code} unchanged", ArrivalSafety.endOutcome(o, true, false, stored) == o)
                check("B1: no own ack + ${o.code} + nothing posted clears", !ArrivalSafety.keepsAlert(ParsePolicy.arrivalEffect(o), false, false))
                // A Parse tap is not an arrival: unchanged (its own alert stays, LEAVE).
                check("B1: a tap + ${o.code} unchanged", ArrivalSafety.endOutcome(o, false, true, stored) == o)
            }
            for (o in Ox.values().filter { it != Ox.WATCHDOG && it != Ox.ERROR }) {
                check("B1: own ack leaves ${o.code} unchanged", ArrivalSafety.endOutcome(o, true, true, stored) == o)
            }
            run {
                var reads = 0
                ArrivalSafety.endOutcome(Ox.PARSED, true, true) { reads++; true }
                ArrivalSafety.endOutcome(Ox.WATCHDOG, true, false) { reads++; true }
                check("B1: the stored item is read only when it decides", reads == 0)
            }
            check("B1: own ack + SHOW_READY with nothing posted keeps the alert", ArrivalSafety.keepsAlert(Fx.SHOW_READY, false, true))
            check("B1: own ack + stored result posted keeps", ArrivalSafety.keepsAlert(Fx.SHOW_PARSED, true, true))
            check("B1: stored result with no count says 1 waiting", ArrivalSafety.storedWaiting(0) == 1 && ArrivalSafety.storedWaiting(-1) == 1)
            check("B1: a real count is kept", ArrivalSafety.storedWaiting(3) == 3)
        }

        // --- Judge F1c N1: the receiver's 3 s Tap Parse and its repeat skip a message a Parse tap holds
        run {
            check("N1: held and unclaimed -> post", ArrivalSafety.receiverMayPost(stillHeld = true, claimed = false))
            check("N1: held but claimed (tap in flight) -> no post", !ArrivalSafety.receiverMayPost(true, true))
            check("N1: gone -> no post", !ArrivalSafety.receiverMayPost(false, false) && !ArrivalSafety.receiverMayPost(false, true))
            val dir = File(System.getProperty("java.io.tmpdir"), "mmogo_f1c_n1_" + System.nanoTime())
            try {
                val store = HeldStore(dir)
                val id = store.put("Made-up test message, no real data.", System.currentTimeMillis())
                check("N1: put", id != null)
                if (id != null) {
                    check("N1: fresh item not claimed", !store.isClaimed(id))
                    check("N1: claim -> claimed", store.claim(id) && store.isClaimed(id))
                    store.release(id)
                    check("N1: release -> not claimed", !store.isClaimed(id))
                    store.claim(id)
                    store.ack(id)
                    check("N1: ack -> not claimed", !store.isClaimed(id))
                }
            } finally {
                dir.deleteRecursively()
            }
        }

        // --- source pins
        if (srcDir == null) {
            fails.add("source folder not given (-Dmmogo.src)")
            return fails
        }
        fun src(name: String): String =
            try { File(srcDir, name).readText().replace("\r\n", "\n") } catch (_: Throwable) { "" }

        val rx = src("SmsReceiver.kt")
        val iPut = rx.indexOf(".put(body, ")
        val iTracked = rx.indexOf("SmsReceiverLogic.trackedKind(body)")
        val iSafety = rx.indexOf("Notifier.postSafety(context, id)")
        val iAsync = rx.indexOf("goAsync()")
        val iHold = rx.indexOf("WatchdogThread.hold(pending, ")
        val iSleep = rx.indexOf("Thread.sleep(SmsReceiverLogic.ALERT_DELAY_MS)")
        val iPeek = rx.indexOf("AutoReadStores.held(app).peek(id)")
        val iSleep2 = rx.indexOf("Thread.sleep(SmsReceiverLogic.ALERT_REPEAT_AFTER_MS)")
        val iStart = rx.indexOf("ArrivalParser.start(app, id, hold, receivedAt)")
        check("receiver: every step present", listOf(iPut, iTracked, iSafety, iAsync, iHold, iSleep, iPeek, iStart).all { it > 0 })
        check("receiver: safety alert after the held write and the tracked gate", iSafety > iPut && iSafety > iTracked)
        check("receiver: safety alert before goAsync, the wait, the peek and the parse", iSafety < iAsync && iSafety < iSleep && iSafety < iPeek && iSafety < iStart)
        check("receiver: one safety post", Regex("Notifier\\.postSafety\\(").findAll(rx).count() == 1)
        check("receiver: deadline armed before the wait", iHold in (iAsync + 1) until iSleep)
        check("receiver: the deadline counts from onReceive", rx.contains("ArrivalSafety.deadlineDelayMs(receivedAt, SystemClock.elapsedRealtime())"))
        check("receiver: a refused pop-up clears the safety alert", !rx.contains("Notifier.post(app, id)") && rx.contains("Notifier.postOrClear(app, id)"))
        // Judge F1c N1: both receiver posts (3 s and the repeat) skip a message a Parse tap holds.
        val mayPost = "ArrivalSafety.receiverMayPost(AutoReadStores.held(app).peek(id) != null, AutoReadStores.held(app).isClaimed(id))"
        val iMay1 = rx.indexOf(mayPost)
        val iMay2 = rx.indexOf(mayPost, iMay1 + 1)
        check("N1: the 3 s post skips a claimed message", iMay1 in (iSleep + 1) until iStart)
        check("N1: the repeat skips a claimed message", iMay2 > iSleep2 && iSleep2 > 0 && rx.contains("$mayPost && Notifier.isActive(app, id)"))
        check("N1: no unguarded held check left in the receiver thread", !rx.contains("if (AutoReadStores.held(app).peek(id) != null"))
        check("N1: isClaimed is the claim set, under the store lock", src("HeldStore.kt").contains("@Synchronized\n    fun isClaimed(id: String): Boolean = claims.contains(id)"))
        check("receiver: finished through the once-only hold", rx.contains("if (!handedOver) hold.finish()") && !rx.contains("pending.finish()"))

        val nt = src("Notifier.kt")
        check("safety = the Tap Parse alert, quiet", nt.contains("fun postSafety(context: Context, heldId: String): Boolean = post(context, heldId, quiet = true)"))
        check("safety on the quiet channel", nt.contains("val channel = if (quiet) CHANNEL_ID else POPUP_CHANNEL_ID"))
        check("safety silenced (no pop-up, no sound)", nt.contains("if (quiet) builder.setGroup(SILENT_GROUP).setGroupAlertBehavior(Notification.GROUP_ALERT_SUMMARY)"))
        val post = nt.substring(maxOf(0, nt.indexOf("fun post(context")), maxOf(0, nt.indexOf("fun isActive(")))
        check("safety and pop-up share the message's id", post.contains("val id = NotifierPure.notificationId(heldId)") && post.contains("nm.notify(id, builder.build())"))
        check("postOrClear cancels when refused", nt.contains("if (!posted) {") && nt.substring(maxOf(0, nt.indexOf("fun postOrClear"))).contains("cancel(context, heldId)"))

        // Every alert that can follow on arrival replaces under the same id (no tag, the same id function).
        for (f in listOf("ParseNotifier.kt", "AskNotifier.kt", "HardRuleArrival.kt")) {
            val t = src(f)
            val notifies = Regex("nm\\.notify\\(([^,]+),").findAll(t).map { it.groupValues[1].trim() }.toList()
            check("$f: notifies", notifies.isNotEmpty())
            check("$f: every notify uses the held id's notification id", notifies.all { it == "NotifierPure.notificationId(heldId)" })
        }

        val rn = src("ParseRunner.kt")
        val iWd = rn.indexOf("WatchdogThread.schedule(ParsePolicy.watchdogMs(job.arrival), wd)")
        val iEngine = rn.indexOf("FlutterEngine(job.ctx, null, false)")
        check("runner: watchdog on the timer thread", iWd > 0)
        check("runner: watchdog armed before the engine is built", iWd in 1 until iEngine)
        check("runner: watchdog finishes the broadcast off the main thread first", rn.contains("val wd = Runnable {\n            job.pending?.finish()\n            main.post { finish(job, ParsePolicy.Outcome.WATCHDOG.code, 0) }"))
        check("runner: main-thread watchdog only as a fallback", rn.contains("if (!WatchdogThread.schedule(ParsePolicy.watchdogMs(job.arrival), wd)) main.postDelayed(wd, "))
        check("runner: both timers removed on finish", rn.contains("WatchdogThread.cancel(it)") && rn.contains("main.removeCallbacks(it)"))
        check("runner: an arrival with no alert clears the safety alert", rn.contains("if (job.arrival && !ArrivalSafety.keepsAlert(effect, posted, job.ownAck)) Notifier.cancel(ctx, job.id)"))
        // Judge F1c B1: the own-ack flag is set only right after this job's ack, and decides the end outcome.
        val iAck = rn.indexOf("AutoReadStores.held(job.ctx).ack(job.id)")
        val iOwn = rn.indexOf("job.ownAck = true")
        check("B1 pin: own ack recorded right after this job's ack", iAck > 0 && iOwn > iAck && iOwn < rn.indexOf("result.success(\"acked\")"))
        check("B1 pin: one place sets it", Regex("ownAck = true").findAll(rn).count() == 1)
        check("B1 pin: the end outcome goes through endOutcome with the flag",
            rn.contains("val outcome = ArrivalSafety.endOutcome(sent, job.arrival, job.ownAck) { ParseResultAlert.itemStored(ctx, job.id) }") &&
                rn.contains("val effect = ParsePolicy.effectFor(outcome, job.arrival)"))
        check("B1 pin: a rerouted result shows with its own outcome code and at least 1 waiting",
            rn.contains("ctx, job.id, outcome.code, if (outcome != sent) ArrivalSafety.storedWaiting(waiting) else waiting,"))
        val ra = src("ParseResultAlert.kt")
        val stored = ra.substring(maxOf(0, ra.indexOf("fun itemStored")))
        check("B1 pin: item stored = the pending key in the plugin file, unreadable -> alert",
            stored.contains("contains(AskStore.PENDING_PREFIX + id)") && stored.contains("catch (_: Throwable) {\n            true"))
        check("runner: Tap Parse after a peek clears when refused", ra.contains("posted = Notifier.postOrClear(ctx, id)"))
        // Judge F1c N7: the result mapping lives in ParseResultAlert (moved, not copied).
        check("N7: runner delegates every result alert", rn.contains("ParseResultAlert.showParsed(") && rn.contains("ParseResultAlert.leave(ctx, job.id)") && rn.contains("ParseResultAlert.postReady(ctx, job.id, job.arrivedAtMs, job.pending)"))
        check("N7: no copy left in the runner", !rn.contains("fun postReady(") && !rn.contains("fun autoMarkHeld(") && !rn.contains("HardRuleArrival.queueIfAuto("))
        check("runner: arrival keeps the real onReceive time", rn.contains("fun submitArrival(ctx: Context, id: String, hold: OnceFinish, receivedAtMs: Long)"))
        check("runner: no raw PendingResult finish left", !rn.contains("try { pending?.finish() }") && !rn.contains("try { job.pending?.finish() }"))

        val ap = src("ArrivalParser.kt")
        check("arrival parser hands the hold to the runner", ap.contains("ParseRunner.submitArrival(ctx, id, hold, receivedAtMs)"))

        val wt = src("WatchdogThread.kt")
        check("timer thread is its own HandlerThread", wt.contains("HandlerThread(ArrivalSafety.WATCHDOG_THREAD)") && wt.contains("Handler(t.looper)"))
        check("timer thread never uses the main looper", !wt.contains("getMainLooper"))
        for (w in listOf("AlarmManager", "WakeLock", "startService", "JobScheduler")) check("timer thread: no $w", !wt.contains(w))
        return fails
    }
}

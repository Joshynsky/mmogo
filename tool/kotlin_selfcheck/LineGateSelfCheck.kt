package app.mmogo.autoread

/**
 * 0.2.3 H1: plain-JVM checks of [LineGate], [HandOff] and [LineConfig] (the shared line's decision logic). Ported from the
 * 01-12 spike's 27 checks; the spike's "app engine gone / starting" lines changed with the two H1 rules (an app engine that
 * exists but has its line closed is QUEUE, not WRITE_ALONE; the watchdog verdict [LineGate.timeoutAction]).
 * Returns the names of the failed checks (empty = all pass); [count] is how many ran.
 */
object LineGateSelfCheck {
    var count = 0
        private set

    fun runAll(): List<String> {
        val fails = ArrayList<String>()
        count = 0
        fun check(name: String, ok: Boolean) {
            count++
            if (!ok) fails.add(name)
        }

        // --- no app engine in this process: the background writes alone, holding the lock
        run {
            val g = LineGate()
            check("closed: background gets WRITE_ALONE", g.bgAcquire() == LineGate.Decision.WRITE_ALONE)
            check("closed: lock is held", g.bgHeld && g.holderToken() > 0L)
            check("closed: a second background job is QUEUE with why BG_BUSY",
                g.bgAcquire() == LineGate.Decision.QUEUE && g.lastWhy == LineGate.Why.BG_BUSY)
            val t = g.holderToken()
            check("closed: release frees the lock", g.bgRelease(t) && !g.bgHeld)
            check("closed: a repeated release does nothing", !g.bgRelease(t))
            check("closed: after release the next background job may write alone", g.bgAcquire() == LineGate.Decision.WRITE_ALONE)
        }
        // --- app alive (line open): hand off, never open
        run {
            val g = LineGate()
            var ran = 0
            check("open: app opens at once when nobody holds", g.appOpening { ran++ } && ran == 1 && g.appLineOpen)
            g.setAppReachable(true)
            check("open+reachable: HAND_OFF, the lock is NOT taken", g.bgAcquire() == LineGate.Decision.HAND_OFF && !g.bgHeld)
            check("open+reachable: why = APP_OPEN", g.lastWhy == LineGate.Why.APP_OPEN)
            g.setAppReachable(false)
            check("open+engine gone: QUEUE (never a write alongside)",
                g.bgAcquire() == LineGate.Decision.QUEUE && g.lastWhy == LineGate.Why.APP_UNREACHABLE && !g.bgHeld)
            g.appClosed()
            check("closed again, no engine: background may write alone", g.bgAcquire() == LineGate.Decision.WRITE_ALONE)
        }
        // --- H1: an app engine exists but its line is not open (starting, retry, reset): leave it to the app
        run {
            val g = LineGate()
            g.setAppReachable(true)
            check("H1 app engine present, line closed: QUEUE with why APP_STARTING, no lock taken",
                g.bgAcquire() == LineGate.Decision.QUEUE && g.lastWhy == LineGate.Why.APP_STARTING && !g.bgHeld)
            g.setAppReachable(false)
            check("H1 app engine gone, line closed: WRITE_ALONE again", g.bgAcquire() == LineGate.Decision.WRITE_ALONE)
        }
        // --- the reverse race: app opens while a background job holds the lock
        run {
            val g = LineGate()
            g.bgAcquire()
            val t = g.holderToken()
            var opened = 0
            val first = g.appOpening { opened++ }
            check("race: app open does NOT run while the background holds", !first && opened == 0 && !g.appLineOpen)
            check("race: one waiter", g.waiting() == 1)
            var opened2 = 0
            g.appOpening { opened2++ }
            check("race: two waiters", g.waiting() == 2)
            check("race: marker still off while waiting", !g.appLineOpen)
            g.bgRelease(t)
            check("race: release lets BOTH waiters through, exactly once", opened == 1 && opened2 == 1 && g.waiting() == 0)
            check("race: marker is on for the app after release", g.appLineOpen && !g.bgHeld)
            check("race: no violation", g.violations == 0)
            g.setAppReachable(true)
            check("race: the next background job is handed off", g.bgAcquire() == LineGate.Decision.HAND_OFF)
        }
        // --- the check-and-take is one step: marker + lock never both
        run {
            val g = LineGate()
            var both = false
            repeat(1000) { i ->
                when (i % 4) {
                    0 -> g.bgAcquire()
                    1 -> g.appOpening { }
                    2 -> g.holderToken().let { if (it > 0L) g.bgRelease(it) }
                    else -> g.appClosed()
                }
                if (g.appLineOpen && g.bgHeld) both = true
            }
            check("never both: marker and lock are not set together (1000 mixed steps)", !both && g.violations == 0)
        }
        // --- threads: many background jobs and app opens at once (the methods are synchronized)
        run {
            val g = LineGate()
            val bad = java.util.concurrent.atomic.AtomicInteger(0)
            val inCritical = java.util.concurrent.atomic.AtomicInteger(0)
            val threads = (1..8).map { n ->
                Thread {
                    repeat(2000) {
                        if (n % 2 == 0) {
                            if (g.bgAcquire() == LineGate.Decision.WRITE_ALONE) {
                                val t = g.holderToken()
                                if (g.bothSet()) bad.incrementAndGet()
                                if (inCritical.incrementAndGet() != 1) bad.incrementAndGet()
                                inCritical.decrementAndGet()
                                g.bgRelease(t)
                            }
                        } else {
                            if (g.appOpening { }) {
                                if (g.bothSet()) bad.incrementAndGet()
                                g.appClosed()
                            }
                        }
                    }
                }
            }
            threads.forEach { it.start() }
            threads.forEach { it.join() }
            check("threads: no overlap of background lock and app marker, no violations", bad.get() == 0 && g.violations == 0)
        }
        // --- stale release and forced open
        run {
            val g = LineGate()
            g.bgAcquire()
            val t = g.holderToken()
            check("stale: a release with another token does nothing", !g.bgRelease(t + 5) && g.bgHeld)
            var opened = 0
            val w = Runnable { opened++ }
            g.appOpening(w)
            check("forced: after the app's own time limit it opens anyway and counts a violation",
                g.appForced(w) && opened == 1 && g.violations == 1)
            check("forced: a second force does nothing", !g.appForced(w) && opened == 1)
        }
        // --- H1 watchdog verdict (rule 5)
        run {
            val g = LineGate()
            check("watchdog: handle reported closed -> RELEASE (engine or app, whichever)",
                g.timeoutAction(true) == LineGate.TimeoutAction.RELEASE)
            check("watchdog: no close reported, no app engine here -> KILL_PROCESS",
                g.timeoutAction(false) == LineGate.TimeoutAction.KILL_PROCESS)
            g.setAppReachable(true)
            check("watchdog: no close reported, an app engine exists -> KEEP_HELD (never kill a shown app)",
                g.timeoutAction(false) == LineGate.TimeoutAction.KEEP_HELD)
            check("watchdog: closed + app engine -> RELEASE", g.timeoutAction(true) == LineGate.TimeoutAction.RELEASE)
        }
        // --- hand-off answers
        run {
            val got = ArrayList<HandOff.Result>()
            HandOff { got.add(it) }.answer("done")
            HandOff { got.add(it) }.answer("late")
            HandOff { got.add(it) }.answer("failed")
            HandOff { got.add(it) }.answer(null)
            HandOff { got.add(it) }.noAnswer()
            check("handoff: done -> DONE, late -> LATE, failed/null/no answer -> FALLBACK",
                got == listOf(HandOff.Result.DONE, HandOff.Result.LATE, HandOff.Result.FALLBACK, HandOff.Result.FALLBACK, HandOff.Result.FALLBACK))
            val once = ArrayList<HandOff.Result>()
            val h = HandOff { once.add(it) }
            h.noAnswer() // timeout first
            h.answer("done") // late answer arrives afterwards
            check("handoff: timeout first, late answer ignored -> completes exactly once, as fallback",
                once == listOf(HandOff.Result.FALLBACK) && h.isDone())
            val once2 = ArrayList<HandOff.Result>()
            val h2 = HandOff { once2.add(it) }
            h2.answer("done")
            h2.noAnswer() // the timer fires after the answer
            check("handoff: answer first, timer afterwards ignored -> DONE once", once2 == listOf(HandOff.Result.DONE))
        }
        // --- constants the Dart side and the emulator script rely on
        run {
            check("config: the one switch is ON by default", LineConfig.ENABLED)
            check("config: hand-off limit 2.5 s, writer Dart cap shorter than the writer watchdog",
                LineConfig.HANDOFF_TIMEOUT_MS == 2500L && LineConfig.WRITER_DART_CAP_MS < LineConfig.WRITER_WATCHDOG_MS)
            check("config: the writer watchdog ends before the arrival broadcast deadline",
                LineConfig.WRITER_WATCHDOG_MS < ArrivalSafety.BROADCAST_DEADLINE_MS)
        }
        return fails
    }
}

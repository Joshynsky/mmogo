package app.mmogo.autoread

import java.io.File

/** Entry point for tool/kotlin_selfcheck/run.ps1: runs every self-check and exits non-zero on any failure. */
fun main() {
    var failed = 0

    val dir = File(System.getProperty("java.io.tmpdir"), "heldcheck_" + System.nanoTime())
    val held = HeldStoreSelfCheck.run(dir)
    println("HeldStore: " + (if (held.isEmpty()) "ALL PASS" else "FAILS=" + held.size))
    held.forEach { println("  FAIL: $it") }
    failed += held.size

    val notifier = NotifierSelfCheck.runAll()
    notifier.forEach { println("  FAIL: $it") }
    println("Notifier: " + (if (notifier.isEmpty()) "ALL PASS" else "FAILS=" + notifier.size))
    failed += notifier.size

    val sms = SmsReceiverSelfCheck.runAll()
    sms.forEach { println("  FAIL: $it") }
    println("SmsReceiverLogic: " + (if (sms.isEmpty()) "ALL PASS" else "FAILS=" + sms.size))
    failed += sms.size

    val bridge = BridgeSelfCheck.runAll()
    bridge.forEach { println("  FAIL: $it") }
    println("BridgeLogic: " + (if (bridge.isEmpty()) "ALL PASS" else "FAILS=" + bridge.size))
    failed += bridge.size

    val parse = ParseSelfCheck.runAll()
    parse.forEach { println("  FAIL: $it") }
    println("ParsePolicy (stage 2): " + (if (parse.isEmpty()) "ALL PASS" else "FAILS=" + parse.size))
    failed += parse.size

    val alert = AlertTextSelfCheck.runAll()
    alert.forEach { println("  FAIL: $it") }
    println("AlertText (0.2.0 S10): " + (if (alert.isEmpty()) "ALL PASS" else "FAILS=" + alert.size))
    failed += alert.size

    val ask = AskFirstSelfCheck.runAll()
    ask.forEach { println("  FAIL: $it") }
    println("AskFirst (0.2.1): " + (if (ask.isEmpty()) "ALL PASS" else "FAILS=" + ask.size))
    failed += ask.size

    val hard = HardRuleSelfCheck.runAll(System.getProperty("mmogo.parity"))
    hard.forEach { println("  FAIL: $it") }
    println("HardRule parity (0.2.2 B2, " + HardRuleSelfCheck.count + " checks): " + (if (hard.isEmpty()) "ALL PASS" else "FAILS=" + hard.size))
    failed += hard.size

    val pick = PickSelfCheck.runAll()
    pick.forEach { println("  FAIL: $it") }
    println("Pick (0.2.3 F1b): " + (if (pick.isEmpty()) "ALL PASS" else "FAILS=" + pick.size))
    failed += pick.size

    val safety = ArrivalSafetySelfCheck.runAll(System.getProperty("mmogo.src"))
    safety.forEach { println("  FAIL: " + it) }
    println("ArrivalSafety (0.2.3 F1c): " + (if (safety.isEmpty()) "ALL PASS" else "FAILS=" + safety.size))
    failed += safety.size

    val line = LineGateSelfCheck.runAll()
    line.forEach { println("  FAIL: " + it) }
    println("LineGate (0.2.3 H1, " + LineGateSelfCheck.count + " checks): " + (if (line.isEmpty()) "ALL PASS" else "FAILS=" + line.size))
    failed += line.size

    val rec = RecordedAlertSelfCheck.runAll()
    rec.forEach { println("  FAIL: " + it) }
    println("RecordedAlert (0.2.3 H2, " + RecordedAlertSelfCheck.count + " checks): " + (if (rec.isEmpty()) "ALL PASS" else "FAILS=" + rec.size))
    failed += rec.size

    if (failed != 0) System.exit(1)
}

#!/usr/bin/env python3
"""
0.2.3 H1 ("one shared line") + H2 ("Recorded ... Undo" alert, cases 8 and 9) - emulator run against the REAL app (debug build). Written, NOT yet run by its author.

  python tool/line_test/run.py                 dry run: prints the plan and runs NO adb
  python tool/line_test/run.py --selftest      checks this script's own parsing and verification, NO adb
  python tool/line_test/run.py --go --adb <full path to adb>     the real run (the orchestrator, emulator only)

Build the APK first (it contains the debug-only test hook, src/autoreadDebug, which a release build never has):
  flutter build apk --debug --flavor autoread --dart-define=MMOGO_AUTOREAD=true
The debug app id is io.github.joshynsky.mmogo.next (the same id as the "mmogo next" build on the emulator).

What a case does. A made-up queued entry (a waiting item with an Ask first hint plus its Yes mark: the same two things
a Yes tap leaves) is put in the app's preferences by the test hook (op seed), and the hook then makes the very call the
"Queued" alerts make (op fire -> SharedLine.queuedSignal). The Auto-record and pick marks go through the identical import;
only the Yes mark is seeded here. The words-only line log (files/line_log.txt, created by the hook) says which way the gate
decided (alone / handoff / queue) and how long a hand-off took. The database is pulled and checked on the PC.

Safety:
  * Only an emulator serial (emulator-NNNN) is accepted. A phone is refused.
  * The app is stopped only with `am kill` or `kill -9` (run-as). NEVER force-stop. NEVER uninstalls. NEVER `pm clear`
    (unless you pass --clear: made-up data on the emulator only).
  * Made-up data only: counterparty "LINE TESTER", codes LNE.... The script refuses to run on an app that already holds
    other transactions unless --allow-existing (its own LNE rows stay in the app afterwards: made-up, delete them there).
  * Logs hold words, ms and counts. No message text exists in this test at all.

PASS rules (every case): no lost entry, no duplicate (one row per code once the app has opened and imported what was
left queued), PRAGMA integrity_check ok, no half row (all fields as seeded), no gate violation (an app open forced past a
held lock), no `database is locked` line in the device log that the entry did not survive. Case specifics below.
"""
import argparse
import base64
import hashlib
import json
import os
import random
import re
import sqlite3
import subprocess
import sys
import tempfile
import time

PKG = "io.github.joshynsky.mmogo.next"
RECEIVER = f"{PKG}/app.mmogo.autoread.LineTestReceiver"
ACTIVITY = f"{PKG}/app.mmogo.MainActivity"
APK_DEFAULT = os.path.join("build", "app", "outputs", "flutter-apk", "app-autoread-debug.apk")
AMOUNT = 12345
LABEL = "LINE TESTER"
PHONE = "0700000000"
CASES = ["1", "2a", "2b", "2c", "3", "4", "5", "6", "7", "8", "9", "10", "11"]


# ----------------------------------------------------------------------------------------------- pure helpers
def entry_id(name):
    """A valid held id: 32 lowercase hex."""
    return hashlib.md5(name.encode()).hexdigest()


def item_json(eid, code, cat, now_ms):
    """The waiting item as lib/autoread/data/pending_items_store.dart stores it (a Dart test reads this shape)."""
    return json.dumps({
        "id": eid, "heldAt": now_ms - 60_000, "flagged": False, "code": code, "type": "sendMoney",
        "amountCents": AMOUNT, "costCents": 0, "label": LABEL, "phone": PHONE, "account": None, "agent": None,
        "other": False, "occurredAt": now_ms - 120_000, "rl": "ask", "rc": "SM", "rk": PHONE, "sg": [cat],
    }, separators=(",", ":"))


def airtime_item_json(eid, code, now_ms):
    """H3: a parsed AIRTIME waiting item (For myself, no hint) as the store keeps it. Made-up amount; no number, no text."""
    return json.dumps({
        "id": eid, "heldAt": now_ms - 60_000, "flagged": False, "code": code, "type": "airtime",
        "amountCents": AMOUNT, "costCents": 0, "label": None, "phone": None, "account": None, "agent": None,
        "other": False, "occurredAt": now_ms - 120_000,
    }, separators=(",", ":"))


def parse_log(text):
    """'LINE ev=decide d=alone' -> {'ev': 'decide', 'd': 'alone'}; the TEST lines too."""
    out = []
    for line in text.splitlines():
        if not line.startswith("LINE "):
            continue
        kv = {}
        for tok in line[5:].split(" "):
            if "=" in tok:
                k, v = tok.split("=", 1)
                kv[k] = v
        out.append(kv)
    return out


def decisions(events):
    """Counts of the gate's decisions in a log: {'alone': n, 'handoff': n, 'queue': n}."""
    c = {"alone": 0, "handoff": 0, "queue": 0}
    for e in events:
        if e.get("ev") == "decide" and e.get("d") in c:
            c[e["d"]] += 1
    return c


def handoffs(events):
    """[(result, ms)] of the hand-offs."""
    return [(e.get("result"), int(e.get("ms", "0"))) for e in events if e.get("ev") == "handoff"]


def violations(events):
    return sum(1 for e in events if e.get("ev") == "app-open-FORCED")


# --- H2: the "Recorded ... Undo" alert (cases 8 and 9)
def notification_id(eid):
    """NotifierPure.notificationId: the first 8 hex characters, positive int."""
    return int(eid[:8], 16) & 0x7FFFFFFF


def alerts_of(log_text):
    """The `TEST alert ...` lines the debug hook writes for op `alerts`: [{id, actions, title, text}] (made-up words only)."""
    return [{"id": int(m.group(1)), "actions": int(m.group(2)), "title": m.group(3), "text": m.group(4)}
            for m in re.finditer(r"^LINE TEST alert id=(\d+) actions=(\d+) title=(.*?) text=(.*)$", log_text, re.M)]


def count_ev(events, ev, **kw):
    return sum(1 for e in events if e.get("ev") == ev and all(e.get(k) == v for k, v in kw.items()))


def row_state(db_path, code):
    """[(id, deleted_at)] of every row with this code (live or in Recently deleted)."""
    con = sqlite3.connect(db_path)
    try:
        return [(r[0], r[1]) for r in con.execute("SELECT rowid, deleted_at FROM transactions WHERE display_code = ? ORDER BY rowid", (code,))]
    finally:
        con.close()


def recorded_verdict(alerts, nid, events, *, expect_title_start, expect_actions, expect_text_start=None):
    """-> list of reasons it is NOT right: exactly one alert for the entry, the right words, the right number of buttons,
    and the Recorded alert was posted exactly once."""
    why = []
    mine = [a for a in alerts if a["id"] == nid]
    if len(mine) != 1:
        why.append(f"{len(mine)} alerts for the entry (want 1)")
    else:
        if not mine[0]["title"].startswith(expect_title_start):
            why.append(f"alert title {mine[0]['title']!r} does not start with {expect_title_start!r}")
        if mine[0]["actions"] != expect_actions:
            why.append(f"alert has {mine[0]['actions']} buttons (want {expect_actions})")
        if expect_text_start is not None and not mine[0]["text"].startswith(expect_text_start):
            why.append(f"alert text {mine[0]['text']!r} does not start with {expect_text_start!r}")
        if "Queued" in mine[0]["title"] + mine[0]["text"] or "queued for recording" in mine[0]["text"]:
            why.append("the Queued alert was not replaced")
    return why


def overlaps(events):
    """How many app opens really had to wait for a background job (the race of case 5)."""
    return sum(1 for e in events if e.get("ev") == "app-open-waits")


def check_db(path, codes, cat):
    """Everything checked in one pulled database (opening it rolls a hot journal back, like the app's own open)."""
    con = sqlite3.connect(path)
    try:
        ic = con.execute("PRAGMA integrity_check").fetchall()
        integrity = len(ic) == 1 and ic[0][0] == "ok"
        found, dup, half, other = {}, [], [], 0
        for code, amount, label, c, src, deleted in con.execute(
            "SELECT display_code, amount_cents, counterparty_label, classification_id, source_type, deleted_at FROM transactions"
        ):
            if not (code or "").startswith("LNE"):
                other += 1
                continue
            if deleted is not None:
                continue
            found[code] = found.get(code, 0) + 1
            if (amount, label, c, src) != (AMOUNT, LABEL, cat, "SEND_MONEY"):
                half.append(code)
        dup = sorted(k for k, v in found.items() if v > 1)
        missing = sorted(set(codes) - set(found))
        stray = sorted(set(found) - set(codes))  # rows of other cases are fine; reported only
        return {"integrity": integrity, "missing": missing, "duplicates": dup, "half": half, "present": sorted(set(found) & set(codes)),
                "others": other, "stray": stray}
    finally:
        con.close()


def verdict(db, events, *, expect_present, allow_queued=False):
    """-> (ok, reasons). [expect_present]: all of the case's codes must be rows (after the final import)."""
    why = []
    if not db["integrity"]:
        why.append("integrity_check not ok")
    if db["duplicates"]:
        why.append(f"duplicates {db['duplicates']}")
    if db["half"]:
        why.append(f"half rows {db['half']}")
    if violations(events):
        why.append("gate violation (app open forced past a held lock)")
    if expect_present and db["missing"]:
        why.append(f"lost entries {db['missing']}")
    return (not why), why


# ----------------------------------------------------------------------------------------------- adb
class Dev:
    def __init__(self, adb, serial):
        self.adb, self.serial = adb, serial

    def run(self, *args, timeout=60, binary=False):
        p = subprocess.run([self.adb, "-s", self.serial, *args], capture_output=True, timeout=timeout)
        return p.stdout if binary else p.stdout.decode("utf-8", "replace") + p.stderr.decode("utf-8", "replace")

    def sh(self, cmd, timeout=60):
        return self.run("shell", cmd, timeout=timeout)

    def popen_sh(self, cmd):
        return subprocess.Popen([self.adb, "-s", self.serial, "shell", cmd], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)

    def pid(self):
        out = self.sh(f"pidof {PKG}").strip()
        return int(out.split()[0]) if out and out.split()[0].isdigit() else None

    def start_app(self, wait=7.0):
        self.sh(f"am start -n {ACTIVITY}")
        time.sleep(wait)

    def close_app(self):
        """HOME, then am kill (background only), then kill -9 as the app itself if it is still there. Never force-stop."""
        self.sh("input keyevent KEYCODE_HOME")
        time.sleep(1)
        self.sh(f"am kill {PKG}")
        time.sleep(1.5)
        p = self.pid()
        if p:
            self.sh(f"run-as {PKG} kill -9 {p}")
            time.sleep(1.5)
        return self.pid() is None

    def log_clear(self):
        self.sh(f"run-as {PKG} rm -f files/line_log.txt")
        self.run("logcat", "-c")

    def log_read(self):
        return self.run("exec-out", "run-as", PKG, "cat", "files/line_log.txt", binary=True).decode("utf-8", "replace")

    def logcat_locked(self):
        out = self.run("logcat", "-d", timeout=60)
        return sum(1 for l in out.splitlines() if "database is locked" in l.lower() or "SQLITE_BUSY" in l)

    def pull_db(self, dest):
        os.makedirs(dest, exist_ok=True)
        for name in ("mmogo.db", "mmogo.db-journal", "mmogo.db-wal", "mmogo.db-shm"):
            data = self.run("exec-out", "run-as", PKG, "cat", f"databases/{name}", binary=True)
            path = os.path.join(dest, name)
            if data and not data.startswith(b"cat:") and b"No such file" not in data[:200]:
                open(path, "wb").write(data)
            elif os.path.exists(path):
                os.remove(path)
        return os.path.join(dest, "mmogo.db")

    def broadcast(self, op, eid, item_b64=None, more=""):
        extra = f" --es item '{item_b64}'" if item_b64 else ""
        return f"am broadcast -n {RECEIVER} --es op {op} --es id {eid}{extra}{more}"


def active_category(db_path):
    con = sqlite3.connect(db_path)
    try:
        r = con.execute("SELECT id FROM classifications WHERE active = 1 ORDER BY id LIMIT 1").fetchone()
        return r[0]
    finally:
        con.close()


# ----------------------------------------------------------------------------------------------- the run
class Run:
    def __init__(self, dev, out, cat):
        self.dev, self.out, self.cat = dev, out, cat
        self.n = 0
        self.results = {}

    def new_entry(self, tag):
        self.n += 1
        code = f"LNE{tag.upper()}{self.n:03d}"[:12]
        return entry_id(f"{tag}-{self.n}-{time.time()}"), code

    def seed(self, eid, code, fire=False):
        b64 = base64.b64encode(item_json(eid, code, self.cat, int(time.time() * 1000)).encode()).decode()
        return self.dev.sh(self.dev.broadcast("seedfire" if fire else "seed", eid, b64))

    def fire(self, eid, wait=True):
        cmd = self.dev.broadcast("fire", eid)
        if wait:
            return self.dev.sh(cmd)
        return self.dev.popen_sh(cmd)

    def snapshot(self, case, codes, *, expect_present=True, label=""):
        """Pull the database now and check it."""
        dest = os.path.join(self.out, f"case-{case}{label}")
        path = self.dev.pull_db(dest)
        open(os.path.join(dest, "line_log.txt"), "w").write(self.dev.log_read())
        events = parse_log(self.dev.log_read())
        return check_db(path, codes, self.cat), events

    def settle_in_app(self, wait=9.0):
        """Open the app so its own ingest imports whatever is still queued; then leave it as it is."""
        self.dev.start_app(wait)

    def finish(self, case, ok, notes, extra=None):
        self.results[case] = {"result": ok if isinstance(ok, str) else ("PASS" if ok else "FAIL"), "notes": notes, **(extra or {})}
        print(f"  case {case}: {self.results[case]['result']}  {'; '.join(notes)}")

    # --- cases
    def case_1(self):
        """App closed (no process): three writes alone. The rows must be on disk BEFORE the app is opened."""
        d = self.dev
        d.close_app()
        d.log_clear()
        ents = [self.new_entry("A") for _ in range(3)]
        for eid, code in ents:
            self.seed(eid, code, fire=True)
            time.sleep(4)
        codes = [c for _, c in ents]
        db0, ev = self.snapshot("1", codes, label="-before-open")
        dec = decisions(ev)
        self.settle_in_app()
        db1, ev1 = self.snapshot("1", codes, label="-after-open")
        ok, why = verdict(db1, ev1, expect_present=True)
        written_before = len(db0["present"])
        if written_before != 3:
            why.append(f"only {written_before} of 3 rows were on disk before the app opened (decisions {dec})")
        self.finish("1", ok and written_before == 3, why or [f"3 of 3 rows written before the app opened, decisions {dec}"], {"decisions": dec})

    def _in_front_case(self, case, bursts, parallel, gap, restart=True):
        d = self.dev
        if restart:
            d.close_app()
            d.start_app(8)
        d.log_clear()
        ents = []
        for b in range(bursts):
            batch = [self.new_entry(case) for _ in range(parallel)]
            ents += batch
            for eid, code in batch:
                self.seed(eid, code)
            procs = [self.fire(eid, wait=False) for eid, _ in batch]
            for p in procs:
                p.wait(timeout=30)
            time.sleep(gap)
        time.sleep(3)
        codes = [c for _, c in ents]
        db, ev = self.snapshot(case, codes)
        dec, hos = decisions(ev), handoffs(ev)
        ok, why = verdict(db, ev, expect_present=True)
        fallbacks = [h for h in hos if h[0] != "done"]
        slow = [h for h in hos if h[1] > 2500]
        if dec["handoff"] != len(ents):
            why.append(f"expected {len(ents)} hand-offs, decisions {dec}")
        locked = d.logcat_locked()
        if locked:
            why.append(f"{locked} 'database is locked' lines in the device log")
        self.finish(case, ok and not why, why or [f"{len(ents)} hand-offs, slowest {max([h[1] for h in hos] or [0])} ms, decisions {dec}"],
                    {"decisions": dec, "handoffs": hos, "fallbacks": len(fallbacks), "slow": len(slow)})

    def case_2a(self):
        """App in front: 5 entries one second apart (each handed off)."""
        self._in_front_case("2a", bursts=5, parallel=1, gap=1.0)

    def case_2b(self):
        """App in front: 4 bursts of 4 entries fired at the same moment."""
        self._in_front_case("2b", bursts=4, parallel=4, gap=1.0)

    def case_2c(self):
        """App in front and idle for a while, then 2 entries."""
        self.dev.close_app()
        self.dev.start_app(8)
        time.sleep(20)
        self._in_front_case("2c", bursts=2, parallel=1, gap=2.0, restart=False)

    def case_3(self):
        """Crash mid-write: the process is killed (kill -9) at a random moment after fire; 14 times. Afterwards the app
        opens: every entry must be exactly one complete row (a row already committed is kept, the rest is imported)."""
        d = self.dev
        rnd = random.Random(7)
        ents = []
        for i in range(14):
            d.close_app()
            d.log_clear()
            eid, code = self.new_entry("C")
            ents.append((eid, code))
            self.seed(eid, code)  # the mark is stored first (blocking)
            p = self.fire(eid, wait=False)
            time.sleep(rnd.choice([0.05, 0.2, 0.4, 0.7, 1.0, 1.3, 1.6, 2.0]))
            pid = d.pid()
            if pid:
                d.sh(f"run-as {PKG} kill -9 {pid}")
            try:
                p.wait(timeout=15)
            except Exception:
                p.kill()
            time.sleep(1)
            db, _ = self.snapshot("3", [code], label=f"-kill{i:02d}")
            bad = [] if (db["integrity"] and not db["half"] and not db["duplicates"]) else ["after kill: " + str(db)]
            if bad:
                self.finish("3", False, bad)
                return
        codes = [c for _, c in ents]
        self.settle_in_app(12)
        db, ev = self.snapshot("3", codes, label="-final")
        ok, why = verdict(db, ev, expect_present=True)
        self.finish("3", ok, why or ["14 kills: integrity ok after each, every entry exactly one complete row after the app opened"])

    def case_4(self):
        """Double arrival: the same entry twice at once and one after the other (app closed), and twice at once (app open)."""
        d = self.dev
        codes, ev_all = [], []
        # (a) app closed, parallel
        d.close_app()
        d.log_clear()
        eid, code = self.new_entry("D")
        codes.append(code)
        self.seed(eid, code)
        ps = [self.fire(eid, wait=False) for _ in range(2)]
        [p.wait(timeout=30) for p in ps]
        time.sleep(4)
        # (b) app closed, one after the other
        eid2, code2 = self.new_entry("D")
        codes.append(code2)
        self.seed(eid2, code2)
        self.fire(eid2)
        time.sleep(4)
        self.fire(eid2)
        time.sleep(3)
        ev_all += parse_log(d.log_read())
        # (c) app open, parallel
        self.settle_in_app()
        eid3, code3 = self.new_entry("D")
        codes.append(code3)
        self.seed(eid3, code3)
        ps = [self.fire(eid3, wait=False) for _ in range(2)]
        [p.wait(timeout=30) for p in ps]
        time.sleep(4)
        db, ev = self.snapshot("4", codes)
        ok, why = verdict(db, ev + ev_all, expect_present=True)
        self.finish("4", ok, why or ["each doubled entry is one row"], {"decisions": decisions(ev + ev_all)})

    def case_5(self):
        """The app opens while a background write runs: fire, then start the app after a growing delay (8 runs)."""
        d = self.dev
        ents, ovl, evs = [], 0, []
        for delay in [0.0, 0.1, 0.2, 0.3, 0.5, 0.7, 0.9, 1.2]:
            d.close_app()
            d.log_clear()
            eid, code = self.new_entry("E")
            ents.append((eid, code))
            self.seed(eid, code)
            p = self.fire(eid, wait=False)
            time.sleep(delay)
            d.sh(f"am start -n {ACTIVITY}")
            time.sleep(9)
            p.wait(timeout=30)
            ev = parse_log(d.log_read())
            evs += ev
            ovl += overlaps(ev)
        codes = [c for _, c in ents]
        db, ev = self.snapshot("5", codes)
        ok, why = verdict(db, evs, expect_present=True)
        if ok and ovl < 3:
            self.finish("5", "INCONCLUSIVE", [f"all clean but the app open waited for the writer only {ovl} time(s); need 3+"], {"overlaps": ovl})
        else:
            self.finish("5", ok, why or [f"{ovl} real overlaps, all clean"], {"overlaps": ovl})

    def case_6(self):
        """App alive in the background with the screen off: 5 entries, each handed off."""
        d = self.dev
        d.close_app()
        d.start_app(8)
        d.log_clear()
        d.sh("input keyevent KEYCODE_SLEEP")
        time.sleep(3)
        ents = [self.new_entry("F") for _ in range(5)]
        for eid, code in ents:
            self.seed(eid, code, fire=True)
            time.sleep(1.2)
        time.sleep(3)
        codes = [c for _, c in ents]
        db, ev = self.snapshot("6", codes)
        d.sh("input keyevent KEYCODE_WAKEUP")
        dec, hos = decisions(ev), handoffs(ev)
        ok, why = verdict(db, ev, expect_present=True)
        if dec["handoff"] != 5:
            why.append(f"expected 5 hand-offs with the screen off, decisions {dec}")
        self.finish("6", ok and not why, why or [f"5 hand-offs with the screen off, slowest {max([h[1] for h in hos] or [0])} ms"],
                    {"decisions": dec, "handoffs": hos})

    def case_7(self):
        """Back pressed: the screen is closed but the process may live on. Alive: entries must be LEFT QUEUED (never written
        alongside) and recorded once the app opens. Process gone: the writer may write alone (rows present, once)."""
        d = self.dev
        d.close_app()
        d.start_app(8)
        d.sh("input keyevent KEYCODE_BACK")
        time.sleep(3)
        alive = d.pid() is not None
        d.log_clear()
        ents = [self.new_entry("G") for _ in range(3)]
        for eid, code in ents:
            self.seed(eid, code, fire=True)
            time.sleep(2)
        codes = [c for _, c in ents]
        db0, ev0 = self.snapshot("7", codes, label="-before-open")
        dec = decisions(ev0)
        why = []
        if alive and dec["alone"] > 0:
            why.append(f"process was alive after Back but a write ALONE was decided: {dec}")
        if alive and db0["present"]:
            why.append(f"rows written while the process was alive after Back: {db0['present']}")
        self.settle_in_app(10)
        db1, ev1 = self.snapshot("7", codes, label="-after-open")
        ok, w2 = verdict(db1, ev0 + ev1, expect_present=True)
        why += w2
        self.finish("7", ok and not why, why or [f"processAliveAfterBack={alive}, decisions {dec}, all recorded once after the app opened"],
                    {"processAliveAfterBack": alive, "decisions": dec})

    # --- H2: the "Recorded ... Undo" alert
    def _alerts(self, eid):
        """Asks the hook to list our active alerts, then returns (all alerts, this entry's notification id)."""
        d = self.dev
        d.sh(d.broadcast("alerts", eid))
        time.sleep(1.5)
        return alerts_of(d.log_read()), notification_id(eid)

    def _undo(self, eid, row, wait=4.0):
        d = self.dev
        d.sh(d.broadcast("undo", eid, more=f" --el row {row}"))
        time.sleep(wait)

    def _recorded_flow(self, case, *, in_background, airtime=False):
        """One made-up entry through the real Queued alert (op fireq), then: ONE Recorded alert with Undo (it replaced the
        Queued one), Undo removes that row only (soft delete), a second Undo does nothing (same process), and a third Undo
        from a fresh process says 'gone' and changes nothing. [in_background]: the app is alive but not in front (hand-off,
        the app's own line); else no process exists (the headless writer)."""
        d = self.dev
        d.close_app()
        if in_background:
            d.start_app(8)
            d.sh("input keyevent KEYCODE_HOME")
            time.sleep(2)
        d.log_clear()
        d.sh(d.broadcast("details", entry_id("x"), more=" --es v on"))
        eid, code = self.new_entry(("H" if in_background else "I") + ("A" if airtime else ""))
        if airtime:
            # H3: a parsed airtime item that waits + the For myself switch ON; then what a phone Parse tap ends with.
            b64 = base64.b64encode(airtime_item_json(eid, code, int(time.time() * 1000)).encode()).decode()
            d.sh(d.broadcast("seedair", eid, b64, more=f" --el cents {AMOUNT}"))
            d.sh(d.broadcast("fireair", eid, more=f" --el cents {AMOUNT}"))
        else:
            self.seed(eid, code)
            d.sh(d.broadcast("fireq", eid))
        time.sleep(5)
        why = []
        db1, ev1 = self.snapshot(case, [code], label="-after-write")
        rows = row_state(os.path.join(self.out, f"case-{case}-after-write", "mmogo.db"), code)
        if len(rows) != 1 or rows[0][1] is not None:
            why.append(f"want one live row after the write, got {rows}")
            self.finish(case, False, why)
            return
        row = rows[0][0]
        want = decisions(ev1)["handoff" if in_background else "alone"]
        if want != 1:
            why.append(f"expected the {'hand-off' if in_background else 'headless write'} decision once, got {decisions(ev1)}")
        alerts, nid = self._alerts(eid)
        ev1 = parse_log(d.log_read())
        why += recorded_verdict(alerts, nid, ev1, expect_title_start="Recorded Ksh" if airtime else "Recorded", expect_actions=1,
                                expect_text_start="For myself" if airtime else None)
        posted = count_ev(ev1, "recorded", posted="true")
        if posted != 1:
            why.append(f"the Recorded alert was posted {posted} times (want 1)")
        # Undo 1: removes exactly that row
        d.log_clear()
        self._undo(eid, row)
        db2, _ = self.snapshot(case, [code], label="-after-undo")
        rows2 = row_state(os.path.join(self.out, f"case-{case}-after-undo", "mmogo.db"), code)
        if len(rows2) != 1 or rows2[0][1] is None:
            why.append(f"Undo did not move the row to Recently deleted: {rows2}")
        if not db2["integrity"]:
            why.append("integrity_check not ok after Undo")
        alerts, _ = self._alerts(eid)
        mine = [a for a in alerts if a["id"] == nid]
        if len(mine) != 1 or mine[0]["title"] != "Entry removed" or mine[0]["actions"] != 0:
            why.append(f"after Undo the alert should read 'Entry removed' with no button, got {mine}")
        stamp = rows2[0][1] if rows2 else None
        # Undo 2 (same process): nothing happens
        d.log_clear()
        self._undo(eid, row, wait=3.0)
        ev3 = parse_log(d.log_read())
        if count_ev(ev3, "undo-ignored") != 1:
            why.append(f"a second tap in the same process should be ignored once, log {[e.get('ev') for e in ev3]}")
        # Undo 3 (fresh process): the row answers 'gone', nothing changes
        d.close_app()
        d.log_clear()
        self._undo(eid, row, wait=5.0)
        db4, _ = self.snapshot(case, [code], label="-after-undo3")
        rows4 = row_state(os.path.join(self.out, f"case-{case}-after-undo3", "mmogo.db"), code)
        if rows4 != rows2:
            why.append(f"a repeated Undo changed the row: {rows2} -> {rows4}")
        alerts, _ = self._alerts(eid)
        mine = [a for a in alerts if a["id"] == nid]
        if len(mine) != 1 or mine[0]["title"] != "Nothing to undo":
            why.append(f"a repeated Undo from a fresh process should read 'Nothing to undo', got {mine}")
        self.finish(case, not why, why or [f"one Recorded alert with Undo, Undo removed row {row} only, second tap ignored, third said gone"],
                    {"decisions": decisions(ev1), "row": row, "deletedAt": stamp})

    def case_8(self):
        """H2, app closed (no process): the headless writer records, ONE Recorded alert with Undo replaces the Queued one;
        Undo (headless) removes that row only; a second Undo does nothing; a third from a fresh process says gone."""
        self._recorded_flow("8", in_background=False)

    def case_9(self):
        """H2, app alive but not in front (HOME): the hand-off records, the same alert; Undo goes to the app's own line."""
        self._recorded_flow("9", in_background=True)


    def case_10(self):
        """H3, app closed (no process): a phone Parse of airtime (For myself ON) -> the headless writer records it, ONE alert
        'Recorded Ksh N' / 'For myself ...' with Undo replaces the 'queued for recording' line; Undo removes that row only."""
        self._recorded_flow("10", in_background=False, airtime=True)

    def case_11(self):
        """H3, app alive but not in front (HOME): the hand-off records the airtime (the app's own line), the same alert and Undo."""
        self._recorded_flow("11", in_background=True, airtime=True)


# ----------------------------------------------------------------------------------------------- main
def selftest():
    """No adb. Builds a tiny database and logs by hand and checks that the verification sees what it must."""
    fails = 0

    def check(name, ok):
        nonlocal fails
        print(("ok    " if ok else "FAIL  ") + name)
        fails += 0 if ok else 1

    eid = entry_id("x")
    check("entry id is 32 lowercase hex", re.fullmatch(r"[0-9a-f]{32}", eid) is not None)
    j = json.loads(item_json(eid, "LNEA001", 4, 1_800_000_000_000))
    check("item json has the Ask first hint and the fields the codec needs",
          j["rl"] == "ask" and j["sg"] == [4] and j["rc"] == "SM" and j["type"] == "sendMoney" and j["id"] == eid
          and isinstance(j["amountCents"], int) and isinstance(j["heldAt"], int) and isinstance(j["occurredAt"], int))
    ev = parse_log("LINE ev=decide d=alone\nLINE ev=decide d=handoff why=app_open\nLINE ev=handoff result=done ms=84\n"
                   "LINE ev=app-open-waits\nLINE ev=app-open-FORCED violations=1\nLINE ev=decide d=queue why=app_unreachable\nnoise\n")
    check("log parsing counts decisions", decisions(ev) == {"alone": 1, "handoff": 1, "queue": 1})
    check("log parsing reads hand-offs, overlaps and violations", handoffs(ev) == [("done", 84)] and overlaps(ev) == 1 and violations(ev) == 1)

    tmp = tempfile.mkdtemp()

    def make(rows, corrupt=False):
        p = os.path.join(tmp, f"t{make.n}.db")
        make.n += 1
        con = sqlite3.connect(p)
        con.execute("CREATE TABLE transactions (display_code TEXT, amount_cents INT, counterparty_label TEXT, classification_id INT, source_type TEXT, deleted_at INT)")
        for r in rows:
            con.execute("INSERT INTO transactions VALUES (?,?,?,?,?,?)", r)
        con.commit()
        con.close()
        if corrupt:
            data = bytearray(open(p, "rb").read())
            data[:16] = b"NOT A DATABASE.."
            open(p, "wb").write(bytes(data))
        return p

    make.n = 0
    good = ("LNEA001", AMOUNT, LABEL, 4, "SEND_MONEY", None)
    d = check_db(make([good]), ["LNEA001"], 4)
    check("one clean row passes", verdict(d, [], expect_present=True)[0])
    d = check_db(make([]), ["LNEA001"], 4)
    check("a lost entry is reported", not verdict(d, [], expect_present=True)[0] and d["missing"] == ["LNEA001"])
    d = check_db(make([good, good]), ["LNEA001"], 4)
    check("a duplicate is reported", not verdict(d, [], expect_present=True)[0] and d["duplicates"] == ["LNEA001"])
    d = check_db(make([("LNEA001", 1, LABEL, 4, "SEND_MONEY", None)]), ["LNEA001"], 4)
    check("a half / wrong row is reported", not verdict(d, [], expect_present=True)[0] and d["half"] == ["LNEA001"])
    d = check_db(make([("LNEA001", AMOUNT, LABEL, 4, "SEND_MONEY", 5)]), ["LNEA001"], 4)
    check("a soft-deleted row does not count as present", d["missing"] == ["LNEA001"])
    d = check_db(make([good]), ["LNEA001"], 4)
    check("a gate violation fails a case", not verdict(d, [{"ev": "app-open-FORCED"}], expect_present=True)[0])
    try:
        d = check_db(make([good], corrupt=True), ["LNEA001"], 4)
        bad = not d["integrity"]
    except sqlite3.DatabaseError:
        bad = True
    check("a damaged file is reported", bad)
    d = check_db(make([("other", 1, "x", 1, "CASH", None)]), ["LNEA001"], 4)
    check("rows of the user's own data are counted, not touched", d["others"] == 1)
    # --- H2
    eid2 = "0123456789abcdef0123456789abcdef"
    check("notification id is the first 8 hex digits as a positive int", notification_id(eid2) == 0x01234567 and notification_id("ffffffff" + "0" * 24) == 0x7FFFFFFF)
    log = "\n".join([
        "LINE TEST alerts n=2",
        "LINE TEST alert id=19088743 actions=1 title=Recorded an entry text=Tap Undo to remove it.",
        "LINE TEST alert id=5 actions=0 title=Other thing text=x text=y",
        "",
    ])
    al = alerts_of(log)
    check("alert lines are parsed (title and text keep their spaces)", len(al) == 2 and al[0]["title"] == "Recorded an entry" and al[0]["text"] == "Tap Undo to remove it." and al[0]["actions"] == 1)
    check("one right alert passes", recorded_verdict(al, 19088743, [], expect_title_start="Recorded", expect_actions=1) == [])
    check("a missing alert is reported", recorded_verdict(al, 99, [], expect_title_start="Recorded", expect_actions=1) != [])
    check("a wrong title or button count is reported", len(recorded_verdict(al, 19088743, [], expect_title_start="Entry", expect_actions=0)) == 2)
    two = al + [dict(al[0])]
    check("two alerts for one entry are reported", recorded_verdict(two, 19088743, [], expect_title_start="Recorded", expect_actions=1) != [])
    check("a Queued alert left in place is reported", recorded_verdict([{"id": 7, "actions": 0, "title": "M-Pesa message received", "text": "Queued. It will be added when mmogo opens."}], 7, [], expect_title_start="M-Pesa", expect_actions=0) != [])
    evs = parse_log("\n".join([
        "LINE ev=recorded posted=true auto=false",
        "LINE ev=recorded-repeat",
        "LINE ev=undo-ignored",
        "LINE ev=recorded posted=false auto=true",
        "",
    ]))
    check("log events are counted by field", count_ev(evs, "recorded", posted="true") == 1 and count_ev(evs, "undo-ignored") == 1)
    pdb = make([good, ("LNEA001", AMOUNT, LABEL, 4, "SEND_MONEY", 55)])
    check("row_state lists live and deleted rows of one code", [r[1] for r in row_state(pdb, "LNEA001")] == [None, 55])
    # --- H3: airtime
    aj = json.loads(airtime_item_json(eid2, "LNEHA001", 1_800_000_000_000))
    check("airtime item json: type airtime, For myself, no hint, no label, no number",
          aj["type"] == "airtime" and aj["other"] is False and "rl" not in aj and aj["label"] is None and aj["phone"] is None
          and aj["account"] is None and isinstance(aj["amountCents"], int))
    air = [{"id": 7, "actions": 1, "title": "Recorded Ksh 123.45", "text": "For myself. Tap Undo to remove it."}]
    check("an airtime alert (title amount only, text the kind, one button) passes",
          recorded_verdict(air, 7, [], expect_title_start="Recorded Ksh", expect_actions=1, expect_text_start="For myself") == [])
    check("an airtime alert with the wrong kind is reported",
          recorded_verdict(air, 7, [], expect_title_start="Recorded Ksh", expect_actions=1, expect_text_start="For another") != [])
    stale = [{"id": 7, "actions": 2, "title": "Parse done", "text": "Parsed. Ksh 123.45 airtime is queued for recording."}]
    check("the 'queued for recording' line left in place is reported",
          recorded_verdict(stale, 7, [], expect_title_start="Parse", expect_actions=2) != [])
    check("cases 10 and 11 exist", hasattr(Run, "case_10") and hasattr(Run, "case_11") and "10" in CASES and "11" in CASES)
    return 1 if fails else 0


def plan():
    print(__doc__)
    print("Plan (cases): " + ", ".join(CASES))
    print("  1  app closed, 3 writes ALONE; rows must be on disk before the app opens")
    print("  2a app in front, 5 entries, each handed off")
    print("  2b app in front, 4 bursts of 4 entries at the same moment")
    print("  2c app in front and idle 20 s, 2 entries")
    print("  3  crash mid-write: 14 kill -9 at random moments; integrity after each; one complete row each after the app opens")
    print("  4  double arrival: the same entry twice (parallel and sequential, app closed; parallel, app open): one row")
    print("  5  the app opens while a background write runs (8 delays); INCONCLUSIVE below 3 real overlaps")
    print("  6  app in the background, screen off, 5 entries handed off")
    print("  7  Back pressed: process alive = left queued, never written alongside; recorded once when the app opens")
    print("  8  H2: app closed: headless write, ONE Recorded alert with Undo; Undo removes that row only; 2nd Undo ignored; 3rd (fresh process) says gone")
    print("  9  H2: app alive, not in front: hand-off, the same alert; Undo through the app's own line")
    print("  10 H3: app closed: phone Parse of airtime (For myself ON): headless write, ONE 'Recorded Ksh N' alert with Undo; Undo removes that row only")
    print("  11 H3: app alive, not in front: the hand-off records the airtime; the same alert and Undo through the app's own line")
    print("Dry run only: no adb was run.")
    return 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--go", action="store_true")
    ap.add_argument("--selftest", action="store_true")
    ap.add_argument("--adb", default="adb")
    ap.add_argument("--serial", default="emulator-5554")
    ap.add_argument("--apk", default=APK_DEFAULT)
    ap.add_argument("--cases", default=",".join(CASES))
    ap.add_argument("--out", default=os.path.join(tempfile.gettempdir(), "line_test_out"))
    ap.add_argument("--no-install", action="store_true", help="the same build is already installed; skip install -r (needs spare storage)")
    ap.add_argument("--clear", action="store_true", help="pm clear the app first (made-up data on the emulator only)")
    ap.add_argument("--allow-existing", action="store_true")
    ap.add_argument("--print-item", action="store_true", help="print the made-up item JSON for fixed inputs (a Dart test reads it)")
    ap.add_argument("--print-airtime-item", action="store_true", help="H3: print the made-up AIRTIME item JSON (a Dart test reads it)")
    a = ap.parse_args()
    if a.print_airtime_item:
        print(airtime_item_json(entry_id("shape"), "LNEHA001", 1_800_000_000_000))
        return 0
    if a.print_item:
        print(item_json(entry_id("shape"), "LNEA001", 4, 1_800_000_000_000))
        return 0
    if a.selftest:
        rc = selftest()
        print("SELFTEST PASS" if rc == 0 else "SELFTEST FAIL")
        return rc
    if not a.go:
        return plan()
    if not re.fullmatch(r"emulator-\d+", a.serial):
        print("REFUSED: only an emulator serial (emulator-NNNN) is accepted.")
        return 2
    dev = Dev(a.adb, a.serial)
    if a.serial not in dev.run("devices"):
        print(f"REFUSED: {a.serial} is not connected.")
        return 2
    os.makedirs(a.out, exist_ok=True)
    out = "Success (skipped, --no-install)" if a.no_install else dev.run("install", "-r", "-t", a.apk, timeout=600)
    print(out.strip())
    if "Success" not in out:
        print("INSTALL FAILED (look for 'Success'); nothing was run.")
        return 2
    if a.clear:
        dev.sh(f"pm clear {PKG}")
    dev.sh(f"pm grant {PKG} android.permission.POST_NOTIFICATIONS")
    dev.start_app(10)
    dev.close_app()
    path = dev.pull_db(os.path.join(a.out, "start"))
    if not os.path.exists(path):
        print("No database after the first launch (is the app past its first screen?). Nothing run.")
        return 2
    con = sqlite3.connect(path)
    existing = con.execute("SELECT COUNT(*) FROM transactions WHERE display_code NOT LIKE 'LNE%'").fetchone()[0]
    con.close()
    if existing and not a.allow_existing:
        print(f"REFUSED: the app already holds {existing} transaction(s) that are not this test's. Use --allow-existing or --clear.")
        return 2
    cat = active_category(path)
    run = Run(dev, a.out, cat)
    for c in [x.strip() for x in a.cases.split(",") if x.strip()]:
        print(f"== case {c}")
        try:
            getattr(run, "case_" + c)()
        except Exception as e:  # a script problem must show as a failure, never as a pass
            run.finish(c, False, [f"script error: {type(e).__name__}: {e}"])
    json.dump(run.results, open(os.path.join(a.out, "results.json"), "w"), indent=2)
    print("\nRESULT TABLE")
    worst = 0
    for c, r in run.results.items():
        print(f"  {c:3} {r['result']:13} {'; '.join(r['notes'])[:150]}")
        worst = max(worst, {"PASS": 0, "INCONCLUSIVE": 1, "FAIL": 2}[r["result"]])
    print(f"\nresults.json and per-case databases/logs: {a.out}")
    print("The app keeps this test's made-up LNE... rows; nothing was uninstalled or force-stopped.")
    return 0 if worst == 0 else 1


if __name__ == "__main__":
    sys.exit(main())

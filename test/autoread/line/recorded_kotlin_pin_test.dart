@Tags(['autoread'])
library;

// 0.2.3 H2 (the "Recorded ... Undo" alert), Kotlin side. The pure parts (words, undo plan, follow-ups, once-per-entry memory) are
// run by tool/kotlin_selfcheck/run.ps1 (RecordedAlertSelfCheck); these tests read the Kotlin SOURCE and pin the names the Dart
// side shares, that the Undo goes only through the shared line, and the places the alert is wired in.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mmogo/autoread/data/queued_yes_toast.dart' show kQueuedYesUndo, kQueuedYesUndone;
import 'package:mmogo/autoread/line/line_channel.dart';

const _k = 'android/app/src/autoread/kotlin/app/mmogo/autoread';
String _kt(String n) => File('$_k/$n').readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  final shared = _kt('SharedLine.kt');
  final writer = _kt('LineWriter.kt');
  final gate = _kt('LineGate.kt');
  final alert = _kt('RecordedAlert.kt');
  final notifier = _kt('RecordedNotifier.kt');
  final receiver = _kt('ParseActionReceiver.kt');

  test('channel names, the writer argument and the answers match the Dart constants', () {
    expect(shared, contains('"$kLineRecorded" ->'));
    expect(shared, contains('"$kLineUndoRecorded"'));
    expect(writer, contains('"$kLineRecorded" ->'));
    expect(writer, contains('"$kLineUndone" ->'));
    expect(writer, contains('const val UNDO_ARG = "$kLineUndoArg"'));
    expect(gate, contains('"$kLineGone" -> Result.GONE'));
    expect(alert, contains('"done" -> FollowUp.UNDONE'));
    expect(alert, contains('"gone" -> FollowUp.GONE'));
    expect(kLineDone, 'done');
    expect(kLineGone, 'gone');
  });

  test('the notice map keys Dart sends are the keys Kotlin reads', () {
    for (final key in ['id', 'rowId', 'cents', 'auto', 'name', 'category']) {
      expect(shared, contains('m["$key"]'), reason: key);
    }
  });

  test('the Undo goes only through the shared line: the gate decides, no database is opened from Kotlin', () {
    final undo = shared.substring(shared.indexOf('fun undoRecorded'), shared.indexOf('fun undoEnded'));
    expect(undo, contains('RecordedAlert.undoPlan(gate.bgAcquire())'));
    expect(undo, contains('HAND_OFF_TO_APP'));
    expect(undo, contains('WRITE_HEADLESS'));
    expect(undo, contains('LEAVE_AND_OPEN_APP'));
    expect(undo, contains('LineWriter.start(app, heldId, token, hold, undoRowId = rowId)'));
    // the first thing a tap does is the once-per-entry check; a second tap returns before the gate is asked
    expect(undo.indexOf('beginUndo'), lessThan(undo.indexOf('bgAcquire')));
    for (final src in [alert, notifier, shared, writer]) {
      expect(src, isNot(contains('SQLiteDatabase')));
      expect(src, isNot(contains('openDatabase')));
      expect(src, isNot(contains('.execSQL')));
    }
    // the switch off: an Undo is never attempted (nothing is claimed)
    expect(undo, contains('if (!LineConfig.ENABLED)'));
  });

  test('the headless Undo is the same writer job: two more arguments, an own report, and a follow-up even when nothing is reported', () {
    expect(writer, contains('listOf(id, UNDO_ARG, undoRowId.toString())'));
    // the watchdog / error path of an Undo job still ends with a follow-up (never a silent tap)
    final fin = writer.substring(writer.indexOf('private fun finish'));
    expect(fin, contains('SharedLine.undoEnded(job.ctx, job.id, null)'));
  });

  test('the alert replaces the Queued one (same notification id), Undo needs an unlocked phone, and it is never repeated', () {
    expect(RegExp(r'NotifierPure\.notificationId\(heldId\)').allMatches(notifier).length, greaterThanOrEqualTo(3));
    expect(notifier, contains('setAuthenticationRequired(true)'));
    expect(notifier, contains('FLAG_IMMUTABLE'));
    expect(notifier, contains('putExtra(RecordedAlert.EXTRA_ROW_ID, rowId)'));
    expect(notifier, contains('RecordedAlert.timeoutMs(shown, AutoReadSwitch.alertMinutes(ctx))'));
    expect(notifier, contains('AutoReadSwitch.alertDetails(ctx)'));
    expect(notifier, contains('KEYGUARD_SERVICE'));
    expect(notifier, contains('setPublicVersion'));
    expect(shared, contains('recorded.firstPost(id)'));
  });

  test('the receiver routes the Undo through the broadcast hold, like Yes and pick', () {
    expect(receiver, contains('RecordedAlert.ACTION_UNDO -> withLineHold(id) { SharedLine.undoRecorded(ctx, id, intent.getLongExtra(RecordedAlert.EXTRA_ROW_ID, -1L)) }'));
  });

  test('the words: the button and the removed line say what the in-app Undo says', () {
    expect(alert, contains('const val LABEL_UNDO = "$kQueuedYesUndo"'));
    expect(alert, contains('const val TEXT_UNDONE = "$kQueuedYesUndone"'));
    expect(alert, contains('Tap Undo to remove it.'));
    expect(alert, contains('"Recorded \$amount to \$name"'));
  });

  test('the debug test receiver has the two ops the emulator script uses for H2, and is debug-only', () {
    final dbg = File('android/app/src/autoreadDebug/kotlin/app/mmogo/autoread/LineTestReceiver.kt').readAsStringSync();
    expect(dbg, contains('op == "undo"'));
    expect(dbg, contains('SharedLine.undoRecorded('));
    expect(dbg, contains('op == "alerts"'));
    expect(File('android/app/src/main/AndroidManifest.xml').readAsStringSync(), isNot(contains('LineTestReceiver')));
  });
}

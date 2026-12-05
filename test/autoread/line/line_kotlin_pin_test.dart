@Tags(['autoread'])
library;

// 0.2.3 H1 (the shared line), Kotlin side. There is no Kotlin unit-test project: the gate logic is run by
// tool/kotlin_selfcheck/run.ps1 (LineGateSelfCheck, 36 checks); these tests read the Kotlin SOURCE and pin the names the Dart
// side shares, the one switch, and the places the line is wired in (the device behaviour is the emulator script's job).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mmogo/autoread/line/line_channel.dart';

const _k = 'android/app/src/autoread/kotlin/app/mmogo/autoread';
String _kt(String n) => File('$_k/$n').readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  final shared = _kt('SharedLine.kt');
  final writer = _kt('LineWriter.kt');
  final gate = _kt('LineGate.kt');
  final runner = _kt('ParseRunner.kt');

  test('channel names, entry function and answers match the Dart constants', () {
    expect(shared, contains('const val APP_CHANNEL = "$kLineChannel"'));
    expect(writer, contains('const val CHANNEL = "$kLineWriterChannel"'));
    expect(writer, contains('const val ENTRY_FUNCTION = "$kLineWriterEntry"'));
    expect(shared, contains('"$kLineOpening" ->'));
    expect(shared, contains('"$kLineClosed" ->'));
    expect(shared, contains('"$kLineImportQueued"'));
    expect(gate, contains('"$kLineDone" -> Result.DONE'));
    expect(gate, contains('"$kLineLate" -> Result.LATE'));
    expect(runner, contains('"$kLineEnter" ->'));
    expect(runner, contains('"$kLineLeave" ->'));
    expect(gate, contains('const val WRITER_DART_CAP_MS = $kLineWriterCapMs' 'L'));
  });

  test('the ONE switch is ON, every entry point of the line checks it, and the writer is the only thing that starts an engine', () {
    expect(gate, contains('const val ENABLED = true'));
    expect(RegExp(r'LineConfig\.ENABLED').allMatches(shared).length, greaterThanOrEqualTo(4));
    // queuedSignal and readerEnter both return before touching the gate while the switch is off
    expect(shared.substring(shared.indexOf('fun queuedSignal')), contains('if (!LineConfig.ENABLED) return'));
    expect(shared.substring(shared.indexOf('fun readerEnter')), contains('if (!LineConfig.ENABLED) return -1L'));
    expect(RegExp(r'FlutterEngine\(').allMatches(shared), isEmpty);
    expect(RegExp(r'FlutterEngine\(').allMatches(writer), hasLength(1));
  });

  test('both queued alerts call the line AFTER their own push to an app in front, which stays exactly once', () {
    for (final f in ['AskNotifier.kt', 'HardRuleArrival.kt']) {
      final src = _kt(f);
      final push = src.indexOf('AutoReadBridge.onArrived()\n');
      final line = src.indexOf('SharedLine.queuedSignal(ctx, heldId)');
      expect(push, greaterThan(0), reason: f);
      expect(line, greaterThan(push), reason: f);
      expect(RegExp(r'SharedLine\.queuedSignal').allMatches(src), hasLength(1), reason: f);
      expect(RegExp(r'AutoReadBridge\.onArrived\(\)').allMatches(src).where((m) => !src.substring(0, m.start).split('\n').last.contains('*') && !src.substring(0, m.start).split('\n').last.contains('//')), hasLength(1), reason: f);
    }
  });

  test('the app engine registers its end of the line, and the Yes / pick receiver holds the broadcast for a writer', () {
    final hooks = File('android/app/src/autoread/kotlin/app/mmogo/FeatureHooks.kt').readAsStringSync().replaceAll('\r\n', '\n');
    expect(hooks, contains('app.mmogo.autoread.SharedLine.attachApp(activity.applicationContext, engine)'));
    final recv = _kt('ParseActionReceiver.kt');
    expect(recv, contains('AskAlert.ACTION_YES -> withLineHold(id) { yes(ctx, id) }'));
    expect(recv, contains('withLineHold(id) { pick('));
    // the pin of the Yes line elsewhere is unchanged
    expect(recv, contains('if (AskFirstPrefs.writeYes(ctx, id, System.currentTimeMillis())) AskNotifier.postQueued(ctx, id) else Notifier.cancel(ctx, id)'));
  });

  test('the background never opens the database from Kotlin, and the watchdog never releases a lock on its own', () {
    for (final f in [shared, writer, gate]) {
      expect(f, isNot(contains('openDatabase')));
      expect(f, isNot(contains('SQLiteDatabase')));
    }
    // the only releases go through settle(), which asks the gate for the verdict first
    expect(RegExp(r'gate\.bgRelease').allMatches(shared), hasLength(1));
    expect(shared, contains('gate.timeoutAction(closedConfirmed)'));
    expect(writer, isNot(contains('bgRelease')));
    // the headless writer registers exactly the two plugins it needs
    expect(writer, contains('engine.plugins.add(SharedPreferencesPlugin())'));
    expect(writer, contains('engine.plugins.add(com.tekartik.sqflite.SqflitePlugin())'));
  });

  test('the parse runner ends a history look-up that never closed through the gate, and hands the broadcast over once', () {
    expect(runner, contains('SharedLine.readerLeave(ctx, job.lineToken, false)'));
    expect(runner, contains('if (SharedLine.takeHoldOf(job.id)) pendingHandedOver = true'));
    expect(runner, contains('SharedLine.currentHold = job.pending'));
  });
}

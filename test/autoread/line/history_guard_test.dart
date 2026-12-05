@Tags(['autoread'])
library;

// 0.2.3 H1 (the shared line): the headless Parse's read-only history look-up opens the database file through its OWN SQLite
// copy, so it must ask the gate first (guard) and, inside the app, use the app's own handle (sharedDb). The old behaviour is
// unchanged when neither is given.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mmogo/autoread/history/ffi_history_reader.dart';
import 'package:mmogo/autoread/line/history_guard.dart';
import 'package:mmogo/autoread/rules/rule_model.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Guard implements HistoryLineGuard {
  _Guard(this.answer, this.log);
  final bool answer;
  final List<String> log;
  @override
  Future<bool> enter() async {
    log.add('enter');
    return answer;
  }

  @override
  Future<void> leave() async => log.add('leave');
}

/// Counts opens and logs closes, delegating to the real ffi factory.
class _LoggingFactory implements DatabaseFactory {
  _LoggingFactory(this.log);
  final List<String> log;
  @override
  Future<Database> openDatabase(String path, {OpenDatabaseOptions? options}) async {
    log.add('open');
    return _LoggingDb(await databaseFactoryFfi.openDatabase(path, options: options), log);
  }

  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

class _LoggingDb implements Database {
  _LoggingDb(this.inner, this.log);
  final Database inner;
  final List<String> log;
  @override
  Future<void> close() async {
    await inner.close();
    log.add('close');
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(String sql, [List<Object?>? arguments]) => inner.rawQuery(sql, arguments);

  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Directory dir;
  late String path;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('hist_guard_');
    path = '${dir.path}${Platform.pathSeparator}mmogo.db';
    final db = await databaseFactoryFfi.openDatabase(path);
    await db.execute('CREATE TABLE transactions (id INTEGER PRIMARY KEY AUTOINCREMENT, source_type TEXT NOT NULL, '
        'counterparty_label TEXT, counterparty_phone TEXT, paybill_account_number TEXT, '
        'classification_id INTEGER NOT NULL, transaction_occurred_at INTEGER NOT NULL, deleted_at INTEGER)');
    for (var i = 0; i < 3; i++) {
      await db.insert('transactions', {
        'source_type': 'SEND_MONEY',
        'counterparty_label': 'JANE',
        'counterparty_phone': '0712345678',
        'classification_id': 4,
        'transaction_occurred_at': i,
      });
    }
    await db.close();
  });
  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('the gate says no: the file is never opened, the answer is null (the summary answers instead)', () async {
    final log = <String>[];
    final r = FfiHistoryReader(dbPath: () async => path, factory: _LoggingFactory(log), guard: _Guard(false, log));
    expect(await r.topTwo(ReceiverType.sendMoney, '0712345678'), isNull);
    expect(log, ['enter']);
  });

  test('the gate says yes: read, close the handle, THEN leave (the lock goes back after the close)', () async {
    final log = <String>[];
    final r = FfiHistoryReader(dbPath: () async => path, factory: _LoggingFactory(log), guard: _Guard(true, log));
    expect(await r.topTwo(ReceiverType.sendMoney, '0712345678'), [4]);
    expect(log, ['enter', 'open', 'close', 'leave']);
  });

  test('a missing file after the gate said yes still leaves the gate', () async {
    final log = <String>[];
    final r = FfiHistoryReader(dbPath: () async => '${dir.path}/none.db', factory: _LoggingFactory(log), guard: _Guard(true, log));
    expect(await r.topTwo(ReceiverType.sendMoney, '0712345678'), isNull);
    expect(log, ['enter', 'leave']);
  });

  test('sharedDb: the app\'s own handle is used, never opened or closed here, the guard is not asked', () async {
    final own = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(singleInstance: false));
    final log = <String>[];
    final r = FfiHistoryReader(dbPath: () async => 'unused', factory: _LoggingFactory(log), guard: _Guard(false, log), sharedDb: () async => own);
    expect(await r.topTwo(ReceiverType.sendMoney, '0712345678'), [4]);
    expect(log, isEmpty);
    expect(own.isOpen, isTrue); // still the app's, still open
    await own.close();
  });

  test('without a guard or a shared handle it behaves as before H1', () async {
    final log = <String>[];
    final r = FfiHistoryReader(dbPath: () async => path, factory: _LoggingFactory(log));
    expect(await r.topTwo(ReceiverType.sendMoney, '0712345678'), [4]);
    expect(log, ['open', 'close']);
  });

  test('ChannelHistoryGuard: true only for a true answer; any error or odd answer fails closed; leave sends the id', () async {
    final calls = <MethodCall>[];
    var answer = true as Object?;
    const ch = MethodChannel('test/guard');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
      calls.add(call);
      final a = answer;
      if (a is Exception) throw a;
      return answer;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, null));
    final g = ChannelHistoryGuard(ch, 'a' * 32);
    expect(await g.enter(), isTrue);
    answer = false;
    expect(await g.enter(), isFalse);
    answer = null;
    expect(await g.enter(), isFalse);
    answer = PlatformException(code: 'x');
    expect(await g.enter(), isFalse);
    answer = null;
    await g.leave();
    expect(calls.map((c) => c.method), ['lineEnter', 'lineEnter', 'lineEnter', 'lineEnter', 'lineLeave']);
    expect(calls.last.arguments, {'id': 'a' * 32});
  });
}

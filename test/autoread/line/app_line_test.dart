@Tags(['autoread'])
library;

// 0.2.3 H1 (the shared line), the app's end: the database hooks around the real open / close, and the hand-off handler.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mmogo/autoread/line/app_line.dart';
import 'package:mmogo/autoread/line/line_channel.dart';
import 'package:mmogo/data/db/app_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Directory dir;
  late List<String> log;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('app_line_');
    log = [];
    AppDatabase.resetInProgress = false;
    AppDatabase.beforeOpenHook = () async => log.add('before');
    AppDatabase.afterCloseHook = () async => log.add('after');
  });
  tearDown(() async {
    AppLine.uninstall();
    AppDatabase.resetInProgress = false;
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  AppDatabase gated({bool hooks = true, DatabaseFactory? factory}) => AppDatabase.forPath(
        () async => '${dir.path}${Platform.pathSeparator}mmogo.db',
        factory: factory ?? databaseFactoryFfi,
        gateHooks: hooks,
      );

  test('the gate is asked BEFORE the file is opened and told AFTER it is closed', () async {
    final db = gated();
    await db.database;
    expect(log, ['before']);
    expect(File('${dir.path}${Platform.pathSeparator}mmogo.db').existsSync(), isTrue);
    await db.close();
    expect(log, ['before', 'after']);
  });

  test('the open waits for the gate (a background job holds the file)', () async {
    final release = Completer<void>();
    AppDatabase.beforeOpenHook = () async {
      log.add('before');
      await release.future;
      log.add('released');
    };
    final db = gated();
    final opening = db.database;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(db.isOpen, isFalse);
    expect(File('${dir.path}${Platform.pathSeparator}mmogo.db').existsSync(), isFalse); // not even created yet
    release.complete();
    await opening;
    expect(log, ['before', 'released']);
    await db.close();
  });

  test('a failed open clears the marker (the gate is told closed)', () async {
    final db = AppDatabase.forPath(
      () async => '${dir.path}${Platform.pathSeparator}mmogo.db',
      factory: _FailingFactory(),
      gateHooks: true,
    );
    await expectLater(db.database, throwsA(anything));
    expect(log, ['before', 'after']);
  });

  test('during a Reset the close does NOT tell the gate: the line stays open on purpose', () async {
    final db = gated();
    await db.database;
    AppDatabase.resetInProgress = true;
    await db.close();
    expect(log, ['before']);
  });

  test('a hook that throws does not stop the open or the close', () async {
    AppDatabase.beforeOpenHook = () async => throw StateError('no channel');
    AppDatabase.afterCloseHook = () async => throw StateError('no channel');
    final db = gated();
    await db.database;
    expect(db.isOpen, isTrue);
    await db.close();
    expect(db.isOpen, isFalse);
  });

  test('an instance without gateHooks (every other test) never calls the hooks', () async {
    final db = gated(hooks: false);
    await db.database;
    await db.close();
    expect(log, isEmpty);
  });

  test('install sets both hooks; a hand-off with no repository yet is an error (Kotlin leaves it queued)', () async {
    const ch = MethodChannel('test/line');
    final asked = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
      asked.add(call.method);
      return 0;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, null));
    AppLine.install(channel: ch);
    await AppDatabase.beforeOpenHook!();
    await AppDatabase.afterCloseHook!();
    expect(asked, [kLineOpening, kLineClosed]);
    // No repository yet: the hand-off throws, which Kotlin reads as "leave it queued".
    await expectLater(AppLine.handOff({'deadline': 1}), throwsStateError);
  });

  test('a missing channel (no gate on this side) reads as "go": the open is not blocked', () async {
    const ch = MethodChannel('test/none');
    AppLine.install(channel: ch);
    await AppDatabase.beforeOpenHook!(); // MissingPluginException swallowed
    await AppDatabase.afterCloseHook!();
  });
}

class _FailingFactory implements DatabaseFactory {
  @override
  Future<Database> openDatabase(String path, {OpenDatabaseOptions? options}) => throw StateError('cannot open');
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

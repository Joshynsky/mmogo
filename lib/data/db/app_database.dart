import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_open.dart';
import 'migrations.dart';
import 'open_stage.dart';

/// Owns the single sqflite [Database] instance for the whole app.
///
/// Built against the CURRENT DDL only — see [AppSchema] for the actual DDL, which
/// this class just opens a real on-device database against:
///   - `classification_groups` (seed: 4 rows, POCHI_LA_BIASHARA disabled)
///   - `classifications` (seed: 12 rows, group-scoped uniqueness)
///   - `transactions` (revised DDL — counterparty_phone,
///     classification_id, deleted_at) + the two group-scope guard triggers
///   - `counterparty_classification_map` (no seed rows)
///
/// Desktop note: sqflite's native implementation targets mobile only.
/// `sqflite_common_ffi` supplies the desktop FFI backend; this file
/// initializes it for Windows/Linux so a desktop launch gets a real,
/// working database, not just Android/iOS.
class AppDatabase {
  AppDatabase._internal()
      : _pathOverride = null,
        _factoryOverride = null,
        _gateHooks = true;

  /// Test seam: a database at [path] (a temp path) opened through [factory].
  /// The real app never uses this; tests use it so no test can reach the
  /// real database file.
  ///
  /// [gateHooks] true (tests of the shared line only): this instance also calls [beforeOpenHook] / [afterCloseHook].
  AppDatabase.forPath(Future<String> Function() path, {DatabaseFactory? factory, bool gateHooks = false})
      : _pathOverride = path,
        _factoryOverride = factory,
        _gateHooks = gateHooks;

  static final AppDatabase instance = AppDatabase._internal();

  final Future<String> Function()? _pathOverride;
  final DatabaseFactory? _factoryOverride;

  /// 0.2.3 H1: only the app's real instance (and a test instance that asks for it) tells the shared line.
  final bool _gateHooks;

  /// How long [close] may take before it gives up (a timeout is a failure of
  /// the reset at step "database").
  Duration closeTimeout = const Duration(seconds: 10);

  /// Set by "Reset app" BEFORE the handle is closed, cleared only when the
  /// reset flag is removed or the reset stops with a failure. While it is set
  /// the [database] getter refuses to open (or create) the file, so a query
  /// from a screen cannot bring `mmogo.db` back in the middle of a reset.
  static bool resetInProgress = false;

  Database? _db;

  /// S10c (OF1/E0): how far the last open attempt got. Reset at the start of
  /// every attempt; only the open-failure classifier reads it.
  OpenStage lastOpenStage = OpenStage.none;

  bool get isOpen => _db != null;

  Future<Database> get database async {
    if (resetInProgress) {
      throw StateError('A data operation is in progress');
    }
    if (_db != null) return _db!;
    _db = await _openGated();
    return _db!;
  }

  /// 0.2.3 H1 (autoread build only; null in the standard build and in every test): asked BEFORE the real file is opened.
  /// The shared line (lib/autoread/line) makes the open wait while a background job holds the database alone, and tells
  /// the Android side that the app's own handle is now open. A [forPath] database never calls it (unless asked to).
  static Future<void> Function()? beforeOpenHook;

  /// 0.2.3 H1: told after the handle is closed, or after an open failed (the marker goes off). Skipped while a Reset is
  /// in progress: the line then stays "open" on purpose, so no background job can touch the file being deleted.
  static Future<void> Function()? afterCloseHook;

  Future<Database> _openGated() async {
    final gated = _gateHooks && beforeOpenHook != null;
    if (gated) {
      try {
        await beforeOpenHook!();
      } catch (_) {
        // The gate could not be asked: the open goes on (the Android side answers nothing = no background job runs).
      }
    }
    try {
      return await _open();
    } catch (_) {
      if (gated && !resetInProgress) await _tell(afterCloseHook);
      rethrow;
    }
  }

  Future<void> _tell(Future<void> Function()? hook) async {
    if (hook == null) return;
    try {
      await hook();
    } catch (_) {}
  }

  /// The full path of the database file (without opening it).
  Future<String> databasePath() async {
    final override = _pathOverride;
    if (override != null) return override();
    final String dbDirPath;
    if (!kIsWeb && (Platform.isWindows || Platform.isLinux)) {
      // getDatabasesPath() is unsupported by databaseFactoryFfi on some
      // platforms; use the app's documents directory instead.
      final dir = await getApplicationDocumentsDirectory();
      dbDirPath = dir.path;
    } else {
      dbDirPath = await getDatabasesPath();
    }
    return p.join(dbDirPath, 'mmogo.db');
  }

  Future<Database> _open() async {
    // Desktop targets (Windows/Linux) have no first-party sqflite plugin —
    // route through sqflite_common_ffi's sqlite3-backed factory instead.
    // Mobile (Android/iOS) keeps the default plugin-backed factory.
    if (_factoryOverride == null && !kIsWeb && (Platform.isWindows || Platform.isLinux)) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    lastOpenStage = OpenStage.none;
    final dbPath = await databasePath();
    debugPrint('AppDatabase: opening $dbPath');

    // DB1: the one shared open function (foreign-key rule lives there). The
    // onUpgrade wrapper only records the stage (S10c, E0); the migration is
    // unchanged.
    return openMmogoDatabase(
      _factoryOverride ?? databaseFactory,
      dbPath,
      onUpgrade: (db, oldVersion, newVersion) async {
        lastOpenStage = OpenStage.inUpgrade;
        await AppMigrations.migrate(db, oldVersion, newVersion);
        lastOpenStage = OpenStage.afterUpgrade;
      },
    );
  }

  /// Closes and clears the cached instance. Bounded by [closeTimeout]: a
  /// handle that will not close throws a [TimeoutException] and stays cached.
  Future<void> close() async {
    final db = _db;
    if (db == null) return;
    await db.close().timeout(closeTimeout);
    _db = null;
    if (_gateHooks && !resetInProgress) await _tell(afterCloseHook);
  }
}

@Tags(['autoread'])
library;

// 0.2.3 W3: the category names the phone alert and the background parse read (prefs autoread_cat_names_v1)
// follow a Manage categories add, rename, delete and restore at once, through the repository's ONE refresh
// (reached by CategoryEditHook), not only after the next app import. Unchanged names are not written again.
// Real in-memory database, made-up category names.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mmogo/autoread/bridge/fake_autoread_bridge.dart';
import 'package:mmogo/autoread/data/queued_yes.dart';
import 'package:mmogo/autoread/data/real_waiting_repository.dart';
import 'package:mmogo/autoread/rules/fake_undone_codes.dart';
import 'package:mmogo/autoread/service/autoread_service.dart';
import 'package:mmogo/data/db/category_edit_hook.dart';
import 'package:mmogo/data/db/classification_dao.dart';
import 'package:mmogo/data/db/schema.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../support/pending_store_stand_in.dart';

final _t0 = DateTime(2026, 12, 1, 19, 10);

class _NoMarks implements YesMarks {
  @override
  Future<Map<String, DateTime>> read() async => const {};
  @override
  Future<void> remove(Iterable<String> ids) async {}
}

void main() {
  late Database db;
  late RealWaitingRepository repo;
  late int group;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(
            version: 5,
            singleInstance: false,
            onConfigure: (d) => d.execute('PRAGMA foreign_keys = ON'),
            onCreate: (d, v) async {
              await AppSchema.createSchema(d);
              await AppSchema.seed(d);
            }));
    group = (await db.rawQuery("SELECT id FROM classification_groups WHERE code = 'SEND_MONEY'")).first['id']! as int;
    final store = InMemoryPendingStore();
    final bridge = FakeAutoReadBridge(now: () => _t0);
    repo = RealWaitingRepository(
      bridge: bridge,
      store: store,
      service: AutoReadService(bridge: bridge, store: store, savedCodes: TransactionCodeLookup(() async => db), now: () => _t0),
      database: () async => db,
      now: () => _t0,
      captureIdentity: () async => true,
      timer: (after, fire) => Timer(const Duration(days: 365), () {}),
      readAirtimeAuto: () async => false,
      writeAirtimeAuto: (_) async {},
      readAirtimeAutoOther: () async => false,
      writeAirtimeAutoOther: (_) async {},
      yesMarks: _NoMarks(),
      undoneCodes: FakeUndoneCodes(),
      onQueuedYes: (_) {},
    );
    CategoryEditHook.hook = repo.refreshCategoryNames; // as main.dart wires it
  });
  tearDown(() async {
    CategoryEditHook.hook = null;
    repo.dispose();
    await db.close();
  });

  Future<Map<String, dynamic>> cached() async {
    final raw = (await SharedPreferences.getInstance()).getString(kCategoryNamesKey);
    return raw == null ? const {} : jsonDecode(raw) as Map<String, dynamic>;
  }

  test('add, rename, delete and restore each refresh the cached names at once (no import in between)', () async {
    await repo.ingest(); // the app opened: names written once
    expect(await cached(), isNotEmpty);

    final id = await ClassificationDao.createClassification(db, groupId: group, name: 'Sample Snacks');
    await CategoryEditHook.changed();
    expect((await cached())['$id'], 'Sample Snacks');

    await ClassificationDao.renameClassification(db, id: id, newName: 'Sample Treats');
    await CategoryEditHook.changed();
    expect((await cached())['$id'], 'Sample Treats');

    await ClassificationDao.softDeleteClassification(db, id: id);
    await CategoryEditHook.changed();
    expect((await cached()).containsKey('$id'), isFalse); // a deleted category never shows as the alert's button

    await ClassificationDao.restoreClassification(db, id: id);
    await CategoryEditHook.changed();
    expect((await cached())['$id'], 'Sample Treats');
  });

  test('unchanged names: the refresh writes nothing', () async {
    await repo.ingest();
    final p = await SharedPreferences.getInstance();
    expect(p.getString(kCategoryNamesKey), isNotNull);
    await p.remove(kCategoryNamesKey); // a write would put it back
    await CategoryEditHook.changed();
    expect(p.getString(kCategoryNamesKey), isNull);
  });

  test('a refresh before any import writes the names; a second one with no edit writes nothing', () async {
    await repo.refreshCategoryNames();
    final p = await SharedPreferences.getInstance();
    expect(p.getString(kCategoryNamesKey), isNotNull);
    await p.remove(kCategoryNamesKey);
    await repo.refreshCategoryNames();
    expect(p.getString(kCategoryNamesKey), isNull);
  });

  test('no hook (standard build): changed() does nothing and never throws', () async {
    CategoryEditHook.hook = null;
    await CategoryEditHook.changed();
    CategoryEditHook.hook = () async => throw StateError('made-up failure');
    await CategoryEditHook.changed(); // swallowed: the edit itself is already saved
  });
}

/// §AUTOREAD.RULES_WIRING - joins the finished rule pieces to the running app (0.2.1: Suggested and Ask
/// first). `main.dart` calls [RulesWiring.install] once, inside `if (kAutoReadCompiled)`; it:
/// - builds the history reader (summary first, the live database read as a second chance), the history
///   summary writer, the offers list ([SuggestionsController]) and the ledger-event listener;
/// - sets `LevelsDeps.instance` (so Settings shows the Suggest rows and the Remembered page its second
///   tab lists people), with a real Suggest settings port and a "people with history" source;
/// - listens to the ledger hooks (add, edit, delete, restore, bulk) and to the "Record receiver
///   details" switch (OFF clears the undone codes and the summary; B-HIDE: the rules are only hidden until
///   ON, Forget all and Delete data still erase them).
/// - 0.2.2 item 2 (I1): the real Auto-record screen objects: ONE pause port ([pausePort], shared by the
///   Remembered page card and banner, the To do banner and tag and the Settings row), the one pill
///   ([RuleChangePill]) as the notice of the level sheet AND of the offers list (with its Change ceiling),
///   and the restore result's rule notes next to the backup seams ([installBackupRules]).
/// - 0.2.2 item 2 redesign (I2): the Set up list ([LedgerSetupRecipientsSource]) and the category chips picker
///   ([showCategoryChipsPicker]) into LevelsDeps, and the pinned "paused" notice sync ([pauseNotice]; main.dart
///   calls its resumed() on every app resume).
///
/// Everything is lazy (the database is opened by whoever asks first). Auto-read build only.
library;

import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:sqflite_common_ffi/sqflite_ffi.dart' show Database;

import '../../data/db/app_database.dart';
import '../ui/settings/settings_search_autoread_rows.dart';
import '../../data/db/ledger_hooks.dart';
import '../../data/prefs/app_prefs.dart';
import '../bridge/pause_notice_bridge.dart';
import '../logic/airtime_auto.dart' show kAirtimeAutoOtherPrefKey, kAirtimeAutoPrefKey;
import '../data/all_category_choices.dart';
import '../data/known_people.dart';
import '../data/lazy_category_choices.dart';
import '../data/ledger_rule_events.dart';
import '../data/pending_items_store.dart';
import '../data/setup_recipients_source.dart';
import '../data/suggested_chips_source.dart';
import '../background/labelling_pending_store.dart';
import '../history/fallback_history_reader.dart';
import '../history/ffi_history_reader.dart';
import '../history/history_reader.dart';
import '../history/history_summary_writer.dart';
import '../history/rule_labeler.dart';
import '../history/summary_history_reader.dart';
import '../rules/pause_notice_sync.dart';
import '../rules/prefs_suggest_settings.dart';
import '../rules/receiver_key.dart' show isPochiPerson;
import '../runtime.dart';
import '../ui/levels/category_chips_picker.dart' show showCategoryChipsPicker;
import '../ui/levels/hard_rule_ports.dart' show PrefsHardRulePausePort;
import '../ui/levels/level_sheet_open.dart' show openOfferCeilingSheet;
import '../ui/levels/levels_deps.dart';
import '../ui/levels/restore_rule_messages.dart';
import '../ui/notifications/rule_change_pill.dart';
import '../ui/notifications/suggestions_controller.dart';
import '../../data/backup/restore_rules.dart' show RuleRestoreSink, RulesRestoreOutcome, RulesRestorePlan;
import '../rules/rule_restore.dart';
import '../../data/backup/backup_rules.dart' show BackupRuleInput;
import '../../data/backup/rule_backup_seams.dart';
import '../rules/rule_backup_source.dart';

class RulesWiring {
  RulesWiring._();

  /// Where the wiring opens the ledger. The app's one database; a test swaps it for its own so no test can
  /// reach the real file.
  static Future<Database> Function() database = () => AppDatabase.instance.database;

  /// The history for the app's own screens and labelling: the summary the app keeps fresh first (cheap,
  /// no database open per person), then the live database read when there is no summary yet.
  static final HistoryReader appHistory =
      FallbackHistoryReader(SummaryHistoryReader(), FfiHistoryReader(sharedDb: () => database())); // H1: the app's own handle

  /// The ledger -> preferences summary (rebuilt on open, record, undo, category change, restore).
  static final HistorySummaryWriter summary =
      HistorySummaryWriter(rows: () async => readHistoryRows(await database()));

  /// 0.2.2: the suggested chips of a waiting item, from the app's rules, history summary and details setting.
  static SuggestedChipsSource chipsSource() => SuggestedChipsSource(
        rules: AutoReadRuntime.ruleStore,
        history: appHistory,
        recordReceiverDetails: AppPrefs.readCaptureIdentityPreference,
      );

  /// The offers "Ask first next time?" (one list for the bell and the Notifications page).
  static SuggestionsController? suggestions;

  static LedgerRuleEvents? _events;
  static Future<void> _tail = Future<void>.value();

  static Future<T> _serial<T>(Future<T> Function() op) {
    final run = _tail.then((_) => op());
    _tail = run.then<void>((_) {}, onError: (_) {});
    return run;
  }

  static bool get installed => _events != null;

  /// The ONE "Pause all Auto-record" port (key `autoread_hard_paused`): every pause control reads it
  /// through [LevelsDeps.instance], so a change in one place shows in all of them. Kept across a
  /// reinstall (the stored value is the truth; this only shares the change signal).
  static final PrefsHardRulePausePort pausePort = PrefsHardRulePausePort();

  /// The pinned "Auto-record is paused" phone notice, kept in step with [pausePort] and the rules (B-PAUSE).
  /// Set by [install], removed by [uninstall]; main.dart calls `resumed()` on every app resume.
  static PauseNoticeSync? pauseNotice;

  /// Safe to call twice. Sets the hooks, [LevelsDeps.instance] and [suggestions].
  static void install() {
    if (installed) return;
    installSettingsSearchRows(); // the Settings search finds Reading messages and Auto-record rows
    final controller = suggestions ??= SuggestionsController(
      engine: AutoReadRuntime.ruleEngine,
      store: AutoReadRuntime.ruleStore,
      notice: const RuleChangePill(), // shown only while the Auto-record screens are on
      onChangeCeiling: openOfferCeilingSheet,
    );
    final events = _events = LedgerRuleEvents(
      engine: AutoReadRuntime.ruleEngine,
      store: AutoReadRuntime.ruleStore,
      undone: AutoReadRuntime.undoneCodes,
      summary: summary,
      database: () => database(),
      detailsOn: AppPrefs.readCaptureIdentityPreference,
      pochiRemembered: (name) => isPochiPerson(name),
    );
    LedgerHooks.onInserted = (id) => unawaited(_serial(() => events.inserted(id)));
    LedgerHooks.onEdited = (id) => unawaited(_serial(() => events.edited(id)));
    LedgerHooks.onRemoved = (id) => unawaited(_serial(() => events.removed(id)));
    LedgerHooks.onRestored = (id) => unawaited(_serial(() => events.ledgerChanged(id)));
    LedgerHooks.onBulk = () => unawaited(_serial(() => events.ledgerChanged()));
    AppPrefs.onCaptureIdentityWritten = (on) {
      if (!on) unawaited(_detailsOff());
    };
    LevelsDeps.instance = LevelsDeps(
      store: AutoReadRuntime.ruleStore,
      history: appHistory,
      categories: AllCategoryChoices(() => database()),
      categoriesFor: (t) => LazyCategoryChoices(() => database(), sourceTypeOfReceiver(t)),
      suggest: PrefsSuggestSettings(onChanged: () => unawaited(controller.refresh())),
      known: KnownPeopleSource(database: () => database(), detailsOn: AppPrefs.readCaptureIdentityPreference).call,
      pause: pausePort,
      notice: const RuleChangePill(),
      setup: LedgerSetupRecipientsSource(
          database: () => database(),
          store: AutoReadRuntime.ruleStore,
          detailsOn: AppPrefs.readCaptureIdentityPreference,
          pochiRemembered: (name) => isPochiPerson(name)),
      pickCategories: showCategoryChipsPicker,
    );
    pauseNotice ??= PauseNoticeSync(
      pause: pausePort,
      store: AutoReadRuntime.ruleStore,
      bridge: pauseNoticeBridge(),
      detailsOn: AppPrefs.readCaptureIdentityPreference,
      airtimeOn: _airtimeKindsOn,
    );
    unawaited(pauseNotice!.start()); // app open: posts again after a reboot or a swipe
  }

  /// How many airtime kinds are on Auto-record (0 to 2), read fresh. Pause all pauses them, so the pause notice
  /// counts them with the people. Any read failure throws: the sync pass then keeps things as they are.
  static Future<int> _airtimeKindsOn() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    return (p.getBool(kAirtimeAutoPrefKey) == true ? 1 : 0) + (p.getBool(kAirtimeAutoOtherPrefKey) == true ? 1 : 0);
  }

  /// The pause notice's channel to Android; a test swaps it for a fake.
  static PauseNoticeBridge Function() pauseNoticeBridge = () => MethodChannelPauseNoticeBridge();

  /// Removes the hooks (tests, or a restart of the app object). Leaves the stored data alone.
  static void uninstall() {
    LedgerHooks.onInserted = null;
    LedgerHooks.onEdited = null;
    LedgerHooks.onRemoved = null;
    LedgerHooks.onRestored = null;
    LedgerHooks.onBulk = null;
    AppPrefs.onCaptureIdentityWritten = null;
    RuleBackupSeams.uninstall(); // both rule seams go together
    uninstallRestoreRuleMessages(); // and the restore result's rule notes with them
    uninstallSettingsSearchRows();
    LevelsDeps.instance = null;
    pauseNotice?.dispose(); // the notice itself stays (it must stay while mmogo is closed)
    pauseNotice = null;
    suggestions?.dispose();
    suggestions = null;
    _events = null;
    _tail = Future<void>.value(); // a stuck earlier step must not block the next install
  }

  /// "Record receiver details" went OFF: the undone codes and the summary go. B-HIDE (PM 25-11): the rules
  /// are NOT erased; the store hides them until ON (Forget all and Delete data still erase).
  static Future<void> _detailsOff() => _serial(() async {
        await AutoReadRuntime.ruleGuard.clearDetailsOffData();
        await summary.clear();
        await suggestions?.refresh();
      });

  /// The app opened (or came back): the summary follows the ledger.
  static Future<void> rebuildSummary() => _serial(() async {
        await summary.rebuild(recordReceiverDetails: await AppPrefs.readCaptureIdentityPreference());
      });

  /// A Replace restore committed: every person goes back to Suggested (rules, undone codes and the old
  /// summary removed), then the summary is rebuilt from the restored ledger. A Merge restore never
  /// calls this (it only rebuilds the summary, through the bulk hook). Since B1 the restore's rules step
  /// ([restoreSink], queued after this) then puts the FILE's rules back (none from a 0.2.1 file).
  static Future<void> afterReplaceRestore() => _serial(() async {
        await AutoReadRuntime.ruleGuard.afterReplaceRestore();
        await summary.rebuild(recordReceiverDetails: await AppPrefs.readCaptureIdentityPreference());
        await suggestions?.refresh();
      });

  /// The restore's rules step (0.2.2 item 2, S-4b): the file's rules go into the rule store through
  /// the SAME serial queue as [afterReplaceRestore], so on a Replace the hook's wipe (queued first, from
  /// the trail hook) always runs BEFORE this import. The rule list shown follows. Reaches the app's
  /// `RestoreService` through [installBackupRules] (B1).
  static RuleRestoreSink restoreSink() => _WiringRestoreSink();

  /// The export's rules source (B1): the rule store's rules, read on the SAME serial queue, so an export
  /// (automatic, manual or a Replace's safety copy) never reads half of a restore's import or a wipe.
  /// Empty while "Record receiver details" is OFF (the store answers empty then).
  static Future<List<BackupRuleInput>> backupSource() => _serial(() => backupRulesFrom(AutoReadRuntime.ruleStore));

  /// 0.2.2 item 2 (B1): puts the rules into backups and reads them back on restore, BOTH seams in one
  /// call (`RuleBackupSeams.install` takes the pair). `main.dart` calls it once, after [install], inside
  /// `if (kAutoReadCompiled)`. Safe to call twice. [uninstall] clears both.
  /// I1: the restore result's rule notes (U6: rules left out with details OFF, people to review) are
  /// installed in the same call, NOT behind the Auto-record flag: wherever a restore can bring rules back
  /// or drop them, the result says so.
  static void installBackupRules() {
    RuleBackupSeams.install(source: backupSource, sink: restoreSink());
    installRestoreRuleMessages();
  }

  /// The after-Replace-restore hook main installs: it CHAINS what was there ([prior]), empties the
  /// shown airtime trail ([clearTrail]) and sends every person back to Suggested; the restore's rules step
  /// ([restoreSink]) then puts the file's rules back (none from a 0.2.1 file). Never overwrites.
  static void Function() restoreHook({void Function()? prior, required void Function() clearTrail}) => () {
        try {
          prior?.call();
        } catch (_) {}
        try {
          clearTrail();
        } catch (_) {}
        unawaited(afterReplaceRestore());
      };

  /// Delete data finished: the summary is already wiped with the rules; nothing is rebuilt (no rows).
  /// The pause key is removed directly (not through the port), so the notice sync reads again at once.
  static Future<void> afterDeleteData() => _serial(() async {
        await summary.clear();
        await suggestions?.refresh();
        await pauseNotice?.recheck();
      });

  /// A store that labels what it saves (who, level, up to 2 categories) for the in-app Parse; the
  /// background engine builds its own labeller (it has no app objects).
  static PendingItemsStore labelling(PendingItemsStore inner) => LabellingPendingStore(
        inner,
        RuleLabeler(
          rules: AutoReadRuntime.ruleStore,
          history: appHistory,
          recordReceiverDetails: AppPrefs.readCaptureIdentityPreference,
        ),
      );
}

class _WiringRestoreSink implements RuleRestoreSink {
  @override
  Future<RulesRestoreOutcome> apply(RulesRestorePlan plan) => RulesWiring._serial(() async {
        final out = await RuleRestoreApplier(
          store: AutoReadRuntime.ruleStore,
          detailsOn: AppPrefs.readCaptureIdentityPreference,
        ).apply(plan);
        await RulesWiring.suggestions?.refresh();
        return out;
      });
}

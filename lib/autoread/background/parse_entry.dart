/// The Dart entry of "Parse from the notification" (stage 2, Wave C).
///
/// Kotlin's `ParseActionReceiver` starts a short-lived HEADLESS FlutterEngine with only
/// shared_preferences registered and runs [parseEntry] with the held id. This file runs the REAL
/// parser (the same [AutoReadService] the app uses) and talks to Kotlin over a channel that only
/// exists in that engine ([kBackgroundChannel]).
///
/// Sequence (the service enforces it): peekHeld -> parse -> write the waiting item -> READ IT BACK
/// -> ackHeld. Kotlin refuses the ack when the generation moved (Off, Delete data) or Parse is no
/// longer allowed; this side then removes the item it wrote. A failure at any step leaves the held
/// message held; Kotlin keeps the notification, so the body tap still parses in the app.
///
/// The headless engine has NO database plugin, so the saved-transactions check is skipped here (the
/// in-app Categorize save already treats an already-recorded code as a no-op). Only parsed fields are
/// written, never the text. The message body is never logged, printed or put in an error; only the
/// outcome code and a count of waiting items go back to Kotlin.
///
/// Autoread flavor only. Kotlin starts `parseFromNotificationEntry` in lib/main.dart BY NAME (the
/// entry point must live in the program's main library); that function calls [parseEntry] only when
/// `kAutoReadCompiled` is true, so the standard build tree-shakes this whole folder.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../bridge/autoread_bridge.dart';
import '../bridge/method_channel_autoread_bridge.dart';
import '../../data/prefs/app_prefs.dart' show AppPrefs;
import '../data/pending_items_store.dart';
import '../history/fallback_history_reader.dart';
import '../history/ffi_history_reader.dart';
import '../history/history_reader.dart';
import '../history/rule_labeler.dart';
import '../history/suggested_chips.dart';
import '../history/summary_history_reader.dart';
import '../line/history_guard.dart';
import '../data/queued_yes.dart' show kCategoryNamesKey;
import '../logic/airtime_auto.dart';
import '../model/rule_hint.dart';
import '../model/waiting_item.dart' show WaitingItem, WaitingKind, isValidHeldId;
import '../rules/hard_rule_decision.dart' show hardPausedFromRaw, ruleKindOfSource;
import '../rules/prefs_hard_rule_pause.dart' show kHardPausedPrefsKey;
import '../rules/rule_model.dart' show RuleLevel;
import '../rules/prefs_rule_store.dart' show PrefsRuleStore;
import '../rules/prefs_undone_codes.dart' show PrefsUndoneCodes;
import '../rules/rule_store.dart';
import '../rules/undone_codes.dart';
import '../service/autoread_service.dart';
import 'arrival_gate.dart';
import 'labelling_pending_store.dart';

/// The headless channel. Kotlin mirror: ParsePolicy.BG_CHANNEL (a test pins them).
const String kBackgroundChannel = 'app.mmogo/autoread_bg';

/// The codes sent in `done`. Kotlin mirror: ParsePolicy.Outcome (a test pins them).
const String kBgParsed = 'parsed';
const String kBgDuplicate = 'duplicate';
const String kBgUnreadable = 'unreadable';
const String kBgGone = 'gone';
const String kBgNotSaved = 'not_saved';
const String kBgFull = 'full';
const String kBgStale = 'stale';
const String kBgError = 'error';

/// 0.2.3 F1: an arrival peek found a person who is NOT parsed on arrival (Suggested, new, unreadable, airtime,
/// withdrawal, details off; 0.2.3: a Pochi name follows its own rule). Nothing was stored or acked; Kotlin posts
/// the "Tap Parse" pop-up.
const String kBgSuggested = 'suggested';

/// Every code this side can send ('watchdog' is Kotlin's own).
const List<String> kBackgroundOutcomeCodes = [
  kBgParsed,
  kBgDuplicate,
  kBgUnreadable,
  kBgGone,
  kBgNotSaved,
  kBgFull,
  kBgStale,
  kBgError,
  kBgSuggested,
];

/// What a background parse ended as: a code and how many parsed items are now waiting (a number).
class BackgroundResult {
  const BackgroundResult(this.code, this.waiting, {this.queuedAirtimeCents, this.askCategoryId, this.chipIds = const []});
  final String code;

  /// Items that still need the user to pick a category. A parsed airtime item that the app will
  /// add on its own (its switch is ON) is not counted.
  final int waiting;

  /// Set only when the item just parsed is airtime that will be added on its own: its amount in
  /// cents (a number, never text). The notification words it as queued.
  final int? queuedAirtimeCents;

  /// Set only when the item just parsed belongs to a person at the Ask first level: the category its hint
  /// offers (an id, a number, never text). Kotlin then asks "Record as [Category]?" instead of "Parsed".
  final int? askCategoryId;

  /// 0.2.3 F1b: set only when the item just parsed belongs to a Suggested person with history: the suggested
  /// category ids in the in-app chip order (LEFT TO RIGHT, the most used LAST; at most 2; active categories only;
  /// never Paybill). Kotlin shows the most used one (the last) as a button. Numbers only, never text.
  final List<int> chipIds;

  @override
  String toString() => 'BackgroundResult($code, $waiting, $queuedAirtimeCents, $askCategoryId, $chipIds)';
}

/// 0.2.3 F1b: the suggestion chips of a freshly parsed item, from its own hint (the history the labeler read at
/// the Parse tap) and the categories that are active now ([activeCategoryIds]), by the signed chip rule
/// ([suggestedChips]: Send Money, Pochi and Till only, at most 2, inactive dropped, most used last). Empty for an
/// Ask first / Auto-record hint, a hint of another kind than the payment, or no hint.
List<int> chipIdsOf(WaitingItem item, Set<int> activeCategoryIds) {
  final h = item.hint;
  final p = item.parsed;
  if (item.kind != WaitingKind.waitingCategory || h == null || p == null) return const [];
  if (h.level != RuleLevel.suggested || h.key.isEmpty || ruleKindOfSource(p.sourceType) != h.type) return const [];
  return suggestedChips(type: h.type, history: h.suggested, activeCategoryIds: activeCategoryIds);
}

/// The active category ids as the app last wrote them for the alert (the keys of [kCategoryNamesKey]); empty when
/// absent or unreadable (then no chip is offered: fails closed). Read only.
Future<Set<int>> readActiveCategoryIds() async {
  try {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    final raw = p.getString(kCategoryNamesKey);
    if (raw == null) return const {};
    final m = jsonDecode(raw);
    if (m is! Map) return const {};
    return {
      for (final e in m.entries)
        if (e.value is String && (e.value as String).trim().isNotEmpty) ?int.tryParse('${e.key}'),
    };
  } catch (_) {
    return const {};
  }
}

/// The category an Ask first [hint] offers, or null (no hint, another level, nothing offered). Only the
/// Ask first level asks a question; Suggested hints stay labels for the app.
int? askCategoryOf(RuleHint? hint) =>
    hint != null && hint.level == RuleLevel.askFirst && hint.suggested.isNotEmpty ? hint.suggested.first : null;

/// The two airtime kinds' Auto-record storage (the old switches) as the app saved them (both default OFF).
typedef AirtimeSwitches = ({bool myself, bool other});

Future<AirtimeSwitches> readAirtimeSwitches() async {
  final p = await SharedPreferences.getInstance();
  await p.reload();
  // 0.2.3 item 7: "Pause all Auto-record" also pauses airtime (any doubt reads as paused): both read as OFF then.
  if (hardPausedFromRaw(p.get(kHardPausedPrefsKey))) return (myself: false, other: false);
  return (myself: p.getBool(kAirtimeAutoPrefKey) ?? false, other: p.getBool(kAirtimeAutoOtherPrefKey) ?? false);
}

/// There is no database in the headless engine: nothing is "already saved" here.
class NoSavedCodes implements CodeLookup {
  const NoSavedCodes();
  @override
  Future<bool> contains(String displayCode) async => false;
}

/// The "Record receiver details" switch as the app saved it (default ON). Read only.
Future<bool> readRecordReceiverDetails() async {
  try {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    return p.getBool(AppPrefs.keyCaptureIdentityPreference) ?? true;
  } catch (_) {
    return true;
  }
}

/// The channel to Kotlin's runner. It answers for ONE id (the one it started with) and reports whether
/// Kotlin refused the ack.
class BackgroundBridge extends MethodChannelAutoReadBridge {
  BackgroundBridge({required MethodChannel channel, required super.generation})
      : _ch = channel,
        super(channel: channel);

  final MethodChannel _ch;

  /// True when Kotlin did not ack (the generation moved or Parse is no longer allowed).
  bool stale = false;

  @override
  Future<void> ackHeld(String id, {required int generation}) async {
    if (!isValidHeldId(id)) return;
    final r = await _ch.invokeMethod<Object?>('ackHeld', <String, Object?>{'id': id, 'generation': generation});
    if (r != 'acked') stale = true;
  }
}

/// The parse itself, with its collaborators passed in so a test can run it with fakes.
Future<BackgroundResult> runBackgroundParse({
  required String id,
  required AutoReadBridge bridge,
  required PendingItemsStore store,
  bool Function()? wasStale,
  SmsParseFn? parser,
  Future<AirtimeSwitches> Function()? readSwitches,
  RuleLabeler? labeler,
  UndoneCodes? undone,
  Future<Set<int>> Function()? activeCategoryIds,
}) async {
  if (!isValidHeldId(id)) return const BackgroundResult(kBgGone, 0);
  // Auto-record 0.2.1: the background only LABELS the item (who, level, up to 2 categories) and skips a
  // code the user just undid. It never writes a rule, the summary or the database.
  final service = AutoReadService(
    bridge: bridge,
    store: labeler == null ? store : LabellingPendingStore(store, labeler),
    savedCodes: undone == null ? const NoSavedCodes() : UndoneCodeLookup(undone, DateTime.now),
    now: DateTime.now,
    parser: parser,
  );
  final outcome = await service.parse(id);
  if (wasStale?.call() ?? false) {
    // Kotlin did not ack: the generation moved (Off or Delete data) or Parse was turned off while we
    // worked. Discard what this run wrote; the message stays held.
    try {
      await store.remove(id);
    } catch (_) {}
    return const BackgroundResult(kBgStale, 0);
  }
  var waiting = 0;
  int? queuedCents;
  int? askCategory;
  var chips = const <int>[];
  try {
    final items = await store.list();
    var sw = (myself: false, other: false);
    try {
      sw = await (readSwitches ?? readAirtimeSwitches)();
    } catch (_) {}
    waiting = waitingCategoryCount(items, myselfOn: sw.myself, otherOn: sw.other);
    for (final i in items) {
      if (i.id == id && isAutoRecordEligible(i, myselfOn: sw.myself, otherOn: sw.other)) {
        queuedCents = i.parsed!.amountCents;
      }
      if (i.id == id && i.kind == WaitingKind.waitingCategory) askCategory = askCategoryOf(i.hint);
      if (i.id == id && outcome == ParseOutcome.parsed && i.hint?.level == RuleLevel.suggested) {
        var active = const <int>{};
        try {
          active = await (activeCategoryIds ?? readActiveCategoryIds)();
        } catch (_) {}
        chips = chipIdsOf(i, active);
      }
    }
  } catch (_) {
    try {
      waiting = await store.count();
    } catch (_) {}
  }
  switch (outcome) {
    case ParseOutcome.parsed:
      return BackgroundResult(kBgParsed, waiting, queuedAirtimeCents: queuedCents, askCategoryId: askCategory, chipIds: chips);
    case ParseOutcome.duplicate:
      return BackgroundResult(kBgDuplicate, waiting, queuedAirtimeCents: queuedCents);
    case ParseOutcome.gone:
      return BackgroundResult(kBgGone, waiting);
    case ParseOutcome.couldNotRead:
      return BackgroundResult(
        switch (service.lastFailure) {
          ParseFailure.notRecognised || ParseFailure.tooLong => kBgUnreadable,
          ParseFailure.queueFull => kBgFull,
          ParseFailure.notSaved => kBgNotSaved,
          null => kBgError,
        },
        waiting,
      );
  }
}

/// Sends `done` to Kotlin at most once per run (a late error after a normal end sends nothing).
class BackgroundReporter {
  BackgroundReporter(this._ch);
  final MethodChannel _ch;
  bool _sent = false;

  bool get sent => _sent;

  Future<void> done(String code, int waiting, {int? queuedAirtimeCents, int? askCategoryId, List<int> chipIds = const []}) async {
    if (_sent) return;
    _sent = true;
    try {
      await _ch.invokeMethod<void>('done', <String, Object?>{
        'outcome': code,
        'waiting': waiting,
        'queuedAirtimeCents': ?queuedAirtimeCents,
        'askCategoryId': ?askCategoryId,
        if (chipIds.isNotEmpty) 'chipIds': chipIds,
      });
    } catch (_) {}
  }
}

/// The whole entry, testable: [args] is `[heldId]`, or `[heldId, kArrivalArg]` for a parse Kotlin started on
/// arrival (0.2.3 F1): the arrival peek ([arrivalRoute]) then decides first, and a person who is not parsed on
/// arrival ends as [kBgSuggested] with nothing stored.
///
/// [rules] and [undone] are the device-local rule store and undone-codes list (both read only here);
/// null means no labelling. [history] defaults to the live database read (FFI, 1.5 s cap) with the
/// preferences summary as the fallback. A test may pass a ready [labeler].
Future<void> runBackgroundEntry(
  List<String> args, {
  MethodChannel? channel,
  BackgroundReporter? reporter,
  RuleStore? rules,
  UndoneCodes? undone,
  HistoryReader? history,
  RuleLabeler? labeler,
}) async {
  final ch = channel ?? const MethodChannel(kBackgroundChannel);
  final out = reporter ?? BackgroundReporter(ch);
  final id = args.isEmpty ? '' : args.first;
  if (!isValidHeldId(id)) return out.done(kBgGone, 0);
  final store = SharedPrefsPendingItemsStore();
  final bridge = BackgroundBridge(channel: ch, generation: store.readGeneration);
  try {
    final lab = labeler ??
        (rules == null
            ? null
            : RuleLabeler(
            rules: rules,
            history: history ?? FallbackHistoryReader(FfiHistoryReader(guard: ChannelHistoryGuard(ch, id)), SummaryHistoryReader()),
            recordReceiverDetails: readRecordReceiverDetails,
          ));
    if (args.length > 1 && args[1] == kArrivalArg) {
      final route = await arrivalRoute(
        id: id,
        bridge: bridge,
        labeler: lab,
        undone: undone == null ? null : UndoneCodeLookup(undone, DateTime.now),
      );
      if (route == ArrivalRoute.suggested) return out.done(kBgSuggested, 0);
    }
    final r = await runBackgroundParse(
      id: id,
      bridge: bridge,
      store: store,
      wasStale: () => bridge.stale,
      labeler: lab,
      undone: undone,
    );
    await out.done(r.code, r.waiting,
        queuedAirtimeCents: r.queuedAirtimeCents, askCategoryId: r.askCategoryId, chipIds: r.chipIds);
  } catch (_) {
    // Only the fact of a failure goes back; never the error text (it could carry the message).
    await out.done(kBgError, 0);
  }
}

/// Called by `parseFromNotificationEntry` in lib/main.dart (the function Kotlin's `ParseRunner` starts;
/// ParsePolicy.ENTRY_LIBRARY / ENTRY_FUNCTION).
void parseEntry(List<String> args) {
  final out = BackgroundReporter(const MethodChannel(kBackgroundChannel));
  PlatformDispatcher.instance.onError = (Object e, StackTrace s) {
    unawaited(out.done(kBgError, 0));
    return true;
  };
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    // The background engine has no app objects: it builds the preferences-backed rule store and undone
    // codes itself (read only here). The history reader defaults to the live database read with the
    // preferences summary as the fallback.
    await runBackgroundEntry(args, reporter: out, rules: PrefsRuleStore(), undone: PrefsUndoneCodes());
  }, (Object e, StackTrace s) {
    unawaited(out.done(kBgError, 0));
  });
}
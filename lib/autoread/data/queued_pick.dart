/// §AUTOREAD.QUEUED_PICK (0.2.3 F1b): a CATEGORY tapped on the suggestion alert after a Parse tap.
///
/// The alert after a Parse tap for a Suggested person with history shows: [Top category] | Change category |
/// Later. A tap on the category works like Yes on an Ask first alert: Kotlin QUEUES it (it records nothing) as
/// ONE mark under the same per-item key the Yes uses ([kYesMarkPrefix] + id), value "pick:CATEGORY:MS"
/// (a string; a Yes mark is a number, an automatic mark "auto:MS", so neither older reader takes it). mmogo
/// records it the next time it ingests (open or resume) through the repository's own save, after it re-checks
/// the item itself:
///  - the mark is younger than [kYesMarkLife] (not from the future);
///  - the item still waits for a category, parsed, its code not undone in the last 24 h;
///  - same person: the item's own hint is Suggested, its kind is the kind of the parsed payment, a kind that
///    gets chips (Send Money, Pochi, Till; never Paybill), and the tapped category is one of THIS item's own
///    suggestions (so a mark can never record into another person's category);
///  - the category is still active.
/// Anything else drops the mark unrecorded (the item, if any, keeps waiting). One mark per item, the item leaves
/// the list when recorded: one tap is one entry. The recorded entry gets the usual "Recorded" notice with Undo.
/// Kotlin mirror of the value: PickLogic (PickLogic.kt). No message text is read or stored here.
library;

import 'package:shared_preferences/shared_preferences.dart';

import '../history/suggested_chips.dart' show kChipReceiverTypes;
import '../model/waiting_item.dart';
import '../rules/hard_rule_decision.dart' show ruleKindOfSource;
import '../rules/rule_model.dart';
import 'queued_yes.dart';

/// The tag of a category-pick mark value: "pick:CATEGORY:MS". Kotlin mirror: PickLogic.PICK_TAG.
const String kPickMarkTag = 'pick:';

/// One queued category tap: the category and the tap time.
class PickMark {
  const PickMark(this.categoryId, this.at);
  final int categoryId;
  final DateTime at;
}

/// The pick in a stored mark value, or null (a Yes mark, an automatic mark, anything malformed).
PickMark? pickMarkOf(Object? raw) {
  if (raw is! String || !raw.startsWith(kPickMarkTag)) return null;
  final parts = raw.substring(kPickMarkTag.length).split(':');
  if (parts.length != 2) return null;
  final cat = int.tryParse(parts[0]);
  final ms = int.tryParse(parts[1]);
  if (cat == null || cat < 1 || ms == null) return null;
  return PickMark(cat, DateTime.fromMillisecondsSinceEpoch(ms));
}

/// The value Kotlin writes (used by tests and kept beside the reader so the two cannot drift).
String pickMarkValue(int categoryId, int ms) => '$kPickMarkTag$categoryId:$ms';

abstract class PickMarks {
  /// Item id -> pick. Reloads first (Kotlin wrote it from another thread).
  Future<Map<String, PickMark>> read();

  /// Removes the key only while it still holds a pick mark.
  Future<void> remove(Iterable<String> ids);
}

class PrefsPickMarks implements PickMarks {
  PrefsPickMarks({Future<SharedPreferences> Function()? prefs}) : _prefs = prefs ?? SharedPreferences.getInstance;
  final Future<SharedPreferences> Function() _prefs;

  @override
  Future<Map<String, PickMark>> read() async {
    final p = await _prefs();
    await p.reload();
    final out = <String, PickMark>{};
    for (final k in p.getKeys().where((k) => k.startsWith(kYesMarkPrefix))) {
      final id = k.substring(kYesMarkPrefix.length);
      final m = pickMarkOf(p.get(k));
      if (isValidHeldId(id) && m != null) out[id] = m;
    }
    return out;
  }

  @override
  Future<void> remove(Iterable<String> ids) async {
    final p = await _prefs();
    for (final id in ids) {
      if (pickMarkOf(p.get('$kYesMarkPrefix$id')) != null) await p.remove('$kYesMarkPrefix$id');
    }
  }
}

/// PURE. Which picks to record and which marks to drop (see the library comment for every check except the
/// category being active, which QueuedYesImporter asks the database through recordPicks (queued_record.dart)).
QueuedYesPlan pickQueuedPicks({
  required Iterable<WaitingItem> items,
  required Map<String, PickMark> marks,
  required Set<String> undoneCodes,
  required DateTime now,
}) {
  final byId = {for (final i in items) i.id: i};
  final picks = <QueuedYesPick>[];
  final drop = <String>[];
  for (final e in marks.entries) {
    final age = now.difference(e.value.at);
    final item = byId[e.key];
    final p = item?.parsed;
    final hint = item?.hint;
    final kind = p == null ? null : ruleKindOfSource(p.sourceType);
    final ok = !age.isNegative &&
        age < kYesMarkLife &&
        item != null &&
        item.kind == WaitingKind.waitingCategory &&
        p != null &&
        hint != null &&
        hint.level == RuleLevel.suggested &&
        hint.key.isNotEmpty &&
        kind != null &&
        kind == hint.type &&
        kChipReceiverTypes.contains(kind) &&
        hint.suggested.contains(e.value.categoryId) &&
        !undoneCodes.contains(p.code);
    if (ok) {
      picks.add(QueuedYesPick(item, e.value.categoryId));
    } else {
      drop.add(e.key);
    }
  }
  return QueuedYesPlan(picks, drop);
}

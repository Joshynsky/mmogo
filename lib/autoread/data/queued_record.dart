/// §AUTOREAD.QUEUED_RECORD (0.2.3, Judge N2): the ONE "record these picks" loop every queued step uses (a Yes,
/// an automatic mark, a category pick), and the undone-code set built once per importer run.
///
/// Each step keeps its own marks and its own PURE choice of what to record (queued_yes.dart, queued_pick.dart);
/// this file only runs the chosen picks through the repository's save:
///  - a pick whose [recordPicks] `allowed` check says no is finished without a row (the item stays in To do);
///  - a save that writes a row adds one [QueuedYesRecorded] (the "Recorded" notice with Undo);
///  - a save that writes nothing (code already recorded) is finished without a notice;
///  - a check or save that THROWS keeps its mark (not finished; tried again at the next ingest until it expires).
/// No message text is read or stored here.
library;

import '../model/waiting_item.dart';
import '../rules/undone_codes.dart';
import 'queued_yes.dart';

/// The M-Pesa codes of [items] the user undid recently, asked of the store at most once per run (the first step
/// that has marks asks; later steps reuse it). A lookup that throws is not kept, so the next step asks again,
/// exactly as when each step built its own set.
class UndoneCodesOnce {
  UndoneCodesOnce(this._items, this._undone, this.now);
  final List<WaitingItem> _items;
  final UndoneCodes _undone;

  /// The run's time, used for the undone lookup and for the mark ages.
  final DateTime now;
  Set<String>? _codes;

  Future<Set<String>> get() async => _codes ??= await _build();

  Future<Set<String>> _build() async => <String>{
        for (final i in _items)
          if (i.parsed != null && await _undone.contains(i.parsed!.code, now: now)) i.parsed!.code,
      };
}

/// Records every pick of [plan], in order, appending to [done]. Returns the ids of every mark it finished
/// ([plan]'s drops first, then each pick that was refused, recorded or already recorded); a pick whose check or
/// save threw is left out so its mark stays. [afterRow] runs on each written row before its notice is added
/// (its own failure is ignored). [pick] marks each notice as a category pick (W1 wording). Throws only if [plan]
/// itself is unusable; callers wrap it.
Future<List<String>> recordPicks({
  required QueuedYesPlan plan,
  required Future<bool> Function(QueuedYesPick pick) allowed,
  required Future<int?> Function(String itemId, int categoryId) record,
  required List<QueuedYesRecorded> done,
  bool automatic = false,
  bool pick = false,
  Future<void> Function(int rowId)? afterRow,
}) async {
  final finished = <String>[...plan.drop];
  for (final p in plan.picks) {
    try {
      if (!await allowed(p)) {
        finished.add(p.item.id); // refused (category gone, re-check failed): the item stays for a human choice
        continue;
      }
      final row = await record(p.item.id, p.categoryId);
      finished.add(p.item.id);
      if (row != null) {
        if (afterRow != null) {
          try {
            await afterRow(row);
          } catch (_) {}
        }
        done.add(QueuedYesRecorded(
            itemId: p.item.id,
            rowId: row,
            amountCents: p.item.parsed!.amountCents,
            categoryId: p.categoryId,
            automatic: automatic,
            pick: pick));
      }
    } catch (_) {
      // Keep the mark; the item is still there.
    }
  }
  return finished;
}

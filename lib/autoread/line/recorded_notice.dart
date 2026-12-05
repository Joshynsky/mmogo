/// §AUTOREAD.LINE.RECORDED_NOTICE - 0.2.3 H2: what Dart tells Kotlin about one row a background write recorded, so the
/// phone can show "Recorded Ksh 321 to NAME ... Undo". Only plain labels cross: the name has no digit and no mask star
/// ([plainPersonName]); Kotlin shows them only with "What alerts show" on and an unlocked phone, else the alert is generic.
/// No code, phone number, balance or message text is ever part of it. Kotlin mirror: SharedLine.postRecordedFrom.
library;

import '../logic/plain_name.dart' show plainPersonName;

class RecordedNotice {
  RecordedNotice({
    required this.itemId,
    required this.rowId,
    required this.amountCents,
    required this.automatic,
    String? name,
    String? category,
  })  : name = plainPersonName(name),
        category = (category == null || category.trim().isEmpty) ? null : category.trim();

  /// The waiting item's id (the alert's own id; Kotlin replaces the "Queued" alert under it).
  final String itemId;

  /// The ledger row the write created (Undo soft-deletes exactly this row; ids are never reused: AUTOINCREMENT).
  final int rowId;
  final int amountCents;

  /// Auto-record (no tap): the alert pops up. A Yes or a category tap: it stays quiet (the person just tapped).
  final bool automatic;
  final String? name;
  final String? category;

  Map<String, Object?> toMap() => {
        'id': itemId,
        'rowId': rowId,
        'cents': amountCents,
        'auto': automatic,
        'name': name,
        'category': category,
      };
}

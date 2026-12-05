/// AUTOREAD QUEUED_YES toast: tells the user that a Yes tapped on a phone alert was recorded when mmogo opened,
/// with Undo (the row moves to Recently deleted, the same soft delete as every other Undo; the person's level is
/// not touched). Shown as a top pill toast on the root overlay, so it appears on whatever page is open; after
/// Undo the same top pill says where the row went ([kQueuedYesUndone], F-3: never a bottom snackbar). The no-tap
/// (Auto-record) twin is §AUTOREAD.HARD_RULE_ARRIVAL_TOAST. A missing overlay (a test, a closing app) shows
/// nothing; the entry is recorded either way.
library;

import '../../domain/format/money.dart';
import '../../ui/widgets/pill_toast.dart';
import 'queued_yes.dart';

// SIGNED (PM 04-12-2026)
String queuedYesToast(String amount) => 'Recorded $amount from your Yes on the alert.';
// SIGNED (PM 04-12-2026): 0.2.3 W1, a category tapped on the alert (F1b pick); the person never tapped Yes.
String queuedPickToast(String amount) => 'Recorded $amount from the alert.';
// SIGNED (PM 04-12-2026)
const String kQueuedYesUndo = 'Undo';
// SIGNED (PM 04-12-2026)
const String kQueuedYesUndone = 'Moved to Recently deleted. You can restore it there within 1 hour.';

/// Shows one toast per recorded entry (a category pick gets its own line, W1); the pill replaces the one before it, so the last shows. [undo] moves that
/// entry's row to Recently deleted.
void showQueuedYesToasts(List<QueuedYesRecorded> recorded, Future<void> Function(QueuedYesRecorded e) undo) {
  for (final e in recorded) {
    PillToast.show(
      e.pick ? queuedPickToast(kshTrim(e.amountCents)) : queuedYesToast(kshTrim(e.amountCents)),
      actionLabel: kQueuedYesUndo,
      onAction: () async {
        await undo(e);
        PillToast.show(kQueuedYesUndone);
      },
    );
  }
}

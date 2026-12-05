import 'withdrawal_use_section.dart' show WithdrawalPick;

/// §ANALYTICS.EDIT_RESULTS — what the edit sheet hands back to the screen that opened it.
/// The edit form's "Delete" choice (handled by the screen, like the swipe).
class AnalyticsDeleteRequest {
  const AnalyticsDeleteRequest();
}

/// 0.2.0 S9: the "How it was paid" block was tapped: the screen that opened the sheet shows the Fuliza page.
class AnalyticsOpenFuliza {
  const AnalyticsOpenFuliza();
}

/// 0.2.1: a linked Cash entry row in the withdrawal sheet was tapped: the screen opens that entry's sheet.
class AnalyticsOpenLinked {
  const AnalyticsOpenLinked(this.entryId);
  final int entryId;
}

/// T13's edit form result: exactly the field set `TransactionDao.update`
/// accepts.
class AnalyticsEditResult {
  const AnalyticsEditResult({
    required this.amountCents,
    required this.transactionOccurredAt,
    required this.classificationId,
    this.counterpartyLabel,
    this.counterpartyPhone,
    this.paybillAccountNumber,
    this.transactionCostCents,
    this.agentNumber,
    this.withdrawalPick,
  });

  /// 0.2.1: withdrawal rows only: the "What was this money for?" choice, null = not changed.
  final WithdrawalPick? withdrawalPick;

  final int amountCents;
  final int transactionOccurredAt;
  final int classificationId;
  final String? counterpartyLabel;
  final String? counterpartyPhone;
  final String? paybillAccountNumber;
  final int? transactionCostCents;

  /// Withdrawal rows only: digits, 1 to 20, or null when left empty.
  final String? agentNumber;
}

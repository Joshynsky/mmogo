// T5 — SMS parsing engine (WBS row T5).
//
// The transaction-type vocabulary a successfully-parsed M-Pesa SMS can
// resolve to. Deliberately excludes CASH — no parser path ever produces a
// cash transaction (the `transactions.source_type` CHECK and
// `classification_groups` reflect this: CASH has no matching group/parser).
// 0.1.2: pochi, agentWithdrawal and airtime exist as stored types; the parser
// produces agentWithdrawal and airtime since S8a; pochi since 0.2.3 F3 (a
// name-only message, no phone and no account, is read as Pochi).
enum SmsSourceType { sendMoney, payBill, buyGoods, pochi, agentWithdrawal, airtime }

/// Maps each [SmsSourceType] to the exact string stored in
/// `transactions.source_type` / `classification_groups.code`
/// (`lib/data/db/schema.dart`), for T6 to use unmodified when it writes a
/// row from a successful parse.
extension SmsSourceTypeDb on SmsSourceType {
  String get dbValue => switch (this) {
        SmsSourceType.sendMoney => 'SEND_MONEY',
        SmsSourceType.payBill => 'PAYBILL',
        SmsSourceType.buyGoods => 'BUY_GOODS',
        SmsSourceType.pochi => 'POCHI_LA_BIASHARA',
        SmsSourceType.agentWithdrawal => 'AGENT_WITHDRAWAL',
        SmsSourceType.airtime => 'AIRTIME',
      };
}

/// The four values plus the M-Pesa code that a successful parse must
/// extract, one field per column T6 will eventually write:
///   - [code]                    -> `transactions.display_code`
///   - [sourceType]              -> `transactions.source_type`
///   - [amountCents]             -> `transactions.amount_cents`
///   - [transactionCostCents]    -> `transactions.transaction_cost_cents`
///   - [counterpartyLabel]       -> `transactions.counterparty_label`
///     (receiver name for Send Money, business/merchant name for
///     Paybill/Buy Goods)
///   - [counterpartyPhone]       -> `transactions.counterparty_phone`
///     (Send Money only, verbatim as the SMS carries it, no reformatting)
///   - [paybillAccountNumber]    -> `transactions.paybill_account_number`
///     (Paybill only)
///   - [transactionOccurredAt]   -> `transactions.transaction_occurred_at`
///     (epoch millis, local device time, matching the column's INTEGER
///     epoch-millis convention used elsewhere in schema.dart)
///
/// This class is a pure data holder — T5 does not write to the database
/// (that's T6's job; T5 has no dependency on T1's schema at
/// all, only on producing values shaped to fit it later).
class ParsedSmsFields {
  final String code;
  final SmsSourceType sourceType;
  final int amountCents;
  final int transactionCostCents;
  final String? counterpartyLabel;
  final String? counterpartyPhone;
  final String? paybillAccountNumber;

  /// Agent withdrawal only (0.1.2 S8a): the agent's till digits, 1 to 20,
  /// for `transactions.agent_number`. Null for every other rule. Not wired to
  /// the database yet (S8c).
  final String? agentNumber;
  final int transactionOccurredAt;

  /// Airtime only (WBS row 17): true when the message said the airtime was bought
  /// `for <digits>` (another number). The digits themselves are never kept. False
  /// for every other message. Carried in memory and in the pending item; a saved
  /// entry's kind is its category, not a column.
  final bool airtimeOther;

  const ParsedSmsFields({
    required this.code,
    required this.sourceType,
    required this.amountCents,
    required this.transactionCostCents,
    required this.counterpartyLabel,
    required this.counterpartyPhone,
    required this.paybillAccountNumber,
    this.agentNumber,
    required this.transactionOccurredAt,
    this.airtimeOther = false,
  }) : assert(!airtimeOther || sourceType == SmsSourceType.airtime,
            'airtimeOther is only for the airtime type');

  @override
  String toString() =>
      'ParsedSmsFields(code: $code, sourceType: $sourceType, '
      'amountCents: $amountCents, transactionCostCents: $transactionCostCents, '
      'counterpartyLabel: $counterpartyLabel, counterpartyPhone: $counterpartyPhone, '
      'paybillAccountNumber: $paybillAccountNumber, agentNumber: $agentNumber, '
      'transactionOccurredAt: $transactionOccurredAt, airtimeOther: $airtimeOther)';

  @override
  bool operator ==(Object other) =>
      other is ParsedSmsFields &&
      other.code == code &&
      other.sourceType == sourceType &&
      other.amountCents == amountCents &&
      other.transactionCostCents == transactionCostCents &&
      other.counterpartyLabel == counterpartyLabel &&
      other.counterpartyPhone == counterpartyPhone &&
      other.paybillAccountNumber == paybillAccountNumber &&
      other.agentNumber == agentNumber &&
      other.transactionOccurredAt == transactionOccurredAt &&
      other.airtimeOther == airtimeOther;

  @override
  int get hashCode => Object.hash(
        code,
        sourceType,
        amountCents,
        transactionCostCents,
        counterpartyLabel,
        counterpartyPhone,
        paybillAccountNumber,
        agentNumber,
        transactionOccurredAt,
        airtimeOther,
      );
}

import 'parsed_sms_fields.dart';

/// §DOMAIN.PARSING.NAME_ONLY_FIELDS — the fields of a `sent to <NAME>` message
/// that carries no phone and no account (0.1.2 S8a, NO1).
///
/// It has NO source type of its own: the message could be a Pochi la Biashara
/// payment or a person-to-person send with the number missing. 0.2.3 F3 (PM
/// choice B): [SmsParser.parse] reads it as Pochi ([asPochi]); the paste screen
/// still gets these raw fields ([SmsParser.parseForPaste]) so a remembered
/// Send Money answer can win and the user can Change it.
class NameOnlyFields {
  final String code;
  final int amountCents;
  final int transactionCostCents;
  final String name;
  final int transactionOccurredAt;

  const NameOnlyFields({
    required this.code,
    required this.amountCents,
    required this.transactionCostCents,
    required this.name,
    required this.transactionOccurredAt,
  });

  /// 0.2.3 F3: the message as a Pochi la Biashara payment, the name as its
  /// label (the same shape a remembered Pochi answer gives, see
  /// `resolveNameOnly`), no phone, no account.
  ParsedSmsFields asPochi() => ParsedSmsFields(
        code: code,
        sourceType: SmsSourceType.pochi,
        amountCents: amountCents,
        transactionCostCents: transactionCostCents,
        counterpartyLabel: name,
        counterpartyPhone: null,
        paybillAccountNumber: null,
        transactionOccurredAt: transactionOccurredAt,
      );

  @override
  String toString() => 'NameOnlyFields(code: $code, amountCents: $amountCents, '
      'transactionCostCents: $transactionCostCents, name: $name, '
      'transactionOccurredAt: $transactionOccurredAt)';

  @override
  bool operator ==(Object other) =>
      other is NameOnlyFields &&
      other.code == code &&
      other.amountCents == amountCents &&
      other.transactionCostCents == transactionCostCents &&
      other.name == name &&
      other.transactionOccurredAt == transactionOccurredAt;

  @override
  int get hashCode => Object.hash(
      code, amountCents, transactionCostCents, name, transactionOccurredAt);
}

// NO1 (0.1.2 S8a): the name-only rule. Invented data.
import 'package:flutter_test/flutter_test.dart';
import 'package:mmogo/domain/parsing/parse_result.dart';
import 'package:mmogo/domain/parsing/parsed_sms_fields.dart';
import 'package:mmogo/domain/parsing/rules/name_only_rule.dart';
import 'package:mmogo/domain/parsing/sms_parser.dart';

import 'sample_messages.dart';

void main() {
  test('golden: on the paste screen a name-only message is a needs-type result with every field', () {
    final r = SmsParser.parseForPaste(kSampleNameOnly);
    expect(r, isA<ParseNeedsType>());
    final f = (r as ParseNeedsType).fields;
    expect(f.code, 'POI1U2Y3T4');
    expect(f.amountCents, 15000);
    expect(f.transactionCostCents, 0);
    expect(f.name, 'Sample Person');
    expect(f.transactionOccurredAt, DateTime(2026, 10, 8, 16, 45).millisecondsSinceEpoch);
  });

  test('0.2.3 F3: the shared parse reads a name-only message as Pochi, name as label, no phone or account', () {
    final r = SmsParser.parse(kSampleNameOnly);
    expect(r, isA<ParseSuccess>());
    final f = (r as ParseSuccess).fields;
    expect(f.sourceType, SmsSourceType.pochi);
    expect(f.code, 'POI1U2Y3T4');
    expect(f.amountCents, 15000);
    expect(f.transactionCostCents, 0);
    expect(f.counterpartyLabel, 'Sample Person');
    expect(f.counterpartyPhone, isNull);
    expect(f.paybillAccountNumber, isNull);
    expect(f.agentNumber, isNull);
    expect(f.transactionOccurredAt, DateTime(2026, 10, 8, 16, 45).millisecondsSinceEpoch);
    // Same fields as the paste parse turned into Pochi.
    expect(f, (SmsParser.parseForPaste(kSampleNameOnly) as ParseNeedsType).fields.asPochi());
  });

  test('whitespace tolerant: double spaces and a tab are collapsed', () {
    final r = SmsParser.parseForPaste(nameOnly('Sample   \t Person'));
    expect((r as ParseNeedsType).fields.name, 'Sample Person');
    final s = SmsParser.parse(nameOnly('Sample   \t Person'));
    expect((s as ParseSuccess).fields.counterpartyLabel, 'Sample Person');
  });

  // 0.2.3 F3 field shape (bug 2): a double space in the name and the new
  // "See all your balances now <link>" trailer. Invented code, name and link.
  const fieldShape =
      'ZZQ1A2B3C4 Confirmed. Ksh100.00 sent to FAKENAME  TESTPERSON on 28/11/26 at 7:55 PM. '
      'New M-PESA balance is Ksh316.26. Transaction cost, Ksh0.00. Amount you can transact '
      'within the day is 499,585.00. See all your balances now https://example.invalid/abc12';

  test('0.2.3 F3: the field shape (double space, balances link trailer) parses as Pochi', () {
    final r = SmsParser.parse(fieldShape);
    expect(r, isA<ParseSuccess>());
    final f = (r as ParseSuccess).fields;
    expect(f.sourceType, SmsSourceType.pochi);
    expect(f.code, 'ZZQ1A2B3C4');
    expect(f.amountCents, 10000);
    expect(f.transactionCostCents, 0);
    expect(f.counterpartyLabel, 'FAKENAME TESTPERSON');
    expect(f.counterpartyPhone, isNull);
    expect(f.transactionOccurredAt, DateTime(2026, 11, 28, 19, 55).millisecondsSinceEpoch);
  });

  test('0.2.3 F3: the field shape with capital KSH and a fee also parses as Pochi', () {
    final t = fieldShape.replaceAll('Ksh', 'KSH').replaceFirst('cost, KSH0.00', 'cost, KSH7.00');
    final f = (SmsParser.parse(t) as ParseSuccess).fields;
    expect(f.sourceType, SmsSourceType.pochi);
    expect(f.transactionCostCents, 700);
  });

  test('0.2.3 F3: the same text WITH a phone is still Send Money (rule order kept)', () {
    final t = fieldShape.replaceFirst('TESTPERSON on', 'TESTPERSON 0712345678 on');
    final f = (SmsParser.parse(t) as ParseSuccess).fields;
    expect(f.sourceType, SmsSourceType.sendMoney);
    expect(f.counterpartyPhone, '0712345678');
  });

  test('NAME HAS NO DIGITS: a Pochi name with a digit stays not parsed', () {
    expect(SmsParser.parse(nameOnly('Shop 24')), isA<ParseError>());
    expect(SmsParser.parse(nameOnly('Sample Person2')), isA<ParseError>());
  });

  test('FEE MANDATORY: no fee line or an unreadable fee is not understood', () {
    expect(SmsParser.parse(kSampleNameOnly.replaceFirst('Transaction cost, Ksh0.00.', '')),
        isA<ParseError>());
    expect(SmsParser.parse(kSampleNameOnly.replaceFirst('Ksh0.00', 'Ksh-')),
        isA<ParseError>());
  });

  test('name cap: 100 characters ok, 101 not understood', () {
    expect(kNameOnlyMaxChars, 100);
    final n100 = 'A' * 100;
    expect((SmsParser.parseForPaste(nameOnly(n100)) as ParseNeedsType).fields.name, n100);
    expect(SmsParser.parse(nameOnly('A' * 101)), isA<ParseError>());
  });

  test('a "for account" message is a Paybill, never name-only', () {
    // An account of letters has no digit to stop the name group, so only the
    // "for account" guard keeps this out of the name-only rule.
    final alpha = kSamplePaybill.replaceFirst('998877', 'ABCDEF');
    expect(NameOnlyRule.tryParse(alpha), isNull);
    final r = SmsParser.parse(alpha);
    expect(r, isA<ParseSuccess>());
    expect((r as ParseSuccess).fields.sourceType, SmsSourceType.payBill);
  });

  test('the paste screen safe behaviour: needs-type is not a ParseError', () {
    // paste_card.dart (parseForPaste) hands ParseNeedsType to the screen.
    expect(SmsParser.parseForPaste(kSampleNameOnly), isNot(isA<ParseError>()));
    expect(SmsParser.parse(kSampleNameOnly), isNot(isA<ParseError>()));
    expect(SmsParser.kSmsNoMatchReason, isNotEmpty);
  });
}

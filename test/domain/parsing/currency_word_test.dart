// 0.2.3 (PM 01-12-2026): the currency word before an amount may be Ksh, KSH,
// ksh, Kes or KES (a real KCB Paybill text wrote "KSH50.00" and was not
// recognised). Every text here is MADE UP: codes, names, numbers, amounts.
import 'package:flutter_test/flutter_test.dart';
import 'package:mmogo/domain/parsing/fuliza_parser.dart';
import 'package:mmogo/domain/parsing/parse_result.dart';
import 'package:mmogo/domain/parsing/parsed_sms_fields.dart';
import 'package:mmogo/domain/parsing/sms_parser.dart';

ParsedSmsFields _ok(String text) {
  final r = SmsParser.parse(text);
  expect(r, isA<ParseSuccess>(), reason: text);
  return (r as ParseSuccess).fields;
}

void main() {
  group('currency word', () {
    test('Paybill in capitals (the KCB shape) reads, fee included', () {
      final f = _ok('TZZ1AAA001 Confirmed. KSH50.00 sent to TEST BANK Paybill AC for account 1234567890 '
          'on 1/12/26 at 10:19 AM New M-PESA balance is KSH4,906.44. Transaction cost, KSH5.00.Amount you '
          'can transact within the day is 499,930.00. See all your balances now https://example.invalid/x');
      expect(f.sourceType, SmsSourceType.payBill);
      expect(f.amountCents, 5000);
      expect(f.transactionCostCents, 500);
      expect(f.counterpartyLabel, 'TEST BANK Paybill AC');
      expect(f.paybillAccountNumber, '1234567890');
    });

    test('Send Money with lower-case ksh', () {
      final f = _ok('TZZ1AAA002 Confirmed. ksh150.00 sent to ANN TESTER 0712345678 on 1/12/26 at 11:10 AM. '
          'New M-PESA balance is ksh2,000.00. Transaction cost, ksh7.00.');
      expect(f.sourceType, SmsSourceType.sendMoney);
      expect(f.amountCents, 15000);
      expect(f.transactionCostCents, 700);
    });

    test('Buy Goods with Kes and a space before the amount', () {
      final f = _ok('TZZ1AAA003 Confirmed. Kes 80.00 paid to TEST SHOP. on 1/12/26 at 9:05 AM.'
          'New M-PESA balance is Kes 1,000.00. Transaction cost, Kes 0.00.');
      expect(f.sourceType, SmsSourceType.buyGoods);
      expect(f.amountCents, 8000);
      expect(f.transactionCostCents, 0);
    });

    test('Paybill with KES', () {
      final f = _ok('TZZ1AAA004 Confirmed. KES3,200.00 sent to TEST LOOP C2B for account 999888777 on 1/12/26 '
          'at 10:21 AM New M-PESA balance is KES1,681.44. Transaction cost, KES25.00.');
      expect(f.sourceType, SmsSourceType.payBill);
      expect(f.amountCents, 320000);
      expect(f.transactionCostCents, 2500);
    });

    test('Withdrawal with KSH', () {
      final f = _ok('TZZ1AAA005 Confirmed.on 1/12/26 at 2:00 PMWithdraw KSH500.00 from 123456 - TEST AGENT '
          'SHOP New M-PESA balance is KSH900.00. Transaction cost, KSH29.00.');
      expect(f.amountCents, 50000);
      expect(f.transactionCostCents, 2900);
    });

    test('Airtime with KES', () {
      final f = _ok('TZZ1AAA006 confirmed.You bought KES20.00 of airtime on 1/12/26 at 3:00 PM.'
          'New M-PESA balance is KES880.00. Transaction cost, KES0.00.');
      expect(f.amountCents, 2000);
    });

    test('Ksh (the usual spelling) still reads', () {
      final f = _ok('TZZ1AAA007 Confirmed. Ksh100.00 sent to BEN TESTER 0798765432 on 1/12/26 at 8:00 AM. '
          'New M-PESA balance is Ksh500.00. Transaction cost, Ksh0.00.');
      expect(f.amountCents, 10000);
    });

    test('a look-alike word is still refused (Ksx)', () {
      final r = SmsParser.parse('TZZ1AAA008 Confirmed. Ksx100.00 sent to BEN TESTER 0798765432 on 1/12/26 at '
          '8:00 AM. Transaction cost, Ksx0.00.');
      expect(r, isNot(isA<ParseSuccess>()));
    });

    test('Fuliza repayment with KES reads', () {
      final r = FulizaParser.parse('TZZ1AAA009 Confirmed. KES 100.00 from your M-PESA has been used to fully pay '
          'your outstanding Fuliza M-PESA. Available Fuliza M-PESA limit is KES 500.00.');
      expect(r, isA<FulizaRepayment>());
      expect((r as FulizaRepayment).amountCents, 10000);
    });

    test('upper-case word with a space, and lower-case kes', () {
      expect(_ok('TZZ1AAA010 Confirmed. KSH 60.00 paid to TEST SHOP. on 1/12/26 at 9:05 AM.'
              'New M-PESA balance is KSH 1,000.00. Transaction cost, KSH 0.00.')
          .amountCents, 6000);
      expect(_ok('TZZ1AAA011 Confirmed. kes70.00 paid to TEST SHOP. on 1/12/26 at 9:05 AM.'
              'New M-PESA balance is kes1,000.00. Transaction cost, kes0.00.')
          .amountCents, 7000);
    });

    test('two spaces between the word and the amount are refused', () {
      final r = SmsParser.parse('TZZ1AAA012 Confirmed. KSH  60.00 paid to TEST SHOP. on 1/12/26 at 9:05 AM.'
          'Transaction cost, KSH0.00.');
      expect(r, isNot(isA<ParseSuccess>()));
    });
  });
}

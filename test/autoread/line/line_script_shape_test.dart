@Tags(['autoread'])
library;

// 0.2.3 H1: the emulator script (tool/line_test/run.py) builds its made-up waiting item itself. This pins that the REAL
// codec reads that shape back as an Ask first item with the category the script offers, so the script's seeded entries are
// the kind a Yes tap leaves. Skipped when no python is on the PATH.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mmogo/autoread/data/pending_items_store.dart';
import 'package:mmogo/autoread/data/queued_yes.dart';
import 'package:mmogo/autoread/logic/airtime_auto.dart' show isAutoRecordEligible;
import 'package:mmogo/autoread/model/waiting_item.dart';
import 'package:mmogo/autoread/rules/rule_model.dart';
import 'package:mmogo/domain/parsing/parsed_sms_fields.dart';

void main() {
  test('the script\'s item JSON decodes to an Ask first waiting item the Yes import would pick', () async {
    ProcessResult r;
    try {
      r = await Process.run('python', ['tool/line_test/run.py', '--print-item']);
    } on ProcessException {
      markTestSkipped('no python on the PATH');
      return;
    }
    expect(r.exitCode, 0);
    final item = decodePendingItem((r.stdout as String).trim());
    expect(item, isNotNull);
    expect(isValidHeldId(item!.id), isTrue);
    expect(item.kind, WaitingKind.waitingCategory);
    expect(item.parsed!.sourceType, SmsSourceType.sendMoney);
    expect(item.parsed!.code, 'LNEA001');
    expect(item.hint!.level, RuleLevel.askFirst);
    expect(item.hint!.suggested, [4]);
    final plan = pickQueuedYes(
      items: [item],
      marks: {item.id: DateTime.now().subtract(const Duration(seconds: 5))},
      undoneCodes: const {},
      now: DateTime.now(),
    );
    expect(plan.picks, hasLength(1));
    expect(plan.picks.single.categoryId, 4);
    expect(plan.drop, isEmpty);
  });

  test('H3: the airtime item of the script JSON decodes to a parsed airtime item (For myself, no hint) the airtime auto-record picks', () async {
    ProcessResult r;
    try {
      r = await Process.run('python', ['tool/line_test/run.py', '--print-airtime-item']);
    } on ProcessException {
      markTestSkipped('no python on the PATH');
      return;
    }
    expect(r.exitCode, 0);
    final item = decodePendingItem((r.stdout as String).trim());
    expect(item, isNotNull);
    expect(isValidHeldId(item!.id), isTrue);
    expect(item.kind, WaitingKind.waitingCategory);
    expect(item.parsed!.sourceType, SmsSourceType.airtime);
    expect(item.parsed!.airtimeOther, isFalse);
    expect(item.parsed!.code, 'LNEHA001');
    expect(item.hint, isNull);
    expect(isAutoRecordEligible(item, myselfOn: true, otherOn: false), isTrue);
    expect(isAutoRecordEligible(item, myselfOn: false, otherOn: true), isFalse);
  });
}

/// §AUTOREAD.LEVELS.HARD_RULE_CONFIRM: the question before a person is put on Auto-record (mock dialog
/// "hard", from the level sheet and the offer card). Two bodies: no ceiling, or with a ceiling.
/// Shown only for a NEW Auto-record, never when only the ceiling changes (the caller decides).
library;

import 'package:flutter/material.dart';

import 'hard_rule_copy.dart';
import 'levels_copy.dart' show kLevelSheetCancel;

/// Asks "Auto-record {name}?". True only when the user taps Turn on; Cancel, scrim and Back give false.
Future<bool> showHardRuleConfirm(BuildContext context,
    {required String name, required String category, int? ceilingCents, bool paybill = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (_) => HardRuleConfirmDialog(name: name, category: category, ceilingCents: ceilingCents, paybill: paybill),
  );
  return r ?? false;
}

class HardRuleConfirmDialog extends StatelessWidget {
  const HardRuleConfirmDialog(
      {super.key, required this.name, required this.category, this.ceilingCents, this.paybill = false});
  final String name;

  /// 0.2.3 H3: a Paybill person (business + this account): the words say "for this account" and never show the account.
  final bool paybill;
  final String category;
  final int? ceilingCents;

  @override
  Widget build(BuildContext context) {
    const minSize = Size(64, 44);
    final c = ceilingCents;
    final biz = paybillBusinessOf(name);
    return AlertDialog(
      title: Text(paybill ? hardConfirmTitlePaybill(biz) : hardConfirmTitle(name), key: const Key('hardConfirmTitle')),
      content: SingleChildScrollView(
        child: Text(
          paybill
              ? (c == null ? hardConfirmBodyPaybill(biz, category) : hardConfirmBodyPaybillCeiling(biz, category, c))
              : (c == null ? hardConfirmBodyNoCeiling(name, category) : hardConfirmBodyCeiling(name, category, c)),
          key: const Key('hardConfirmBody'),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('hardConfirmCancel'),
          style: TextButton.styleFrom(minimumSize: minSize),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text(kLevelSheetCancel),
        ),
        FilledButton(
          key: const Key('hardConfirmOk'),
          style: FilledButton.styleFrom(minimumSize: minSize),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text(kHardConfirmTurnOn),
        ),
      ],
    );
  }
}

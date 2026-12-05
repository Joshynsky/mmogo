import 'package:flutter/material.dart';

import '../../../autoread/rules/receiver_key.dart';
import '../../../autoread/rules/rule_model.dart' show ReceiverType;
import '../../../autoread/ui/levels/level_sheet_open.dart'
    show openLevelSheetFor;
import '../../../autoread/ui/levels/levels_deps.dart';
import '../../../data/db/analytics_dao.dart';

/// §ANALYTICS.EDIT_RULE — F7 (0.2.3): the edit sheet's Rule button. Rule is for Send Money, Paybill, Buy
/// Goods and Pochi rows (a Send Money row that Fuliza helped pay for is still a Send Money row). It shows
/// only while "Record receiver details" is on, only when the rule store is wired in, and only when the row's
/// SAVED details give a person key (a Send Money row with no phone has none). It opens the existing person
/// sheet (the one "Set up a recipient" opens) for that person; it ignores edits not saved yet.

/// The receiver kind of a row's source type, or null for the types that never hold a rule (Cash,
/// Withdrawal, Airtime).
ReceiverType? editRuleReceiverType(String sourceType) => switch (sourceType) {
  'SEND_MONEY' => ReceiverType.sendMoney,
  'PAYBILL' => ReceiverType.payBill,
  'BUY_GOODS' => ReceiverType.buyGoods,
  'POCHI_LA_BIASHARA' => ReceiverType.pochi,
  _ => null,
};

/// Who the Rule button is about: the rule type, the key the rule is stored under, the saved name.
typedef EditRuleTarget = ({ReceiverType type, String key, String name});

/// The Rule target of [tx] (its saved values), or null when there is no Rule button for it.
/// [pochiPerson] decides whether a Pochi name is a rule person (default: [isPochiPerson]).
Future<EditRuleTarget?> editRuleTarget(
  AnalyticsTransactionRow tx, {
  required bool detailsOn,
  Future<bool> Function(String name)? pochiPerson,
}) async {
  final type = editRuleReceiverType(tx.sourceType);
  if (type == null || !detailsOn) return null;
  final label = tx.counterpartyLabel?.trim();
  var pochi = false;
  if (type == ReceiverType.pochi && label != null && label.isNotEmpty) {
    pochi = await (pochiPerson ?? isPochiPerson)(label);
  }
  final key = receiverKey(
    type,
    phone: tx.counterpartyPhone,
    business: label,
    account: tx.paybillAccountNumber,
    shopName: label,
    name: label,
    pochiRemembered: pochi,
  );
  if (key == null) return null;
  return (
    type: type,
    key: key,
    name: label == null || label.isEmpty ? tx.displayName : label,
  );
}

/// What the edit sheet uses for its Rule button. A hook file (see `kAutoReadHookFiles`): the only place the
/// edit sheet reaches the rules. [deps] null = the app's one ([LevelsDeps.instance]); none wired (the standard
/// build, or tests that do not need it) = no Rule button. [pochiPerson] is for tests (null = recipient memory).
class EditRuleHook {
  const EditRuleHook({this.deps, this.pochiPerson});

  final LevelsDeps? deps;
  final Future<bool> Function(String name)? pochiPerson;

  LevelsDeps? get _deps => deps ?? LevelsDeps.instance;

  /// The Rule target of [tx], or null (no rules wired, or none of [editRuleTarget]'s conditions hold).
  Future<EditRuleTarget?> target(
    AnalyticsTransactionRow tx, {
    required bool detailsOn,
  }) async => _deps == null
      ? null
      : editRuleTarget(tx, detailsOn: detailsOn, pochiPerson: pochiPerson);

  /// Opens the person sheet for [t] over the edit sheet, with the "future payments, not this entry" line.
  /// Back closes it and the edit sheet is still there, edits kept.
  Future<void> open(BuildContext context, EditRuleTarget t) async {
    final d = _deps;
    if (d == null) return;
    await openLevelSheetFor(context, d, t.type, t.key, t.name, fromEdit: true);
  }
}

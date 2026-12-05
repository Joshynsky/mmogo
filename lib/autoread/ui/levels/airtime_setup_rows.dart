/// §AUTOREAD.LEVELS.AIRTIME_SETUP_ROWS: what the Set up sheet lists when the A chip is chosen (0.2.3 item 7,
/// PM-signed mock mk-air-layout): the one-line hint, then "For myself" and "For another number", each with the
/// Auto-record tag when set and "not set up" when not. A tap opens the airtime rule sheet. No search match
/// is applied to these rows (they have no name to search; the people list is what the search filters). "All" in
/// the sheet never lists them (PM Q6).
library;

import 'package:flutter/material.dart';

import '../../../ui/theme/app_colors.dart';
import '../../../ui/widgets/tap_target.dart' show kMinTapTarget;
import '../../logic/airtime_auto.dart';
import 'airtime_kinds.dart';
import 'hard_rule_copy.dart';
import 'setup_row.dart' show SetupLevelTag;
import '../../rules/rule_model.dart' show RuleLevel;

/// The hint line under the chips for the A chip.
class AirtimeSetupHint extends StatelessWidget {
  const AirtimeSetupHint({super.key});

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 6),
      child: Text(kAirtimeSetUpHint,
          key: const Key('setupAirtimeHint'), style: TextStyle(fontSize: 13, height: 1.35, color: p.mutedInk)),
    );
  }
}

/// One airtime kind in the Set up sheet.
class AirtimeSetupRow extends StatelessWidget {
  const AirtimeSetupRow({super.key, required this.kind, required this.set, required this.onTap});
  final AirtimeKind kind;
  final bool set;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final line = set ? kAirtimeIdentity : '$kAirtimeIdentity · $kAirtimeNotSetUp';
    return Semantics(
      button: true,
      label: airtimeSetupRowSpoken(kind, set: set, autoRecordName: kHardLevelAutoRecord),
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: kMinTapTarget + 12),
          padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 14, 10),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(kind.label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.ink)),
                const SizedBox(height: 2),
                Text(line, key: const Key('airtimeSetupLine'), style: TextStyle(fontSize: 12.5, height: 1.35, color: p.mutedInk)),
              ]),
            ),
            if (set) ...[const SizedBox(width: 8), const SetupLevelTag(level: RuleLevel.autoRecord)],
          ]),
        ),
      ),
    );
  }
}

/// The two rows as sliver children (hint first). [controller] is listened to, so a switch shows at once.
class AirtimeSetupList extends StatelessWidget {
  const AirtimeSetupList({super.key, required this.controller, required this.onPick});
  final AirtimeAutoController controller;
  final ValueChanged<AirtimeKind> onPick;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const AirtimeSetupHint(),
        for (final k in kAirtimeKinds) ...[
          Divider(height: 1, thickness: 1, color: p.line),
          AirtimeSetupRow(
            key: Key('setupAirRow.${k.id}'),
            kind: k,
            set: airtimeKindSet(controller, k),
            onTap: () => onPick(k),
          ),
        ],
      ]),
    );
  }
}

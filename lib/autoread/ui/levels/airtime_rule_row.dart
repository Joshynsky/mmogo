/// §AUTOREAD.LEVELS.AIRTIME_RULE_ROW: a SET airtime kind as a row inside the Auto-record group of the main
/// "Suggest and auto-record" page (0.2.3 item 7, PM-signed mock mk-air-layout: after the people, with the phone
/// tile the old switch had; an unset kind draws no row). The whole row is one button with a chevron; it opens the
/// airtime rule sheet. While "Pause all Auto-record" is on the row says so ([kHardRowPaused]): the item then waits
/// in To categorize as it does with the switch off.
library;

import 'package:flutter/material.dart';

import '../../../ui/theme/app_colors.dart';
import '../../../ui/widgets/tap_target.dart' show kMinTapTarget;
import 'airtime_kinds.dart';
import 'hard_rule_copy.dart';

class AirtimeRuleRow extends StatelessWidget {
  const AirtimeRuleRow({super.key, required this.kind, required this.onTap, this.paused = false});
  final AirtimeKind kind;
  final VoidCallback onTap;

  /// "Pause all Auto-record" is on.
  final bool paused;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final line = paused ? kHardRowPaused : kAirtimeRowLine;
    return Semantics(
      button: true,
      label: '${kind.label}, $kAirtimeIdentity, $kHardLevelAutoRecord, $line',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        key: Key('airtimeRow.${kind.id}'),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: kMinTapTarget + 12),
          padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 8, 10),
          child: Row(children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: p.tint, borderRadius: BorderRadius.circular(10)),
              child: Icon(Icons.phone_android_outlined, size: 20, color: p.tintInk),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(kind.label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.ink)),
                const SizedBox(height: 2),
                Text(kAirtimeIdentity,
                    key: const Key('airtimeRowDetail'), style: TextStyle(fontSize: 12.5, height: 1.35, color: p.mutedInk)),
                Text(line,
                    key: Key(paused ? 'airtimeRowPaused' : 'airtimeRowLine'),
                    style: TextStyle(fontSize: 13, height: 1.35, fontWeight: FontWeight.w700, color: p.softInk)),
              ]),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, size: 22, color: p.mutedInk),
          ]),
        ),
      ),
    );
  }
}

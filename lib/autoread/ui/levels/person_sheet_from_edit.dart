/// §AUTOREAD.LEVELS.PERSON_SHEET_FROM_EDIT: 0.2.3 F7. The tinted info line at the top of the person sheet
/// when it was opened from the edit sheet's Rule button: "Applies to {name}'s future payments, not this
/// entry." Tinted box, info icon, text follows the app's text scale. WORDING-DRAFT (hard_rule_copy.dart).
library;

import 'package:flutter/material.dart';

import '../../../ui/theme/app_colors.dart';
import 'hard_rule_copy.dart';

class PersonFromEditLine extends StatelessWidget {
  const PersonFromEditLine({super.key, required this.name});
  final String name;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final text = hardAppliesToFuture(name);
    return Semantics(
      container: true,
      label: text,
      excludeSemantics: true,
      child: Container(
        key: const Key('personFromEditLine'),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(color: p.tint, borderRadius: BorderRadius.circular(14)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(Icons.info_outline_rounded, size: 18, color: p.tintInk),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text, style: TextStyle(fontSize: 13.5, height: 1.4, color: p.tintInk)),
            ),
          ],
        ),
      ),
    );
  }
}

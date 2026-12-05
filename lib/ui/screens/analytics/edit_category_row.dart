import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../widgets/tap_target.dart';
import 'edit_rows.dart' show editRowsStacked;
import 'sheet_parts.dart';

/// §ANALYTICS.EDIT_CATEGORY_ROW — F7 (0.2.3): the Category block of the edit sheet. The label, then ONE
/// line: the `Category: <name>` chip, `Change`, and (when [onRule] is given) `Rule`. The chip is the only
/// flexible item and ends in "..." first; Change and Rule are 44 dp tall and never shrink. At large text
/// (over 125%) or on a very narrow sheet the line may wrap: the chip alone on line 1, Change + Rule on line 2.

/// SIGNED (PM 04-12-2026) (F7): the Rule button's word (PM signed plain "Rule" with the mock, 02-12-2026).
const String kEditRuleLabel = 'Rule';

/// Below this width the chip and both buttons cannot share a line (chip keeps room for ~5.5 em).
const double _kOneLineMinWidth = 250;

class EditCategoryRow extends StatelessWidget {
  const EditCategoryRow({super.key, required this.palette, required this.name, required this.onChange, this.onRule});

  final AppPalette palette;
  final String name;
  final VoidCallback onChange;

  /// Null = no Rule button (the types and conditions are decided by the sheet).
  final VoidCallback? onRule;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(color: p.primary, borderRadius: const BorderRadius.all(Radius.circular(999))),
      child: Text(
        'Category: $name',
        key: const Key('editClassificationChosen'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.onPrimary),
      ),
    );
    Widget button(Key key, String text, VoidCallback onTap) => TextButton(
      key: key,
      onPressed: onTap,
      style: TextButton.styleFrom(
        minimumSize: const Size(kMinTapTarget, kMinTapTarget),
        padding: const EdgeInsets.symmetric(horizontal: 10),
      ),
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        style: TextStyle(fontWeight: FontWeight.w700, color: p.primary),
      ),
    );
    final change = button(const Key('editChooseClassificationButton'), 'Change', onChange);
    final rule = onRule == null ? null : button(const Key('editRuleButton'), kEditRuleLabel, onRule!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        analyticsFieldLabel(p, 'Category'),
        const SizedBox(height: 4),
        LayoutBuilder(
          builder: (context, c) {
            final wrap = editRowsStacked(context) || c.maxWidth < _kOneLineMinWidth;
            if (wrap) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  chip,
                  Row(mainAxisSize: MainAxisSize.min, children: [change, ?rule]),
                ],
              );
            }
            return Row(
              children: [
                Flexible(child: chip),
                const SizedBox(width: 6),
                change,
                ?rule,
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Row 17: an airtime row's category is read-only (set by the message), with its note and no Change or Rule.
class EditAirtimeCategory extends StatelessWidget {
  const EditAirtimeCategory({super.key, required this.palette, required this.name});

  final AppPalette palette;
  final String name;

  /// SIGNED (PM 04-12-2026) (row 17): the note under the read-only category of an airtime row.
  static const String note = 'Set when the airtime was read. It cannot be changed.';

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Flexible(child: analyticsFieldLabel(p, 'Category')),
            const SizedBox(width: 4),
            Icon(Icons.lock_outline_rounded, size: 13, color: p.mutedInk, semanticLabel: 'locked'),
          ],
        ),
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: analyticsFieldBox(p),
          child: Semantics(
            label: 'Category: $name. $note',
            excludeSemantics: true,
            child: Text(
              name,
              key: const Key('editClassificationReadOnly'),
              style: TextStyle(fontSize: 13, color: p.softInk),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          note,
          key: const Key('editClassificationReadOnlyNote'),
          style: TextStyle(fontSize: 11.5, height: 1.4, color: p.mutedInk),
        ),
      ],
    );
  }
}

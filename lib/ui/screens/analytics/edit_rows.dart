import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/analytics/analytics_period.dart';
import '../../theme/app_colors.dart';
import '../../widgets/ksh_input_formatter.dart';
import '../../widgets/tabular.dart';
import '../../widgets/tap_target.dart';
import 'format.dart';
import 'sheet_parts.dart';

/// §ANALYTICS.EDIT_ROWS — F7 (0.2.3, mock mk-edit-sheet): the compact rows of the edit sheet. One bordered
/// block; every row is at least 44 dp: label at the start, value after it. A pencil marks a row you can
/// edit (the row IS the field: tapping it focuses it, so the value is typed in place), a padlock marks a
/// row read from the M-Pesa message (not tappable). At large text (over 125%) the label sits above the value.
String fmtEditDateTime(DateTime d, DateTime now) {
  final time = analyticsHhmm(d);
  if (sameDay(d, now)) return 'Today, $time';
  return '${weekdayShort(d)}, ${fmtDayMonth(d)} ${d.year} · $time';
}

/// True when the text is scaled past 125%: rows stack (label above value).
bool editRowsStacked(BuildContext context) => MediaQuery.textScalerOf(context).scale(10) / 10 > 1.25;

class EditRowsBlock extends StatelessWidget {
  const EditRowsBlock({super.key, required this.palette, required this.rows});

  final AppPalette palette;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: p.line, width: 1.5),
        borderRadius: const BorderRadius.all(Radius.circular(12)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < rows.length; i++) ...[if (i > 0) Divider(height: 1, color: p.line), rows[i]],
        ],
      ),
    );
  }
}

/// The shared row layout: [label] and [value] side by side (or stacked at large text), [end] after them.
class _RowFrame extends StatelessWidget {
  const _RowFrame({required this.label, required this.value, this.end});

  final Widget label;
  final Widget value;
  final List<Widget>? end;

  @override
  Widget build(BuildContext context) {
    final tail = end ?? const <Widget>[];
    final stacked = editRowsStacked(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: kMinTapTarget),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        child: stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  label,
                  Row(children: [Expanded(child: value), ...tail]),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(flex: 4, child: label),
                  const SizedBox(width: 8),
                  Expanded(flex: 6, child: value),
                  ...tail,
                ],
              ),
      ),
    );
  }
}

Widget _label(AppPalette p, String text, {bool locked = false}) => Row(
  children: [
    Flexible(child: analyticsFieldLabel(p, text)),
    if (locked) ...[
      const SizedBox(width: 4),
      Icon(Icons.lock_outline_rounded, size: 13, color: p.mutedInk, semanticLabel: 'locked'),
    ],
  ],
);

/// A message-owned row: padlock after the label, the value in soft ink, no tap. An optional [trailing]
/// (the Copy button) sits at the end.
class EditLockedRow extends StatelessWidget {
  const EditLockedRow({
    super.key,
    required this.palette,
    required this.label,
    required this.text,
    this.valueKey,
    this.trailing,
  });

  final AppPalette palette;
  final String label;
  final String text;
  final Key? valueKey;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return _RowFrame(
      label: _label(p, label, locked: true),
      value: Semantics(
        label: '$text, from the M‑Pesa message, cannot be changed',
        excludeSemantics: true,
        child: Text(
          text,
          key: valueKey,
          style: TextStyle(fontSize: 13, fontFeatures: tabularFigures, color: p.softInk),
        ),
      ),
      end: [?trailing],
    );
  }
}

/// A row you can type in. The row is the field (borderless; pencil at the end); tapping anywhere on it
/// focuses the field. [errorText] shows under the value. [trailing] is the Copy button while it shows.
/// [onChanged] (when given) is called on every edit so the sheet can redraw (live errors, Save state).
class EditFieldRow extends StatefulWidget {
  const EditFieldRow({
    super.key,
    required this.palette,
    required this.label,
    required this.controller,
    required this.fieldKey,
    this.keyboard,
    this.onChanged,
    this.money = false,
    this.digitsOnly = false,
    this.maxLength,
    this.errorText,
    this.trailing,
  });

  final AppPalette palette;
  final String label;
  final TextEditingController controller;
  final Key fieldKey;
  final TextInputType? keyboard;
  final VoidCallback? onChanged;
  final bool money;
  final bool digitsOnly;
  final int? maxLength;
  final String? errorText;
  final Widget? trailing;

  @override
  State<EditFieldRow> createState() => _EditFieldRowState();
}

class _EditFieldRowState extends State<EditFieldRow> {
  final FocusNode _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    OutlineInputBorder border(Color c) => OutlineInputBorder(
      borderRadius: const BorderRadius.all(Radius.circular(8)),
      borderSide: BorderSide(color: c, width: 1.5),
    );
    const none = OutlineInputBorder(borderSide: BorderSide.none);
    final field = TextField(
      key: widget.fieldKey,
      controller: widget.controller,
      focusNode: _focus,
      keyboardType: widget.keyboard,
      maxLength: widget.maxLength,
      buildCounter: widget.maxLength == null
          ? null
          : (_, {required currentLength, required isFocused, maxLength}) => null,
      inputFormatters: widget.money
          ? const [KshInputFormatter()]
          : widget.digitsOnly
          ? [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(widget.maxLength ?? 20)]
          : null,
      cursorColor: p.primary,
      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.ink),
      decoration: InputDecoration(
        errorText: widget.errorText,
        errorMaxLines: 3,
        errorStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.diffUp),
        errorBorder: border(p.diffUp),
        focusedErrorBorder: border(p.diffUp),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        enabledBorder: none,
        disabledBorder: none,
        focusedBorder: border(p.primary),
        border: none,
      ),
      onChanged: widget.onChanged == null ? null : (_) => widget.onChanged!(),
    );
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: _focus.requestFocus,
      child: _RowFrame(
        label: _label(p, widget.label),
        value: Semantics(label: widget.label, child: field),
        end: [
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Icon(Icons.edit_outlined, size: 16, color: p.primary),
            ),
          ),
          ?widget.trailing,
        ],
      ),
    );
  }
}

/// The Date & time row of a hand-added row: the whole row opens the date and time pickers.
class EditDateRow extends StatelessWidget {
  const EditDateRow({super.key, required this.palette, required this.text, required this.onTap});

  final AppPalette palette;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Semantics(
      button: true,
      label: 'Date & time, $text. Change',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        key: const Key('editDateTimeChangeLink'),
        onTap: onTap,
        child: _RowFrame(
          label: _label(p, 'Date & time'),
          value: Text(
            text,
            key: const Key('editDateTimeText'),
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.ink),
          ),
          end: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Icon(Icons.edit_outlined, size: 16, color: p.primary),
            ),
          ],
        ),
      ),
    );
  }
}

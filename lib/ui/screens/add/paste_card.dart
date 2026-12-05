import 'package:flutter/material.dart';

import '../../../domain/parsing/name_only_fields.dart';
import '../../../domain/parsing/parse_result.dart';
import '../../../domain/parsing/parsed_sms_fields.dart';
import '../../../domain/parsing/sms_parser.dart';
import '../../copy/privacy_copy.dart';
import '../../theme/app_colors.dart';
import '../../widgets/error_notes.dart';

/// §ADD.PASTE — the paste-first card: a "Paste M-Pesa SMS" card that leads the M-Pesa form, a bottom sheet
/// with a paste box and "Fill it in" (using the EXISTING [SmsParser] — no
/// new parsing logic), and, once a parse has filled the form, a "Filled in
/// from your SMS. Check it below." strip with "Start over" in its place.
///
/// A parse failure shows INLINE in the sheet (`_PasteSheet`'s own `_error`
/// state) — this replaces the old dialog-based error
/// (`mpesa_tab_body.dart`'s `_showParseErrorDialog`, now retired with that
/// file).
class PasteCard extends StatelessWidget {
  const PasteCard({
    super.key,
    required this.filled,
    required this.onParsed,
    required this.onNameOnly,
    required this.onStartOver,
    this.tourKey,
  });

  final bool filled;

  /// Fired once a paste is successfully parsed — the shell applies every
  /// field (D1/D2/D3/D4 in the old `mpesa_tab_body.dart`, now this
  /// screen's own rules) and sets `filled = true`.
  final ValueChanged<ParsedSmsFields> onParsed;

  /// 0.1.2 S8c-2: fired once a NAME-ONLY message is parsed (no type yet). The
  /// paste sheet has already closed; the screen fills the type-independent
  /// fields, looks the name up and (0.2.3 F3) fills it as Pochi on a miss.
  final ValueChanged<NameOnlyFields> onNameOnly;

  /// D2 — clears the whole form back to manual entry with the Type pills
  /// selectable again.
  final VoidCallback onStartOver;

  /// Lets Add's coach tour spotlight the card.
  final GlobalKey? tourKey;

  Future<void> _openSheet(BuildContext context) async {
    final result = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const _PasteSheet(),
    );
    if (result is ParsedSmsFields) {
      onParsed(result);
    } else if (result is NameOnlyFields) {
      onNameOnly(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    if (filled) {
      return Container(
        key: const Key('addFilledStrip'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: palette.tint, borderRadius: BorderRadius.circular(14)),
        child: Row(
          children: [
            Icon(Icons.check_circle, size: 18, color: palette.tintInk),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Filled in from your SMS. Check it below.',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: palette.tintInk),
              ),
            ),
            TextButton(
              key: const Key('addStartOverButton'),
              onPressed: onStartOver,
              style: TextButton.styleFrom(foregroundColor: palette.tintInk),
              child: const Text('Start over', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      );
    }
    final button = Material(
      color: palette.tint,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        key: const Key('addPasteButton'),
        borderRadius: BorderRadius.circular(18),
        onTap: () => _openSheet(context),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 21,
                backgroundColor: palette.primary,
                child: Icon(Icons.sms_outlined, color: palette.onPrimary, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Parse M\u2011Pesa message',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: palette.tintInk),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'We fill everything in. You check it before it’s saved.',
                      style: TextStyle(fontSize: 12, color: palette.tintInk.withValues(alpha: 0.85)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return KeyedSubtree(key: tourKey, child: button);
  }
}

/// The "Paste the M-Pesa SMS" bottom sheet — a paste textarea, an inline
/// error on a failed parse (never a dialog), and "Fill it in".
class _PasteSheet extends StatefulWidget {
  const _PasteSheet();

  @override
  State<_PasteSheet> createState() => _PasteSheetState();
}

class _PasteSheetState extends State<_PasteSheet> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    // 0.2.3 F3: parseForPaste keeps a name-only message as ParseNeedsType so the
    // screen can apply a remembered answer, else fill it as Pochi (Change stays).
    final result = SmsParser.parseForPaste(_controller.text);
    switch (result) {
      case ParseSuccess(:final fields):
        Navigator.of(context).pop(fields);
      case ParseError(:final reason):
        // Covers ParseTooLong too (a ParseError subtype): both stay in the
        // sheet, as a light-red box, and fill nothing.
        setState(() => _error = reason);
      case ParseNeedsType(:final fields):
        // S8c-2 (NO4): the paste sheet closes for a name-only message; the
        // screen then fills the form AFTER this sheet is gone (0.2.3 F3: as
        // Pochi unless a remembered answer says otherwise).
        Navigator.of(context).pop(fields);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final border = OutlineInputBorder(borderSide: BorderSide(color: palette.line));
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Container(
          decoration: BoxDecoration(
            color: palette.card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Parse the M\u2011Pesa message',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: palette.ink),
              ),
              const SizedBox(height: 4),
              Text(kIndependenceShort, style: TextStyle(fontSize: 12, color: palette.mutedInk)),
              const SizedBox(height: 10),
              TextField(
                key: const Key('addPasteTextField'),
                controller: _controller,
                maxLines: 6,
                style: TextStyle(color: palette.ink),
                cursorColor: palette.primary,
                // A stale "couldn't recognize" error goes as soon as the text changes.
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Long-press here and paste the whole confirmation message',
                  hintStyle: TextStyle(color: palette.mutedInk),
                  border: border,
                  enabledBorder: border,
                  focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: palette.primary, width: 1.5)),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: KeyedSubtree(key: const Key('addPasteError'), child: ErrorBox(_error!)),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('addPasteCancelButton'),
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.ink,
                        side: BorderSide(color: palette.line),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      key: const Key('addPasteSubmitButton'),
                      onPressed: _submit,
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.primary,
                        foregroundColor: palette.onPrimary,
                      ),
                      child: const Text('Parse'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

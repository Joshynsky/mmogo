import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/format/source_types.dart';
import '../../theme/app_colors.dart';
import '../../widgets/tap_target.dart';
import 'copy_button.dart' show kCopiedLabel, kCopyLabel;

/// §ANALYTICS.EDIT_HEADER — F7 (0.2.3): the edit sheet's title row ("Edit transaction" + Delete) and the one
/// header line `Name · Type · Code`. The type word is a 44 dp button (opens "Type cannot be changed"); a
/// copy icon sits after the code and always shows (the code is not a receiver detail; PM-signed defaults).
class EditTitleRow extends StatelessWidget {
  const EditTitleRow({super.key, required this.palette, required this.onDelete});

  final AppPalette palette;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Row(
      children: [
        Expanded(
          child: Text(
            'Edit transaction',
            key: const Key('editTitle'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.ink),
          ),
        ),
        // Delete is unchanged: red icon + word, 48 high, and the screen shows the 8 s Undo.
        TextButton.icon(
          key: const Key('editDeleteButton'),
          onPressed: onDelete,
          icon: Icon(Icons.delete_outline_rounded, size: 18, color: p.diffUp),
          label: Text(
            'Delete',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: p.diffUp),
          ),
          style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
        ),
      ],
    );
  }
}

class EditHeaderLine extends StatelessWidget {
  const EditHeaderLine({
    super.key,
    required this.palette,
    required this.name,
    required this.sourceType,
    required this.code,
    required this.onTypeTap,
  });

  final AppPalette palette;
  final String name;
  final String sourceType;

  /// Null for Cash (it has no code).
  final String? code;
  final VoidCallback onTypeTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final base = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.mutedInk);
    final type = sourceTypeName(sourceType);
    final dot = Text(' · ', style: base);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: base.copyWith(color: p.softInk)),
        dot,
        TextButton(
          key: const Key('editTypeLabel'),
          onPressed: onTypeTap,
          style: TextButton.styleFrom(
            minimumSize: const Size(kMinTapTarget, kMinTapTarget),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          child: Semantics(
            label: 'Type: $type. Tap to see why it cannot be changed',
            excludeSemantics: true,
            child: Text(
              type,
              style: base.copyWith(
                decoration: TextDecoration.underline,
                decorationStyle: TextDecorationStyle.dotted,
                decorationColor: p.mutedInk,
              ),
            ),
          ),
        ),
        if (code != null) ...[
          dot,
          Text(code!, style: base),
          EditCopyIcon(palette: p, text: code!),
        ],
      ],
    );
  }
}

/// A 44 dp copy icon: copies [text]; shows a check for two seconds ("Copied" is spoken).
class EditCopyIcon extends StatefulWidget {
  const EditCopyIcon({super.key, required this.palette, required this.text});

  final AppPalette palette;
  final String text;

  @override
  State<EditCopyIcon> createState() => _EditCopyIconState();
}

class _EditCopyIconState extends State<EditCopyIcon> {
  bool _copied = false;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    if (!mounted) return;
    setState(() => _copied = true);
    _reset?.cancel();
    _reset = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    liveRegion: true,
    label: _copied ? '$kCopiedLabel: transaction code' : '$kCopyLabel transaction code',
    excludeSemantics: true,
    onTap: _copy,
    child: IconButton(
      key: const Key('copy-transaction code'),
      onPressed: _copy,
      constraints: const BoxConstraints(minWidth: kMinTapTarget, minHeight: kMinTapTarget),
      icon: Icon(_copied ? Icons.check : Icons.copy, size: 16, color: widget.palette.primary),
    ),
  );
}

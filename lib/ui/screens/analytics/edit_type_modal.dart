import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';

/// §ANALYTICS.EDIT_TYPE_MODAL — the "Type cannot be changed" box the type word in the edit sheet's header opens.
Future<void> showEditTypeModal(BuildContext context, AppPalette p) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    key: const Key('editTypeModal'),
    backgroundColor: p.card,
    title: Text(
      'Type cannot be changed',
      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.ink),
    ),
    content: Text(
      'The type cannot be changed. If it is wrong, delete this transaction and add it again.',
      style: TextStyle(fontSize: 13, color: p.softInk),
    ),
    actions: [
      TextButton(
        key: const Key('editTypeModalOk'),
        onPressed: () => Navigator.of(ctx).pop(),
        child: Text('OK', style: TextStyle(fontWeight: FontWeight.w700, color: p.primary)),
      ),
    ],
  ),
);

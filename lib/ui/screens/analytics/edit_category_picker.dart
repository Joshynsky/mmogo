import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../theme/app_colors.dart';
import '../../widgets/bottom_sheet_shell.dart';
import '../../widgets/flat_classification_picker.dart';
import '../../widgets/mpesa_classification_picker.dart';

/// §ANALYTICS.EDIT_CATEGORY_PICKER — the edit form's classification chooser: the real Add-flow pickers
/// (`MpesaClassificationPicker` locked to the row's type, or Cash's flat `FlatClassificationPicker`), both
/// painted with the edit sheet's palette.
class EditClassificationPickerSheet extends StatelessWidget {
  const EditClassificationPickerSheet({super.key, required this.db, required this.sourceType, required this.palette});

  final Database db;
  final String sourceType;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return BottomSheetShell(
      palette: p,
      children: [
        Text(
          'Choose a category',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.ink),
        ),
        sourceType == 'CASH'
            ? FlatClassificationPicker(
                db: db,
                palette: p,
                onClassificationSelected: (item) => Navigator.of(context).pop(item),
              )
            : MpesaClassificationPicker(
                db: db,
                palette: p,
                groupCode: sourceType,
                onClassificationSelected: (item) => Navigator.of(context).pop(item),
              ),
      ],
    );
  }
}

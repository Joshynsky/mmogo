import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';

/// §ANALYTICS.EDIT_SHEET_SHELL — F7 (0.2.3): the edit sheet's frame. Same card, corners and 16/16/22
/// padding as BottomSheetShell, but the body scrolls and the [footer] (Cancel / Save) is pinned under a
/// divider, so Save stays reachable at large text.
class EditSheetShell extends StatelessWidget {
  const EditSheetShell({super.key, required this.palette, required this.children, required this.footer});

  final AppPalette palette;
  final List<Widget> children;
  final Widget footer;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          boxShadow: const [BoxShadow(color: Color(0x2E000000), blurRadius: 30, offset: Offset(0, -8))],
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  key: const Key('editSheetBody'),
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 12), children[i]],
                    ],
                  ),
                ),
              ),
              Divider(height: 1, color: p.line),
              Padding(
                key: const Key('editSheetFooter'),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: footer,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// §AUTOREAD.LEVELS.AIRTIME_RULE_SHEET: the airtime kind's rule sheet (0.2.3 item 7, PM-signed mock mk-air-layout; the
/// look of the person sheet). Suggest and Ask first are greyed with the reason line (airtime is always airtime);
/// only Auto-record applies. The category is fixed and locked (the kind decides it) and there is no limit field
/// (PM Q4: no limit for airtime). NOT SET: tap Auto-record, then Save. SET: "Turn off Auto-record" (no "Are you
/// sure?", PM Q5) and Save. Both go through the old switch's own callback ([setAirtimeKind]) so storage and ingest
/// are unchanged, and both say the app's existing on / off notice. Words are in airtime_kinds.dart (WORDING-DRAFT).
library;

import 'package:flutter/material.dart';

import '../../../ui/theme/app_colors.dart';
import '../../../ui/widgets/pill_toast.dart';
import '../../logic/airtime_auto.dart';
import '../../rules/rule_model.dart';
import 'airtime_kinds.dart';
import 'hard_rule_copy.dart';
import 'person_sheet_parts.dart';
import 'person_sheet_rules.dart' show kPersonSheetHeightFactor;

/// Opens the rule sheet of [kind] over [context]; completes when it is closed.
Future<void> showAirtimeRuleSheet(BuildContext context, AirtimeAutoController controller, AirtimeKind kind) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => AirtimeRuleSheet(controller: controller, kind: kind),
  );
}

class AirtimeRuleSheet extends StatefulWidget {
  const AirtimeRuleSheet({super.key, required this.controller, required this.kind});
  final AirtimeAutoController controller;
  final AirtimeKind kind;

  @override
  State<AirtimeRuleSheet> createState() => _AirtimeRuleSheetState();
}

class _AirtimeRuleSheetState extends State<AirtimeRuleSheet> {
  bool _picked = false;
  bool _busy = false;

  bool get _set => airtimeKindSet(widget.controller, widget.kind);

  Future<void> _apply(bool on) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await setAirtimeKind(widget.controller, widget.kind, on);
    } catch (_) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    PillToast.show(airtimeKindToast(widget.kind, on));
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final mq = MediaQuery.of(context);
    final room = mq.size.height - mq.viewInsets.bottom - mq.padding.top;
    final height = (mq.size.height * kPersonSheetHeightFactor).clamp(0.0, room < 0 ? 0.0 : room);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final set = _set;
        final chosen = set || _picked;
        return Padding(
          padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
          child: Container(
            key: const Key('airtimeRuleSheet'),
            height: height,
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
              boxShadow: const [BoxShadow(color: Color(0x2E000000), blurRadius: 30, offset: Offset(0, -8))],
            ),
            child: SafeArea(
              top: false,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Center(
                  child: ExcludeSemantics(
                    child: Container(
                      margin: const EdgeInsets.only(top: 8, bottom: 4),
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(color: p.line, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(6, 0, 16, 4),
                  child: PersonSheetHeader(name: widget.kind.label, onBack: () => Navigator.of(context).maybePop()),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(10, 0, 16, 4),
                  child: Text(kAirtimeIdentity,
                      key: const Key('airtimeSheetIdentity'), style: TextStyle(fontSize: 13.5, color: p.softInk)),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    key: const Key('airtimeSheetBody'),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                      PersonLevelChoice(
                        selected: chosen ? RuleLevel.autoRecord : null,
                        autoAllowed: true,
                        onlyAuto: true,
                        reason: kAirtimeOnlyAuto,
                        onPick: _busy || set ? null : (_) => setState(() => _picked = true),
                      ),
                      const SizedBox(height: 12),
                      const PersonPaybillLine(key: Key('airtimeOnlyAutoLine'), text: kAirtimeOnlyAuto),
                      const SizedBox(height: 12),
                      PersonHowBox(
                        key: const Key('airtimeHow'),
                        title: kHardAutoHowTitle,
                        text: airtimeAutoHow(widget.kind),
                      ),
                      const SizedBox(height: 12),
                      _FixedCategory(name: widget.kind.categoryName),
                    ]),
                  ),
                ),
                Divider(height: 1, color: p.line),
                Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 16), child: _footer(p, set, chosen)),
              ]),
            ),
          ),
        );
      },
    );
  }

  Widget _footer(AppPalette p, bool set, bool chosen) {
    final save = FilledButton(
      key: const Key('airtimeSheetSave'),
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        shape: const StadiumBorder(),
        backgroundColor: p.primary,
        foregroundColor: p.onPrimary,
      ),
      // Set already: Save only closes (nothing changed). Not set: Save needs Auto-record ticked first.
      onPressed: _busy
          ? null
          : set
              ? () => Navigator.of(context).pop()
              : chosen
                  ? () => _apply(true)
                  : null,
      child: const Text(kHardSave, textAlign: TextAlign.center),
    );
    if (!set) return save;
    final off = OutlinedButton(
      key: const Key('airtimeSheetTurnOff'),
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), shape: const StadiumBorder()),
      onPressed: _busy ? null : () => _apply(false),
      child: const Text(kAirtimeTurnOff, textAlign: TextAlign.center),
    );
    if (personSheetStacked(context)) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        off,
        const SizedBox(height: 8),
        save,
      ]);
    }
    return Row(children: [
      Expanded(flex: 3, child: off),
      const SizedBox(width: 10),
      Expanded(flex: 2, child: save),
    ]);
  }
}

/// The category, fixed: the label, the kind's category with a lock, and the reason it cannot change.
class _FixedCategory extends StatelessWidget {
  const _FixedCategory({required this.name});
  final String name;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text(kHardCategoryLabel, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.ink)),
      const SizedBox(height: 6),
      Semantics(
        label: '$kHardCategoryLabel, $name, $kAirtimeCategoryFixed',
        excludeSemantics: true,
        child: Container(
          key: const Key('airtimeFixedCategory'),
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: p.line, width: 1.5),
          ),
          child: Row(children: [
            Icon(Icons.lock_outline, size: 16, color: p.softInk),
            const SizedBox(width: 8),
            Expanded(child: Text(name, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.softInk))),
          ]),
        ),
      ),
      const SizedBox(height: 4),
      Text(kAirtimeCategoryFixed, style: TextStyle(fontSize: 12.5, height: 1.35, color: p.mutedInk)),
    ]);
  }
}

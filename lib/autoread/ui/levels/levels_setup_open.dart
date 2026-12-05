/// §AUTOREAD.LEVELS.SETUP_OPEN: the bottom bar's "Set up" action (0.2.2 item 2 redesign, I2): opens the Set up
/// sheet (setup_sheet.dart) over the Remembered page's second tab with the app's Set up list
/// ([LevelsDeps.setup]). A row opens that person's sheet (openLevelSheetFor, with the chips picker and the row's
/// "{k} payments"); the Set up sheet waits for it, reads its list again and puts the focus back on the row. The
/// A chip (0.2.3 item 7) lists "For myself" and "For another number"; a tap opens the airtime rule sheet
/// (airtime_rule_sheet.dart) over the Set up sheet and the sheet waits for it. No Set up list = no action (the
/// bar hides its button).
library;

import 'package:flutter/widgets.dart';

import '../../logic/airtime_auto.dart';
import 'airtime_rule_sheet.dart';
import 'level_sheet_open.dart';
import 'levels_deps.dart';
import 'setup_sheet.dart';

/// The Set up action for [d] (null when there is no Set up list). [context] is the tab's.
Future<void> Function(BuildContext context, AirtimeAutoController airtime)? setUpActionFor(LevelsDeps d) {
  final source = d.setup;
  if (source == null) return null;
  return (context, airtime) => showSetupSheet(
        context,
        source: source,
        onPick: (r) => openLevelSheetFor(context, d, r.type, r.key, r.displayName, paymentCount: r.paymentCount),
        airtime: airtime,
        onAirtimePick: (kind) => showAirtimeRuleSheet(context, airtime, kind),
      );
}

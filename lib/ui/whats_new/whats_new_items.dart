import 'package:flutter/material.dart';

import '../../autoread/autoread_feature.dart';
import '../../autoread/ui/whats_new_autoread_copy.dart';
import '../copy/whats_new_pager_copy.dart';
import '../screens/settings/settings_targets.dart';

/// §UI.WHATSNEW.ITEMS — the items of the What's-new page and what each says (0.2.2: split out of
/// `whats_new_cards.dart`). A hook file (see `kAutoReadHookFiles`): the auto-read build's items
/// and lines are reached only inside `if (kAutoReadCompiled)`, so the standard build drops them.

/// A second "open this Settings area" button on an item (0.2.1 #10): its [target] id, its [label] and its [key].
class WhatsNewLink {
  const WhatsNewLink({required this.target, required this.label, required this.key});

  final String target;
  final String label;
  final Key key;
}

/// What one item says. [paragraphs] come first; the two route buttons and the
/// privacy emphasis are item extras.
class WhatsNewItem {
  const WhatsNewItem({
    required this.id,
    required this.title,
    required this.summary,
    required this.origin,
    this.paragraphs = const [],
    this.settingsTarget,
    this.extraLinks = const [],
    this.backupButton = false,
    this.boldFirst = false,
    this.group = WhatsNewGroup.headline,
  });

  final String id;
  final String title;
  final String summary;

  /// The tag line: [kWhatsNewTagNew].
  final String origin;
  final List<String> paragraphs;

  /// The Settings area the "Open in Settings" button opens and outlines (null: no button).
  final String? settingsTarget;

  /// More Settings buttons, after the first one.
  final List<WhatsNewLink> extraLinks;
  final bool backupButton;

  /// The first paragraph is the signed Privacy sentence: shown in the ink colour, bold.
  final bool boldFirst;

  /// Where the page puts the item: always shown, in the "More changes" fold, or last (Privacy).
  final WhatsNewGroup group;
}

/// The three places an item can sit on the page.
enum WhatsNewGroup { headline, more, last }

/// A "More changes" row: its own words only, one paragraph, no button.
WhatsNewItem _more(String id, String title, String summary, List<String> paragraphs) =>
    WhatsNewItem(id: id, origin: kWhatsNewTagNew, title: title, summary: summary, paragraphs: paragraphs, group: WhatsNewGroup.more);

/// The page's items for this build (PM-signed draft, 26-11-2026; order changed by the PM 27-11-2026: Auto-record items first, then search, regroup, black, backups, ocean; the five
/// shared items, then (auto-read only) the four Auto-record items, the "More changes" fold, and
/// Privacy last.
List<WhatsNewItem> whatsNewItems() => [
  if (kAutoReadCompiled) ...const [
    WhatsNewItem(
      id: 'alerts',
      origin: kWhatsNewTagNew,
      title: kWhatsNewAlertsTitle,
      summary: kWhatsNewAlertsSummary,
      paragraphs: [kWhatsNewAlertsBody],
    ),
    WhatsNewItem(
      id: 'background',
      origin: kWhatsNewTagNew,
      title: kWhatsNewBackgroundTitle,
      summary: kWhatsNewBackgroundSummary,
      paragraphs: [kWhatsNewBackgroundBody],
    ),
  ],
  const WhatsNewItem(
    id: 'ksh',
    origin: kWhatsNewTagNew,
    title: kWhatsNewKshTitle,
    summary: kWhatsNewKshSummary,
    paragraphs: [kWhatsNewKshBody],
  ),
  const WhatsNewItem(
    id: 'pochi',
    origin: kWhatsNewTagNew,
    title: kWhatsNewPochiTitle,
    summary: kWhatsNewPochiSummary,
    paragraphs: [kWhatsNewPochiBody],
  ),
  if (kAutoReadCompiled)
    const WhatsNewItem(
      id: 'airtime',
      origin: kWhatsNewTagNew,
      title: kWhatsNewAirtimeTitle,
      summary: kWhatsNewAirtimeSummary,
      paragraphs: [kWhatsNewAirtimeBody],
      settingsTarget: kSettingsTargetRemembered,
    ),
  // More changes (fold).
  if (kAutoReadCompiled) ...[
    _more('last7', kWhatsNewLast7Title, kWhatsNewLast7Body, [kWhatsNewLast7Body]),
    _more('notnowalert', kWhatsNewNotNowAlertTitle, kWhatsNewNotNowAlertBody, [kWhatsNewNotNowAlertBody]),
    _more('alertdetails', kWhatsNewAlertDetailsTitle, kWhatsNewAlertDetailsBody, [kWhatsNewAlertDetailsBody]),
    _more('paybill', kWhatsNewPaybillTitle, kWhatsNewPaybillBody, [kWhatsNewPaybillBody]),
  ],
  _more('editsheet', kWhatsNewEditSheetTitle, kWhatsNewEditSheetBody, [
    kWhatsNewEditSheetBody,
    if (kAutoReadCompiled) kWhatsNewEditSheetRuleBody,
  ]),
  _more('namenote', kWhatsNewNameNoteTitle, kWhatsNewNameNoteBody, [kWhatsNewNameNoteBody]),
  // Last.
  if (kAutoReadCompiled)
    const WhatsNewItem(
      id: 'privacy',
      origin: kWhatsNewTagNew,
      title: kWhatsNewCard5Title,
      summary: kWhatsNewPrivacyAutoReadSummary,
      paragraphs: [kWhatsNewPrivacyAutoReadBody, kWhatsNewPrivacyRules],
      boldFirst: true,
      group: WhatsNewGroup.last,
    )
  else
    const WhatsNewItem(
      id: 'privacy',
      origin: kWhatsNewTagNew,
      title: kWhatsNewCard5Title,
      summary: kWhatsNewCard5Summary,
      paragraphs: [kWhatsNewCard5Body, kWhatsNewPrivacyRules],
      boldFirst: true,
      group: WhatsNewGroup.last,
    ),
];

/// The line under the title for this build.
String whatsNewIntro() => kWhatsNewIntro;

/// The Updates entry's text for this build (the auto-read build has its own line).
String whatsNewEntryBody() => kAutoReadCompiled ? kWhatsNewAutoEntry : kWhatsNewEntryBody;

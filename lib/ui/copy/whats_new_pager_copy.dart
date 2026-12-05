/// 0.1.2 A5a (WN1, PK2, CW2): the What's-new page's words (the page replaced the
/// six-card sheet). 0.2.3: every item text is the PM-signed draft
/// `_pipeline/v0.2.3/WHATS-NEW-0.2.3-WORDING-DRAFT-2026-12-04.md` (signed 04-12-2026). The fixed
/// sentences come from their one source constant and are never retyped here. This file holds the
/// standard build's words and the words shared by both builds; the other build's own words are in
/// `lib/autoread/ui/whats_new_autoread_copy.dart`. The 0.2.3 page lists only 0.2.3 items.
library;

import 'privacy_copy.dart';

/// The version the page is about. A FIXED constant (not `AppInfo`): the page's
/// title and the Updates entry say 0.2.3 (PM 31-10-2026: they must match the build).
// WORDING-SIGNED (0.2.3, PM 04-12-2026)
const kWhatsNewPagerVersion = '0.2.3';

/// The tag on each item.
// WORDING-SIGNED (0.2.3, PM 04-12-2026)
const kWhatsNewTagNew = 'New in 0.2.3';

const kWhatsNewPagerTitle = "What's new in mmogo $kWhatsNewPagerVersion";

/// The Updates entry (a synthetic card, not a stored notice). The other build has its own line,
/// `kWhatsNewAutoEntry` (see `whatsNewEntryBody()`).
// WORDING-SIGNED (0.2.3, PM 04-12-2026)
const kWhatsNewEntryBody = 'Ksh in any case, Pochi names, and small fixes.';

/// PLACEHOLDER (not the mock's "See what's new": that label opens the browser
/// for release notices, see the Updates footnote).
const kWhatsNewEntryButton = "Read what's new";

/// The line under the title.
// WORDING-SIGNED (0.2.3, PM 04-12-2026)
const kWhatsNewIntro = 'Tap one to read it.';

// The fold and the line above Privacy.
// WORDING-SIGNED (0.2.3, PM 04-12-2026)
// SIGNED (PM 04-12-2026): More changes, both builds.
const kWhatsNewEditSheetTitle = 'Edit sheet';
const kWhatsNewEditSheetBody = 'The edit sheet is tidier and quicker to use.';

const kWhatsNewStill = 'Everything from 0.2.2 is still here.';
const kWhatsNewMoreLabel = 'More changes';
const kWhatsNewMoreShow = 'Show more changes';
const kWhatsNewMoreHide = 'Hide more changes';
const kWhatsNewOpenInSettings = 'Open in Settings';

/// The banner at the very top of the standard build's page; its link opens the install guide.
// WORDING-SIGNED (0.2.3, PM 04-12-2026)
const kWhatsNewBannerHead = 'This is the standard version of mmogo';
const kWhatsNewBannerBody =
    'There is a second version that reads your M\u2011Pesa messages for you. '
    'It asks for SMS permission, so Google Play Protect may block it when you install it. '
    'The guide shows how to get past that. It is separate and optional.';
const kWhatsNewBannerLink = 'Read the install guide';

// Items shown in both builds. The words only the other build shows are in
// `lib/autoread/ui/whats_new_autoread_copy.dart`.
// WORDING-SIGNED (0.2.3, PM 04-12-2026)

// 1. Ksh in any case
const kWhatsNewKshTitle = 'Ksh in any case';
const kWhatsNewKshSummary = 'Ksh, KSH, Kes and KES all work.';
const kWhatsNewKshBody =
    'mmogo used to understand only one way of writing the amount. It now reads Ksh, KSH, ksh, Kes and KES the same way.';

// 2. Pochi names
const kWhatsNewPochiTitle = 'Pochi has its own place';
const kWhatsNewPochiSummary = 'Pochi is now separate from Send Money.';
const kWhatsNewPochiBody =
    'A message with a name but no phone number is now kept as a Pochi payment, apart from Send Money, so you can tell them apart. '
    'Before, mmogo did not have enough to go on and had to ask you every time a Pochi message came. '
    'Now Pochi has its own section. You can still change it to Send Money.';

// More changes (fold, both builds)
const kWhatsNewNameNoteTitle = 'Names you answer';
const kWhatsNewNameNoteBody =
    'When you answer Pochi or Send Money for a name, the name is saved with the payment, like any other name. '
    'It is not shared.';

// The closing item: the signed sentence is never retyped; the second paragraph is the signed rules line.
const kWhatsNewCard5Title = 'Privacy';

/// The closed line and the first, bold paragraph: the signed sentence.
const kWhatsNewCard5Summary = kPrivacySentenceStandard;
const kWhatsNewCard5Body = kPrivacySentenceStandard;

/// The second paragraph of the Privacy item, in both builds (unchanged from 0.2.1).
const kWhatsNewPrivacyRules = 'The rules you set for each person stay on this phone. They are in your backups, so keep your backup files private. mmogo never sends them anywhere.';

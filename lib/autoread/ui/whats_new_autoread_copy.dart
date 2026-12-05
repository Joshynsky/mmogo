/// The auto-read build's words on the What's-new page (0.1.2 A5a): its banner, the
/// items only it shows, the lines it adds to shared items and its Privacy item.
/// The page reaches this file only inside `if (kAutoReadCompiled)`.
///
/// 0.2.2: every text is the PM-signed draft
/// `_pipeline/v0.2.3/WHATS-NEW-0.2.3-WORDING-DRAFT-2026-12-04.md` (signed 04-12-2026). The intro
/// is the same as the standard build's (kWhatsNewIntro).
library;

// WORDING-SIGNED (0.2.2, PM 26-11-2026)
const kWhatsNewAutoBannerHead = 'This is the auto-read version of mmogo';
const kWhatsNewAutoBannerBody =
    'It reads your M\u2011Pesa messages and puts them on a waiting list for you to categorize and review. '
    'If you do not want SMS permission, the standard version works without it. '
    'If your phone blocked the install, the install guide shows how.';
const kWhatsNewAutoBannerLink = 'Open the install guide';

/// The Updates entry text in this build (replaces the shared line).
// WORDING-SIGNED (0.2.3, PM 04-12-2026)
const kWhatsNewAutoEntry = 'Fixes for alerts, Ksh in any case, Pochi names, and Auto-record that works with mmogo closed.';

// 0.2.3 items, this build only. WORDING-SIGNED (0.2.3, PM 04-12-2026)
const kWhatsNewAlertsTitle = 'Alerts';
const kWhatsNewAlertsSummary = 'Alerts broke in 0.2.2. They work again.';
const kWhatsNewAlertsBody =
    'In 0.2.2 some M-Pesa messages stopped giving you their alert. That is fixed. '
    'Every M-Pesa payment message now shows the same alert and waits for you.';

const kWhatsNewBackgroundTitle = 'Auto-record with mmogo closed';
const kWhatsNewBackgroundSummary = 'Auto-record now works when mmogo is closed.';
const kWhatsNewBackgroundBody =
    'With mmogo closed, an Auto-record payment is written in the background and you get an alert with an Undo button. '
    'With mmogo open, the app writes it. It is never recorded twice.';

const kWhatsNewAirtimeTitle = 'Airtime';
const kWhatsNewAirtimeSummary = 'Airtime rules moved next to Auto-record.';
const kWhatsNewAirtimeBody =
    'A tidier look: pick For myself or For another number. '
    'Suggest and Ask first are greyed out because airtime is always airtime.';

// More changes (fold, this build only)
const kWhatsNewLast7Title = 'Last 7 payments';
const kWhatsNewLast7Body =
    'mmogo looks at the last 7 payments to a person when it suggests a category or offers Ask first.';

const kWhatsNewNotNowAlertTitle = 'Not now';
const kWhatsNewNotNowAlertBody = 'The alert’s dismiss button now says "Not now".';

const kWhatsNewAlertDetailsTitle = 'Alert details';
const kWhatsNewAlertDetailsBody =
    'The "Show details" title is no longer cut off, and "Parsed. N waiting" shows the right count.';

// SIGNED (PM 04-12-2026): this build adds a line to the Edit sheet item, and the Paybill item.
const kWhatsNewEditSheetRuleBody = 'It has a Rule button to set Auto-record for that person.';

const kWhatsNewPaybillTitle = 'Paybill';
const kWhatsNewPaybillBody =
    'Auto-record for a Paybill business asks for this account only. Other accounts at the same business are not affected.';

/// The Privacy item of this build: the closed line and the bold first paragraph are the
/// signed permissions line (13-11-2026); the second paragraph is the shared kWhatsNewPrivacyRules.
const kWhatsNewPrivacyAutoReadSummary = 'This version asks for SMS and notification permission. Your messages stay on this phone.';
const kWhatsNewPrivacyAutoReadBody = kWhatsNewPrivacyAutoReadSummary;

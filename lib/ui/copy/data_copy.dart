/// B13 — the single source for the 0.1.1 data-safety wording (backup warning,
/// cloud-sync notice, network disclosure, feedback hint, why Restore asks,
/// phone-to-phone note). Widgets use these constants; none of them re-types the
/// sentences. The text is the PM-approved wording from the signed-off prototype
/// (`ui-surfaces.md` 0.1.1 inventory, W1, W2, W4, W6, W7, XFER).
///
/// Never write "nothing is sent anywhere" or "no permissions" anywhere in the
/// app: the update check uses the internet (criteria 31 to 35).
library;

/// W1: shown before the share sheet, in the auto-backup setup, and on the
/// Privacy page.
const kBackupFileWarning =
    'This backup is not encrypted. It contains your transactions, including names, phone numbers and Paybill account numbers, and the rules you set for each person. Anyone who gets the file can read it. Keep it somewhere private.';

/// F3 (R42 / R46): the short form, shown ONCE on the Back up now card. The full
/// W1 above stays on the Privacy page and in the auto-backup setup sheet; the
/// contents sentence lives in the Backup page's "?" sheet.
const kBackupNotEncryptedShort = 'Backups are not encrypted.';

/// F3: the "?" sheet of the Backup page ("About backups"). W3 stays visible on
/// the page; the phone-to-phone sentence is here only ([kPhoneTransferNotice]).
const kBackupHelpTitle = 'About backups';
const kBackupContentsNote = 'This backup is not encrypted. It contains your transactions, including names, phone numbers and Paybill account numbers, and the rules you set for each person. Anyone who gets the file can read it. Keep it somewhere private.';
const kBackupHelpParagraphs = [kPhoneTransferNotice, kBackupContentsNote];

/// W2: shown once each time a backup folder is picked, before it is saved, and
/// on the Privacy page.
const kCloudSyncNotice =
    'If this folder is synced to a cloud service such as Google Drive, OneDrive or Dropbox, your backup files, '
    'with their names and phone numbers, will be copied there too. '
    'Choose a folder that is not synced if you do not want that.';

/// How often the update check runs (Lead ruling: measured from the last
/// successful check; a failed or offline attempt does not use up the week).
const kUpdateCheckCadence = 'mmogo checks when you open the app, and at most once a week after a successful check.';

/// W7 plus the cadence: what leaves the phone (Privacy page, What's new,
/// Settings).
const kNetworkDisclosure = '$kNetworkSentence $kUpdateCheckCadence';

/// W6: under the Send feedback row.
const kFeedbackHint = 'Do not paste M\u2011Pesa messages, names or phone numbers into a public issue.';

/// W4 (a and b): the merge-or-replace dialog's explanation of why Restore asks.
const kWhyRestoreAsks =
    'Merge adds what is missing and skips entries already on this phone (matched by M\u2011Pesa code). '
    "Replace removes this phone's transactions, categories you made and saved receivers, then puts the file's data in. "
    'Use Merge unless you want this phone to match the file exactly. '
    'On a new phone both give the same result. '
    'On a phone that already has entries, only you know which you want.';

/// §DATA.COPY.F3 — S10a F3 (orchestrator decision, PM to confirm): Replace and Undo do not
/// touch the remembered recipients. PROSE ONLY (no key name: the guard test
/// scans lib/data/backup). Shown in the Replace confirmation (S10b).
// WORDING-DRAFT (0.2.1, PM picked option B 20-11-2026): the names kept, then the levels reset.
const kRememberedRecipientsNotInBackup =
    'The names mmogo remembers are kept. Replace and Undo leave them alone. Delete data clears them. '
    "Replace also puts in the people's settings the file has; anyone on Auto-record waits for your Keep. "
    'A file with none (made before 0.2.2) puts everyone back to Suggested.';

/// 0.2.2 (slice D, finding 2): the rules line of the first restore dialog. Absent when the file has none.
// WORDING-DRAFT
const kRestoreRulesLabel = "People's settings";
String restoreRulesValue(int n) => '$n in the file';

/// XFER (amendment 8): the backup file is the only route to a new phone.
const kPhoneTransferNotice =
    "Android's phone-to-phone transfer will not carry mmogo data. "
    'A backup file is the only way to move to a new phone.';

/// D7 (S10b, A7): the ONE place this sentence is written. Shown on the Backup
/// page only (S11 / WN1 reuses the constant; the Privacy page does not).
const kBackupNotRestorableByOlder = 'A backup made with 0.1.2 cannot be restored by 0.1.1 or older.';

/// 0.2.0 (S12): backups now carry Fuliza records (schema 4). WORDING-DRAFT, PM to sign at the wording gate.
const kBackupNotRestorableByOlderV4 = 'A backup made with 0.2.0 cannot be restored by 0.1.3 or older.';

/// 0.2.1: the What's new Backups item (signed mock 20-11-2026).
// WORDING-DRAFT (0.2.1, signed mock 20-11-2026)
const kBackupNotRestorableByOlderV5 = 'A backup made with 0.2.1 cannot be restored by 0.2.0 or older.';

/// 0.2.2: backups now carry each person's settings. The What's new Backups item's direction lines.
// WORDING-SIGNED (0.2.2, PM 26-11-2026)
const kBackupNotRestorableByOlderV6 = 'A backup made with 0.2.2 cannot be restored by 0.2.1 or older.';
const kBackupOlderStillRestoreV6 = 'Backups from 0.2.1 and earlier still restore.';

/// W3: why a backup matters (Backup page header, What's-new, Privacy page).
const kUninstallErasesNotice = 'Uninstalling mmogo erases your data from this phone. Only a backup you saved can bring it back.';

// --- B17: the Restore flow (prototype wording, `ui-surfaces.md` W4, W5) -------

/// The button on the Backup page.
const kRestoreButtonLabel = 'Restore from a file';

/// One-line explanation under the Restore button.
const kRestoreIntro = 'Pick a mmogo backup file. Nothing changes until you choose how to restore it.';

/// Modal progress labels.
const kRestoreCheckingFile = 'Checking file...';
const kRestoreRestoring = 'Restoring...';
const kRestoreUndoing = 'Undoing...';

/// Rejection dialog (plain reason, then "Nothing was changed.").
const kRestoreRejectTitle = "This file can't be restored";
const kRestoreNothingChanged = 'Nothing was changed.';
const kRejectNotMmogo = 'This is not a mmogo backup.';
const kRejectNewer = 'This backup was made by a newer version of mmogo. Update the app first.';
const kRejectDamaged = 'This file is damaged or incomplete.';
const kRejectTooLarge = 'This file is too large to be a backup.';
const kRejectInvalidEntry = 'This backup has an invalid entry';

/// Every restore failure shows this one message (PM wording; B15/B16 ruling f).
const kRestoreFailedTitle = 'Could not restore';
const kRestoreFailedMessage = 'Could not restore. Nothing was changed.';

/// Merge-or-replace dialog.
const kMergeDialogTitle = 'Restore from this backup?';
const kMergeOptionTitle = 'Merge';
const kMergeOptionHelp = 'Keep what is here and add what is missing.';
const kReplaceOptionTitle = 'Replace';
const kReplaceOptionHelp = "Swap this phone's data for the file's data.";
const kBackupHasNoEntries = 'This backup has no entries.';

/// Replace confirmation.
const kReplaceConfirmTitle = 'Replace everything on this phone?';
const kReplaceConfirmButton = 'Replace everything';
const kReplaceEmptyFileNote = 'This backup has no entries. Replacing with it will leave this phone with no transactions at all.';

/// Replace confirmation: why Undo is not exact (B15/B16 ruling b).
const kUndoNotExactNotice =
    'Undo is not exact. Recently deleted entries are gone for good. '
    'Entries you add after Replacing are lost if you Undo. '
    'A setting that was not set before keeps the value Replace gave it.';

/// W5.
String replaceRemovesLine(int transactions, int categories, int receivers) =>
    'Replace will remove ${_n(transactions, 'transaction', 'transactions')}, '
    '${_n(categories, 'category you made', 'categories you made')} and '
    '${_n(receivers, 'saved receiver', 'saved receivers')} from this phone, '
    "including recently deleted ones, and put the file's data in. "
    'A safety copy of the current data is saved first so you can undo.';

String _n(int n, String one, String many) => '$n ${n == 1 ? one : many}';

/// Result sheet.
const kResultMergedTitle = 'Merged from the backup';
const kResultReplacedTitle = 'Replaced from the backup';
const kResultUndoneTitle = 'Previous data restored';
const kResultMergeNote = 'Skipped entries were already on this phone (matched by M\u2011Pesa code). Nothing here was changed or deleted.';
const kResultReplaceNote = 'Everything on this phone now matches the file.';
const kResultSafetyCopyNote = 'A safety copy of what was on this phone is kept in the app, so you can undo.';
const kResultUndoneNote = 'The data from before the replace is back. Entries added after the replace were not kept.';

/// S10b A2 (PM placeholder): the Undo result after a Replace that lost [n]
/// rows. Never claims the data "is back" in full.
String resultUndoneLostNote(int n) =>
    'Everything except ${n == 1 ? 'that entry' : 'those $n entries'} is back. '
    'Entries added after the replace were not kept.';

/// S10b A2 (PM placeholder): the safety copy could not be removed after Undo.
const kResultSafetyCopyStillThere = 'The safety copy could not be removed. It stays in the app until the next Replace or Delete data.';
const kSettingsNotApplied = 'Restored, but some settings could not be applied.';

/// Auto-backup card (B21), wording from the signed-off prototype.
const kAutoBackupPausedSubtitle = 'Auto-backup is paused. Choose a folder again to resume.';
const kAutoBackupOffSubtitle = 'Off. mmogo can save a backup file to a folder you choose, after every N saved entries.';
const kAutoBackupOnNoFolderSubtitle = 'On. Choose a folder to start.';
const kAutoBackupPausedBannerTitle = 'Auto-backup is paused.';
const kAutoBackupPausedBannerBody = ' mmogo can no longer use the folder you picked. Choose a folder again to resume.';
const kAutoBackupNoFolderBanner = 'No folder yet. Choose where the backup files go and auto-backup starts.';

/// S10b A6: replaces the old "Last auto-backup failed" banner. No button, no stripe.
const kAutoBackupStuckLine = 'The last automatic backup did not finish and was stopped. It will try again after your next saved entry.';
const kAutoBackupPausedStatus = 'No automatic retry while paused.';
const kAutoBackupFolderHint =
    'On Android 11 and later, top-level folders such as Downloads are refused. '
    'Pick or create a subfolder, for example Documents / mmogo-backups.';
const kAutoBackupSetupTitle = 'Set up auto-backup';
const kCloudSyncTitle = 'Is this folder synced?';

String autoBackupOnSubtitle(int n) => 'On. A new file after every $n saved ${n == 1 ? 'entry' : 'entries'}.';
String autoBackupSetupIntro(int n, int k) =>
    'mmogo will save a backup file to a folder you choose, after every $n saved '
    '${n == 1 ? 'entry' : 'entries'}, and keep the newest $k.';
String autoBackupIsOnToast(int n) => 'Auto-backup is on. The first backup is made after $n saved ${n == 1 ? 'entry' : 'entries'}.';

// --- B27 / B28 / B49: the Updates page and its Settings row ------------------

/// W7 on its own (the cadence sentence follows separately where needed).
const kNetworkSentence = '$kNetworkUsedOnlySentence $kNetworkSeenSentence';

/// The two halves of W7. The What's-new Privacy card uses only the second half,
/// because [kPrivacySentenceStandard] already says the internet is used only to
/// check for updates (F4, R14). Everywhere else the full [kNetworkSentence] is used.
const kNetworkUsedOnlySentence = 'The internet is used only to check for updates.';
const kNetworkSeenSentence =
    'GitHub sees your IP address and that the request comes from the mmogo app. '
    'No entries, names or messages are sent.';

const kUpdatesTitle = 'Updates';
const kUpdatesSwitchTitle = 'Check for updates when you open the app, at most once a week';
const kUpdatesCheckNowLabel = 'Check for updates now';
// WORDING-DRAFT (PM sign-off): the download button shown beside the check button when an update is waiting.
const kUpdatesDownloadLabel = 'Update';
const kUpdatesCheckingLabel = 'Checking...';
const kUpdatesSeeWhatsNew = "See what's new";
const kUpdatesShowAllNotes = 'Show all notes';
const kUpdatesShowFewerNotes = 'Show fewer notes';
const kUpdatesNewPill = 'New';
const kUpdatesEmptyTitle = 'No updates yet.';
const kUpdatesEmptyOff = 'Update checks are off. Turn them on with the switch above.';
// R2 (F2): the Updates footnote ("Release notes come from GitHub ...") is gone; the network
// sentence stays in the switch subtitle below and on the Privacy page.

/// Under "Check for updates now" while the automatic switch is off (Q2, PM-signed
/// 08-10-2026). Not shown when checks are on.
const kUpdatesCheckNowOffCaption = 'Automatic checks are off. This checks once, now.';
const kUpdatesCouldNotOpen = 'Could not open the browser.';

/// The switch row subtitle: the last successful check (or none yet) when on,
/// "no request" when off, then the network sentence.
String updatesSwitchSubtitle({required bool on, required String? lastChecked}) =>
    '${on ? (lastChecked == null ? 'Not checked yet.' : 'Last checked $lastChecked.') : 'Off: mmogo makes no request.'} '
    '$kNetworkSentence';

/// The "Check for updates now" answer, in plain words.
const kCheckNowNewVersion = 'A new version is out. Its notice is below.';
const kCheckNowUpToDate = 'You have the latest version.';
const kCheckNowFailed = 'Could not check just now. Check your internet connection and try again.';

/// Settings > Updates row subtitle.
const kSettingsUpdatesOff = 'Checking is off';
const kSettingsUpdatesNewVersion = 'A new version is out';
String settingsUpdatesOn(String? lastChecked) =>
    lastChecked == null ? 'Checking is on. Not checked yet.' : 'Checking is on. Last checked $lastChecked.';

/// A release notice's heading, from its tag (`v0.1.2` or `0.1.2`).
String updateNoticeTitle(String tag) => 'mmogo ${tag.startsWith('v') ? tag.substring(1) : tag} is out';

/// The first-launch greeting notice (B49).
const kWelcomeNoticeTitle = 'Hello, and welcome to mmogo';
const kWelcomeNoticeNotes =
    'Thanks for installing mmogo. One thing is new: update checks are switched on.\n\n'
    '$kNetworkSentence\n'
    'When a new version is out, it shows up here and the bell shows a dot. '
    'mmogo checks when you open the app, at most once a week.\n\n'
    'You can switch update checks off at the top of this page.';

/// The "auto-backup is paused" notice (B52).
const kBackupPausedNoticeTitle = 'Auto-backup is paused';
const kBackupPausedNoticeNotes =
    'mmogo can no longer use the backup folder you picked, so no new backup files are being made. '
    'Your entries are safe on this phone. '
    'Open Backup and restore and choose a folder again to start backing up.';
const kBackupPausedNoticeButton = 'Open Backup and restore';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../widgets/pill_toast.dart';
import '../../../app_info.dart';
import '../../../autoread/autoread_feature.dart';
import '../../../autoread/ui/reading_settings_section.dart';
import '../../../autoread/ui/settings/auto_record_settings_section.dart';
import '../../../data/db/app_database.dart';
import '../../../data/db/export_dao.dart';
import '../../../data/maintenance/delete_data_service.dart';
import '../../../data/maintenance/export_temp_sweep.dart';
import '../../../data/prefs/app_prefs.dart';
import '../../../data/prefs/backup_prefs.dart';
import '../../../domain/analytics/chart_blocks.dart' show MonthChartStyle, WhereItWentStyle, YearViewAmounts;
import '../../copy/data_copy.dart';
import '../../copy/settings_copy.dart';
import '../../shell/primary_shell.dart';
import '../../shell/routes.dart';
import '../../shell/secondary_scaffold.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_palette_scope.dart';
import '../../widgets/coach_tour.dart';
import '../../widgets/highlight_pulse.dart';
import 'debug_update_seed_tap.dart';
import 'settings_targets.dart';
import '../backup/backup_export_flow.dart';
import '../backup/backup_format.dart';
import '../fuliza/fuliza_source.dart';
import 'about_section.dart';
import 'adding_section.dart';
import 'data_section.dart';
import 'look_section.dart';
import 'remembered_hook_row.dart';
import 'search/settings_search_button.dart';
import 'search/settings_search_entry.dart';
import 'search/settings_search_overlay.dart';
import 'settings_row_target.dart';

/// Settings' coach-tour page id (the seen flag is `tour_seen_settings`).
const settingsTourId = 'settings';

/// B48: a secondary page opened from Profile's "Settings" row (it was the
/// fifth bottom-nav tab until then). T2's original routing scope for this screen:
/// the two links that hand off to secondary pages (Manage Classifications,
/// Recently Deleted) and back. T8 wired the "Manage Classifications" link to
/// its real page. T10 wired "Export CSV" to the real `ExportDao` query +
/// `share_plus` share sheet (CSV export has no table of its own). T18 wired the "Auto-recognize classifications" toggle to
/// `AppPrefs`' real read/write pair. T23 reworked the page to the T23 draft
/// mock (seamless top bar, palette tokens only, a working colour palette).
/// 0.1.2 S9a (ST1, signed mock M9): sections LOOK, ADDING ENTRIES, YOUR DATA
/// (careful), ABOUT; the Look rows write the Look prefs explicitly and refresh
/// Home and Analytics through `PrimaryShell.active?.dataChanged()`; the
/// Appearance icons drive the whole app's light/dark (`AppPaletteController`).
/// S9b-2: the Delete data row is the last row of Your data (delete_data_row.dart).
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.db, this.exportCsv, this.deleteData, this.restart, this.backupFlow, this.rememberedHook});

  /// Auto-read build only: swaps in the one Remembered row.
  final RememberedRowHook? rememberedHook;

  /// Test-only injection seam (defaults to `null` in real app usage, which
  /// resolves via `AppDatabase.instance.database` at bootstrap — same
  /// convention `manage_classifications_screen.dart`/
  /// `recently_deleted_screen.dart` already use). A real
  /// `sqflite_common_ffi` `Database` hangs indefinitely inside
  /// `testWidgets` in this environment, so widget tests drive this screen
  /// against a fake `Database` instead.
  final Database? db;

  /// Test-only injection seam for the write-temp-file + `share_plus`
  /// share-sheet side effect ([_defaultExportCsv]). `null` in real app
  /// usage resolves to the real implementation, which touches
  /// `path_provider`/`share_plus` platform channels not available inside
  /// `testWidgets` in this environment — widget tests inject a fake here to
  /// exercise the button's enabled/disabled state and success/failure
  /// SnackBar without a real platform channel, while `export_dao_test.dart`
  /// separately, authoritatively proves the real CSV content/row-count
  /// against a genuine in-memory sqlite3 database.
  final Future<void> Function(String csvContent, int transactionCount)? exportCsv;

  /// Delete data seams (S9b-2, A1/A2/A9). Null = the real service from the one
  /// factory (`DeleteDataServices.create`), `RestartScope.restart` and the real
  /// Back up now flow. Tests pass fakes (see `test/support/fake_delete_data.dart`).
  final DeleteDataService? deleteData;
  final Future<bool> Function(BuildContext)? restart;
  final BackupExportFlow? backupFlow;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Database? _db;
  bool _loading = true;
  int _activeCount = 0;
  bool _exporting = false;
  // Sane default while `_loading` is true: matches AppPrefs' own
  // documented default (ON) so the switch doesn't visibly flip from
  // off->on once the real read resolves in the common case.
  bool _autoRecognize = true;
  // Same remembered value as the Add screen's receiver tick (default ON).
  bool _captureReceiver = true;
  // Fuliza kill-switch (default ON).
  bool _showFuliza = true;
  // The Look values, read in _bootstrap (the prefs' own defaults until then).
  int _firstDay = AppPrefs.defaultFirstDayOfWeek;
  MonthChartStyle _monthStyle = MonthChartStyle.weeks;
  YearViewAmounts _yearAmounts = YearViewAmounts.quarters;
  bool _showWithdrawals = false;
  WhereItWentStyle _whereStyle = WhereItWentStyle.button;
  String _backupSubtitle = 'Never backed up';
  bool _backupPaused = false;

  // Coach-tour anchors.
  final _paletteTourKey = GlobalKey();
  final _dataTourKey = GlobalKey();
  final _addingTourKey = GlobalKey();
  final _autoTourKey = GlobalKey();
  bool _tourOffered = false;

  // Search pick: the row to pulse and a counter so the same row pulses again (see settings_row_target.dart).
  String? _pulseId;
  int _pulseSerial = 0;

  /// A search result was tapped: the row scrolls into view and pulses.
  void _jumpTo(SettingsSearchEntry entry) {
    if (!mounted) return;
    setState(() {
      _pulseId = entry.id;
      _pulseSerial++;
    });
  }

  /// A What's new link's area, taken once when the page opens; the first-visit tour waits for
  /// another visit while it is set.
  final String? _highlight = HighlightRequest.take();

  @override
  void initState() {
    super.initState();
    BackupPrefs.pausedNotifier.addListener(_onPausedChanged);
    _bootstrap();
  }

  @override
  void dispose() {
    BackupPrefs.pausedNotifier.removeListener(_onPausedChanged);
    super.dispose();
  }

  /// Shows the tour (or its unfinished rest) once the frame has painted.
  void _offerTour() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) CoachTour.maybeStart(context, pageId: settingsTourId, steps: _tourSteps());
    });
  }

  Future<void> _bootstrap() async {
    final db = widget.db ?? await AppDatabase.instance.database;
    if (!mounted) return;
    final count = await ExportDao.activeTransactionCount(db);
    final autoRecognize = await AppPrefs.readAutoRecognizeClassifications();
    final captureReceiver = await AppPrefs.readCaptureIdentityPreference();
    final showFuliza = await FulizaSource.readShow();
    final backupSubtitle = await _readBackupSubtitle();
    await _readLook();
    if (!mounted) return;
    setState(() {
      _db = db;
      _activeCount = count;
      _autoRecognize = autoRecognize;
      _captureReceiver = captureReceiver;
      _showFuliza = showFuliza;
      _backupSubtitle = backupSubtitle;
      _loading = false;
    });
    if (!_tourOffered) {
      _tourOffered = true;
      if (_highlight == null) _offerTour();
    }
  }

  /// Reads the five Look values (also after Backup closes: a restore may have
  /// changed them). Does not call setState; the caller does.
  Future<void> _readLook() async {
    _firstDay = await AppPrefs.readFirstDayOfWeek();
    _monthStyle = await AppPrefs.readMonthChartStyle();
    _yearAmounts = await AppPrefs.readYearViewAmounts();
    _showWithdrawals = await AppPrefs.readShowWithdrawalsInChart();
    _whereStyle = await AppPrefs.readWhereItWentStyle();
  }

  /// After a Look write: Home and Analytics re-read their prefs at once (the
  /// same notifier Add and a restore use). Settings is pushed over the shell.
  void _lookChanged() => PrimaryShell.active?.dataChanged();

  void _setAppearance(String mode) {
    // Applies at once (the whole app), persists in the background. Device-only.
    AppPaletteScope.of(context).selectAppearance(mode);
  }

  Future<void> _pickFirstDay() async {
    final day = await showFirstDayDialog(context, current: _firstDay);
    if (day == null || !mounted) return; // Cancel, a tap outside or Back: nothing changes
    final changed = day != _firstDay;
    setState(() => _firstDay = day);
    await AppPrefs.writeFirstDayOfWeek(day);
    _lookChanged();
    // R22: a short toast when the day really changed (not for the same day again).
    if (changed && mounted) {
      PillToast.show(weeksNowStartOnText(kFirstDayNames[day - 1]), duration: kWeeksToastDuration);
    }
  }

  Future<void> _setMonthStyle(MonthChartStyle v) async {
    setState(() => _monthStyle = v);
    await AppPrefs.writeMonthChartStyle(v);
    _lookChanged();
  }

  Future<void> _setYearAmounts(YearViewAmounts v) async {
    setState(() => _yearAmounts = v);
    await AppPrefs.writeYearViewAmounts(v);
    _lookChanged();
  }

  Future<void> _setShowWithdrawals(bool v) async {
    setState(() => _showWithdrawals = v);
    await AppPrefs.writeShowWithdrawalsInChart(v);
    _lookChanged();
  }

  Future<void> _setWhereStyle(WhereItWentStyle v) async {
    setState(() => _whereStyle = v);
    await AppPrefs.writeWhereItWentStyle(v);
    _lookChanged();
  }

  /// The newer of the manual and automatic backup times, or `Never backed up`;
  /// when auto-backup is paused the subtitle says so (and [_backupPaused]
  /// shows the warning dot).
  Future<String> _readBackupSubtitle() async {
    final paused = await BackupPrefs.readEnabled() && await BackupPrefs.readPaused();
    _backupPaused = paused;
    if (paused) return kAutoBackupPausedSubtitle;
    final manual = await BackupPrefs.readLastManualAt();
    final auto = await BackupPrefs.readLastAt();
    final last = (manual != null && auto != null) ? (manual.isAfter(auto) ? manual : auto) : (manual ?? auto);
    return backupRowSubtitle(last);
  }

  /// Auto-backup paused or resumed while this page is open.
  Future<void> _onPausedChanged() async {
    final subtitle = await _readBackupSubtitle();
    if (!mounted) return;
    setState(() => _backupSubtitle = subtitle);
  }

  /// Opens the Backup page and refreshes the row's subtitle when it closes.
  Future<void> _openBackup() async {
    await Navigator.of(context).pushNamed(Routes.backup);
    if (!mounted) return;
    // A restore on that page may have changed the data and the switches here.
    final db = _db;
    final count = db == null ? _activeCount : await ExportDao.activeTransactionCount(db);
    final autoRecognize = await AppPrefs.readAutoRecognizeClassifications();
    final captureReceiver = await AppPrefs.readCaptureIdentityPreference();
    final subtitle = await _readBackupSubtitle();
    await _readLook();
    if (!mounted) return;
    setState(() {
      _activeCount = count;
      _autoRecognize = autoRecognize;
      _captureReceiver = captureReceiver;
      _backupSubtitle = subtitle;
    });
  }

  /// Flips the switch immediately (never waits on the write) then persists
  /// in the background — same "update local state now, persist
  /// fire-and-forget" shape as [_handleExport]'s SnackBar-on-completion
  /// pattern, but without a SnackBar: a `Switch` gives its own instant
  /// visual feedback, so no extra confirmation UI is needed here.
  void _handleAutoRecognizeChanged(bool value) {
    setState(() => _autoRecognize = value);
    AppPrefs.writeAutoRecognizeClassifications(value);
  }

  void _handleShowFulizaChanged(bool value) {
    setState(() => _showFuliza = value);
    FulizaSource.writeShow(value);
  }

  void _handleCaptureReceiverChanged(bool value) {
    setState(() => _captureReceiver = value);
    AppPrefs.writeCaptureIdentityPreference(value);
  }

  /// Real (non-test) share-sheet implementation: writes the CSV to a temp
  /// file (needed because `share_plus`'s `ShareParams.files` wraps
  /// `Intent.ACTION_SEND` with a file attachment, not raw text) then hands
  /// it to the OS share sheet (the settled mechanism for export).
  static Future<void> _defaultExportCsv(String csvContent, int transactionCount) async {
    final dir = await getTemporaryDirectory();
    // 0.1.3 SEC-03: an export left by an older version goes first; ours and the plugin's copy go
    // as soon as the share returns (the backup flow deletes its temp file the same way).
    await sweepExportTemp(dir);
    final fileName = '$kExportTempPrefix${DateTime.now().millisecondsSinceEpoch}.csv';
    final path = p.join(dir.path, fileName);
    try {
      await File(path).writeAsString(csvContent);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(path, mimeType: 'text/csv', name: fileName)],
          subject: 'mmogo CSV export',
        ),
      );
    } finally {
      await sweepExportTemp(dir);
    }
  }

  Future<void> _handleExport() async {
    final db = _db;
    if (db == null || _activeCount == 0 || _exporting) return;
    setState(() => _exporting = true);
    try {
      final rows = await ExportDao.activeTransactions(db);
      final csv = ExportDao.toCsv(rows);
      final exportFn = widget.exportCsv ?? _defaultExportCsv;
      await exportFn(csv, rows.length);
      if (!mounted) return;
      PillToast.show('CSV exported — ${rows.length} transaction${rows.length == 1 ? '' : 's'}');
    } catch (_) {
      if (!mounted) return;
      PillToast.show('CSV export failed — please try again');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  /// The auto-read build passes the hook: People (in Auto-record) then replaces the Remembered row in Adding entries.
  bool get _hasPeopleRow => widget.rememberedHook != null;

  // Tour text is DRAFT (item 3 slice E, PM signs): the Adding step loses "review the names mmogo remembers" in
  // the auto-read build (that row is People now), and the auto-read build has one more step for Auto-record.
  List<CoachStep> _tourSteps() => [
    CoachStep(
      target: _paletteTourKey,
      text: 'Pick a colour palette, and choose light or dark under Appearance. The other choices here set how Home and Analytics look.',
    ),
    CoachStep(
      target: _addingTourKey,
      text: _hasPeopleRow
          ? 'Suggest categories for repeat receivers, or manage your categories.'
          : 'Suggest categories for repeat receivers, manage your categories, or review the names mmogo remembers.',
      onEnter: () => scrollIntoView(_addingTourKey),
      actionLabel: 'Open Manage categories',
      onAction: () async {
        // The tour pauses here; when Manage categories is closed, pick it up
        // at the next step.
        await Navigator.of(context).pushNamed(Routes.manageClassifications);
        if (mounted) {
          CoachTour.maybeStart(context, pageId: settingsTourId, steps: _tourSteps());
        }
      },
    ),
    if (_hasPeopleRow)
      CoachStep(
        target: _autoTourKey,
        text: 'Choose who mmogo records for you, pause it, and decide when it offers to ask first.',
        onEnter: () => scrollIntoView(_autoTourKey),
      ),
    CoachStep(
      target: _dataTourKey,
      text: 'Back up and restore, share everything as a CSV, or bring back deleted transactions.',
      onEnter: () => scrollIntoView(_dataTourKey),
    ),
  ];

  String get _exportSubtitle {
    if (_loading) return 'Loading…';
    if (_activeCount == 0) return 'No transactions to export yet';
    if (_exporting) return 'Preparing export…';
    return 'Share all $_activeCount transaction${_activeCount == 1 ? '' : 's'} as CSV';
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final exportEnabled = !_loading && _activeCount > 0 && !_exporting;
    // B48: a secondary page opened from Profile (back button, no bottom bar).
    return PopScope(
      // R22: the First day toast goes the moment Settings starts to close.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) PillToast.dismissNow();
      },
      child: SecondaryScaffold(
        title: kSettingsTitle,
        followPalette: true,
        actions: [SettingsSearchButton(onPressed: () => showSettingsSearch(context, onPick: _jumpTo))],
        // No pull-to-refresh on Settings (PM direct decision, T23 draft):
        // nothing here changes from elapsed time the way Home/Analytics do.
        // A Column, not a lazy list: every row is built, so a search pick can scroll to any of them.
        body: SettingsJumpScope(
          pulseId: _pulseId,
          serial: _pulseSerial,
          child: SingleChildScrollView(
            key: const Key('settingsScroll'),
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LookSection(
                  palette: palette,
                  tourKey: _paletteTourKey,
                  appearance: AppPaletteScope.of(context).appearance,
                  onAppearance: _setAppearance,
                  firstDay: _firstDay,
                  onFirstDay: _pickFirstDay,
                  monthStyle: _monthStyle,
                  onMonthStyle: _setMonthStyle,
                  yearAmounts: _yearAmounts,
                  onYearAmounts: _setYearAmounts,
                  showWithdrawals: _showWithdrawals,
                  onShowWithdrawals: _setShowWithdrawals,
                  whereStyle: _whereStyle,
                  onWhereStyle: _setWhereStyle,
                ),
                const SizedBox(height: 14),
                AddingSection(
                  palette: palette,
                  tourKey: _addingTourKey,
                  autoRecognize: _autoRecognize,
                  onAutoRecognizeChanged: _loading ? null : _handleAutoRecognizeChanged,
                  captureReceiver: _captureReceiver,
                  onCaptureReceiverChanged: _loading ? null : _handleCaptureReceiverChanged,
                  showFuliza: _showFuliza,
                  onShowFulizaChanged: _loading ? null : _handleShowFulizaChanged,
                  showRemembered: !_hasPeopleRow,
                  highlight: _highlight,
                ),
                const SizedBox(height: 14),
                if (kAutoReadCompiled) ...[
                  HighlightPulse(active: _highlight == kSettingsTargetReading, alignment: 0, child: const ReadingSettingsSection()),
                  const SizedBox(height: 14),
                ],
                if (kAutoReadCompiled || _hasPeopleRow) ...[
                  KeyedSubtree(
                    key: _autoTourKey,
                    child: AutoRecordSettingsSection(
                      people: widget.rememberedHook == null
                          ? null
                          : SettingsRowTarget(
                              id: 'auto.people',
                              alsoFor: const {'auto.airtime'}, // airtime Auto-record is set from the People page (Set up, then A)
                              child: HighlightPulse(
                                active: _highlight == kSettingsTargetRemembered,
                                child: RememberedHookRow(key: const Key('settingsRemembered'), palette: palette, hook: widget.rememberedHook!),
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                DataSection(
                  palette: palette,
                  tourKey: _dataTourKey,
                  exportSubtitle: _exportSubtitle,
                  exportEnabled: exportEnabled,
                  onExport: _handleExport,
                  backupSubtitle: _backupSubtitle,
                  onBackup: _openBackup,
                  backupPaused: _backupPaused,
                  deleteData: widget.deleteData,
                  restart: widget.restart,
                  backupFlow: widget.backupFlow,
                ),
                const SizedBox(height: 14),
                AboutSection(palette: palette),
                const SizedBox(height: 14),
                DebugUpdateSeedTap(
                  child: Text(
                    '${AppInfo.name} ${AppInfo.versionName} · your data stays on this phone',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11.5, color: palette.mutedInk),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// §AUTOREAD.UI.SETTINGS — the Settings card for reading M-Pesa messages
/// (FE-N7): the Read switch with a plain status line, the "Capture is on but
/// not working: fix" row (only when Read is on and a permission is missing),
/// Delete held messages (with a confirmation) and the restricted-settings help.
///
/// Placed after Adding entries in Settings (item 3 slice E): Read, Parse, What alerts show, Hide details
/// after, Trouble turning it on, Delete held messages. The Suggest and Pause rows are in their own section
/// ([AutoRecordSettingsSection]). Autoread flavor only; the Settings screen reaches it inside `if (kAutoReadCompiled)`.
library;

import 'package:flutter/material.dart';

import '../../ui/widgets/pill_toast.dart';
import '../../ui/screens/settings/settings_row_target.dart';
import '../../ui/screens/settings/settings_widgets.dart';
import '../../ui/theme/app_colors.dart';
import '../logic/reading_controller.dart';
import 'alert_minutes_dialog.dart';
import 'consent_sheet.dart';
import 'details_upgrade_card.dart';
import 'restricted_help_sheet.dart';
import 'settings_autoread_copy.dart';

class ReadingSettingsSection extends StatefulWidget {
  /// [controller] null = the app's one controller ([ReadingControllerHolder]);
  /// when that is unset too, nothing is drawn.
  const ReadingSettingsSection({super.key, this.controller});

  final ReadingController? controller;

  @override
  State<ReadingSettingsSection> createState() => _ReadingSettingsSectionState();
}

class _ReadingSettingsSectionState extends State<ReadingSettingsSection> with WidgetsBindingObserver {
  ReadingState? _state;
  bool _busy = false;
  String? _message;
  // True when a fix attempt ended still blocked: the fix row then says so.
  bool _stillBlocked = false;

  ReadingController? get _c => widget.controller ?? ReadingControllerHolder.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from Android settings: look again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final c = _c;
    if (c == null) return;
    final s = await c.state();
    if (!mounted) return;
    setState(() {
      _state = s;
      if (!s.broken) _stillBlocked = false;
    });
  }

  Future<void> _runBusy(Future<void> Function() body) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await body();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _deniedText(Denied d) => switch (d) {
        Denied.sms => kReadDeniedSms,
        Denied.notifications => kReadDeniedNotifications,
        Denied.blocked => kReadDeniedBlocked,
      };

  Future<void> _onSwitch(bool wantOn) => _runBusy(() async {
        final c = _c;
        if (c == null) return;
        _message = null;
        if (wantOn) {
          // Consent first; Allow (with Read on) is the only way to the system
          // dialogs. Not now stores nothing and leaves the app as it was.
          if (!await c.hasConsent()) {
            if (!mounted) return;
            final choice = await showConsentSheet(
              context,
              autostartHelp: _state?.autostartHelp ?? false,
              onOpenAutostart: _openAutostart,
            );
            if (choice == null) return;
            if (!await c.recordConsent()) {
              if (mounted) setState(() => _message = kReadFailed);
              return;
            }
            // Switch 2 is kept in the auto-read prefs; default ON, as chosen.
            if (!await c.setParse(choice.parse)) _message = kReadFailed;
            // Row 16: the details choice is written too, so no phone that agrees now is left on the fallback.
            if (!await c.setAlertDetails(choice.details)) _message = kReadFailed;
          }
          final r = await c.turnOn();
          if (!mounted) return;
          switch (r.outcome) {
            case TurnOnOutcome.on:
              break; // keeps a "could not save Parse" message, if any
            case TurnOnOutcome.denied:
              _message = _deniedText(r.denied!);
            case TurnOnOutcome.needsConsent:
            case TurnOnOutcome.failed:
              _message = kReadFailed;
          }
        } else {
          final r = await c.turnOff();
          if (!mounted) return;
          _message = switch (r) {
            TurnOffResult.off => null,
            TurnOffResult.stillOn => kReadStillOn,
          };
        }
        await _refresh();
      });

  Future<void> _onParse(bool on) => _runBusy(() async {
        final c = _c;
        if (c == null) return;
        _message = await c.setParse(on) ? null : kReadFailed;
        await _refresh();
      });

  /// The one-time card: either answer writes the key, which ends the card.
  Future<void> _onDetailsCard(bool details) => _runBusy(() async {
        final c = _c;
        if (c == null) return;
        _message = await c.setAlertDetails(details) ? null : kReadFailed;
        await _refresh();
      });

  Future<void> _onAlerts() async {
    final c = _c;
    final s = _state;
    if (c == null || s == null || _busy) return;
    final pick = await showDialog<bool>(
      context: context,
      builder: (_) => _AlertsDialog(showDetails: s.alertDetails),
    );
    if (pick == null || pick == s.alertDetails || !mounted) return;
    await _runBusy(() async {
      _message = await c.setAlertDetails(pick) ? null : kReadFailed;
      await _refresh();
    });
  }

  Future<void> _onAlertMinutes() async {
    final c = _c;
    final s = _state;
    if (c == null || s == null || _busy) return;
    final pick = await showAlertMinutesDialog(context, s.alertMinutes);
    if (pick == null || pick == s.alertMinutes || !mounted) return;
    await _runBusy(() async {
      _message = await c.setAlertMinutes(pick) ? null : kReadFailed;
      await _refresh();
    });
  }

  /// Only ever called from the user's tap on "Open Autostart settings".
  Future<void> _openAutostart() async {
    await _c?.openAutostartSettings();
  }

  Future<void> _onFix() => _runBusy(() async {
        final c = _c;
        if (c == null) return;
        final r = await c.turnOn();
        if (!mounted) return;
        if (r.outcome == TurnOnOutcome.denied) {
          _stillBlocked = true;
          await _refresh();
          if (mounted) await _openHelp();
        } else {
          _stillBlocked = false;
          await _refresh();
        }
      });

  Future<void> _openHelp() {
    final c = _c;
    return showRestrictedHelpSheet(
      context,
      onOpenAppSettings: () async {
        await c?.openAppSettings();
      },
    );
  }

  Future<void> _onDeleteHeld() async {
    final c = _c;
    if (c == null || _busy) return;
    final yes = await showDialog<bool>(context: context, builder: (_) => const _DeleteHeldDialog());
    if (yes != true || !mounted) return;
    await _runBusy(() async {
      final ok = await c.deleteHeld();
      if (!mounted) return;
      PillToast.show(ok ? kDeleteHeldDone : kDeleteHeldFailed);
      await _refresh();
    });
  }

  String _status(ReadingState s) {
    if (_busy) return kReadStatusWorking;
    final m = _message;
    if (m != null) return m;
    if (!s.available) return kReadStatusUnavailable;
    return s.on ? kReadStatusOn : kReadStatusOff;
  }

  String _fixSubtitle(ReadingState s) {
    if (_stillBlocked) return kFixStillBlocked;
    if (!s.smsAllowed && !s.notificationsAllowed) return kFixBoth;
    return !s.smsAllowed ? kFixSms : kFixNotifications;
  }

  @override
  Widget build(BuildContext context) {
    final s = _state;
    if (_c == null || s == null) return const SizedBox.shrink();
    final AppPalette palette = AppPalette.of(context);
    return Column(
      key: const Key('readingSection'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionLabel(kReadingSectionLabel, palette: palette),
        if (s.detailsChoiceNeeded) DetailsUpgradeCard(palette: palette, busy: _busy, onChoose: _onDetailsCard),
        SettingsCard(
          palette: palette,
          child: Column(
            children: [
              SettingsRowTarget(
                id: 'reading.read',
                child: SettingsToggle(
                  key: const Key('readingSwitch'),
                  palette: palette,
                  icon: Icons.sms_outlined,
                  label: kReadLabel,
                  subtitle: _status(s),
                  first: true,
                  value: s.on,
                  onChanged: (!s.available || _busy) ? null : _onSwitch,
                ),
              ),
              SettingsRowTarget(
                id: 'reading.parse',
                child: SettingsToggle(
                  key: const Key('parseSwitch'),
                  palette: palette,
                  icon: Icons.touch_app_outlined,
                  label: kParseLabel,
                  subtitle: s.on ? kConsentParseDesc : kParseGreyLine,
                  value: s.on && s.parseOn, // F6 (0.2.2): greyed AND shown off while Read is off; the stored choice is kept in the prefs
                  onChanged: (!s.available || !s.on || _busy) ? null : _onParse,
                ),
              ),
              SettingsRowTarget(
                id: 'reading.alerts',
                alsoFor: s.alertDetails ? const {} : const {'reading.hide'}, // no minutes row while alerts are generic
                child: SettingsLink(
                  key: const Key('alertsRow'),
                  palette: palette,
                  icon: Icons.notifications_active_outlined,
                  label: kAlertsLabel,
                  subtitle: s.alertDetails ? kAlertsDetails : kAlertsGeneric,
                  onTap: (s.available && !_busy) ? _onAlerts : null,
                ),
              ),
              if (s.alertDetails)
                SettingsRowTarget(
                  id: 'reading.hide',
                  child: SettingsLink(
                    key: const Key('alertMinutesRow'),
                    palette: palette,
                    icon: Icons.timer_outlined,
                    label: kAlertMinutesLabel,
                    subtitle: alertMinutesText(s.alertMinutes),
                    onTap: (s.available && !_busy) ? _onAlertMinutes : null,
                  ),
                ),
              if (s.autostartHelp)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
                  child: AutostartBlock(key: const Key('settingsAutostart'), onOpen: _openAutostart),
                ),
              if (s.broken)
                SettingsLink(
                  key: const Key('readingFixRow'),
                  palette: palette,
                  icon: Icons.build_circle_outlined,
                  label: kFixLabel,
                  subtitle: _fixSubtitle(s),
                  warningDot: true,
                  onTap: _busy ? null : _onFix,
                ),
              SettingsRowTarget(
                id: 'reading.trouble',
                child: SettingsLink(
                  key: const Key('readingHelpRow'),
                  palette: palette,
                  icon: Icons.help_outline,
                  label: kHelpRowLabel,
                  subtitle: kHelpRowSubtitle,
                  onTap: _openHelp,
                ),
              ),
              SettingsRowTarget(
                id: 'reading.deleteHeld',
                child: SettingsLink(
                  key: const Key('readingDeleteHeld'),
                  palette: palette,
                  icon: Icons.delete_sweep_outlined,
                  label: kDeleteHeldLabel,
                  subtitle: s.heldCount == 0 ? kDeleteHeldNone : deleteHeldSubtitle(s.heldCount),
                  onTap: (s.available && s.heldCount > 0 && !_busy) ? _onDeleteHeld : null,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// "What alerts show": Generic or Show details. Pops true for details. The
/// lock-screen note is in the dialog.
class _AlertsDialog extends StatelessWidget {
  const _AlertsDialog({required this.showDetails});
  final bool showDetails;

  @override
  Widget build(BuildContext context) {
    Widget option(Key key, String label, String desc, bool value) => SimpleDialogOption(
          key: key,
          onPressed: () => Navigator.of(context).pop(value),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                Icon(showDetails == value ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: Theme.of(context).textTheme.titleSmall),
                      Text(desc, style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
    return SimpleDialog(
      title: const Text(kAlertsDialogTitle),
      children: [
        option(const Key('alertsGeneric'), kAlertsGeneric, kAlertsGenericDesc, false),
        option(const Key('alertsDetails'), kAlertsDetails, kAlertsDetailsDesc, true),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
          child: Text(kAlertsRecordedNote, style: Theme.of(context).textTheme.bodySmall),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
          child: Text(kAlertsLockNote, style: Theme.of(context).textTheme.bodySmall),
        ),
      ],
    );
  }
}

class _DeleteHeldDialog extends StatelessWidget {
  const _DeleteHeldDialog();

  @override
  Widget build(BuildContext context) {
    const minSize = Size(64, 44);
    return AlertDialog(
      title: const Text(kDeleteHeldTitle),
      content: const Text(kDeleteHeldBody),
      actions: [
        TextButton(
          key: const Key('deleteHeldCancel'),
          style: TextButton.styleFrom(minimumSize: minSize),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text(kDeleteHeldCancel),
        ),
        FilledButton(
          key: const Key('deleteHeldConfirm'),
          style: FilledButton.styleFrom(minimumSize: minSize),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text(kDeleteHeldConfirm),
        ),
      ],
    );
  }
}

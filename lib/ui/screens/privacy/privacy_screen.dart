import 'package:flutter/material.dart';

import '../../../autoread/autoread_feature.dart';
import '../../../autoread/ui/privacy_autoread_copy.dart' show kPrivacyAutoRecordedTrail, kPrivacyBackgroundWrite, kPrivacyHeldDescription;
import '../../copy/data_copy.dart';
import '../../copy/privacy_copy.dart';
import '../../shell/routes.dart';
import '../../shell/secondary_scaffold.dart';
import '../../theme/app_colors.dart';
import '../backup/backup_widgets.dart';
import '../settings/settings_widgets.dart';

/// B32: Settings > Privacy and security > Privacy and your data. Static text
/// only (no data read, no network): what is stored on the phone, what leaves
/// it, the backup-file warning (W1), the cloud-sync warning (W2) and a link
/// row to Backup and restore. All wording is in `ui/copy/`.
class PrivacyScreen extends StatelessWidget {
  /// [autoRead] is true in the auto-read build (0.1.3 F1): its Privacy sentence
  /// names the SMS and notification permission. Tests pass it explicitly.
  const PrivacyScreen({super.key, this.autoRead = kAutoReadCompiled});

  final bool autoRead;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return SecondaryScaffold(
      title: kPrivacyTitle,
      followPalette: true,
      body: ListView(
        key: const Key('privacyScroll'),
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 0, 2, 12),
            child: Text(
              autoRead ? kPrivacySentenceAutoRead : kPrivacySentenceStandard,
              key: const Key('privacySentence'),
              style: TextStyle(fontSize: 15, height: 1.4, fontWeight: FontWeight.w800, color: palette.ink),
            ),
          ),
          _Section(
            palette: palette,
            icon: Icons.folder_outlined,
            title: kPrivacyStoredTitle,
            children: [
              _Para(palette, kPrivacyStoredBody),
              _Para(palette, autoRead ? kPrivacyStoredReceiverDetails : kPrivacyStoredReceiverDetailsStandard),
              if (autoRead) _Para(palette, kPrivacyHeldDescription, key: const Key('privacyHeldDescription')),
              if (autoRead) _Para(palette, kPrivacyAutoRecordedTrail, key: const Key('privacyAutoRecordedTrail')),
              if (autoRead) _Para(palette, kPrivacyBackgroundWrite, key: const Key('privacyBackgroundWrite')),
              _Para(palette, kPrivacyStoredAgentNumber),
              _Para(palette, kPrivacyAirtimeOtherNumber, key: const Key('privacyAirtimeOtherNumber')),
              _Para(palette, kPrivacyStoredRememberedAnswers),
              _Para(palette, '$kUninstallErasesNotice $kPhoneTransferNotice'),
            ],
          ),
          _LeavesSection(palette: palette),
          _Section(
            palette: palette,
            icon: Icons.description_outlined,
            title: kPrivacyBackupFilesTitle,
            children: [
              _Para(palette, kPrivacyBackupFilesBody),
              BackupWarning(palette: palette, text: kBackupFileWarning, bottomGap: 0),
            ],
          ),
          _Section(
            palette: palette,
            icon: Icons.sync_problem_outlined,
            title: kPrivacyCloudTitle,
            children: [_Para(palette, kCloudSyncNotice)],
          ),
          SettingsCard(
            palette: palette,
            child: SettingsLink(
              palette: palette,
              icon: Icons.backup_outlined,
              label: kPrivacyBackupRowTitle,
              subtitle: kPrivacyBackupRowSubtitle,
              first: true,
              onTap: () => Navigator.of(context).pushNamed(Routes.backup),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 14, 2, 0),
            child: BackupCard(palette: palette, children: [_Para(palette, kIndependenceFull, key: const Key('privacyIndependence'))]),
          ),
        ],
      ),
    );
  }
}

/// 0.1.2 S11a (A6): "What leaves the phone". The detail (what exactly is sent,
/// how often, and that it can be switched off) is behind a 44 px toggle,
/// collapsed at first; the "goes online once" line stays visible OUTSIDE it.
class _LeavesSection extends StatefulWidget {
  const _LeavesSection({required this.palette});

  final AppPalette palette;

  @override
  State<_LeavesSection> createState() => _LeavesSectionState();
}

class _LeavesSectionState extends State<_LeavesSection> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    return _Section(
      palette: palette,
      icon: Icons.cloud_outlined,
      title: kPrivacyLeavesTitle,
      children: [
        Semantics(
          container: true,
          button: true,
          expanded: _open,
          label: kPrivacyLeavesToggle,
          excludeSemantics: true,
          onTap: () => setState(() => _open = !_open),
          child: InkWell(
            key: const Key('privacyLeavesToggle'),
            onTap: () => setState(() => _open = !_open),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      kPrivacyLeavesToggle,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: palette.primary),
                    ),
                  ),
                  Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: palette.primary),
                ],
              ),
            ),
          ),
        ),
        if (_open) ...[
          _Para(palette, kNetworkDisclosure, key: const Key('privacyLeavesDetail')),
          _Para(palette, kPrivacyLeavesBody),
        ],
        _Para(palette, kPrivacyCheckNowOnce, bold: true, key: const Key('privacyCheckNowOnce')),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.palette, required this.icon, required this.title, required this.children});

  final AppPalette palette;
  final IconData icon;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: BackupCard(
        palette: palette,
        children: [
          Row(
            children: [
              SettingsRowIcon(icon: icon, palette: palette),
              const SizedBox(width: 10),
              Expanded(
                // S11b (CB5): the section title is a heading for a screen reader.
                child: Semantics(
                  header: true,
                  container: true,
                  child: Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: palette.ink)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }
}

class _Para extends StatelessWidget {
  const _Para(this.palette, this.text, {this.bold = false, super.key});

  final AppPalette palette;
  final String text;
  final bool bold;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: TextStyle(
        fontSize: 13.5,
        height: 1.45,
        color: palette.ink,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
      ),
    ),
  );
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../data/db/analytics_dao.dart';
import '../../../data/db/classification_dao.dart';
import '../../../data/prefs/app_prefs.dart';
import '../../../domain/format/ksh_amount.dart';
import '../../../domain/format/money.dart';
import '../../theme/app_colors.dart';
import '../add/receiver_card.dart' show receiverFieldMaxLength;
import 'copy_button.dart';
import 'edit_category_picker.dart';
import 'edit_category_row.dart';
import 'edit_header.dart';
import 'edit_lock_parts.dart';
import 'edit_results.dart';
import 'edit_rows.dart';
import 'edit_rule.dart';
import 'edit_sheet_shell.dart';
import 'edit_type_modal.dart';
import 'sheet_parts.dart';
import 'withdrawal_use_section.dart';

export 'edit_results.dart';

/// §ANALYTICS.EDIT_SHEET — the edit-transaction form (F7, 0.2.3: the compact layout of mock mk-edit-sheet,
/// PM-signed 02-12-2026). Header line `Name · Type · Code`, one bordered block of rows (pencil = type in
/// place, padlock = read from the message), the withdrawal note, the padlock caption, the Category line
/// (`Category: <chip> | Change | Rule`) and a pinned Cancel / Save footer. The pieces are in edit_header.dart,
/// edit_rows.dart, edit_category_row.dart, edit_rule.dart and edit_sheet_shell.dart; this file holds the
/// state and the save. Same field set and the same DAO call as before: Amount + Date/time + Classification
/// for every type, plus (non-Cash) Receiver/Business/Merchant name, (Send Money) Phone, (Paybill) Account
/// number and Transaction cost. Classification re-pick uses the real Add-flow pickers, locked to the row's
/// own type (the flat list for Cash).
class AnalyticsEditSheet extends StatefulWidget {
  const AnalyticsEditSheet({
    super.key,
    required this.db,
    required this.tx,
    required this.palette,
    this.lockMessageFields,
    this.fulizaPaid,
    this.ruleHook = const EditRuleHook(),
  });

  final Database db;
  final AnalyticsTransactionRow tx;
  final AppPalette palette;

  /// 0.2.0 S9: for a row read from an M‑Pesa message, amount, date and time, phone / account / agent number
  /// and transaction cost are shown read-only (the message's own figures); name and category stay editable.
  /// null = [EditLockSwitch.messageRowsReadOnly] (the debug flavor only), so the signed 0.1.3 standard build is unchanged.
  final bool? lockMessageFields;

  /// 0.2.0 S9: set when a Fuliza borrowing paid for this row (looked up by code); draws "How it was paid".
  final FulizaPaidInfo? fulizaPaid;

  /// 0.2.3 F7: the Rule button's rules (default: the app's; none wired = no Rule button).
  final EditRuleHook ruleHook;

  @override
  State<AnalyticsEditSheet> createState() => _EditTransactionSheetState();
}

class _EditTransactionSheetState extends State<AnalyticsEditSheet> {
  late final _amountController = TextEditingController(text: (widget.tx.amountCents / 100).toStringAsFixed(2));
  late final _labelController = TextEditingController(text: widget.tx.counterpartyLabel ?? '');
  late final _phoneController = TextEditingController(text: widget.tx.counterpartyPhone ?? '');
  late final _accountController = TextEditingController(text: widget.tx.paybillAccountNumber ?? '');
  late final _agentNumberController = TextEditingController(text: widget.tx.agentNumber ?? '');
  late final _costController = TextEditingController(
    text: widget.tx.transactionCostCents == null ? '' : (widget.tx.transactionCostCents! / 100).toStringAsFixed(2),
  );

  /// "Record receiver details" (the existing preference): the Copy buttons and the Rule button show
  /// only while it is on. Off until it has been read.
  bool _showCopy = false;

  /// Who the Rule button is about (null = no Rule button).
  EditRuleTarget? _rule;

  @override
  void initState() {
    super.initState();
    unawaited(_readDetails());
  }

  Future<void> _readDetails() async {
    final on = await AppPrefs.readCaptureIdentityPreference();
    final rule = await widget.ruleHook.target(widget.tx, detailsOn: on);
    if (mounted) {
      setState(() {
        _showCopy = on;
        _rule = rule;
      });
    }
  }

  Future<void> _openRule() async {
    final target = _rule;
    if (target == null) return;
    await widget.ruleHook.open(context, target);
  }

  /// A Copy button beside a field while the receiver-details switch is on.
  Widget? _copy(TextEditingController c, String what) =>
      _showCopy ? CopyFieldButton(controller: c, palette: widget.palette, what: what) : null;

  /// 0.2.1: the withdrawal's "What was this money for?" change (null = untouched).
  WithdrawalPick? _wdPick;

  late DateTime _occurredAt = widget.tx.occurredAt;
  late int _classificationId = widget.tx.classificationId;
  late String _classificationName = widget.tx.classificationName;

  bool get _isCash => widget.tx.sourceType == 'CASH';

  /// The message's own figures are read-only (see [AnalyticsEditSheet.lockMessageFields]).
  bool get _locked => (widget.lockMessageFields ?? EditLockSwitch.messageRowsReadOnly) && widget.tx.fromMessage && !_isCash;
  bool get _isAirtime => widget.tx.sourceType == 'AIRTIME';
  bool get _isWithdrawal => widget.tx.sourceType == 'AGENT_WITHDRAWAL';

  // ED1: the fields follow the type. Cash and Airtime have no name field;
  // Airtime also has no cost field (it stays as stored, 0).
  bool get _hasName => !_isCash && widget.tx.sourceType != 'AIRTIME';
  bool get _hasCost => _hasName;

  @override
  void dispose() {
    _amountController.dispose();
    _labelController.dispose();
    _phoneController.dispose();
    _accountController.dispose();
    _agentNumberController.dispose();
    _costController.dispose();
    super.dispose();
  }

  int? _parsedAmountCents() => parseKshCents(_amountController.text);

  /// An empty cost means 0 (T6's cost-optional precedent); a typed one must
  /// be a valid non-negative amount, else `null` (the form will not save).
  int? _parsedCostCents() {
    final text = _costController.text.trim();
    return text.isEmpty ? 0 : parseKshCents(text, allowZero: true);
  }

  bool get _canSave => _parsedAmountCents() != null && (!_hasCost || _parsedCostCents() != null);

  /// Blank identity fields are stored as NULL, never `''`.
  String? _orNull(TextEditingController c) {
    final t = c.text.trim();
    return t.isEmpty ? null : t;
  }

  Future<void> _pickDateTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _occurredAt,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      builder: (ctx, child) => Theme(data: analyticsPickerTheme(widget.palette), child: child!),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_occurredAt),
      builder: (ctx, child) => Theme(data: analyticsPickerTheme(widget.palette), child: child!),
    );
    if (time == null || !mounted) return;
    setState(() => _occurredAt = DateTime(date.year, date.month, date.day, time.hour, time.minute));
  }

  Future<void> _openClassificationPicker() async {
    final selected = await showModalBottomSheet<ClassificationItem>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true, // keep the header (title, Delete) below the status bar
      backgroundColor: Colors.transparent,
      // The sheet and the Add-flow pickers inside it follow the app's palette
      // (dark when the app is dark).
      builder: (ctx) => Theme(
        data: analyticsPickerTheme(widget.palette),
        child: EditClassificationPickerSheet(db: widget.db, sourceType: widget.tx.sourceType, palette: widget.palette),
      ),
    );
    if (selected != null && mounted) {
      setState(() {
        _classificationId = selected.id;
        _classificationName = selected.name;
      });
    }
  }

  void _save() {
    final amountCents = _parsedAmountCents();
    if (amountCents == null || !_canSave) return;
    Navigator.of(context).pop(
      AnalyticsEditResult(
        amountCents: amountCents,
        transactionOccurredAt: _occurredAt.millisecondsSinceEpoch,
        classificationId: _classificationId,
        // Airtime has no name field: its stored label is written back as it was.
        counterpartyLabel: _isCash ? null : (_hasName ? _orNull(_labelController) : widget.tx.counterpartyLabel),
        counterpartyPhone: (!_isCash && widget.tx.sourceType == 'SEND_MONEY') ? _orNull(_phoneController) : null,
        paybillAccountNumber: (!_isCash && widget.tx.sourceType == 'PAYBILL') ? _orNull(_accountController) : null,
        transactionCostCents: _isCash ? null : (_hasCost ? _parsedCostCents() : (widget.tx.transactionCostCents ?? 0)),
        agentNumber: _isWithdrawal ? _orNull(_agentNumberController) : null,
        withdrawalPick: _isWithdrawal ? _wdPick : null,
      ),
    );
  }

  String get _labelFieldLabel => switch (widget.tx.sourceType) {
    'PAYBILL' => 'Business name',
    'BUY_GOODS' => 'Merchant name',
    'AGENT_WITHDRAWAL' => 'Agent name',
    _ => 'Receiver name',
  };

  /// An editable row (or its locked twin while the message owns the figure). [copyWhat] adds the Copy button.
  Widget _row(
    String label,
    TextEditingController c,
    Key fieldKey, {
    Key? lockedKey,
    String? copyWhat,
    TextInputType? keyboard,
    bool live = false,
    bool money = false,
    bool digitsOnly = false,
    int? maxLength,
    String? errorText,
    bool lockable = false,
    String? lockedText,
  }) {
    final trailing = copyWhat == null ? null : _copy(c, copyWhat);
    if (lockable && _locked) {
      final text = lockedText ?? (c.text.trim().isEmpty ? 'None' : c.text);
      return EditLockedRow(
        key: lockedKey,
        palette: widget.palette,
        label: label,
        text: text,
        trailing: copyWhat != null && c.text.trim().isNotEmpty ? trailing : null,
      );
    }
    return EditFieldRow(
      palette: widget.palette,
      label: label,
      controller: c,
      fieldKey: fieldKey,
      keyboard: keyboard,
      onChanged: live ? () => setState(() {}) : null,
      money: money,
      digitsOnly: digitsOnly,
      maxLength: maxLength,
      errorText: errorText,
      trailing: trailing,
    );
  }

  List<Widget> _rows() {
    final p = widget.palette;
    final tx = widget.tx;
    final dateText = fmtEditDateTime(_occurredAt, DateTime.now());
    return [
      _row(
        'Amount (Ksh)',
        _amountController,
        const Key('editAmountField'),
        lockable: true,
        lockedKey: const Key('editAmountLocked'),
        keyboard: const TextInputType.numberWithOptions(decimal: true),
        live: true,
        money: true,
        errorText: _amountController.text.trim().isNotEmpty && _parsedAmountCents() == null ? kshAmountHelp : null,
      ),
      if (_locked)
        EditLockedRow(
          key: const Key('editDateLockedRow'),
          palette: p,
          label: 'Date & time',
          text: dateText,
          valueKey: const Key('editDateTimeText'),
        )
      else
        EditDateRow(palette: p, text: dateText, onTap: _pickDateTime),
      if (_hasName) ...[
        EditFieldRow(
          palette: p,
          label: _labelFieldLabel,
          controller: _labelController,
          fieldKey: const Key('editLabelField'),
          maxLength: receiverFieldMaxLength,
        ),
        if (_isWithdrawal)
          _row(
            'Agent number',
            _agentNumberController,
            const Key('editAgentNumberField'),
            lockable: true,
            lockedKey: const Key('editAgentNumberLocked'),
            copyWhat: 'agent number',
            keyboard: TextInputType.number,
            digitsOnly: true,
            maxLength: 20,
          ),
        if (tx.sourceType == 'SEND_MONEY')
          _row(
            'Phone',
            _phoneController,
            const Key('editPhoneField'),
            lockable: true,
            lockedKey: const Key('editPhoneLocked'),
            copyWhat: 'phone number',
            keyboard: TextInputType.phone,
            maxLength: receiverFieldMaxLength,
          ),
        if (tx.sourceType == 'PAYBILL')
          _row(
            'Account number',
            _accountController,
            const Key('editAccountField'),
            lockable: true,
            lockedKey: const Key('editAccountLocked'),
            copyWhat: 'account number',
            maxLength: receiverFieldMaxLength,
          ),
      ],
      if (_hasCost)
        _row(
          'Transaction cost (Ksh)',
          _costController,
          const Key('editCostField'),
          lockable: true,
          lockedKey: const Key('editCostLocked'),
          keyboard: const TextInputType.numberWithOptions(decimal: true),
          live: true,
          money: true,
          errorText: _parsedCostCents() == null ? 'Enter a cost from 0 to 10,000,000.00' : null,
        ),
    ];
  }

  /// FN1 long sentence: the edit sheet only, never on a list row.
  Widget _withdrawalNote(AppPalette p) => Container(
    key: const Key('editWithdrawalNote'),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(color: p.track, borderRadius: const BorderRadius.all(Radius.circular(10))),
    child: Semantics(
      liveRegion: true,
      child: Text(
        'Not counted as spending, only the fee of ${kshTrim(_parsedCostCents()!)}.',
        style: TextStyle(fontSize: 11.5, height: 1.4, color: p.mutedInk),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final tx = widget.tx;
    return EditSheetShell(
      palette: p,
      footer: AnalyticsSheetActions(
        palette: p,
        cancelKey: const Key('editCancelButton'),
        primaryKey: const Key('editSaveButton'),
        primaryLabel: 'Save',
        onPrimary: _canSave ? _save : null,
      ),
      children: [
        EditTitleRow(palette: p, onDelete: () => Navigator.of(context).pop(const AnalyticsDeleteRequest())),
        EditHeaderLine(
          palette: p,
          name: tx.displayName,
          sourceType: tx.sourceType,
          code: _isCash ? null : tx.displayCode,
          onTypeTap: () => showEditTypeModal(context, p),
        ),
        // 0.2.0 S9: "How it was paid" (read-only Fuliza tags) for a row a Fuliza borrowing paid for.
        if (widget.fulizaPaid != null)
          EditFulizaBlock(
            palette: p,
            amountCents: tx.amountCents,
            drawCents: widget.fulizaPaid!.drawCents,
            onTap: () => Navigator.of(context).pop(const AnalyticsOpenFuliza()),
          ),
        EditRowsBlock(palette: p, rows: _rows()),
        if (_hasCost && _isWithdrawal && _parsedCostCents() != null) _withdrawalNote(p),
        if (_locked) EditLockedCaption(palette: p),
        if (_isAirtime)
          // Row 17: the kind of an airtime row is its category; it is set by the message and cannot be changed.
          EditAirtimeCategory(palette: p, name: _classificationName)
        else
          EditCategoryRow(
            palette: p,
            name: _classificationName,
            onChange: _openClassificationPicker,
            onRule: _rule == null ? null : _openRule,
          ),
        if (_isWithdrawal)
          WithdrawalUseSection(
            db: widget.db,
            palette: p,
            tx: tx,
            onChanged: (changed, id) => _wdPick = changed ? WithdrawalPick(id) : null,
            onOpenEntry: (id) => Navigator.of(context).pop(AnalyticsOpenLinked(id)),
          ),
      ],
    );
  }
}

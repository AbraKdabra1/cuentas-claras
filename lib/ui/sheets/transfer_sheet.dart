import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/accounts.dart';
import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets/account_widgets.dart';
import '../widgets/common.dart';
import '../widgets/form_fields.dart';
import '../widgets/glass.dart';
import '../widgets/goal_widgets.dart';

/// Abre "Transferir" entre dos cuentas (§5o), con la de origen, la de destino
/// y el monto ya puestos si se dan. Devuelve `true` si se registró.
Future<bool> showTransferSheet(
  BuildContext context, {
  Account? from,
  Account? to,
  int? cents,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final message = await showGlassSheet<String>(
    context: context,
    builder: (_) => TransferSheet(from: from, to: to, cents: cents),
  );
  if (message == null) return false;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
  return true;
}

class TransferSheet extends StatefulWidget {
  const TransferSheet({super.key, this.from, this.to, this.cents});

  final Account? from;
  final Account? to;
  final int? cents;

  @override
  State<TransferSheet> createState() => _TransferSheetState();
}

class _TransferSheetState extends State<TransferSheet> {
  late final _amount = TextEditingController(
    text: widget.cents == null ? '' : formatMoneyInput(widget.cents!),
  );
  final _note = TextEditingController();
  int? _fromId;
  int? _toId;

  /// Meta para la que se aparta o de la que se toma (§5aa).
  int? _goalId;
  late DateTime _date;
  bool _saving = false;
  String? _amountError;
  String? _accountError;

  AppState get _state => AppScope.read(context);

  @override
  void initState() {
    super.initState();
    final state = AppScope.read(context);
    _date = state.today;
    final accounts = state.activeAccounts;
    _fromId = widget.from?.id ?? state.mainAccount?.id ?? accounts.firstOrNull?.id;
    // Por defecto, a la primera de ahorro (o a otra cualquiera).
    _toId =
        widget.to?.id ??
        accounts.where((a) => a.type.isSaving && a.id != _fromId).firstOrNull?.id ??
        accounts.where((a) => a.id != _fromId).firstOrNull?.id;
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final amount = readAmount(_amount.text);
    final from = _state.accountById(_fromId);
    final to = _state.accountById(_toId);
    final accountError = from == null || to == null
        ? 'Elige de qué cuenta y a cuál'
        : from.id == to.id
        ? 'Elige dos cuentas distintas'
        : null;
    if (amount.error != null || accountError != null) {
      setState(() {
        _amountError = amount.error;
        _accountError = accountError;
      });
      return;
    }
    final nav = Navigator.of(context);
    setState(() => _saving = true);
    final note = _note.text.trim();
    final kind = await _state.transfer(
      from: from!,
      to: to!,
      cents: amount.cents!,
      date: _date,
      note: note.isEmpty ? null : note,
      goalId: _goalId,
    );
    nav.pop(switch (kind) {
      TransferKind.saving => 'Apartaste ${formatMoney(amount.cents!)}',
      TransferKind.withdrawal =>
        'Retiraste ${formatMoney(amount.cents!)} de tu ahorro',
      TransferKind.neutral => 'Transferencia registrada',
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final accounts = state.activeAccounts;
    final from = state.accountById(_fromId);
    final to = state.accountById(_toId);
    final kind = from == null || to == null || from.id == to.id
        ? null
        : transferKind(from, to);

    return SheetBody(
      fields: [
        Text('Transferir', style: theme.textTheme.titleLarge),
        const SizedBox(height: 12),
        AmountField(
          key: const ValueKey('transfer-amount'),
          controller: _amount,
          // Con el monto puesto basta con guardar: sin teclado encima.
          autofocus: widget.cents == null,
          color: context.appColors.saving,
          errorText: _amountError,
          onChanged: (_) {
            if (_amountError != null) setState(() => _amountError = null);
          },
        ),
        const SectionLabel('De'),
        AccountChips(
          key: const ValueKey('transfer-from'),
          accounts: accounts,
          selectedId: _fromId,
          onSelected: (id) => setState(() {
            _fromId = id;
            if (_toId == id) _toId = null;
            _accountError = null;
          }),
        ),
        const SectionLabel('A'),
        AccountChips(
          key: const ValueKey('transfer-to'),
          accounts: [
            for (final a in accounts)
              if (a.id != _fromId) a,
          ],
          selectedId: _toId,
          onSelected: (id) => setState(() {
            _toId = id;
            _accountError = null;
          }),
        ),
        if (_accountError != null) ErrorText(_accountError!),
        if (kind != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(child: Text(transferKindText(kind), style: muted)),
              ],
            ),
          ),
        if (kind != null &&
            kind != TransferKind.neutral &&
            state.openGoals.isNotEmpty) ...[
          const SizedBox(height: 16),
          GoalDropdown(
            key: const ValueKey('transfer-goal'),
            label: kind == TransferKind.saving
                ? 'Para la meta (opcional)'
                : 'De la meta (opcional)',
            goals: state.openGoals,
            value: _goalId,
            onChanged: (id) => setState(() => _goalId = id),
          ),
        ],
        const SectionLabel('Fecha'),
        DateChips(
          value: _date,
          today: state.today,
          onChanged: (d) => setState(() => _date = d),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _note,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Nota (opcional)',
            border: OutlineInputBorder(),
          ),
        ),
      ],
      actions: [
        Expanded(
          child: FilledButton(
            onPressed: _saving ? null : () => unawaited(_save()),
            child: const Text('Transferir'),
          ),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets/account_widgets.dart';
import '../widgets/common.dart';
import '../widgets/form_fields.dart';
import '../widgets/glass.dart';

/// Qué se registra en una deuda desde su detalle.
enum DebtAction {
  /// Pago o abono (puede contar como gasto, salvo en tarjetas).
  payment,

  /// "Me prestó más": sube el saldo.
  charge,

  /// Actualizar el saldo al del estado de cuenta.
  adjust,
}

/// Abre la hoja para una acción nueva (`action`) o para ver/editar un
/// movimiento existente (`move`). `initialCents` sugiere el monto (p. ej. lo
/// que falta del estado de cuenta de la tarjeta). Al cerrar muestra el aviso.
Future<void> showDebtMoveSheet(
  BuildContext context, {
  required Debt debt,
  DebtAction? action,
  DebtMove? move,
  int? initialCents,
}) async {
  assert((action == null) != (move == null), 'action o move, no ambos');
  final messenger = ScaffoldMessenger.of(context);
  final message = await showGlassSheet<String>(
    context: context,
    builder: (_) => DebtMoveSheet(
      debt: debt,
      action:
          action ??
          switch (move!.kind) {
            DebtMoveKind.payment => DebtAction.payment,
            DebtMoveKind.charge => DebtAction.charge,
            DebtMoveKind.adjust => DebtAction.adjust,
          },
      move: move,
      initialCents: initialCents,
    ),
  );
  if (message == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Nombre de un movimiento sin gasto para el historial.
String debtMoveLabel(DebtMove m, Debt d) => switch (m.kind) {
  DebtMoveKind.payment when d.type == DebtType.card => 'Pago a la tarjeta',
  DebtMoveKind.payment => 'Pago',
  DebtMoveKind.charge => 'Préstamo adicional',
  DebtMoveKind.adjust => 'Ajuste de saldo',
};

class DebtMoveSheet extends StatefulWidget {
  const DebtMoveSheet({
    super.key,
    required this.debt,
    required this.action,
    this.move,
    this.initialCents,
  });

  final Debt debt;
  final DebtAction action;
  final DebtMove? move;
  final int? initialCents;

  @override
  State<DebtMoveSheet> createState() => _DebtMoveSheetState();
}

class _DebtMoveSheetState extends State<DebtMoveSheet> {
  late final AppState _state = AppScope.read(context);
  late final TextEditingController _amount;
  late final TextEditingController _note;
  late DateTime _date;
  bool _countsAsExpense = true;

  /// Cuenta de la que sale el pago o a la que entra lo prestado (§5o).
  int? _accountId;

  String? _amountError;
  String? _dateError;
  String? _saveError;
  bool _saving = false;

  Debt get _debt => widget.debt;
  DebtMove? get _move => widget.move;
  bool get _isCard => _debt.type == DebtType.card;

  /// Los ajustes no se editan: si estuvo mal, se borra y se vuelve a ajustar.
  bool get _readOnly => _move?.kind == DebtMoveKind.adjust;

  @override
  void initState() {
    super.initState();
    final m = _move;
    final suggested = widget.initialCents;
    _amount = TextEditingController(
      text: m != null
          ? formatMoneyInput(m.amountCents.abs())
          : suggested == null
          ? ''
          : formatMoneyInput(suggested),
    );
    _note = TextEditingController(text: m?.note ?? '');
    _date = m?.date ?? _state.today;
    // Una tarjeta, de la cuenta con la que dijo que la paga (§5ai).
    _accountId = m == null
        ? _state.spendFrom(_debt.accountId)?.id
        : m.accountId;
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  String get _title {
    final m = _move;
    if (m != null) return debtMoveLabel(m, _debt);
    return switch (widget.action) {
      DebtAction.payment => _isCard ? 'Pagar la tarjeta' : 'Registrar pago',
      DebtAction.charge => 'Me prestó más',
      DebtAction.adjust => 'Actualizar saldo',
    };
  }

  Future<void> _save() async {
    if (_saving) return;
    final text = _amount.text.trim();
    final cents = parseMoney(text);
    final isAdjust = widget.action == DebtAction.adjust;
    final amountError = text.isEmpty
        ? 'Escribe el monto'
        : cents == null || (cents == 0 && !isAdjust)
        ? 'Monto no válido'
        : null;
    final dateError = _date.isBefore(_debt.openingDate)
        ? 'No puede ser antes del saldo inicial '
              '(${formatDateLong(_debt.openingDate, _state.today)})'
        : null;
    if (amountError != null || dateError != null) {
      setState(() {
        _amountError = amountError;
        _dateError = dateError;
      });
      return;
    }

    final note = _note.text.trim();
    final nav = Navigator.of(context);
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final String message;
      final m = _move;
      if (m != null) {
        final sign = m.amountCents < 0 ? -1 : 1;
        await _state.updateDebtMove(
          m.copyWith(
            date: _date,
            amountCents: sign * cents!,
            note: () => note.isEmpty ? null : note,
            accountId: () => _accountId,
          ),
        );
        message = 'Cambios guardados';
      } else {
        switch (widget.action) {
          case DebtAction.payment:
            final counts = _countsAsExpense && !_isCard;
            await _state.addDebtPayment(
              _debt,
              cents: cents!,
              date: _date,
              note: note.isEmpty ? null : note,
              countsAsExpense: counts,
              accountId: _accountId,
            );
            message = counts
                ? 'Pago registrado (cuenta como gasto)'
                : 'Pago registrado';
          case DebtAction.charge:
            await _state.addDebtCharge(
              _debt,
              cents: cents!,
              date: _date,
              note: note.isEmpty ? null : note,
              accountId: _accountId,
            );
            message = 'Préstamo adicional registrado';
          case DebtAction.adjust:
            final diff = await _state.adjustDebtBalance(
              _debt,
              cents!,
              date: _date,
            );
            message = diff == 0 ? 'El saldo ya era ese' : 'Saldo actualizado';
        }
      }
      nav.pop(message);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'No se pudo guardar. Intenta de nuevo. ($e)';
      });
    }
  }

  Future<void> _delete() async {
    final nav = Navigator.of(context);
    setState(() => _saving = true);
    try {
      await _state.deleteDebtMove(_move!);
      nav.pop('Movimiento eliminado');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'No se pudo eliminar. Intenta de nuevo. ($e)';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = context.appColors;
    final today = state.today;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final m = _move;

    final List<Widget> fields;
    if (_readOnly) {
      fields = [
        Text(_title, style: theme.textTheme.titleLarge),
        const SizedBox(height: 12),
        Text(
          '${formatMoney(m!.amountCents, signed: true)} el '
          '${formatDateLong(m.date, today)}.',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(
          'Si estuvo mal, bórralo y vuelve a actualizar el saldo.',
          style: muted,
        ),
      ];
    } else {
      final isAdjust = widget.action == DebtAction.adjust;
      fields = [
        Text(_title, style: theme.textTheme.titleLarge),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(_debt.name, style: muted),
        ),
        if (isAdjust)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'Escribe el saldo que marca tu estado de cuenta o la app del '
              'banco. Hoy la app calcula '
              '${formatMoney(state.statusOf(_debt).balanceCents)}; la '
              'diferencia se guarda como ajuste.',
              style: muted,
            ),
          ),
        SectionLabel(switch (widget.action) {
          DebtAction.payment => 'Monto pagado',
          DebtAction.charge => 'Monto que te prestó',
          DebtAction.adjust => 'Saldo real',
        }),
        AmountField(
          key: const ValueKey('debt-move-amount'),
          controller: _amount,
          color: switch (widget.action) {
            DebtAction.payment => colors.income,
            DebtAction.charge => colors.expense,
            DebtAction.adjust => theme.colorScheme.onSurface,
          },
          autofocus: m == null,
          errorText: _amountError,
          onChanged: (_) => setState(() => _amountError = null),
        ),
        const SectionLabel('Fecha'),
        DateChips(
          value: _date,
          today: today,
          onChanged: (d) => setState(() {
            _date = d;
            _dateError = null;
          }),
        ),
        if (_dateError != null) ErrorText(_dateError!),
        if (!isAdjust && state.hasAccounts) ...[
          SectionLabel(
            widget.action == DebtAction.charge ? 'A la cuenta' : 'Desde',
          ),
          AccountChips(
            key: const ValueKey('debt-move-account'),
            accounts: [
              for (final a in state.accounts)
                if (!a.archived || a.id == _accountId) a,
            ],
            selectedId: _accountId,
            allowNone: true,
            onSelected: (id) => setState(() => _accountId = id),
          ),
        ],
        if (widget.action == DebtAction.payment && m == null) ...[
          const SizedBox(height: 8),
          if (_isCard)
            Text(
              'El pago de la tarjeta no cuenta como gasto: tus compras con '
              'ella ya se contaron.',
              style: muted,
            )
          else
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Contarlo como gasto'),
              subtitle: Text(
                _countsAsExpense
                    ? 'Cuenta en tus gastos del mes (Deudas y tarjetas).'
                    : 'Solo baja el saldo. Úsalo si lo que compraste con ese '
                          'dinero ya lo registraste como gasto.',
              ),
              value: _countsAsExpense,
              onChanged: (v) => setState(() => _countsAsExpense = v),
            ),
        ],
        if (!isAdjust) ...[
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('debt-move-note'),
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 80,
            decoration: const InputDecoration(
              labelText: 'Nota (opcional)',
              border: OutlineInputBorder(),
              counterText: '',
            ),
          ),
        ],
      ];
    }

    return SheetBody(
      fields: [...fields, if (_saveError != null) ErrorText(_saveError!)],
      actions: [
        if (m != null) ...[
          TextButton.icon(
            onPressed: _saving ? null : _delete,
            icon: const Icon(Icons.delete_outline_rounded),
            label: const Text('Eliminar'),
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
            ),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: _readOnly
              ? OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cerrar'),
                )
              : FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(m == null ? 'Guardar' : 'Guardar cambios'),
                ),
        ),
      ],
    );
  }
}

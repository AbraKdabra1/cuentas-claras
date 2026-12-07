import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/periods.dart';
import '../../core/recurrence.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets/account_widgets.dart';
import '../widgets/common.dart';
import '../widgets/debt_widgets.dart';
import '../widgets/form_fields.dart';
import '../widgets/glass.dart';

/// Abre la hoja de captura: movimiento nuevo (gasto, salvo otro
/// `initialKind`) o, con `txn`, edición. `initialDebtId` liga el gasto nuevo
/// a una deuda (p. ej. "Registrar compra" desde una tarjeta). Al cerrarse
/// muestra el aviso que corresponda (con "Deshacer" si se borró).
Future<void> showTxnEditor(
  BuildContext context, {
  Txn? txn,
  TxnKind? initialKind,
  int? initialDebtId,
}) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final result = await showGlassSheet<_EditorResult>(
    context: context,
    builder: (_) => TxnEditorSheet(
      txn: txn,
      initialKind: initialKind,
      initialDebtId: initialDebtId,
    ),
  );
  switch (result) {
    case null:
      return;
    case _Deleted(:final txn):
      deleteTxnWithUndo(messenger, state, txn);
    case _Saved(:final message):
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
  }
}

/// Borra el movimiento y ofrece "Deshacer" (lo vuelve a insertar con su id).
void deleteTxnWithUndo(
  ScaffoldMessengerState messenger,
  AppState state,
  Txn txn,
) {
  unawaited(state.deleteTxn(txn));
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: const Text('Movimiento eliminado'),
        // Con acción, el SnackBar no se cierra solo salvo que se pida.
        persist: false,
        action: SnackBarAction(
          label: 'Deshacer',
          onPressed: () => unawaited(state.restoreTxn(txn)),
        ),
      ),
    );
}

sealed class _EditorResult {
  const _EditorResult();
}

final class _Saved extends _EditorResult {
  const _Saved(this.message);
  final String message;
}

final class _Deleted extends _EditorResult {
  const _Deleted(this.txn);
  final Txn txn;
}

/// Hoja inferior para registrar o editar un movimiento (CLAUDE.md §5f): a la
/// vista solo monto, categoría y Guardar; tipo, fecha, nota y lo demás van
/// en "Más opciones", plegado salvo al editar.
class TxnEditorSheet extends StatefulWidget {
  const TxnEditorSheet({
    super.key,
    this.txn,
    this.initialKind,
    this.initialDebtId,
  });

  final Txn? txn;
  final TxnKind? initialKind;
  final int? initialDebtId;

  @override
  State<TxnEditorSheet> createState() => _TxnEditorSheetState();
}

class _TxnEditorSheetState extends State<TxnEditorSheet> {
  late final AppState _state = AppScope.read(context);
  late TxnKind _kind;
  late Nature _nature;
  int? _categoryId;
  late DateTime _date;
  late final TextEditingController _amount;
  late final TextEditingController _note;

  /// Deuda ligada (solo gastos): abono o compra con tarjeta.
  int? _debtId;

  /// Cuentas (§5o): la del ingreso o gasto, o de cuál a cuál en apartados y
  /// retiros. Un movimiento nuevo empieza con la principal.
  int? _accountId;
  int? _toAccountId;

  /// Solo para movimientos nuevos de tipo Fijo.
  bool _repeat = true;
  Frequency _frequency = Frequency.monthly;

  /// "Más opciones" abierto: al editar y al registrar algo ligado a una
  /// deuda (para ver qué hará con su saldo).
  late bool _more = widget.txn != null || widget.initialDebtId != null;

  String? _amountError;
  bool _showCategoryError = false;
  String? _dateError;
  String? _saveError;
  bool _saving = false;

  bool get _isNew => widget.txn == null;

  /// El ingreso de un cobro ("Me pagaron"): abrió un periodo (§5f).
  late final Period? _openedPeriod = widget.txn?.id == null
      ? null
      : _state.periodOpenedBy(widget.txn!.id!);
  bool get _createsRecurring =>
      _isNew &&
      _nature == Nature.fixed &&
      _repeat &&
      _kind != TxnKind.withdrawal;

  @override
  void initState() {
    super.initState();
    final t = widget.txn;
    _kind = t?.kind ?? widget.initialKind ?? TxnKind.expense;
    _nature = t?.nature ?? Nature.variable;
    _categoryId = t?.categoryId;
    _debtId = t?.debtId ?? widget.initialDebtId;
    if (t != null) {
      _accountId = t.accountId;
      _toAccountId = t.toAccountId;
    } else {
      _resetAccounts();
    }
    _date = t?.date ?? _state.today;
    _amount = TextEditingController(
      text: t == null ? '' : formatMoneyInput(t.amountCents),
    );
    _note = TextEditingController(text: t?.note ?? '');
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _setKind(TxnKind kind) => setState(() {
    final wasSavings = _kind.isSavings;
    final changedSides = _kind != kind && (wasSavings || kind.isSavings);
    _kind = kind;
    final id = _categoryId;
    if (id != null && _state.categoryById(id)?.kind != kind.categoryKind) {
      _categoryId = null;
    }
    // Apartar y retirar usan otras cuentas que un gasto o un ingreso.
    if (_isNew || changedSides) _resetAccounts();
  });

  /// Las cuentas por defecto del tipo actual (§5o).
  void _resetAccounts() {
    final d = _state.defaultAccountsFor(_kind);
    _accountId = d.from;
    _toAccountId = d.to;
  }

  /// Compra con tarjeta de crédito: es a crédito, no sale de ninguna cuenta.
  bool get _isCardPurchase =>
      _kind == TxnKind.expense &&
      _state.debtById(_debtId ?? -1)?.type == DebtType.card;

  /// Los retiros de ahorro no tienen naturaleza ni se repiten.
  bool get _isWithdrawal => _kind == TxnKind.withdrawal;

  String get _natureHelp => switch ((_nature, _kind.categoryKind)) {
    (Nature.variable, TxnKind.saving) =>
      'Lo que apartas cuando puedes, sin monto fijo.',
    (Nature.oneTime, TxnKind.saving) =>
      'Un apartado extraordinario: aguinaldo, un bono, una venta.',
    (Nature.fixed, TxnKind.saving) =>
      'Apartas lo mismo cada quincena o cada mes.',
    (_, TxnKind.withdrawal) => '',
    (Nature.variable, TxnKind.expense) =>
      'Cambia de un mes a otro: súper, gasolina, salidas.',
    (Nature.variable, TxnKind.income) =>
      'Entra de forma irregular: comisiones, propinas, trabajos sueltos.',
    (Nature.oneTime, TxnKind.expense) =>
      'Algo extraordinario que no se repite: un viaje, una reparación, '
          'un aparato.',
    (Nature.oneTime, TxnKind.income) =>
      'Algo extraordinario que no se repite: un premio, una venta grande, '
          'una devolución.',
    (Nature.fixed, TxnKind.expense) =>
      'Se repite con el mismo monto: renta, teléfono, suscripciones.',
    (Nature.fixed, TxnKind.income) =>
      'Se repite con el mismo monto: sueldo, una renta que cobras.',
  };

  /// Un cobro no puede quedar en el futuro ni el mismo día que otro.
  String? _checkPaydayDate() {
    final p = _openedPeriod;
    if (p == null) return null;
    if (_date.isAfter(_state.today)) {
      return 'El cobro no puede tener fecha futura';
    }
    if (_state.hasPaydayOn(_date, exceptTxnId: p.incomeTxnId)) {
      return 'Ya hay otro cobro ese día';
    }
    return null;
  }

  Future<void> _save() async {
    if (_saving) return;
    final amount = readAmount(_amount.text);
    final missingCategory = _categoryId == null;
    final dateError = _checkPaydayDate();
    if (amount.error != null || missingCategory || dateError != null) {
      setState(() {
        _amountError = amount.error;
        _showCategoryError = missingCategory;
        _dateError = dateError;
        if (dateError != null) _more = true;
      });
      return;
    }

    final note = _note.text.trim();
    final old = widget.txn;
    final txn = Txn(
      id: old?.id,
      date: _date,
      kind: _kind,
      nature: _isWithdrawal ? Nature.oneTime : _nature,
      categoryId: _categoryId!,
      amountCents: amount.cents!,
      note: note.isEmpty ? null : note,
      recurringId: old?.recurringId,
      createdAt: old?.createdAt ?? _state.clock(),
      debtId: _kind == TxnKind.expense ? _debtId : null,
      accountId: _isCardPurchase ? null : _accountId,
      toAccountId: _kind.isSavings ? _toAccountId : null,
    );

    final nav = Navigator.of(context);
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final String message;
      if (_createsRecurring) {
        final name = note.isEmpty
            ? _state.categoryById(txn.categoryId)!.name
            : note;
        final n = await _state.createRecurringFromTxn(
          txn,
          frequency: _frequency,
          name: name,
        );
        message = recurringCreatedMessage(
          n,
          nextOccurrence(_frequency, _date.day, _date, null, _date),
          _state.today,
        );
      } else {
        await _state.saveTxn(txn);
        final month = _state.month;
        final otherMonth =
            _date.year != month.year || _date.month != month.month;
        message = !_isNew
            ? 'Cambios guardados'
            : otherMonth
            ? '${_kind.label} registrado en '
                  '${formatMonthYear(_date.year, _date.month)}'
            : '${_kind.label} registrado';
      }
      nav.pop(_Saved(message));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'No se pudo guardar. Intenta de nuevo. ($e)';
      });
    }
  }

  String get _title {
    if (_openedPeriod != null) return 'Editar cobro';
    if (!_isNew) return 'Editar movimiento';
    return switch (_kind) {
      TxnKind.expense => 'Nuevo gasto',
      TxnKind.income => 'Nuevo ingreso',
      TxnKind.saving => 'Apartar para tu ahorro',
      TxnKind.withdrawal => 'Retirar de tu ahorro',
    };
  }

  /// Lo que hay en "Más opciones" mientras está plegado: "Gasto · Variable ·
  /// Hoy".
  String _moreSummary(DateTime today) => [
    _kind.label,
    if (!_isWithdrawal) _nature.label,
    relativeDayLabel(_date, today),
    if (_accountSummary case final account?) account,
  ].join(' · ');

  /// La cuenta para el resumen: la del gasto o ingreso, o a dónde va el
  /// apartado y de dónde sale el retiro.
  String? get _accountSummary {
    if (!_state.hasAccounts || _isCardPurchase) return null;
    final id = switch (_kind) {
      TxnKind.saving => _toAccountId,
      _ => _accountId,
    };
    return _state.accountById(id)?.name;
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = context.appColors;
    final mutedSmall = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final opened = _openedPeriod;

    return SheetBody(
      fields: [
        Text(_title, style: theme.textTheme.titleLarge),
        AmountField(
          key: const ValueKey('txn-amount'),
          controller: _amount,
          color: colors.kind(_kind),
          autofocus: _isNew,
          errorText: _amountError,
          onChanged: (_) {
            if (_amountError != null) setState(() => _amountError = null);
          },
        ),
        const SectionLabel('Categoría'),
        CategoryChips(
          categories: state.categoriesFor(_kind, including: _categoryId),
          selectedId: _categoryId,
          recentIds: state.recentSubcategoryIds(_kind),
          showError: _showCategoryError,
          onSelected: (id) => setState(() {
            _categoryId = id;
            _showCategoryError = false;
          }),
        ),
        if (_kind == TxnKind.expense && state.singleCard != null)
          _cardSwitch(state, state.singleCard!, mutedSmall),
        if (opened != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.payments_rounded, size: 18, color: colors.income),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Este cobro abrió el periodo del '
                    '${formatDayOfMonth(opened.startDate)}. Si cambias su '
                    'fecha o lo borras, los periodos se recalculan.',
                    style: mutedSmall,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        InkWell(
          key: const ValueKey('txn-more'),
          onTap: () => setState(() => _more = !_more),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Icon(
                  _more ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                ),
                const SizedBox(width: 8),
                Text('Más opciones', style: theme.textTheme.labelLarge),
                if (!_more) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _moreSummary(state.today),
                      style: mutedSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (_more) ..._moreFields(state, colors, mutedSmall),
        if (_saveError != null) ErrorText(_saveError!),
      ],
      actions: [
        if (!_isNew) ...[
          TextButton.icon(
            onPressed: _saving
                ? null
                : () => Navigator.of(context).pop(_Deleted(widget.txn!)),
            icon: const Icon(Icons.delete_outline_rounded),
            label: const Text('Eliminar'),
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.error,
            ),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_isNew ? 'Guardar' : 'Guardar cambios'),
          ),
        ),
      ],
    );
  }

  /// Tipo de movimiento, naturaleza (y repetir), deuda, fecha y concepto.
  List<Widget> _moreFields(
    AppState state,
    AppColors colors,
    TextStyle? mutedSmall,
  ) {
    final recurringId = widget.txn?.recurringId;
    return [
      // Un cobro sigue siendo ingreso: su tipo no cambia.
      if (_openedPeriod == null) ...[
        SegmentedButton<TxnKind>(
          segments: const [
            ButtonSegment(value: TxnKind.expense, label: Text('Gasto')),
            ButtonSegment(value: TxnKind.income, label: Text('Ingreso')),
            ButtonSegment(value: TxnKind.saving, label: Text('Ahorro')),
          ],
          selected: {_kind.categoryKind},
          showSelectedIcon: false,
          onSelectionChanged: (s) => _setKind(s.first),
        ),
        if (_kind.isSavings) ...[
          const SizedBox(height: 8),
          SegmentedButton<TxnKind>(
            segments: const [
              ButtonSegment(value: TxnKind.saving, label: Text('Apartar')),
              ButtonSegment(value: TxnKind.withdrawal, label: Text('Retirar')),
            ],
            selected: {_kind},
            showSelectedIcon: false,
            onSelectionChanged: (s) => _setKind(s.first),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _isWithdrawal
                  ? 'Usas parte de lo apartado: vuelve a lo disponible para '
                        'gastar. Registra aparte el gasto en que lo uses.'
                  : 'Mueves dinero a tu ahorro: no cuenta como gasto, pero '
                        'ya no está disponible para gastar.',
              style: mutedSmall,
            ),
          ),
        ],
        if (_isNew && _kind == TxnKind.income)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Si es tu sueldo, mejor usa "Me pagaron" en Inicio: así '
              'empieza un periodo nuevo.',
              style: mutedSmall,
            ),
          ),
      ],
      if (!_isWithdrawal) ...[
        const SectionLabel('Tipo'),
        SegmentedButton<Nature>(
          segments: const [
            ButtonSegment(value: Nature.variable, label: Text('Variable')),
            ButtonSegment(value: Nature.oneTime, label: Text('Único')),
            ButtonSegment(value: Nature.fixed, label: Text('Fijo')),
          ],
          selected: {_nature},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _nature = s.first),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(_natureHelp, style: mutedSmall),
        ),
      ],
      if (_isNew && _nature == Nature.fixed && !_isWithdrawal) ...[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Repetir automáticamente'),
          subtitle: const Text('La app lo registrará sola cada vez que toque'),
          value: _repeat,
          onChanged: (v) => setState(() => _repeat = v),
        ),
        if (_repeat) ...[
          FrequencyField(
            value: _frequency,
            onChanged: (f) => setState(() => _frequency = f),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              recurringScheduleHelp(
                frequency: _frequency,
                start: _date,
                today: state.today,
              ),
              style: mutedSmall,
            ),
          ),
        ],
      ],
      // Un cobro ya explica lo suyo arriba.
      if (recurringId != null && _openedPeriod == null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(
            children: [
              Icon(Icons.event_repeat_rounded, size: 18, color: colors.fixed),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Lo registró el fijo '
                  '«${state.recurringById(recurringId)?.name ?? 'borrado'}». '
                  'Cambiarlo aquí no afecta los próximos pagos.',
                  style: mutedSmall,
                ),
              ),
            ],
          ),
        ),
      if (_kind == TxnKind.expense) ..._debtField(state, mutedSmall),
      ..._accountFields(state, mutedSmall),
      const SectionLabel('Fecha'),
      DateChips(
        value: _date,
        today: state.today,
        helpText: 'Fecha del movimiento',
        onChanged: (d) => setState(() {
          _date = d;
          _dateError = null;
        }),
      ),
      if (_dateError != null) ErrorText(_dateError!),
      const SizedBox(height: 16),
      TextField(
        key: const ValueKey('txn-note'),
        controller: _note,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        maxLength: 80,
        decoration: const InputDecoration(
          labelText: 'Concepto (opcional)',
          hintText: 'Ej. Tacos con la familia',
          border: OutlineInputBorder(),
          counterText: '',
        ),
        onSubmitted: (_) => _save(),
      ),
    ];
  }

  /// Cuenta del movimiento (§5o): una para gastos e ingresos; De y A para
  /// apartados y retiros. Sin cuentas o con compra a crédito, nada.
  List<Widget> _accountFields(AppState state, TextStyle? muted) {
    if (_isCardPurchase) return const [];
    final current = {
      _accountId,
      _toAccountId,
      widget.txn?.accountId,
      widget.txn?.toAccountId,
    };
    // Las activas y, si el movimiento ya usaba una archivada, esa también.
    List<Account> options(bool Function(Account a) test) => [
      for (final a in state.accounts)
        if (test(a) && (!a.archived || current.contains(a.id))) a,
    ];
    if (options((_) => true).isEmpty) return const [];
    final editing = !_isNew;
    Widget picker(
      String label,
      List<Account> accounts,
      int? selected,
      ValueChanged<int?> onSelected, {
      required bool allowNone,
    }) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(label),
        AccountChips(
          key: ValueKey('txn-account-$label'),
          accounts: accounts,
          selectedId: selected,
          allowNone: allowNone,
          onSelected: (id) => setState(() => onSelected(id)),
        ),
      ],
    );
    switch (_kind) {
      case TxnKind.income || TxnKind.expense:
        return [
          picker(
            'Cuenta',
            options((_) => true),
            _accountId,
            (id) => _accountId = id,
            allowNone: editing || state.mainAccount == null,
          ),
        ];
      case TxnKind.saving:
        final to = options((a) => a.type.isSaving);
        return [
          picker(
            'De',
            options((a) => !a.type.isSaving),
            _accountId,
            (id) => _accountId = id,
            allowNone: true,
          ),
          if (to.isNotEmpty)
            picker(
              'A',
              to,
              _toAccountId,
              (id) => _toAccountId = id,
              allowNone: editing && widget.txn?.toAccountId == null,
            ),
        ];
      case TxnKind.withdrawal:
        final from = options((a) => a.type.isSaving);
        return [
          if (from.isNotEmpty)
            picker(
              'De',
              from,
              _accountId,
              (id) => _accountId = id,
              allowNone: editing && widget.txn?.accountId == null,
            ),
          picker(
            'A',
            options((a) => !a.type.isSaving),
            _toAccountId,
            (id) => _toAccountId = id,
            allowNone: true,
          ),
        ];
    }
  }

  /// "Pagado con tarjeta" (§5h): liga el gasto, nuevo o ya registrado, a la
  /// tarjeta; entra a su ciclo según su fecha.
  Widget _cardSwitch(AppState state, Debt card, TextStyle? muted) {
    final on = _debtId == card.id;
    final cut = state.cardCutOn(card, _date);
    return SwitchListTile(
      key: const ValueKey('txn-card'),
      contentPadding: EdgeInsets.zero,
      secondary: const Icon(Icons.credit_card_rounded),
      title: const Text('Pagado con tarjeta'),
      subtitle: Text(
        on
            ? 'Entra al corte del ${formatDayMonthShort(cut, state.today)}'
            : card.name,
        style: muted,
      ),
      value: on,
      onChanged: (v) => setState(() => _debtId = v ? card.id : null),
    );
  }

  /// Deuda ligada: solo aparece si hay deudas abiertas (o ya estaba ligado).
  List<Widget> _debtField(AppState state, TextStyle? muted) {
    final debts = [
      for (final d in state.debts)
        if (!d.closed || d.id == _debtId) d,
    ];
    if (debts.isEmpty) return const [];
    final id = _debtId;
    final selected = id == null ? null : state.debtById(id);
    return [
      const SizedBox(height: 16),
      DebtDropdown(
        debts: debts,
        value: _debtId,
        onChanged: (id) => setState(() => _debtId = id),
      ),
      if (selected != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            _date.isBefore(selected.openingDate)
                ? 'Esta fecha es anterior al saldo inicial de '
                      '«${selected.name}»: no cambia su saldo.'
                : debtLinkHelp(selected),
            style: muted,
          ),
        ),
    ];
  }
}

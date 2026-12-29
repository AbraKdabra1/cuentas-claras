import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/currency.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/periods.dart';
import '../../core/recurrence.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/frequent.dart';
import '../../state/subscriptions.dart';
import '../theme.dart';
import '../../state/plans.dart';
import '../widgets/account_widgets.dart';
import '../widgets/category_avatar.dart';
import '../widgets/category_picker.dart';
import '../widgets/common.dart';
import '../widgets/debt_widgets.dart';
import '../widgets/form_fields.dart';
import '../widgets/glass.dart';
import '../widgets/goal_widgets.dart';
import '../widgets/option_pill.dart';
import '../widgets/payment_source_field.dart';
import 'debt_editor.dart';
import 'split_part_sheet.dart';

/// Abre la hoja de captura: movimiento nuevo (gasto, salvo otro
/// `initialKind`) o, con `txn`, edición (una parte abre su ticket completo,
/// §5ag). `initialDebtId` liga el gasto nuevo
/// a una deuda (p. ej. "Registrar compra" desde una tarjeta); `initialGoalId`,
/// el apartado o retiro a una meta, `initialCents` sugiere el monto e
/// `installments` la abre en "A meses" (§5ac). Al cerrarse muestra el aviso
/// que corresponda (con "Deshacer" si se borró).
Future<void> showTxnEditor(
  BuildContext context, {
  Txn? txn,
  TxnKind? initialKind,
  int? initialDebtId,
  int? initialGoalId,
  int? initialCents,
  bool installments = false,
}) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final nav = Navigator.of(context);
  final result = await showGlassSheet<_EditorResult>(
    context: context,
    builder: (_) => TxnEditorSheet(
      txn: txn == null ? null : state.ticketOf(txn).first,
      initialKind: initialKind,
      initialDebtId: initialDebtId,
      initialGoalId: initialGoalId,
      initialCents: initialCents,
      installments: installments,
    ),
  );
  switch (result) {
    case null:
      return;
    case _Deleted(:final txn):
      deleteTxnWithUndo(messenger, state, txn);
    case _Saved(:final newPrice?):
      await _askNewPrice(nav, messenger, state, newPrice);
    case _Saved(:final message, :final undo):
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(message),
            persist: false,
            action: undo == null
                ? null
                : SnackBarAction(
                    label: 'Deshacer',
                    onPressed: () => unawaited(state.deleteTxn(undo)),
                  ),
          ),
        );
  }
}

/// Se corrigió el último cobro de una suscripción (§5ah): ¿es su precio nuevo?
Future<void> _askNewPrice(
  NavigatorState nav,
  ScaffoldMessengerState messenger,
  AppState state,
  ({Recurring recurring, int cents}) price,
) async {
  final r = price.recurring;
  final now = formatMoneyShort(price.cents);
  final change = !nav.mounted
      ? null
      : await showDialog<bool>(
          context: nav.context,
          builder: (ctx) => AlertDialog(
            title: Text('¿${r.name} ahora cuesta $now?'),
            content: Text(
              'Si cambió de precio, los próximos cobros se registran en $now '
              'en lugar de ${formatMoneyShort(r.amountCents)}.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Solo esta vez'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Sí, cambió'),
              ),
            ],
          ),
        );
  var message = 'Cambios guardados';
  if (change ?? false) {
    final updated = r.copyWith(amountCents: price.cents);
    await state.saveRecurring(updated);
    message = priceEditedText(r, updated);
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Borra el movimiento (todo su ticket, si se dividió) y ofrece "Deshacer"
/// (lo vuelve a insertar con su id).
void deleteTxnWithUndo(
  ScaffoldMessengerState messenger,
  AppState state,
  Txn txn,
) {
  final parts = state.ticketOf(txn);
  unawaited(state.deleteTxn(txn));
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          parts.length > 1
              ? 'Ticket eliminado (${parts.length} partes)'
              : 'Movimiento eliminado',
        ),
        // Con acción, el SnackBar no se cierra solo salvo que se pida.
        persist: false,
        action: SnackBarAction(
          label: 'Deshacer',
          onPressed: () => unawaited(state.restoreTxns(parts)),
        ),
      ),
    );
}

sealed class _EditorResult {
  const _EditorResult();
}

final class _Saved extends _EditorResult {
  const _Saved(this.message, {this.undo, this.newPrice});
  final String message;

  /// Se corrigió el cobro de una suscripción: hay que preguntar si ese es su
  /// precio nuevo.
  final ({Recurring recurring, int cents})? newPrice;

  /// Registrado con un toque (§5x): se ofrece "Deshacer".
  final Txn? undo;
}

final class _Deleted extends _EditorResult {
  const _Deleted(this.txn);
  final Txn txn;
}

/// "Café", o su categoría si no tiene concepto.
String frequentName(AppState state, FrequentExpense f) {
  final note = f.last.note?.trim() ?? '';
  return note.isNotEmpty
      ? note
      : state.categoryById(f.last.categoryId)?.name ?? 'Gasto';
}

/// Los gastos que se repiten (§5x): un toque registra uno; mantenerlo
/// presionado llena la hoja con sus datos.
class _FrequentRow extends StatelessWidget {
  const _FrequentRow({
    required this.items,
    required this.onTap,
    required this.onLongPress,
  });

  final List<FrequentExpense> items;
  final ValueChanged<FrequentExpense> onTap;
  final ValueChanged<FrequentExpense> onLongPress;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    Widget chip(FrequentExpense f) {
      final category = state.categoryById(f.last.categoryId)!;
      return Material(
        key: ValueKey('frequent-${f.last.id}'),
        color: scheme.primary.withValues(alpha: 0.10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: scheme.primary.withValues(alpha: 0.35)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onTap(f),
          onLongPress: () => onLongPress(f),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  categoryIcon(category.icon),
                  size: 20,
                  color: categoryColor(context, category),
                ),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: Text(
                    frequentName(state, f),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatMoneyShort(f.last.amountCents),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Frecuentes: un toque los registra',
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (i, f) in items.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  chip(f),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Valor de "Pesos mexicanos" en la lista de monedas.
const String kPesosOption = 'MXN';

/// Hoja inferior para registrar o editar un movimiento (CLAUDE.md §5f y
/// §5w): a la vista Gasto | Ingreso | Ahorro, monto, De contado | A meses
/// (§5ac), categoría, con qué se pagó, fecha y concepto (§5aj) y Guardar; el
/// tipo y lo demás van en "Más opciones", plegado salvo al editar.
class TxnEditorSheet extends StatefulWidget {
  const TxnEditorSheet({
    super.key,
    this.txn,
    this.initialKind,
    this.initialDebtId,
    this.initialGoalId,
    this.initialCents,
    this.installments = false,
  });

  final Txn? txn;
  final TxnKind? initialKind;
  final int? initialDebtId;
  final int? initialGoalId;
  final int? initialCents;
  final bool installments;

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
  final _noteFocus = FocusNode();

  /// El campo del concepto, abierto: lo tocó o ya tiene texto (§5aj).
  bool _noteOpen = false;

  /// Deuda ligada (solo gastos): abono o compra con tarjeta.
  int? _debtId;

  /// Cuentas (§5o): la del ingreso o gasto, o de cuál a cuál en apartados y
  /// retiros. Un movimiento nuevo empieza con la principal.
  int? _accountId;
  int? _toAccountId;

  /// Meta para la que se aparta o de la que se retira (§5aa).
  late int? _goalId = widget.txn?.goalId ?? widget.initialGoalId;

  /// Solo para movimientos nuevos de tipo Fijo.
  bool _repeat = true;
  Frequency _frequency = Frequency.monthly;

  /// Compra a meses (§5p y §5ac): se guarda como compra y sus mensualidades
  /// se anotan solas. Cuántas (`null` = "Otro", lo escrito en `_count`).
  bool _msi = false;

  /// La deuda elegida antes de pasar a "A meses": se recupera al volver a
  /// "De contado".
  int? _cashDebtId;
  int? _months = 6;
  final _count = TextEditingController();
  String? _countError;

  /// El monto es el de cada mes y no el de toda la compra.
  bool _each = false;

  /// Con un crédito de tienda o app: cada cuándo se paga y el primer pago
  /// (`null` = el sugerido).
  Frequency _storeFrequency = Frequency.monthly;
  DateTime? _firstPay;

  /// Anotar como gasto las que ya pasaron (`null` = según qué tan reciente
  /// es la compra).
  bool? _recordPast;

  /// Falta con qué se compró, o el día de corte de la tarjeta.
  String? _creditError;

  /// Ticket dividido (§5ag): las partes de otras categorías. La de arriba se
  /// queda con el resto.
  late final List<SplitPart> _parts;
  String? _splitError;

  /// Otra moneda (§5t): su código (`null` = pesos) y el tipo de cambio.
  String? _currency;
  final _rate = TextEditingController();
  String? _rateError;

  /// "Más opciones" abierto al editar.
  late bool _more = widget.txn != null;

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
      _kind != TxnKind.withdrawal &&
      !_isPlan &&
      !_isTicket;

  @override
  void initState() {
    super.initState();
    final t = widget.txn;
    _kind = t?.kind ?? widget.initialKind ?? TxnKind.expense;
    _nature = t?.nature ?? Nature.variable;
    _categoryId = t?.categoryId;
    _debtId = t?.debtId ?? widget.initialDebtId;
    if (_isNew) {
      final credit = _state.debtById(_debtId ?? -1);
      if (widget.installments || credit?.type == DebtType.store) {
        _msi = true;
        _cashDebtId = credit?.type == DebtType.card ? _debtId : null;
        _pickCredit(credit ?? _state.usualCredit);
      }
    }
    if (t != null) {
      _accountId = t.accountId;
      _toAccountId = t.toAccountId;
    } else {
      _resetAccounts();
    }
    _pickOnlySavingCategory();
    _date = t?.date ?? _state.today;
    if (t != null && t.isForeign) {
      _currency = t.currency;
      _rate.text = formatFxRate(t.rateE4!);
    }
    _parts = [
      if (t != null)
        for (final p in _state.ticketOf(t).skip(1))
          (old: p, categoryId: p.categoryId, cents: p.amountCents),
    ];
    final cents = t == null
        ? widget.initialCents
        : t.isForeign
        ? t.foreignCents!
        : _state.ticketTotalOf(t) ?? t.amountCents;
    final text = cents == null ? '' : formatMoneyInput(cents);
    _amount = TextEditingController.fromValue(
      TextEditingValue(
        text: text,
        // El monto sugerido queda seleccionado: escribir lo reemplaza.
        selection: t == null
            ? TextSelection(baseOffset: 0, extentOffset: text.length)
            : const TextSelection.collapsed(offset: -1),
      ),
    );
    _note = TextEditingController(text: t?.note ?? '');
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    _noteFocus.dispose();
    _count.dispose();
    _rate.dispose();
    super.dispose();
  }

  /// Se puede capturar en otra moneda: gastos e ingresos sueltos (no
  /// apartados, compras a meses, tickets divididos, fijos nuevos ni cobros).
  bool get _canForeign =>
      (_kind == TxnKind.expense || _kind == TxnKind.income) &&
      !_isPlan &&
      !_isTicket &&
      !_createsRecurring &&
      _openedPeriod == null;

  /// La moneda que se usa al guardar (`null` = pesos).
  String? get _foreign => _canForeign ? _currency : null;

  void _setCurrency(String? code) => setState(() {
    final changed = code != _currency;
    _currency = code;
    _rateError = null;
    if (code != null && changed) {
      final last = _state.lastRate(code);
      _rate.text = last == null ? '' : formatFxRate(last);
    }
  });

  /// Monto en la otra moneda (centésimas; el yen, entero).
  int _foreignCents(String code, int cents) =>
      (currencyByCode(code)?.decimals ?? 2) == 0
      ? (cents / 100).round() * 100
      : cents;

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
    _pickOnlySavingCategory();
  });

  /// Con una sola categoría de ahorro no hay nada que elegir.
  void _pickOnlySavingCategory() {
    if (!_isNew || !_kind.isSavings || _categoryId != null) return;
    final options = _state.categoriesFor(_kind);
    if (options.length == 1) _categoryId = options.single.id;
  }

  /// Las cuentas por defecto del tipo actual (§5o).
  void _resetAccounts() {
    final d = _state.defaultAccountsFor(_kind);
    _accountId = d.from;
    _toAccountId = d.to;
  }

  /// La tarjeta o el crédito de "Pagado con" (§5p), o `null` si se pagó con
  /// una cuenta. Un crédito de tienda o app solo sirve para comprar a meses:
  /// un gasto ya registrado con él es un pago.
  Debt? get _credit {
    if (_kind != TxnKind.expense) return null;
    final d = _state.debtById(_debtId ?? -1);
    if (d == null) return null;
    return d.type == DebtType.card || (_isPlan && d.type == DebtType.store)
        ? d
        : null;
  }

  /// Compra a crédito: no sale de ninguna cuenta.
  bool get _isCardPurchase => _credit != null;

  /// Se guarda como compra a meses, no como gasto.
  bool get _isPlan => _msi && _kind == TxnKind.expense;

  /// El gasto está dividido en varias categorías (§5ag).
  bool get _isTicket =>
      _parts.isNotEmpty && _kind == TxnKind.expense && !_isPlan;

  /// Se puede dividir: un gasto suelto de contado en pesos, ya con su
  /// categoría (antes solo estorbaría); no lo que se repite ni el abono de
  /// una deuda.
  bool get _canDivide =>
      _isLoose &&
      _categoryId != null &&
      !_isPlan &&
      _currency == null &&
      !_createsRecurring &&
      (_debtId == null || _credit != null);

  int get _partsCents => _parts.fold(0, (sum, p) => sum + p.cents);

  /// Un gasto nuevo, o uno suelto que se anotó de contado y se quiere cambiar
  /// (no un pago, un fijo ni los intereses de un corte).
  bool get _isLoose {
    if (_kind != TxnKind.expense) return false;
    final t = widget.txn;
    if (t == null) return true;
    if (!t.isExpense || t.isForeign) return false;
    if (t.planId != null || t.recurringId != null) return false;
    final debt = t.debtId == null ? null : _state.debtById(t.debtId!);
    if (debt != null && debt.type != DebtType.card) return false;
    return !_state.cardCycles.any((c) => c.interestTxnId == t.id);
  }

  /// De contado | A meses. A meses se compra con una tarjeta o un crédito:
  /// viene elegido el de siempre.
  void _setMsi(bool value) => setState(() {
    if (value == _msi) return;
    _msi = value;
    _creditError = null;
    _dateError = null;
    if (value) {
      _cashDebtId = _debtId;
      if (_credit == null) _pickCredit(_state.usualCredit);
    } else {
      _debtId = _cashDebtId;
    }
  });

  void _pickCredit(Debt? credit) {
    _debtId = credit?.id;
    _creditError = null;
    _firstPay = null;
    if (credit?.type == DebtType.store) {
      _storeFrequency = _state.storeFrequencyOf(credit!.id!);
    }
  }

  bool get _isStore => _credit?.type == DebtType.store;

  /// Se paga cada mes (siempre con tarjeta): mensualidades; si no, abonos.
  bool get _monthly => !_isStore || _storeFrequency == Frequency.monthly;

  /// Cuántas mensualidades o abonos, o `null` si no se ha dicho.
  int? get _countValue {
    if (_monthly && _months != null) return _months;
    final n = int.tryParse(_count.text.trim());
    return n == null || n < 1 ? null : n;
  }

  DateTime get _firstPayDate =>
      _firstPay ?? suggestedFirstInstallment(_date, _storeFrequency);

  /// La compra con lo escrito, sin quitar las que ya pasaron; `null` si falta
  /// algo.
  Plan? get _draft {
    final credit = _credit;
    final count = _countValue;
    final cents = readAmount(_amount.text).cents;
    if (credit == null || count == null || cents == null) return null;
    if (!_isStore && !credit.isConfiguredCard) return null;
    final note = _note.text.trim();
    return Plan(
      debtId: credit.id!,
      name: note.isNotEmpty
          ? note
          : _state.categoryById(_categoryId ?? -1)?.name ?? 'Compra',
      categoryId: _categoryId ?? 0,
      purchaseDate: _date,
      totalCents: _each ? cents * count : cents,
      installments: count,
      frequency: _isStore ? _storeFrequency : null,
      firstDate: _isStore ? _firstPayDate : null,
      createdAt: _state.clock(),
    );
  }

  /// Cuántas ya pasaron.
  int _pastOf(Plan draft) =>
      elapsedInstallments(_state.previewPlan(draft), _state.today);

  bool get _recordsPast =>
      _recordPast ?? daysBetween(_date, _state.today) <= kRecentPurchaseDays;

  /// La compra como se va a guardar: las que ya pasaron se anotan como gasto
  /// o se dan por pagadas.
  Plan _planToSave(Plan draft) {
    final past = _pastOf(draft);
    return past == 0 || _recordsPast ? draft : draft.withPrior(past);
  }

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
    if (_isPlan) return _savePlan();
    final amount = readAmount(_amount.text);
    final missingCategory = _categoryId == null;
    final dateError = _checkPaydayDate();
    final foreign = _foreign;
    final rate = foreign == null ? null : parseFxRate(_rate.text);
    final rateError = foreign != null && rate == null
        ? 'Escribe el tipo de cambio (pesos por 1 $foreign)'
        : null;
    if (amount.error != null ||
        missingCategory ||
        dateError != null ||
        rateError != null) {
      setState(() {
        _amountError = amount.error;
        _showCategoryError = missingCategory;
        _dateError = dateError;
        _rateError = rateError;
        if (rateError != null) _more = true;
      });
      return;
    }

    if (_isTicket && amount.cents! <= _partsCents) {
      setState(
        () => _splitError =
            'Las otras partes suman ${formatMoneyShort(_partsCents)}: el '
            'total del ticket debe ser mayor',
      );
      return;
    }

    final note = _note.text.trim();
    final old = widget.txn;
    final foreignCents = foreign == null
        ? null
        : _foreignCents(foreign, amount.cents!);
    final pesos = foreign == null
        ? amount.cents!
        : pesosFromForeign(foreignCents!, rate!);
    if (pesos <= 0) {
      setState(() => _amountError = 'Monto no válido');
      return;
    }
    final txn = Txn(
      id: old?.id,
      date: _date,
      kind: _kind,
      nature: _isWithdrawal ? Nature.oneTime : _nature,
      categoryId: _categoryId!,
      amountCents: pesos,
      currency: foreign,
      foreignCents: foreignCents,
      rateE4: foreign == null ? null : rate,
      note: note.isEmpty ? null : note,
      recurringId: old?.recurringId,
      createdAt: old?.createdAt ?? _state.clock(),
      debtId: _kind == TxnKind.expense ? _debtId : null,
      accountId: _isCardPurchase ? null : _accountId,
      toAccountId: _kind.isSavings ? _toAccountId : null,
      // Editar una mensualidad no la separa de su compra.
      planId: _kind == TxnKind.expense ? old?.planId : null,
      goalId: _kind.isSavings ? _goalId : null,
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
        if (foreign != null) await _state.rememberRate(foreign, rate!);
        final ticket = old == null ? const <Txn>[] : _state.ticketOf(old);
        final split = _isTicket;
        if (split || ticket.length > 1) {
          await _state.saveSplit([
            txn.copyWith(amountCents: split ? pesos - _partsCents : pesos),
            if (split)
              for (final p in _parts)
                txn.copyWith(
                  id: () => p.old?.id,
                  categoryId: p.categoryId,
                  amountCents: p.cents,
                  createdAt: p.old?.createdAt ?? _state.clock(),
                ),
          ], replacing: ticket);
        } else {
          await _state.saveTxn(txn);
        }
        final month = _state.month;
        final otherMonth =
            _date.year != month.year || _date.month != month.month;
        final goal = _state.goalById(txn.goalId);
        message = !_isNew
            ? 'Cambios guardados'
            : goal != null
            ? '«${goal.name}»: llevas '
                  '${goalProgressText(_state.goalStatusOf(goal))}'
            : split
            ? 'Ticket registrado en ${_parts.length + 1} partes'
            : otherMonth
            ? '${_kind.label} registrado en '
                  '${formatMonthYear(_date.year, _date.month)}'
            : '${_kind.label} registrado';
      }
      final priced = old == null || old.amountCents == pesos || !txn.isExpense
          ? null
          : _state.priceToConfirm(txn, pesos);
      nav.pop(
        _Saved(
          message,
          newPrice: priced == null ? null : (recurring: priced, cents: pesos),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'No se pudo guardar. Intenta de nuevo. ($e)';
      });
    }
  }

  /// Se ofrecen al anotar un gasto suelto, mientras no se escribe un monto
  /// (§5x).
  bool get _showFrequent =>
      _isNew &&
      _kind == TxnKind.expense &&
      !_msi &&
      _parts.isEmpty &&
      widget.initialDebtId == null &&
      _amount.text.isEmpty;

  /// Un toque: lo registra tal cual con la fecha elegida (hoy).
  Future<void> _saveFrequent(FrequentExpense f) async {
    if (_saving) return;
    final nav = Navigator.of(context);
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final saved = await _state.registerFrequent(f, _date);
      final when = _date == _state.today
          ? ''
          : ' (${relativeDayLabel(_date, _state.today)})';
      nav.pop(
        _Saved(
          '${frequentName(_state, f)}: '
          '${formatMoneyShort(saved.amountCents)} registrado$when',
          undo: saved,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'No se pudo guardar. Intenta de nuevo. ($e)';
      });
    }
  }

  /// Mantener presionado: llena la hoja para cambiar algo antes de guardar.
  void _fillFrequent(FrequentExpense f) {
    unawaited(HapticFeedback.mediumImpact());
    setState(() {
      _amount.text = formatMoneyInput(f.last.amountCents);
      _amountError = null;
      _categoryId = f.last.categoryId;
      _showCategoryError = false;
      _note.text = f.last.note ?? '';
      _noteOpen = false;
      _nature = f.last.nature;
      _debtId = f.last.debtId;
      _accountId = _state.frequentAccount(f);
    });
  }

  /// Compra a meses o a abonos: crea la compra y sus pagos se registran solos
  /// (§5p). Al editar, reemplaza el gasto de contado (§5ac).
  Future<void> _savePlan() async {
    final credit = _credit;
    final draft = _draft;
    final plan = draft == null ? null : _planToSave(draft);
    setState(() {
      _amountError = readAmount(_amount.text).error;
      _showCategoryError = _categoryId == null;
      _creditError = credit == null
          ? 'Elige con qué la compraste'
          : !_isStore && !credit.isConfiguredCard
          ? 'Falta el día de corte de ${credit.name}'
          : null;
      _countError = _countValue != null
          ? null
          : _monthly
          ? 'Escribe cuántos meses'
          : 'Escribe cuántos abonos';
      _dateError = plan != null && plan.prior >= plan.installments
          ? 'Con esa fecha ya pasaron todos los pagos'
          : null;
    });
    if (plan == null || _categoryId == null || _dateError != null) return;
    final nav = Navigator.of(context);
    final old = widget.txn;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final summary = newPlanText(_state.previewPlan(plan), _state.today);
      final created = await _state.addPlan(plan, replacing: old);
      nav.pop(
        _Saved(
          '${old != null
              ? 'El gasto se cambió a meses'
              : plan.isMonthly
              ? 'Compra a meses registrada'
              : 'Compra a abonos registrada'}: $summary'
          '${created == 0
              ? ''
              : created == 1
              ? ' (ya se registró 1)'
              : ' (ya se registraron $created)'}',
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'No se pudo guardar. Intenta de nuevo. ($e)';
      });
    }
  }

  /// Título al editar.
  String get _title => _openedPeriod != null
      ? 'Editar cobro'
      : _isTicket
      ? 'Editar ticket'
      : 'Editar movimiento';

  /// Lo que hay en "Más opciones" mientras está plegado: "Variable". Lo demás
  /// ya está a la vista.
  String get _moreSummary =>
      [if (!_isWithdrawal) _nature.label, ?_foreign].join(' · ');

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = context.appColors;
    final mutedSmall = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final opened = _openedPeriod;
    // A meses, todo lo que hace falta ya está a la vista.
    final more = _isPlan
        ? const <Widget>[]
        : _moreFields(state, colors, mutedSmall);

    return SheetBody(
      fields: [
        // En uno nuevo, el selector ya dice qué se registra (§5w).
        if (!_isNew) ...[
          Text(_title, style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
        ],
        // Un cobro sigue siendo ingreso: su tipo no cambia.
        if (opened == null) ..._kindFields(mutedSmall),
        AmountField(
          key: const ValueKey('txn-amount'),
          controller: _amount,
          // Rojo solo para lo que hay que atender (§5w).
          color: _kind == TxnKind.expense
              ? theme.colorScheme.onSurface
              : colors.kind(_kind),
          autofocus: _isNew,
          errorText: _amountError,
          prefix: _foreign ?? r'$',
          // A meses, el resumen usa el monto; en otra moneda, la línea de
          // cuánto es en pesos; y los frecuentes se quitan al escribir. En un
          // ticket cambia lo que queda.
          onChanged: (_) => setState(() {
            _amountError = null;
            _splitError = null;
          }),
        ),
        // A la vista en todo gasto (§5ac): antes solo salía al elegir una
        // tarjeta ya configurada.
        if (_isLoose && !_isTicket) ...[
          const SizedBox(height: 12),
          SegmentedButton<bool>(
            key: const ValueKey('txn-msi'),
            segments: const [
              ButtonSegment(value: false, label: Text('De contado')),
              ButtonSegment(value: true, label: Text('A meses')),
            ],
            selected: {_msi},
            showSelectedIcon: false,
            onSelectionChanged: (v) => _setMsi(v.first),
          ),
        ],
        // Se pliega al escribir un monto, sin brincos.
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          child: _showFrequent && state.frequent.isNotEmpty
              ? _FrequentRow(
                  items: state.frequent,
                  onTap: _saveFrequent,
                  onLongPress: _fillFrequent,
                )
              : const SizedBox(width: double.infinity),
        ),
        const SectionLabel('Categoría'),
        CategoryPicker(
          categories: state.categoriesFor(_kind, including: _categoryId),
          selectedId: _categoryId,
          recentIds: state.recentSubcategoryIds(_kind),
          showError: _showCategoryError,
          onSelected: (id) => setState(() {
            _categoryId = id;
            _showCategoryError = false;
          }),
        ),
        ..._splitFields(state, mutedSmall),
        if (_isPlan)
          ..._planFields(state, mutedSmall)
        else
          ..._paymentFields(state, mutedSmall),
        ..._goalField(state),
        if (!_isPlan) ...[const SizedBox(height: 14), ..._dateAndNote(state)],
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
        if (more.isNotEmpty) ...[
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
                    _more
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                  ),
                  const SizedBox(width: 8),
                  Text('Más opciones', style: theme.textTheme.labelLarge),
                  if (!_more) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _moreSummary,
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
          if (_more) ...more,
        ],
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

  /// Agrega una parte al ticket o cambia la `index`.
  Future<void> _editPart([int? index]) async {
    final total = readAmount(_amount.text).cents;
    if (total == null) {
      setState(() => _amountError = 'Primero escribe el total del ticket');
      return;
    }
    final current = index == null ? null : _parts[index];
    final part = await showSplitPartSheet(
      context,
      part: current,
      availableCents: total - _partsCents + (current?.cents ?? 0),
      mainName: _state.categoryById(_categoryId ?? -1)?.name,
    );
    if (part == null || !mounted) return;
    setState(() {
      _splitError = null;
      if (index == null) {
        _parts.add(part);
      } else {
        _parts[index] = part;
      }
    });
  }

  /// "Dividir en varias categorías" (§5ag) y, ya dividido, cuánto va a cada
  /// una.
  List<Widget> _splitFields(AppState state, TextStyle? muted) {
    if (!_isTicket) {
      if (!_canDivide) return const [];
      return [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('txn-split'),
            onPressed: () => unawaited(_editPart()),
            icon: const Icon(Icons.call_split_rounded),
            label: const Text('Dividir en varias categorías'),
          ),
        ),
      ];
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final total = readAmount(_amount.text).cents;
    final rest = total == null ? null : total - _partsCents;

    Widget row({
      required int? categoryId,
      required String name,
      String? detail,
      required String amount,
      Color? amountColor,
      Key? key,
      Widget? trailing,
      VoidCallback? onTap,
    }) {
      final category = state.categoryById(categoryId ?? -1);
      return InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              const SizedBox(width: 12),
              Icon(
                category == null
                    ? Icons.category_outlined
                    : categoryIcon(category.icon),
                size: 20,
                color: category == null
                    ? scheme.onSurfaceVariant
                    : categoryColor(context, category),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: theme.textTheme.bodyMedium),
                    if (detail != null) Text(detail, style: muted),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                amount,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: amountColor,
                  fontFeatures: kTabularFigures,
                ),
              ),
              trailing ?? const SizedBox(width: 48),
            ],
          ),
        ),
      );
    }

    return [
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: scheme.primary.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            row(
              key: const ValueKey('split-rest'),
              categoryId: _categoryId,
              name:
                  state.categoryById(_categoryId ?? -1)?.name ??
                  'La categoría de arriba',
              detail: 'Lo que queda',
              amount: rest == null ? '—' : formatMoneyShort(rest),
              amountColor: rest != null && rest <= 0 ? scheme.error : null,
            ),
            for (final (i, p) in _parts.indexed)
              row(
                key: ValueKey('split-$i'),
                categoryId: p.categoryId,
                name: state.categoryById(p.categoryId)?.name ?? 'Categoría',
                amount: formatMoneyShort(p.cents),
                onTap: () => unawaited(_editPart(i)),
                trailing: IconButton(
                  tooltip: 'Quitar',
                  onPressed: () => setState(() {
                    _parts.removeAt(i);
                    _splitError = null;
                  }),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => unawaited(_editPart()),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Agregar otra categoría'),
              ),
            ),
          ],
        ),
      ),
      if (_splitError != null) ErrorText(_splitError!),
    ];
  }

  /// Gasto | Ingreso | Ahorro, siempre a la vista (§5w); en ahorro, además,
  /// Apartar | Retirar.
  List<Widget> _kindFields(TextStyle? mutedSmall) => [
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
  ];

  /// Cuándo fue y qué fue, debajo de "Pagado con" (§5aj): una cinta con Hoy,
  /// Ayer, Otra fecha y Concepto, que al tocarlo se vuelve el campo para
  /// escribirlo. A meses el campo siempre está: le da nombre a la compra.
  List<Widget> _dateAndNote(AppState state) {
    // Con texto nunca se esconde (lo pudo escribir en "A meses"); si lo borra,
    // el campo sigue ahí.
    if (_note.text.isNotEmpty) _noteOpen = true;
    return [
      DateChips(
        value: _date,
        today: state.today,
        helpText: _isPlan ? 'Fecha de la compra' : 'Fecha del movimiento',
        onChanged: (d) => setState(() {
          _date = d;
          _dateError = null;
          if (_isPlan) {
            _firstPay = null;
            _recordPast = null;
          }
        }),
        trailing: [
          if (!_isPlan && !_noteOpen)
            OptionPill(
              key: const ValueKey('txn-note-open'),
              icon: Icons.edit_outlined,
              label: 'Concepto',
              onTap: () => setState(() {
                _noteOpen = true;
                _noteFocus.requestFocus();
              }),
            ),
        ],
      ),
      if (_dateError != null) ErrorText(_dateError!),
      if (_isPlan || _noteOpen) ...[
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('txn-note'),
          controller: _note,
          focusNode: _noteFocus,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          maxLength: _isPlan ? 60 : 80,
          decoration: InputDecoration(
            labelText: _isPlan
                ? '¿Qué compraste? (opcional)'
                : 'Concepto (opcional)',
            hintText: _isPlan ? 'Ej. Celular' : 'Ej. Tacos con la familia',
            border: const OutlineInputBorder(),
            isDense: true,
            counterText: '',
          ),
          // A meses faltan datos más abajo: solo cierra el teclado.
          onSubmitted: _isPlan ? null : (_) => _save(),
        ),
      ],
    ];
  }

  /// De lo más usado a lo menos (§5w): tipo (y repetir), moneda y deuda.
  /// Vacía si no hay nada que elegir (un retiro de ahorro).
  List<Widget> _moreFields(
    AppState state,
    AppColors colors,
    TextStyle? mutedSmall,
  ) {
    final recurringId = widget.txn?.recurringId;
    return [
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
      if (_isNew &&
          _nature == Nature.fixed &&
          !_isWithdrawal &&
          !_isTicket) ...[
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
      if (widget.txn?.planId case final planId?)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(
            children: [
              Icon(Icons.shopping_bag_rounded, size: 18, color: colors.fixed),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Es un pago de la compra '
                  '«${state.planById(planId)?.name ?? 'borrada'}». Cambiarlo '
                  'aquí no cambia los siguientes.',
                  style: mutedSmall,
                ),
              ),
            ],
          ),
        ),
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
      if (_canForeign) ..._currencyFields(mutedSmall),
      if (_kind == TxnKind.expense && _credit == null && !_isTicket)
        ..._debtField(state, mutedSmall),
    ];
  }

  /// Moneda y, en otra moneda, el tipo de cambio y cuánto es en pesos (§5t).
  List<Widget> _currencyFields(TextStyle? muted) {
    final code = _currency;
    final rate = parseFxRate(_rate.text);
    final amount = readAmount(_amount.text).cents;
    return [
      const SizedBox(height: 16),
      PaymentSourceField(
        key: const ValueKey('txn-currency'),
        label: 'Moneda',
        options: [
          (
            value: kPesosOption,
            label: 'Pesos mexicanos',
            icon: Icons.payments_rounded,
          ),
          for (final c in kCurrencies)
            (
              value: c.code,
              label: '${c.code} · ${c.name}',
              icon: Icons.currency_exchange_rounded,
            ),
        ],
        value: code ?? kPesosOption,
        onChanged: (v) => _setCurrency(v == kPesosOption ? null : v),
      ),
      if (code != null) ...[
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('txn-rate'),
          controller: _rate,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
          ],
          decoration: InputDecoration(
            labelText: 'Tipo de cambio',
            prefixText: '1 $code = \$',
            border: const OutlineInputBorder(),
            isDense: true,
            errorText: _rateError,
          ),
          onChanged: (_) => setState(() => _rateError = null),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            amount != null && rate != null
                ? 'Son ${formatMoney(pesosFromForeign(_foreignCents(code, amount), rate))} '
                      'en pesos: así cuenta en tus gastos, tus cuentas y Análisis.'
                : 'Se guarda en pesos con el tipo de cambio que pongas (el '
                      'de tu banco o tu tarjeta).',
            style: muted,
          ),
        ),
      ],
    ];
  }

  /// Cuentas para elegir: las activas y, si el movimiento ya usaba una
  /// archivada, esa también.
  List<Account> _accountsWhere(AppState state, bool Function(Account a) test) {
    final current = {
      _accountId,
      _toAccountId,
      widget.txn?.accountId,
      widget.txn?.toAccountId,
    };
    return [
      for (final a in state.activeAccounts)
        if (test(a)) a,
      for (final a in state.accounts)
        if (a.archived && test(a) && current.contains(a.id)) a,
    ];
  }

  static PaymentOption _accountOption(Account a) =>
      (value: accountOption(a.id!), label: a.name, icon: accountIcon(a.type));

  static const PaymentOption _noAccount = (
    value: kNoAccountOption,
    label: 'Sin cuenta',
    icon: Icons.block_rounded,
  );

  static String _valueOf(int? accountId) =>
      accountId == null ? kNoAccountOption : accountOption(accountId);

  /// "Pagado con" (gastos), "Entra a" (ingresos) o "De" y "A" (apartados y
  /// retiros), a la vista y como listas desplegables (§5p). Sin cuentas ni
  /// tarjetas, nada.
  List<Widget> _paymentFields(AppState state, TextStyle? muted) {
    Widget field(
      String label,
      List<PaymentOption> options,
      String value,
      ValueChanged<String> onChanged,
    ) => PaymentSourceField(
      key: ValueKey('txn-pay-$label'),
      label: label,
      options: options,
      value: value,
      onChanged: (v) => setState(() => onChanged(v)),
    );
    final out = <Widget>[];
    switch (_kind) {
      case TxnKind.expense:
        // Un crédito de tienda compra a meses: no sirve para un ticket.
        final credits = state.creditDebts(
          stores: _isNew && !_isTicket,
          including: _debtId,
        );
        final accounts = _accountsWhere(state, (_) => true);
        if (accounts.isEmpty && credits.isEmpty) return const [];
        final credit = _credit;
        out.add(
          field(
            'Pagado con',
            [
              for (final a in accounts) _accountOption(a),
              for (final d in credits)
                (
                  value: debtOption(d.id!),
                  label: d.name,
                  icon: debtIcon(d.type),
                ),
              _noAccount,
            ],
            credit != null ? debtOption(credit.id!) : _valueOf(_accountId),
            (v) {
              final picked = parsePaymentOption(v);
              if (picked.debt != null) {
                final debt = state.debtById(picked.debt!);
                // Con un crédito de tienda o app siempre es a meses.
                if (debt?.type == DebtType.store) {
                  _msi = true;
                  _cashDebtId = null;
                }
                _pickCredit(debt);
              } else {
                // Una cuenta (o ninguna) desliga la tarjeta.
                if (_credit != null) _debtId = null;
                _accountId = picked.account;
              }
            },
          ),
        );
        if (credit != null) out.addAll(_cardFields(state, credit, muted));
      case TxnKind.income:
        final accounts = _accountsWhere(state, (_) => true);
        if (accounts.isEmpty) return const [];
        out.add(
          field(
            'Entra a',
            [for (final a in accounts) _accountOption(a), _noAccount],
            _valueOf(_accountId),
            (v) => _accountId = parsePaymentOption(v).account,
          ),
        );
      case TxnKind.saving || TxnKind.withdrawal:
        final spend = _accountsWhere(state, (a) => !a.type.isSaving);
        final saving = _accountsWhere(state, (a) => a.type.isSaving);
        if (spend.isEmpty && saving.isEmpty) return const [];
        final fromSaving = _kind == TxnKind.withdrawal;
        final from = [
          for (final a in fromSaving ? saving : spend) _accountOption(a),
          _noAccount,
        ];
        final to = [
          for (final a in fromSaving ? spend : saving) _accountOption(a),
          _noAccount,
        ];
        out.add(
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: field(
                  'De',
                  from,
                  _valueOf(_accountId),
                  (v) => _accountId = parsePaymentOption(v).account,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: field(
                  'A',
                  to,
                  _valueOf(_toAccountId),
                  (v) => _toAccountId = parsePaymentOption(v).account,
                ),
              ),
            ],
          ),
        );
    }
    return [const SizedBox(height: 16), ...out];
  }

  /// Para qué meta se aparta, o de cuál se toma (§5aa). Sin metas, nada.
  List<Widget> _goalField(AppState state) {
    if (!_kind.isSavings) return const [];
    final goals = state.goalsToPick(_goalId);
    if (goals.isEmpty) return const [];
    return [
      const SizedBox(height: 16),
      GoalDropdown(
        key: const ValueKey('txn-goal'),
        label: _isWithdrawal
            ? 'De la meta (opcional)'
            : 'Para la meta (opcional)',
        goals: goals,
        value: _goalId,
        onChanged: (id) => setState(() => _goalId = id),
      ),
    ];
  }

  /// Con tarjeta configurada: a qué corte entra y cuándo se paga (§5p).
  List<Widget> _cardFields(AppState state, Debt card, TextStyle? muted) {
    if (!card.isConfiguredCard) {
      return [
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(debtLinkHelp(card), style: muted),
        ),
      ];
    }
    final today = state.today;
    final cut = state.cardCutOn(card, _date);
    final due = state.cardDueOn(card, cut);
    return [
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(
          'Entra al corte del ${formatDayMonthShort(cut, today)} · se paga '
          'antes del ${formatDayMonthShort(due, today)}',
          style: muted,
        ),
      ),
    ];
  }

  /// Agrega una tarjeta o un crédito sin salir de la captura y lo deja
  /// elegido.
  Future<void> _addCredit(DebtType type) async {
    final id = await showNewDebt(context, type);
    if (id == null || !mounted) return;
    setState(() => _pickCredit(_state.debtById(id)));
  }

  /// Lo que hace falta para una compra a meses (§5ac): con qué, cuántas, si
  /// el monto es el total o el de cada mes, qué fue y cuándo; y lo que se va
  /// a guardar.
  List<Widget> _planFields(AppState state, TextStyle? muted) {
    final credits = state.creditDebts(including: _debtId);
    final credit = _credit;
    final errorCredit = _creditError;
    if (credits.isEmpty) {
      return [
        const SectionLabel('¿Con qué la compraste?'),
        Text(
          'Agrégalo una sola vez y queda para tus siguientes compras.',
          style: muted,
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: () => _addCredit(DebtType.card),
          icon: Icon(debtIcon(DebtType.card)),
          label: const Text('Mi tarjeta de crédito'),
        ),
        FilledButton.tonalIcon(
          onPressed: () => _addCredit(DebtType.store),
          icon: Icon(debtIcon(DebtType.store)),
          label: const Text('Crédito de Mercado Libre o tienda'),
        ),
        if (errorCredit != null) ErrorText(errorCredit),
      ];
    }
    final needsCut = credit != null && !_isStore && !credit.isConfiguredCard;
    final free = credit == null ? null : state.statusOf(credit).availableCents;
    return [
      const SizedBox(height: 16),
      if (credit == null)
        const SectionLabel('¿Con qué la compraste?')
      else
        PaymentSourceField(
          key: const ValueKey('txn-pay-Pagado con'),
          label: 'Pagado con',
          options: [
            for (final d in credits)
              (value: debtOption(d.id!), label: d.name, icon: debtIcon(d.type)),
          ],
          value: debtOption(credit.id!),
          onChanged: (v) => setState(
            () => _pickCredit(state.debtById(parsePaymentOption(v).debt!)),
          ),
        ),
      if (errorCredit != null) ErrorText(errorCredit),
      if (free != null && _isStore)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'Te quedan ${formatMoneyShort(free)} disponibles',
            style: muted,
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => _addCredit(DebtType.store),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Agregar otra tarjeta o crédito'),
        ),
      ),
      if (needsCut) ...[
        Text(
          'Con el día de corte de ${credit.name} la app sabe en qué estado de '
          'cuenta cae cada mensualidad.',
          style: muted,
        ),
        const SizedBox(height: 8),
        FilledButton.tonal(
          onPressed: () async {
            await showDebtEditor(context, debt: credit);
            if (mounted) setState(() => _creditError = null);
          },
          child: const Text('Poner día de corte'),
        ),
      ],
      const SectionLabel('¿Cuándo la compraste?'),
      ..._dateAndNote(state),
      ..._countFields(muted),
      SectionLabel(
        _isStore ? 'El monto es (con intereses, si tiene)' : 'El monto es',
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final each in const [false, true])
            OptionPill(
              key: ValueKey('txn-each-$each'),
              label: !each
                  ? 'Toda la compra'
                  : _monthly
                  ? 'Lo de cada mes'
                  : 'Lo de cada abono',
              selected: _each == each,
              onTap: () => setState(() => _each = each),
            ),
        ],
      ),
      if (_isStore) _firstPayTile(state.today),
      ..._planSummary(state, muted, free),
    ];
  }

  /// Cuántas mensualidades (3, 6, 12… u otro número) o, si no es cada mes,
  /// cuántos abonos.
  List<Widget> _countFields(TextStyle? muted) {
    final typed = !_monthly || _months == null;
    return [
      if (_isStore) ...[
        const SectionLabel('¿Cada cuándo se paga?'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final f in kStoreFrequencies)
              OptionPill(
                key: ValueKey('txn-store-${f.code}'),
                label: f.label,
                selected: _storeFrequency == f,
                onTap: () => setState(() {
                  _storeFrequency = f;
                  _countError = null;
                }),
              ),
          ],
        ),
      ],
      SectionLabel(_monthly ? '¿A cuántos meses?' : '¿En cuántos abonos?'),
      if (_monthly)
        // Las siete caben en un renglón de 360 dp.
        Wrap(
          spacing: 6,
          runSpacing: 8,
          children: [
            for (final n in [...kMsiMonths, null])
              OptionPill(
                key: ValueKey('txn-months-${n ?? 'other'}'),
                label: n == null ? 'Otro' : '$n',
                selected: _months == n,
                onTap: () => setState(() {
                  _months = n;
                  _countError = null;
                }),
              ),
          ],
        ),
      if (typed) ...[
        if (_monthly) const SizedBox(height: 12),
        TextField(
          key: const ValueKey('txn-count'),
          controller: _count,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(3),
          ],
          decoration: InputDecoration(
            labelText: _monthly ? 'Número de meses' : 'Número de abonos',
            border: const OutlineInputBorder(),
            isDense: true,
            errorText: _countError,
          ),
          onChanged: (_) => setState(() => _countError = null),
        ),
      ],
    ];
  }

  /// Con un crédito de tienda o app: cuándo es el primer pago.
  Widget _firstPayTile(DateTime today) {
    final title = _monthly ? 'Primera mensualidad' : 'Primer abono';
    final first = _firstPayDate;
    return ListTile(
      key: const ValueKey('txn-first-pay'),
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.event_repeat_rounded),
      title: Text(title),
      subtitle: Text(formatDateLong(first, today)),
      trailing: const Text('Cambiar'),
      onTap: () async {
        final d = await pickDate(
          context,
          initial: first,
          today: today,
          helpText: title,
        );
        if (d != null && mounted) setState(() => _firstPay = d);
      },
    );
  }

  /// Las que ya pasaron, si la compra es vieja, y lo que se va a guardar.
  List<Widget> _planSummary(AppState state, TextStyle? muted, int? free) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final draft = _draft;
    final past = draft == null ? 0 : _pastOf(draft);
    final plan = draft == null ? null : _planToSave(draft);
    final one = _monthly ? 'mensualidad' : 'abono';
    final total = plan?.totalCents;
    return [
      if (past > 0)
        SwitchListTile(
          key: const ValueKey('txn-past'),
          contentPadding: EdgeInsets.zero,
          title: Text(
            past == 1
                ? 'Ya pasó 1 $one: anotarl${_monthly ? 'a' : 'o'} como gasto'
                : 'Ya pasaron $past: anotarl${_monthly ? 'as' : 'os'} como '
                      'gasto',
          ),
          subtitle: Text(
            _recordsPast
                ? 'Se registran con la fecha en que tocaban.'
                : 'Se dan por pagad${_monthly ? 'as' : 'os'}: solo cuenta lo '
                      'que falta.',
          ),
          value: _recordsPast,
          onChanged: (v) => setState(() {
            _recordPast = v;
            _dateError = null;
          }),
        ),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.primary.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (plan != null) ...[
              Text(
                newPlanText(state.previewPlan(plan), state.today),
                style: theme.textTheme.titleSmall,
              ),
              if (_each) ...[
                const SizedBox(height: 4),
                Text(
                  'En total pagas ${formatMoneyShort(total!)}',
                  style: muted,
                ),
              ],
              const SizedBox(height: 4),
            ],
            Text(
              'Cada $one se anota sol${_monthly ? 'a' : 'o'} como gasto cuando '
              'toca; la compra completa no se cuenta de golpe.'
              '${_isNew ? '' : ' Reemplaza al gasto que ya tenías.'}',
              style: muted,
            ),
          ],
        ),
      ),
      if (free != null && plan != null && plan.remainingCents > free)
        ErrorText(
          'Es más de lo que te queda disponible (${formatMoneyShort(free)})',
        ),
    ];
  }

  /// Deuda ligada: solo aparece si hay deudas abiertas (o ya estaba ligado).
  /// Las tarjetas se eligen en "Pagado con" (§5p).
  List<Widget> _debtField(AppState state, TextStyle? muted) {
    final debts = [
      for (final d in state.debts)
        if (d.type != DebtType.card && (!d.closed || d.id == _debtId)) d,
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

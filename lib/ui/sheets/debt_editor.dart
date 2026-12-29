import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/card_cycles.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/recurrence.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/debts.dart';
import '../../state/plans.dart' show formatRate, parseRate;
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/debt_widgets.dart';
import '../widgets/form_fields.dart';
import '../widgets/glass.dart';
import 'card_cycle_sheet.dart' show readAmountOrZero;

typedef _DebtResult = ({String message, bool deleted, int? id});

/// Abre el editor de una deuda (nueva o existente). Devuelve `true` si se
/// eliminó, para que quien la abrió (el detalle) se cierre.
Future<bool> showDebtEditor(BuildContext context, {Debt? debt}) async =>
    (await _openEditor(context, DebtEditorSheet(debt: debt)))?.deleted ?? false;

/// Agrega una tarjeta o un crédito sin salir de lo que se hacía (§5ac) y
/// devuelve su id, o `null` si se canceló.
Future<int?> showNewDebt(BuildContext context, DebtType type) async =>
    (await _openEditor(context, DebtEditorSheet(initialType: type)))?.id;

Future<_DebtResult?> _openEditor(
  BuildContext context,
  DebtEditorSheet sheet,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final result = await showGlassSheet<_DebtResult>(
    context: context,
    builder: (_) => sheet,
  );
  if (result == null) return null;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(result.message)));
  return result;
}

String _typeHelp(DebtType t) => switch (t) {
  DebtType.loan =>
    'Moto, auto, préstamo personal o de nómina: un total que baja con cada '
        'pago.',
  DebtType.msi =>
    'Una compra a meses que pagas aparte. Si fue con tu tarjeta o con un '
        'crédito, mejor regístrala con "+ Gasto" y "A meses".',
  DebtType.card =>
    'Bancarias y departamentales con corte y fecha límite (Liverpool, '
        'Palacio): el saldo sube con tus compras y baja con tus pagos.',
  DebtType.person => 'Lo que le debes a alguien, sin intereses ni plazos.',
  DebtType.store =>
    'Mercado Libre, Coppel y parecidas. No debes nada hasta que lo uses: '
        'cada compra se paga a meses o en abonos.',
};

String _amountLabel(DebtType t, {required bool isNew}) {
  // Tarjeta: no es su saldo, solo lo que falta por registrar (§5h).
  if (t == DebtType.card) return 'Compras del ciclo sin registrar';
  if (t == DebtType.store) return 'Lo que ya debías (opcional)';
  if (!isNew) return 'Saldo inicial';
  return switch (t) {
    DebtType.loan => 'Lo que te falta pagar (con intereses)',
    DebtType.msi => 'Lo que te falta pagar',
    DebtType.card => 'Compras del ciclo sin registrar',
    DebtType.person => 'Cuánto le debes',
    DebtType.store => 'Lo que ya debías (opcional)',
  };
}

/// Cómo se llama lo que se agrega: una tarjeta o un crédito sin usar no son
/// una deuda.
String _noun(DebtType t) => switch (t) {
  DebtType.card => 'tarjeta',
  DebtType.store => 'crédito',
  _ => 'deuda',
};

String _nameHint(DebtType t) => switch (t) {
  DebtType.loan => 'Ej. Moto, Préstamo de nómina',
  DebtType.msi => 'Ej. Refrigerador',
  DebtType.card => 'Ej. BBVA Azul, Liverpool',
  DebtType.person => 'Ej. Tío Juan',
  DebtType.store => 'Ej. Mercado Libre, Coppel',
};

class DebtEditorSheet extends StatefulWidget {
  const DebtEditorSheet({super.key, this.debt, this.initialType});

  final Debt? debt;

  /// Tipo con el que empieza una nueva.
  final DebtType? initialType;

  @override
  State<DebtEditorSheet> createState() => _DebtEditorSheetState();
}

class _DebtEditorSheetState extends State<DebtEditorSheet> {
  late final AppState _state = AppScope.read(context);
  late DebtType _type;
  late DateTime _openingDate;
  late final TextEditingController _name;
  late final TextEditingController _amount;
  late final TextEditingController _limit;

  // Tarjeta (§5h): día de corte, días para pagar y, al configurarla, el
  // último estado de cuenta.
  late final TextEditingController _cutDay;
  late final TextEditingController _dueDays;
  final _lastReal = TextEditingController();
  DateTime? _lastDue;
  String? _cutError;
  String? _lastRealError;

  // Tarjeta (§5p): tasa de interés anual y CAT, opcionales. Un préstamo
  // también puede llevar su tasa, para el plan de deudas (§5ab).
  late final TextEditingController _rate;
  late final TextEditingController _cat;
  String? _rateError;

  // Plan de pagos (solo préstamo o MSI nuevos).
  bool _withPlan = true;
  final _months = TextEditingController();
  final _payment = TextEditingController();
  final _payments = TextEditingController();
  Frequency _frequency = Frequency.monthly;
  late DateTime _firstPayment;

  String? _nameError;
  String? _amountError;
  String? _limitError;
  String? _planError;
  String? _saveError;
  bool _saving = false;

  Debt? get _old => widget.debt;
  bool get _isNew => _old == null;
  bool get _showPlan => _isNew && _type.hasPaymentPlan;
  Frequency get _planFrequency =>
      _type == DebtType.msi ? Frequency.monthly : _frequency;

  @override
  void initState() {
    super.initState();
    final d = _old;
    final today = _state.today;
    _type = d?.type ?? widget.initialType ?? DebtType.loan;
    _openingDate = d?.openingDate ?? today;
    _name = TextEditingController(text: d?.name ?? '');
    _amount = TextEditingController(
      text: d == null ? '' : formatMoneyInput(d.openingCents),
    );
    _limit = TextEditingController(
      text: d?.limitCents == null ? '' : formatMoneyInput(d!.limitCents!),
    );
    _cutDay = TextEditingController(text: d?.cutDay?.toString() ?? '');
    _dueDays = TextEditingController(
      text: '${d?.dueDays ?? Debt.kDefaultDueDays}',
    );
    _rate = TextEditingController(
      text: d?.rateBp == null ? '' : _rateInput(d!.rateBp!),
    );
    _cat = TextEditingController(
      text: d?.catBp == null ? '' : _rateInput(d!.catBp!),
    );
    _firstPayment = clampedDate(today.year, today.month + 1, today.day);
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _amount,
      _limit,
      _months,
      _payment,
      _payments,
      _cutDay,
      _dueDays,
      _lastReal,
      _rate,
      _cat,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _isCard => _type == DebtType.card;

  /// Tarjeta o línea de crédito: tiene límite.
  bool get _hasLimit => _type.isCredit;
  bool get _hasRate => _isCard || _type == DebtType.loan;

  /// Sin saldo inicial vale $0: tarjeta (compras sin registrar) y tienda.
  bool get _zeroOk => _isCard || _type == DebtType.store;

  /// "52.5" para el campo de una tasa guardada.
  static String _rateInput(int bp) => formatRate(bp).replaceAll(' %', '');

  /// Día de corte escrito (1–31), o `null`.
  int? get _cutDayValue {
    final n = int.tryParse(_cutDay.text.trim());
    return n != null && n >= 1 && n <= 31 ? n : null;
  }

  int get _dueDaysValue {
    final n = int.tryParse(_dueDays.text.trim());
    return n != null && n >= 1 && n <= 60 ? n : Debt.kDefaultDueDays;
  }

  /// La tarjeta se configura por primera vez: pide su último estado de
  /// cuenta.
  bool get _firstConfig => _isCard && _old?.cutDay == null;

  /// Último corte antes de hoy con el día de corte escrito.
  DateTime? get _lastCut {
    final day = _cutDayValue;
    if (day == null) return null;
    return previousCut(cycleCutFor(_state.today, day), day);
  }

  /// Pago y número de pagos según lo escrito, o `null` si falta algo.
  ({int payment, int count})? get _planPreview {
    final balance = parseMoney(_amount.text);
    if (balance == null || balance <= 0) return null;
    if (_type == DebtType.msi) {
      final n = int.tryParse(_months.text.trim());
      if (n == null || n <= 0) return null;
      return (payment: msiInstallment(balance, n), count: n);
    }
    final m = parseMoney(_payment.text);
    if (m == null || m <= 0) return null;
    final n = int.tryParse(_payments.text.trim());
    return (
      payment: m,
      count: n != null && n > 0 ? n : paymentsNeeded(balance, m),
    );
  }

  String _planHelp(DateTime today) {
    final p = _planPreview;
    if (p == null) {
      return _type == DebtType.msi
          ? 'Escribe lo que falta y cuántos meses faltan.'
          : 'Escribe lo que falta y el monto de cada pago.';
    }
    final last = nthOccurrence(
      _planFrequency,
      _firstPayment.day,
      _firstPayment,
      null,
      _firstPayment,
      p.count,
    )!;
    final name = _name.text.trim().isEmpty ? 'esta deuda' : _name.text.trim();
    final count = p.count == 1 ? '1 pago' : '${p.count} pagos';
    return 'Son $count de ${formatMoney(p.payment)}; el último sería el '
        '${formatDateLong(last, today)}. Se crea el fijo «Pago de $name» '
        '(Deudas y tarjetas) y cada pago baja el saldo solo.';
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    final amountText = _amount.text.trim();
    // En una tarjeta (sin compras sin registrar) o una tienda, vacío = $0.
    final cents = amountText.isEmpty && _zeroOk ? 0 : parseMoney(amountText);
    final amountError = amountText.isEmpty && !_zeroOk
        ? 'Escribe el monto'
        : cents == null || (cents == 0 && !_zeroOk)
        ? 'Monto no válido'
        : null;
    final rateText = _rate.text.trim();
    final catText = _cat.text.trim();
    final rate = _hasRate && rateText.isNotEmpty ? parseRate(rateText) : null;
    final cat = _isCard && catText.isNotEmpty ? parseRate(catText) : null;
    final rateError =
        (_hasRate && rateText.isNotEmpty && rate == null) ||
            (_isCard && catText.isNotEmpty && cat == null)
        ? 'Escribe un porcentaje (ej. 52.5)'
        : null;
    final cutText = _cutDay.text.trim();
    final cutDay = _isCard ? _cutDayValue : null;
    final cutError = _isCard && cutText.isNotEmpty && cutDay == null
        ? 'Día no válido (1 a 31)'
        : null;
    final lastCut = _firstConfig ? _lastCut : null;
    final lastReal = readAmountOrZero(_lastReal.text);
    final limitText = _limit.text.trim();
    final limit = limitText.isEmpty ? null : parseMoney(limitText);
    final limitError = _hasLimit && limitText.isNotEmpty && limit == null
        ? 'Límite no válido'
        : null;
    final plan = _showPlan && _withPlan ? _planPreview : null;
    final planError = _showPlan && _withPlan && plan == null
        ? (_type == DebtType.msi
              ? 'Escribe cuántos meses faltan'
              : 'Escribe el monto de cada pago')
        : null;
    final lastRealError = lastCut == null ? null : lastReal.error;
    if (name.isEmpty ||
        amountError != null ||
        limitError != null ||
        planError != null ||
        cutError != null ||
        rateError != null ||
        lastRealError != null) {
      setState(() {
        _rateError = rateError;
        _nameError = name.isEmpty ? 'Escribe un nombre' : null;
        _amountError = amountError;
        _limitError = limitError;
        _planError = planError;
        _cutError = cutError;
        _lastRealError = lastRealError;
      });
      return;
    }

    final old = _old;
    final dueDays = _dueDaysValue;
    final debt = Debt(
      id: old?.id,
      name: name,
      type: _type,
      openingCents: cents!,
      // Al configurar la tarjeta, sus compras sin registrar son de este ciclo.
      openingDate: lastCut != null ? _state.today : _openingDate,
      installments: old?.installments ?? plan?.count,
      limitCents: _hasLimit ? limit : null,
      closed: old?.closed ?? false,
      note: old?.note,
      cutDay: cutDay,
      dueDays: dueDays,
      rateBp: rate,
      catBp: cat,
      payCents: old?.payCents,
      accountId: old?.accountId,
    );
    final CardStatement? lastStatement = lastCut == null
        ? null
        : (
            due: _lastDue ?? suggestedDueDate(lastCut, dueDays),
            realCents: lastReal.cents,
          );
    final nav = Navigator.of(context);
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final id = await _state.saveDebt(
        debt,
        plan: plan == null
            ? null
            : (
                amountCents: plan.payment,
                frequency: _planFrequency,
                firstPayment: _firstPayment,
                payments: plan.count,
              ),
        lastStatement: lastStatement,
      );
      nav.pop((
        message: old != null
            ? 'Cambios guardados'
            : plan != null
            ? 'Deuda registrada con su pago fijo'
            : _type == DebtType.card
            ? 'Tarjeta agregada'
            : _type == DebtType.store
            ? 'Crédito agregado'
            : 'Deuda registrada',
        deleted: false,
        id: id,
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'No se pudo guardar. Intenta de nuevo. ($e)';
      });
    }
  }

  Future<void> _delete() async {
    final d = _old!;
    final nav = Navigator.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return AlertDialog(
          title: Text('¿Eliminar «${d.name}»?'),
          content: const Text(
            'Se borran sus pagos sin gasto y sus ajustes. Los gastos ligados '
            'y su pago fijo se conservan, pero ya no se ligan a esta deuda.\n\n'
            'Si ya la terminaste de pagar, mejor márcala como liquidada.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: TextButton.styleFrom(
                foregroundColor: theme.colorScheme.error,
              ),
              child: const Text('Eliminar'),
            ),
          ],
        );
      },
    );
    if (ok != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await _state.deleteDebt(d);
      nav.pop((message: 'Deuda eliminada', deleted: true, id: null));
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
    void refresh(String _) => setState(() {});

    return SheetBody(
      fields: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            !_isNew
                ? 'Editar ${_noun(_type)}'
                : _type == DebtType.store
                ? 'Nuevo crédito'
                : 'Nueva ${_noun(_type)}',
            style: theme.textTheme.titleLarge,
          ),
        ),
        if (_isNew)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in DebtType.values)
                ChoiceChip(
                  avatar: Icon(debtIcon(t)),
                  label: Text(t.label),
                  selected: _type == t,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _type = t),
                ),
            ],
          )
        else
          Row(
            children: [
              DebtAvatar(type: _type, size: 32),
              const SizedBox(width: 8),
              Flexible(
                child: Text(_type.label, style: theme.textTheme.titleSmall),
              ),
            ],
          ),
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 16),
          child: Text(_typeHelp(_type), style: muted),
        ),
        TextField(
          key: const ValueKey('debt-name'),
          controller: _name,
          autofocus: _isNew,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          maxLength: 60,
          decoration: InputDecoration(
            labelText: 'Nombre',
            hintText: _nameHint(_type),
            border: const OutlineInputBorder(),
            errorText: _nameError,
            counterText: '',
          ),
          onChanged: (_) => setState(() => _nameError = null),
        ),
        // Lo primero de una línea de crédito es de cuánto es (§5ac).
        if (_type == DebtType.store) ...[
          const SizedBox(height: 16),
          _limitField('Tu línea de crédito (opcional)'),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Cuánto te presta como máximo: así ves cuánto te queda '
              'disponible.',
              style: muted,
            ),
          ),
        ],
        SectionLabel(_amountLabel(_type, isNew: _isNew)),
        AmountField(
          key: const ValueKey('debt-amount'),
          controller: _amount,
          color: colors.expense,
          errorText: _amountError,
          onChanged: (_) => setState(() => _amountError = null),
        ),
        if (_isCard)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'No es el saldo de tu estado de cuenta: solo lo que compraste en '
              'este ciclo y no registraste en la app. No cuenta como gasto.',
              style: muted,
            ),
          )
        else if (_type == DebtType.store &&
            _isNew &&
            _amount.text.trim().isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Si ya traes compras a meses, mejor déjalo vacío y agrégalas '
              'una por una con su fecha: la app sabe cuántas faltan.',
              style: muted,
            ),
          )
        else ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_rounded),
            title: const Text('Saldo al día'),
            subtitle: Text(formatDateLong(_openingDate, today)),
            onTap: () async {
              final d = await pickDate(
                context,
                initial: _openingDate,
                today: today,
                helpText: 'Fecha del saldo',
              );
              if (d != null && mounted) setState(() => _openingDate = d);
            },
          ),
          Text(
            'Lo que pase desde esa fecha cambia el saldo; lo anterior ya está '
            'incluido en él.',
            style: muted,
          ),
        ],
        if (_isCard) ..._cardFields(today, muted, colors),
        if (_type == DebtType.loan) ...[
          const SizedBox(height: 16),
          _PercentField(
            fieldKey: const ValueKey('loan-rate'),
            controller: _rate,
            label: 'Tasa de interés anual (opcional)',
            onChanged: (_) => setState(() => _rateError = null),
          ),
          if (_rateError != null) ErrorText(_rateError!),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Viene en tu contrato. Con ella, el plan de deudas calcula '
              'cuánto te ahorras si adelantas pagos.',
              style: muted,
            ),
          ),
        ],
        if (_showPlan) ...[
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Registrar los pagos solo'),
            subtitle: const Text('Crea su pago fijo; cada pago baja el saldo.'),
            value: _withPlan,
            onChanged: (v) => setState(() => _withPlan = v),
          ),
          if (_withPlan) ...[
            if (_type == DebtType.msi)
              _IntField(
                fieldKey: const ValueKey('debt-months'),
                controller: _months,
                label: 'Meses que faltan',
                onChanged: refresh,
              )
            else ...[
              TextField(
                key: const ValueKey('debt-payment'),
                controller: _payment,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
                ],
                decoration: const InputDecoration(
                  labelText: 'Monto de cada pago',
                  prefixText: r'$ ',
                  border: OutlineInputBorder(),
                ),
                onChanged: refresh,
              ),
              const SizedBox(height: 12),
              FrequencyField(
                value: _frequency,
                onChanged: (f) => setState(() => _frequency = f),
              ),
              const SizedBox(height: 12),
              _IntField(
                fieldKey: const ValueKey('debt-payments'),
                controller: _payments,
                label: 'Pagos que faltan (opcional)',
                onChanged: refresh,
              ),
            ],
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_repeat_rounded),
              title: const Text('Próximo pago'),
              subtitle: Text(formatDateLong(_firstPayment, today)),
              onTap: () async {
                final d = await pickDate(
                  context,
                  initial: _firstPayment,
                  today: today,
                  helpText: 'Próximo pago',
                );
                if (d != null && mounted) setState(() => _firstPayment = d);
              },
            ),
            if (_planError != null) ErrorText(_planError!),
            Text(_planHelp(today), style: muted),
          ],
        ],
        if (_saveError != null) ErrorText(_saveError!),
      ],
      actions: [
        if (!_isNew) ...[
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
          child: FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_isNew ? 'Guardar ${_noun(_type)}' : 'Guardar cambios'),
          ),
        ),
      ],
    );
  }

  Widget _limitField(String label) => TextField(
    key: const ValueKey('debt-limit'),
    controller: _limit,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9.,]'))],
    decoration: InputDecoration(
      labelText: label,
      prefixText: r'$ ',
      border: const OutlineInputBorder(),
      errorText: _limitError,
    ),
    onChanged: (_) => setState(() => _limitError = null),
  );

  /// Límite, día de corte, días para pagar y, si se configura por primera
  /// vez, el último estado de cuenta (§5h).
  List<Widget> _cardFields(DateTime today, TextStyle? muted, AppColors colors) {
    final lastCut = _firstConfig ? _lastCut : null;
    final suggested = lastCut == null
        ? null
        : suggestedDueDate(lastCut, _dueDaysValue);
    final lastDue = _lastDue ?? suggested;
    void refresh(String _) => setState(() {
      _cutError = null;
      // Si cambia el corte, la fecha límite vuelve a la sugerida.
      _lastDue = null;
    });
    return [
      const SizedBox(height: 16),
      _limitField('Límite de crédito (opcional)'),
      const SizedBox(height: 12),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('card-cut-day'),
              controller: _cutDay,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(2),
              ],
              decoration: InputDecoration(
                labelText: 'Día de corte',
                border: const OutlineInputBorder(),
                errorText: _cutError,
              ),
              onChanged: refresh,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              key: const ValueKey('card-due-days'),
              controller: _dueDays,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(2),
              ],
              decoration: const InputDecoration(
                labelText: 'Días para pagar',
                border: OutlineInputBorder(),
              ),
              onChanged: refresh,
            ),
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(
          'Si el día no existe en un mes (31), se usa el último. La fecha '
          'límite se sugiere con esos días y la puedes cambiar en cada corte.',
          style: muted,
        ),
      ),
      const SizedBox(height: 12),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _PercentField(
              fieldKey: const ValueKey('card-rate'),
              controller: _rate,
              label: 'Tasa anual (%)',
              onChanged: (_) => setState(() => _rateError = null),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _PercentField(
              fieldKey: const ValueKey('card-cat'),
              controller: _cat,
              label: 'CAT (%)',
              onChanged: (_) => setState(() => _rateError = null),
            ),
          ),
        ],
      ),
      if (_rateError != null) ErrorText(_rateError!),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(
          'Opcionales, vienen en tu estado de cuenta. Con la tasa la app '
          'estima los intereses si pagas solo el mínimo o no pagas.',
          style: muted,
        ),
      ),
      if (lastCut != null && lastDue != null) ...[
        SectionLabel(
          'Último estado de cuenta (corte del '
          '${formatDateLong(lastCut, today)})',
        ),
        AmountField(
          key: const ValueKey('card-last-real'),
          controller: _lastReal,
          color: colors.expense,
          errorText: _lastRealError,
          onChanged: (_) => setState(() => _lastRealError = null),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'El pago para no generar intereses de la app de tu banco; \$0.00 '
            'si ya está pagado. Si lo dejas vacío, lo capturas después.',
            style: muted,
          ),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_rounded),
          title: const Text('Fecha límite'),
          subtitle: Text(formatDateLong(lastDue, today)),
          onTap: () async {
            final d = await pickDate(
              context,
              initial: lastDue,
              today: today,
              helpText: 'Fecha límite de pago',
            );
            if (d != null && mounted) setState(() => _lastDue = d);
          },
        ),
      ],
    ];
  }
}

class _PercentField extends StatelessWidget {
  const _PercentField({
    required this.fieldKey,
    required this.controller,
    required this.label,
    required this.onChanged,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final String label;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: fieldKey,
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
        LengthLimitingTextInputFormatter(6),
      ],
      decoration: InputDecoration(
        labelText: label,
        suffixText: '%',
        border: const OutlineInputBorder(),
      ),
      onChanged: onChanged,
    );
  }
}

class _IntField extends StatelessWidget {
  const _IntField({
    required this.fieldKey,
    required this.controller,
    required this.label,
    required this.onChanged,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final String label;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: fieldKey,
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(3),
      ],
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      onChanged: onChanged,
    );
  }
}

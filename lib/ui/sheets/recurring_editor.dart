import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/recurrence.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/subscriptions.dart';
import '../screens/pay_sources_screen.dart';
import '../theme.dart';
import '../widgets/account_widgets.dart';
import '../widgets/category_picker.dart';
import '../widgets/common.dart';
import '../widgets/debt_widgets.dart';
import '../widgets/form_fields.dart';
import '../widgets/glass.dart';
import '../widgets/goal_widgets.dart';
import '../widgets/payment_source_field.dart';

/// Abre el editor de un fijo (nuevo o, con `recurring`, existente) y muestra
/// el aviso al cerrarse. `draft` es uno nuevo con datos ya puestos (p. ej. el
/// apartado de una meta, §5aa); con `newSubscription`, una suscripción (§5ah).
Future<void> showRecurringEditor(
  BuildContext context, {
  Recurring? recurring,
  Recurring? draft,
  bool newSubscription = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final message = await showGlassSheet<String>(
    context: context,
    builder: (_) => RecurringEditorSheet(
      recurring: recurring,
      draft: draft,
      newSubscription: newSubscription,
    ),
  );
  if (message == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Hoja para crear o editar un fijo: nombre, tipo, monto, categoría,
/// frecuencia, primer pago, fecha de fin opcional, pausar y eliminar.
class RecurringEditorSheet extends StatefulWidget {
  const RecurringEditorSheet({
    super.key,
    this.recurring,
    this.draft,
    this.newSubscription = false,
  });

  final Recurring? recurring;
  final Recurring? draft;
  final bool newSubscription;

  @override
  State<RecurringEditorSheet> createState() => _RecurringEditorSheetState();
}

class _RecurringEditorSheetState extends State<RecurringEditorSheet> {
  late final AppState _state = AppScope.read(context);
  late TxnKind _kind;
  int? _categoryId;
  int? _debtId;

  /// Cuentas de sus movimientos (§5o); `null` = la principal (o la primera
  /// de ahorro, en el destino de un apartado) al generarse.
  int? _accountId;
  int? _toAccountId;

  /// Meta para la que es un apartado (§5aa).
  int? _goalId;
  late Frequency _frequency;
  late DateTime _start;
  DateTime? _end;
  late bool _active;

  /// Cobro manual (§5f): solo ingresos. En uno nuevo se enciende solo si es
  /// quincenal, hasta que se toque el interruptor.
  late bool _manual;
  bool _manualTouched = false;

  /// Es una suscripción (§5ah): solo gastos. Se enciende sola al elegir una
  /// categoría de Suscripciones, hasta que se toque el interruptor.
  late bool _subscription =
      (_old ?? widget.draft)?.subscription ?? widget.newSubscription;
  late bool _subscriptionTouched = widget.newSubscription;
  late final TextEditingController _name;
  late final TextEditingController _amount;

  String? _nameError;
  String? _amountError;
  bool _showCategoryError = false;
  String? _endError;
  String? _saveError;
  bool _saving = false;

  Recurring? get _old => widget.recurring;
  bool get _isNew => _old == null;

  @override
  void initState() {
    super.initState();
    final r = _old ?? widget.draft;
    _kind = r?.kind ?? TxnKind.expense;
    _categoryId = r?.categoryId;
    _debtId = r?.debtId;
    _accountId = r?.accountId;
    _toAccountId = r?.toAccountId;
    _goalId = r?.goalId;
    _frequency = r?.frequency ?? Frequency.monthly;
    _start = r?.startDate ?? _state.today;
    _end = r?.endDate;
    _active = r?.active ?? true;
    _manual = r?.manual ?? false;
    _name = TextEditingController(text: r?.name ?? '');
    _amount = TextEditingController(
      text: r == null || r.amountCents == 0
          ? ''
          : formatMoneyInput(r.amountCents),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _setKind(TxnKind kind) => setState(() {
    if (_kind != kind) {
      _accountId = null;
      _toAccountId = null;
    }
    _kind = kind;
    final id = _categoryId;
    if (id != null && _state.categoryById(id)?.kind != kind) {
      _categoryId = null;
    }
    _suggestManual();
  });

  /// Compras con la tarjeta: a crédito, sin cuenta.
  bool get _isCardPurchase =>
      _kind == TxnKind.expense &&
      _state.debtById(_debtId ?? -1)?.type == DebtType.card;

  /// De dónde sale un gasto fijo (§5ai): una cuenta o, si no abona a una
  /// deuda, una tarjeta de crédito. Sin cuentas ni tarjetas no sale.
  Widget? _sourceField(AppState state) {
    final options = paySourceOptions(
      state,
      cards: _debtId == null || _isCardPurchase,
      currentCard: _debtId,
    );
    if (options.every((o) => o.value == kNoAccountOption)) return null;
    return PaymentSourceField(
      key: const ValueKey('recurring-source'),
      label: '¿De dónde sale?',
      options: options,
      value: _isCardPurchase
          ? debtOption(_debtId!)
          : accountSourceValue(state, _accountId),
      onChanged: (v) => setState(() {
        final source = parsePaymentOption(v);
        if (source.debt != null) {
          _debtId = source.debt;
        } else if (_isCardPurchase) {
          _debtId = null;
        }
        _accountId = source.account;
      }),
    );
  }

  /// Cuenta de sus pagos (§5o): la elegida o, sin elegir, la principal (y
  /// la primera de ahorro como destino de un apartado).
  List<Widget> _accountFields(AppState state) {
    if (_kind == TxnKind.expense || !state.hasAccounts) return const [];
    final defaults = state.defaultAccountsFor(_kind);
    final current = {_accountId, _toAccountId};
    List<Account> options(bool Function(Account a) test) => [
      for (final a in state.accounts)
        if (test(a) && (!a.archived || current.contains(a.id))) a,
    ];
    Widget picker(
      String label,
      List<Account> accounts,
      int? selected,
      ValueChanged<int?> onSelected,
    ) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(label),
        AccountChips(
          key: ValueKey('recurring-account-$label'),
          accounts: accounts,
          selectedId: selected,
          onSelected: (id) => setState(() => onSelected(id)),
        ),
      ],
    );
    switch (_kind) {
      case TxnKind.income || TxnKind.expense || TxnKind.withdrawal:
        return [
          picker(
            'A la cuenta',
            options((_) => true),
            _accountId ?? defaults.from,
            (id) => _accountId = id,
          ),
        ];
      case TxnKind.saving:
        final to = options((a) => a.type.isSaving);
        return [
          picker(
            'De',
            options((a) => !a.type.isSaving),
            _accountId ?? defaults.from,
            (id) => _accountId = id,
          ),
          if (to.isNotEmpty)
            picker(
              'A',
              to,
              _toAccountId ?? defaults.to,
              (id) => _toAccountId = id,
            ),
        ];
    }
  }

  void _setFrequency(Frequency f) => setState(() {
    _frequency = f;
    _suggestManual();
  });

  /// Un ingreso quincenal nuevo es de cobro manual, salvo que se elija otra
  /// cosa.
  void _suggestManual() {
    if (_isNew && !_manualTouched) {
      _manual = _kind == TxnKind.income && _frequency == Frequency.biweekly;
    }
  }

  bool get _isManual => _kind == TxnKind.income && _manual;
  bool get _isSubscription => _kind == TxnKind.expense && _subscription;

  void _pickCategory(int? id) => setState(() {
    _categoryId = id;
    _showCategoryError = false;
    if (_subscriptionTouched || id == null) return;
    final suggested = _state.isSubscriptionCategory(id);
    // En uno que ya existe no se apaga sola.
    if (_isNew || suggested) _subscription = suggested;
  });

  Future<void> _pickStart() async {
    final d = await pickDate(
      context,
      initial: _start,
      today: _state.today,
      helpText: 'Primer pago',
    );
    if (d != null && mounted) {
      setState(() {
        _start = d;
        _endError = null;
      });
    }
  }

  Future<void> _pickEnd() async {
    final d = await pickDate(
      context,
      initial: _end ?? _start,
      today: _state.today,
      helpText: 'Último pago posible',
    );
    if (d != null && mounted) {
      setState(() {
        _end = d;
        _endError = null;
      });
    }
  }

  String _help(DateTime today) {
    if (_isManual) {
      final when = describeFrequency(_frequency, _start.day, _start);
      return '$when. Es cuando sueles cobrar: ese día la app te pregunta si '
          'ya te pagaron.';
    }
    if (_isNew) {
      return recurringScheduleHelp(
        frequency: _frequency,
        start: _start,
        end: _end,
        today: today,
      );
    }
    final when = describeFrequency(_frequency, _start.day, _start);
    return '$when. Los cambios aplican a los próximos pagos; los que ya se '
        'registraron no cambian.';
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    final amount = readAmount(_amount.text);
    final missingCategory = _categoryId == null;
    final end = _end;
    final endError = end != null && end.isBefore(_start)
        ? 'La fecha de fin no puede ser antes del primer pago'
        : null;
    if (name.isEmpty ||
        amount.error != null ||
        missingCategory ||
        endError != null) {
      setState(() {
        _nameError = name.isEmpty ? 'Escribe un nombre' : null;
        _amountError = amount.error;
        _showCategoryError = missingCategory;
        _endError = endError;
      });
      return;
    }

    final old = _old;
    final r = Recurring(
      id: old?.id,
      name: name,
      kind: _kind,
      categoryId: _categoryId!,
      amountCents: amount.cents!,
      frequency: _frequency,
      day: _start.day,
      startDate: _start,
      endDate: end,
      active: _active,
      generatedUntil: old?.generatedUntil,
      note: old?.note,
      debtId: _kind == TxnKind.expense ? _debtId : null,
      manual: _isManual,
      accountId: _isCardPurchase ? null : _accountId,
      toAccountId: _kind == TxnKind.saving ? _toAccountId : null,
      goalId: _kind == TxnKind.saving ? _goalId : null,
      subscription: _isSubscription,
    );
    final nav = Navigator.of(context);
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final today = _state.today;
      final created = await _state.saveRecurring(r);
      final String message;
      if (old == null && r.manual) {
        message = 'Fijo creado. Registra cada cobro con "Me pagaron".';
      } else if (old == null) {
        message = recurringCreatedMessage(
          created,
          nextOccurrence(_frequency, _start.day, _start, end, _start),
          today,
        );
      } else if (old.active && !_active) {
        message = 'Fijo en pausa';
      } else if (!old.active && _active) {
        message = 'Fijo reactivado';
      } else if (r.subscription &&
          r.frequency == old.frequency &&
          r.amountCents != old.amountCents) {
        message = priceEditedText(old, r);
      } else {
        message = 'Cambios guardados';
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
    final r = _old!;
    final count = _state.txnCountFor(r.id!);
    final nav = Navigator.of(context);
    final deleteTxns = await showDialog<bool>(
      context: context,
      builder: (_) => _DeleteRecurringDialog(name: r.name, txnCount: count),
    );
    if (deleteTxns == null || !mounted) return;
    setState(() => _saving = true);
    try {
      await _state.deleteRecurring(r, deleteTxns: deleteTxns);
      nav.pop(switch ((count, deleteTxns)) {
        (0, _) => 'Fijo eliminado',
        (1, true) => 'Fijo y su movimiento eliminados',
        (_, true) => 'Fijo y sus $count movimientos eliminados',
        (1, false) => 'Fijo eliminado; su movimiento se conserva',
        (_, false) => 'Fijo eliminado; sus $count movimientos se conservan',
      });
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
    final end = _end;
    final mutedSmall = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return SheetBody(
      fields: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            widget.newSubscription
                ? 'Nueva suscripción'
                : _isNew
                ? 'Nuevo fijo'
                : 'Editar fijo',
            style: theme.textTheme.titleLarge,
          ),
        ),
        // Una suscripción siempre es un gasto.
        if (!widget.newSubscription) ...[
          SegmentedButton<TxnKind>(
            segments: const [
              ButtonSegment(value: TxnKind.expense, label: Text('Gasto')),
              ButtonSegment(value: TxnKind.income, label: Text('Ingreso')),
              ButtonSegment(value: TxnKind.saving, label: Text('Ahorro')),
            ],
            selected: {_kind},
            showSelectedIcon: false,
            onSelectionChanged: (s) => _setKind(s.first),
          ),
          const SizedBox(height: 16),
        ],
        TextField(
          key: const ValueKey('recurring-name'),
          controller: _name,
          autofocus: _isNew && widget.draft == null,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          maxLength: 60,
          decoration: InputDecoration(
            labelText: 'Nombre',
            hintText: switch (_kind) {
              TxnKind.income => 'Ej. Sueldo, Renta que cobro',
              TxnKind.saving ||
              TxnKind.withdrawal => 'Ej. Ahorro quincenal, Fondo de emergencia',
              TxnKind.expense when widget.newSubscription =>
                'Ej. Netflix, Spotify, Gimnasio',
              TxnKind.expense => 'Ej. Renta, Netflix, Teléfono',
            },
            border: const OutlineInputBorder(),
            errorText: _nameError,
            counterText: '',
          ),
          onChanged: (_) {
            if (_nameError != null) setState(() => _nameError = null);
          },
        ),
        AmountField(
          key: const ValueKey('recurring-amount'),
          controller: _amount,
          color: colors.kind(_kind),
          errorText: _amountError,
          onChanged: (_) {
            if (_amountError != null) setState(() => _amountError = null);
          },
        ),
        const SectionLabel('Categoría'),
        CategoryPicker(
          categories: state.categoriesFor(_kind, including: _categoryId),
          selectedId: _categoryId,
          showError: _showCategoryError,
          initialOpenId: widget.newSubscription
              ? state.subscriptionsCategory?.id
              : null,
          onSelected: _pickCategory,
        ),
        if (_kind == TxnKind.expense) ...[
          if (_sourceField(state) case final field?) ...[
            const SizedBox(height: 16),
            field,
          ],
          // Las tarjetas se eligen en "¿De dónde sale?".
          if (!_isCardPurchase)
            if ([
                  for (final d in state.debts)
                    if (d.type != DebtType.card &&
                        (!d.closed || d.id == _debtId))
                      d,
                ]
                case final debts when debts.isNotEmpty) ...[
              const SizedBox(height: 16),
              DebtDropdown(
                debts: debts,
                value: _debtId,
                onChanged: (id) => setState(() => _debtId = id),
              ),
            ],
          if (_debtId case final id?)
            if (state.debtById(id) case final debt?)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Cada pago generado: ${debtLinkHelp(debt).toLowerCase()}',
                  style: mutedSmall,
                ),
              ),
        ],
        if (_kind == TxnKind.saving)
          if (state.goalsToPick(_goalId) case final goals
              when goals.isNotEmpty) ...[
            const SizedBox(height: 16),
            GoalDropdown(
              key: const ValueKey('recurring-goal'),
              label: 'Para la meta (opcional)',
              goals: goals,
              value: _goalId,
              onChanged: (id) => setState(() => _goalId = id),
            ),
          ],
        ..._accountFields(state),
        const SectionLabel('Cada cuándo'),
        FrequencyField(value: _frequency, onChanged: _setFrequency),
        const SizedBox(height: 8),
        _DateTile(
          icon: Icons.event_rounded,
          title: 'Primer pago',
          value: formatDateLong(_start, today),
          onTap: _pickStart,
        ),
        _DateTile(
          icon: Icons.event_busy_rounded,
          title: 'Fecha de fin (opcional)',
          value: end == null ? 'Sin fecha de fin' : formatDateLong(end, today),
          onTap: _pickEnd,
          onClear: end == null ? null : () => setState(() => _end = null),
        ),
        if (_endError != null) ErrorText(_endError!),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(_help(today), style: mutedSmall),
        ),
        if (_kind == TxnKind.income)
          SwitchListTile(
            key: const ValueKey('recurring-manual'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Cobro manual'),
            subtitle: Text(
              _manual
                  ? 'No se registra solo: cuando te paguen, regístralo con '
                        '"Me pagaron" en Inicio y empieza un periodo nuevo.'
                  : 'Se registra solo cada vez que toca.',
            ),
            value: _manual,
            onChanged: (v) => setState(() {
              _manual = v;
              _manualTouched = true;
            }),
          ),
        if (_kind == TxnKind.expense && !widget.newSubscription)
          SwitchListTile(
            key: const ValueKey('recurring-subscription'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Es una suscripción'),
            subtitle: const Text(
              'Se suma en Suscripciones y ahí ves si cambió de precio.',
            ),
            value: _subscription,
            onChanged: (v) => setState(() {
              _subscription = v;
              _subscriptionTouched = true;
            }),
          ),
        if (!_isNew)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Activo'),
            subtitle: Text(
              !_active
                  ? 'En pausa: no se registran pagos. Al reactivarlo no se '
                        'cobra lo que pasó en pausa.'
                  : _isManual
                  ? 'El día que sueles cobrar te pregunta si ya te pagaron.'
                  : 'Se registra solo cada vez que toca.',
            ),
            value: _active,
            onChanged: (v) => setState(() => _active = v),
          ),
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
            child: Text(
              widget.newSubscription
                  ? 'Guardar'
                  : _isNew
                  ? 'Guardar fijo'
                  : 'Guardar cambios',
            ),
          ),
        ),
      ],
    );
  }
}

class _DateTile extends StatelessWidget {
  const _DateTile({
    required this.icon,
    required this.title,
    required this.value,
    required this.onTap,
    this.onClear,
  });

  final IconData icon;
  final String title;
  final String value;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(value),
      onTap: onTap,
      trailing: onClear == null
          ? null
          : IconButton(
              tooltip: 'Quitar fecha de fin',
              onPressed: onClear,
              icon: const Icon(Icons.close_rounded),
            ),
    );
  }
}

/// Confirma el borrado. Devuelve `null` (cancelar) o si también se borran
/// los movimientos ya registrados.
class _DeleteRecurringDialog extends StatefulWidget {
  const _DeleteRecurringDialog({required this.name, required this.txnCount});

  final String name;
  final int txnCount;

  @override
  State<_DeleteRecurringDialog> createState() => _DeleteRecurringDialogState();
}

class _DeleteRecurringDialogState extends State<_DeleteRecurringDialog> {
  bool _deleteTxns = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final nav = Navigator.of(context);
    final n = widget.txnCount;
    return AlertDialog(
      title: Text('¿Eliminar «${widget.name}»?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Ya no se registrarán más pagos.'),
          if (n > 0) ...[
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _deleteTxns,
              onChanged: (v) => setState(() => _deleteTxns = v ?? false),
              title: Text(
                'Borrar también ${n == 1 ? 'su movimiento registrado' : 'sus $n movimientos registrados'}',
              ),
            ),
            Text(
              switch ((_deleteTxns, n == 1)) {
                (true, true) => 'Desaparece de tu historial y de tus totales.',
                (true, false) =>
                  'Desaparecen de tu historial y de tus totales.',
                (false, true) => 'Se queda en tu historial.',
                (false, false) => 'Se quedan en tu historial.',
              },
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: nav.pop, child: const Text('Cancelar')),
        TextButton(
          onPressed: () => nav.pop(_deleteTxns),
          style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
          child: const Text('Eliminar'),
        ),
      ],
    );
  }
}

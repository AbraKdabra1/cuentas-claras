import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/card_cycles.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/card_stats.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/form_fields.dart';
import '../widgets/glass.dart';

/// Lee un monto que puede ser $0.00 (el pago para no generar intereses).
/// Vacío = `(cents: null, error: null)`.
({int? cents, String? error}) readAmountOrZero(String text) {
  final t = text.trim();
  if (t.isEmpty) return (cents: null, error: null);
  final cents = parseMoney(t);
  return cents == null
      ? (cents: null, error: 'Monto no válido')
      : (cents: cents, error: null);
}

/// Abre el ciclo de una tarjeta para capturar el pago para no generar
/// intereses y corregir la fecha límite (CLAUDE.md §5h).
Future<void> showCardCycleSheet(
  BuildContext context, {
  required Debt card,
  required CycleStatus cycle,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final saved = await showGlassSheet<bool>(
    context: context,
    builder: (_) => CardCycleSheet(card: card, cycle: cycle),
  );
  if (saved != true) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(const SnackBar(content: Text('Estado de cuenta guardado')));
}

class CardCycleSheet extends StatefulWidget {
  const CardCycleSheet({super.key, required this.card, required this.cycle});

  final Debt card;
  final CycleStatus cycle;

  @override
  State<CardCycleSheet> createState() => _CardCycleSheetState();
}

class _CardCycleSheetState extends State<CardCycleSheet> {
  late final AppState _state = AppScope.read(context);
  late final CardCycle _cycle = widget.cycle.cycle;
  late final TextEditingController _real = TextEditingController(
    text: _cycle.realCents == null ? '' : formatMoneyInput(_cycle.realCents!),
  );
  late final TextEditingController _min = TextEditingController(
    text: _cycle.minCents == null ? '' : formatMoneyInput(_cycle.minCents!),
  );
  late final int? _oldInterest = _state.interestOf(_cycle)?.amountCents;
  late final TextEditingController _interest = TextEditingController(
    text: _oldInterest == null ? '' : formatMoneyInput(_oldInterest),
  );
  late DateTime _due = _cycle.dueDate;
  String? _realError;
  String? _minError;
  String? _interestError;
  String? _dueError;
  String? _saveError;
  bool _saving = false;

  DateTime get _suggested =>
      suggestedDueDate(_cycle.cutDate, widget.card.dueDays);

  @override
  void dispose() {
    _real.dispose();
    _min.dispose();
    _interest.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final real = readAmountOrZero(_real.text);
    final min = readAmountOrZero(_min.text);
    final interest = readAmountOrZero(_interest.text);
    final dueError = _due.isBefore(_cycle.cutDate)
        ? 'La fecha límite no puede ser antes del corte'
        : null;
    if (real.error != null ||
        min.error != null ||
        interest.error != null ||
        dueError != null) {
      setState(() {
        _realError = real.error;
        _minError = min.error;
        _interestError = interest.error;
        _dueError = dueError;
      });
      return;
    }
    final nav = Navigator.of(context);
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await _state.saveCardCycle(
        _cycle.copyWith(
          dueDate: _due,
          dueManual: _due != _suggested,
          realCents: () => real.cents,
          minCents: () => min.cents,
        ),
        setInterest: interest.cents != _oldInterest,
        interestCents: interest.cents,
      );
      nav.pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'No se pudo guardar. Intenta de nuevo. ($e)';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final today = state.today;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final estimate = widget.cycle.estimate + widget.cycle.carried;
    return SheetBody(
      fields: [
        Text(
          'Corte del ${formatDateLong(_cycle.cutDate, today)}',
          style: theme.textTheme.titleLarge,
        ),
        const SectionLabel('Pago para no generar intereses'),
        AmountField(
          key: const ValueKey('card-real'),
          controller: _real,
          color: context.appColors.expense,
          errorText: _realError,
          onChanged: (_) => setState(() => _realError = null),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'Cópialo de la app de tu banco; \$0.00 si no debes nada. Vacío, '
            'se usa lo que suman tus compras: ${formatMoney(estimate)}.',
            style: muted,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _SmallAmount(
                fieldKey: const ValueKey('card-min'),
                controller: _min,
                label: 'Pago mínimo',
                errorText: _minError,
                onChanged: (_) => setState(() => _minError = null),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _SmallAmount(
                fieldKey: const ValueKey('card-interest'),
                controller: _interest,
                label: 'Intereses y comisiones',
                errorText: _interestError,
                onChanged: (_) => setState(() => _interestError = null),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'Opcionales. Los intereses y comisiones del corte cuentan como '
            'gasto (Deudas y tarjetas).',
            style: muted,
          ),
        ),
        const SizedBox(height: 8),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_rounded),
          title: const Text('Fecha límite'),
          subtitle: Text(formatDateLong(_due, today)),
          onTap: () async {
            final d = await pickDate(
              context,
              initial: _due,
              today: today,
              helpText: 'Fecha límite de pago',
            );
            if (d != null && mounted) {
              setState(() {
                _due = d;
                _dueError = null;
              });
            }
          },
        ),
        if (_dueError != null) ErrorText(_dueError!),
        if (_due != _suggested)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _due = _suggested),
              child: Text(
                'Usar la sugerida (${formatDateLong(_suggested, today)})',
              ),
            ),
          )
        else
          Text(
            'Sugerida: el corte más ${widget.card.dueDays} días (sin fin de '
            'semana). Si el banco la recorrió por un inhábil, cámbiala.',
            style: muted,
          ),
        if (_saveError != null) ErrorText(_saveError!),
      ],
      actions: [
        Expanded(
          child: FilledButton(
            onPressed: _saving ? null : _save,
            child: const Text('Guardar'),
          ),
        ),
      ],
    );
  }
}

class _SmallAmount extends StatelessWidget {
  const _SmallAmount({
    required this.fieldKey,
    required this.controller,
    required this.label,
    required this.onChanged,
    this.errorText,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final String label;
  final String? errorText;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: fieldKey,
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9.,]'))],
      decoration: InputDecoration(
        labelText: label,
        prefixText: r'$ ',
        border: const OutlineInputBorder(),
        errorText: errorText,
      ),
      onChanged: onChanged,
    );
  }
}

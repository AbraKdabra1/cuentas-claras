import 'package:flutter/material.dart';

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
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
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
  late DateTime _due = _cycle.dueDate;
  String? _realError;
  String? _dueError;
  String? _saveError;
  bool _saving = false;

  DateTime get _suggested =>
      suggestedDueDate(_cycle.cutDate, widget.card.dueDays);

  @override
  void dispose() {
    _real.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final real = readAmountOrZero(_real.text);
    final dueError = _due.isBefore(_cycle.cutDate)
        ? 'La fecha límite no puede ser antes del corte'
        : null;
    if (real.error != null || dueError != null) {
      setState(() {
        _realError = real.error;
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
        ),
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
            'Cópialo de la app de BBVA; \$0.00 si no debes nada. Vacío, se '
            'usa lo que suman tus compras: ${formatMoney(estimate)}.',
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

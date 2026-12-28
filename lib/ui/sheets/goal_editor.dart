import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/text.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/goals.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/form_fields.dart';
import '../widgets/glass.dart';

typedef _GoalResult = ({String message, bool deleted});

/// Abre el editor de una meta nueva o existente (§5aa). Devuelve `true` si se
/// borró.
Future<bool> showGoalEditor(BuildContext context, {Goal? goal}) async {
  final messenger = ScaffoldMessenger.of(context);
  final result = await showGlassSheet<_GoalResult>(
    context: context,
    builder: (_) => GoalEditorSheet(goal: goal),
  );
  if (result == null) return false;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(result.message)));
  return result.deleted;
}

class GoalEditorSheet extends StatefulWidget {
  const GoalEditorSheet({super.key, this.goal});

  final Goal? goal;

  @override
  State<GoalEditorSheet> createState() => _GoalEditorSheetState();
}

class _GoalEditorSheetState extends State<GoalEditorSheet> {
  late final AppState _state = AppScope.read(context);
  late final TextEditingController _name;
  late final TextEditingController _target;
  late final TextEditingController _opening;
  DateTime? _date;

  String? _nameError;
  String? _targetError;
  String? _openingError;
  String? _dateError;
  String? _saveError;
  bool _saving = false;

  Goal? get _old => widget.goal;
  bool get _isNew => _old == null;

  @override
  void initState() {
    super.initState();
    final g = _old;
    _name = TextEditingController(text: g?.name ?? '');
    _target = TextEditingController(
      text: g == null ? '' : formatMoneyInput(g.targetCents),
    );
    _opening = TextEditingController(
      text: g == null || g.openingCents == 0
          ? ''
          : formatMoneyInput(g.openingCents),
    );
    _date = g?.targetDate;
  }

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    _opening.dispose();
    super.dispose();
  }

  /// Lo que dice "Ya llevas": vacío = 0; `null` si no se entiende.
  int? get _openingCents {
    final text = _opening.text.trim();
    return text.isEmpty ? 0 : parseMoney(text);
  }

  Goal _draft(int targetCents, int openingCents) => Goal(
    id: _old?.id,
    name: _name.text.trim(),
    targetCents: targetCents,
    targetDate: _date,
    openingCents: openingCents,
    closed: _old?.closed ?? false,
    createdAt: _old?.createdAt ?? _state.clock(),
  );

  /// Lo que saldría con lo escrito hasta ahora: "Aparta $1,500 por
  /// quincena…".
  String? get _preview {
    final target = readAmount(_target.text).cents;
    final opening = _openingCents;
    if (target == null || opening == null || _date == null) return null;
    return goalAdvice(
      _state.goalStatusOf(_draft(target, opening)),
      _state.today,
    );
  }

  Future<void> _pickDate() async {
    final today = _state.today;
    final d = await pickDate(
      context,
      initial: _date ?? DateTime.utc(today.year, today.month + 6, today.day),
      today: today,
      helpText: '¿Para cuándo?',
    );
    if (d != null && mounted) {
      setState(() {
        _date = d;
        _dateError = null;
      });
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    final folded = foldForSearch(name);
    final duplicate = _state.openGoals.any(
      (g) => g.id != _old?.id && foldForSearch(g.name) == folded,
    );
    final target = readAmount(_target.text);
    final opening = _openingCents;
    final date = _date;
    final nameError = name.isEmpty
        ? 'Escribe para qué es'
        : duplicate
        ? 'Ya tienes una meta con ese nombre'
        : null;
    final dateError =
        date != null && date != _old?.targetDate && date.isBefore(_state.today)
        ? 'Elige una fecha que aún no pase'
        : null;
    if (nameError != null ||
        target.error != null ||
        opening == null ||
        dateError != null) {
      setState(() {
        _nameError = nameError;
        _targetError = target.error;
        _openingError = opening == null ? 'Monto no válido' : null;
        _dateError = dateError;
      });
      return;
    }
    final nav = Navigator.of(context);
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await _state.saveGoal(_draft(target.cents!, opening));
      nav.pop<_GoalResult>((
        message: _isNew ? 'Meta agregada' : 'Cambios guardados',
        deleted: false,
      ));
    } catch (e) {
      _failed('No se pudo guardar. Intenta de nuevo. ($e)');
    }
  }

  Future<void> _delete() async {
    final g = _old!;
    final nav = Navigator.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Eliminar la meta «${g.name}»?'),
        content: const Text(
          'Lo que apartaste sigue en tu ahorro: no se borra ningún '
          'movimiento.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(ctx).colorScheme.error,
            ),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await _state.deleteGoal(g);
      nav.pop<_GoalResult>((message: 'Meta eliminada', deleted: true));
    } catch (e) {
      _failed('No se pudo eliminar. Intenta de nuevo. ($e)');
    }
  }

  void _failed(String message) {
    if (!mounted) return;
    setState(() {
      _saving = false;
      _saveError = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final date = _date;
    final preview = _preview;

    return SheetBody(
      fields: [
        Text(
          _isNew ? 'Nueva meta' : 'Editar meta',
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('goal-name'),
          controller: _name,
          autofocus: _isNew,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          maxLength: 40,
          decoration: InputDecoration(
            labelText: '¿Para qué ahorras?',
            hintText: 'Un viaje, la moto, emergencias…',
            errorText: _nameError,
            border: const OutlineInputBorder(),
            counterText: '',
          ),
          onChanged: (_) {
            if (_nameError != null) setState(() => _nameError = null);
          },
        ),
        const SectionLabel('¿Cuánto necesitas?'),
        AmountField(
          key: const ValueKey('goal-target'),
          controller: _target,
          color: context.appColors.saving,
          errorText: _targetError,
          onChanged: (_) => setState(() => _targetError = null),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('goal-opening'),
          controller: _opening,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
          ],
          decoration: InputDecoration(
            labelText: 'Ya tenía para esto (opcional)',
            prefixText: r'$ ',
            helperText: 'De lo que ya ahorraste. No cambia tus saldos.',
            helperMaxLines: 3,
            errorText: _openingError,
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() => _openingError = null),
        ),
        const SizedBox(height: 8),
        ListTile(
          key: const ValueKey('goal-date'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_rounded),
          title: const Text('¿Para cuándo? (opcional)'),
          subtitle: Text(
            date == null ? 'Sin fecha' : formatDateLong(date, _state.today),
          ),
          trailing: date == null
              ? null
              : IconButton(
                  tooltip: 'Quitar la fecha',
                  onPressed: () => setState(() {
                    _date = null;
                    _dateError = null;
                  }),
                  icon: const Icon(Icons.close_rounded),
                ),
          onTap: () => unawaited(_pickDate()),
        ),
        if (_dateError != null) ErrorText(_dateError!),
        Text(
          preview ?? 'Con fecha, la app te dice cuánto apartar cada quincena.',
          style: muted,
        ),
        if (_saveError != null) ErrorText(_saveError!),
      ],
      actions: [
        if (!_isNew) ...[
          TextButton.icon(
            onPressed: _saving ? null : () => unawaited(_delete()),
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
            onPressed: _saving ? null : () => unawaited(_save()),
            child: Text(_isNew ? 'Guardar meta' : 'Guardar cambios'),
          ),
        ),
      ],
    );
  }
}

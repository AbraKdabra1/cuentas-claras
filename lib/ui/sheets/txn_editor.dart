import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/recurrence.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets/category_avatar.dart';
import '../widgets/common.dart';

/// Abre la hoja de captura: movimiento nuevo o, con `txn`, edición.
/// Al cerrarse muestra el aviso que corresponda (con "Deshacer" si se borró).
Future<void> showTxnEditor(BuildContext context, {Txn? txn}) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final result = await showModalBottomSheet<_EditorResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => TxnEditorSheet(txn: txn),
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

/// Hoja inferior para registrar o editar un gasto o ingreso.
class TxnEditorSheet extends StatefulWidget {
  const TxnEditorSheet({super.key, this.txn});

  final Txn? txn;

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

  /// Solo para movimientos nuevos de tipo Fijo.
  bool _repeat = true;
  Frequency _frequency = Frequency.monthly;

  String? _amountError;
  bool _showCategoryError = false;
  String? _saveError;
  bool _saving = false;

  bool get _isNew => widget.txn == null;
  bool get _createsRecurring => _isNew && _nature == Nature.fixed && _repeat;

  @override
  void initState() {
    super.initState();
    final t = widget.txn;
    _kind = t?.kind ?? TxnKind.expense;
    _nature = t?.nature ?? Nature.variable;
    _categoryId = t?.categoryId;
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
    _kind = kind;
    final id = _categoryId;
    if (id != null && _state.categoryById(id)?.kind != kind) {
      _categoryId = null;
    }
  });

  /// "5 de marzo", con año si no es el actual.
  String _dateText(DateTime d) {
    final base = formatDayOfMonth(d);
    return d.year == _state.today.year ? base : '$base de ${d.year}';
  }

  String get _natureHelp => switch ((_nature, _kind)) {
    (Nature.variable, TxnKind.expense) =>
      'Cambia de un mes a otro: súper, gasolina, salidas.',
    (Nature.variable, TxnKind.income) =>
      'Entra de forma irregular: comisiones, propinas, trabajos sueltos.',
    (Nature.oneTime, TxnKind.expense) => 'Algo extraordinario que no se repite: un viaje, una reparación, un aparato.',
    (Nature.oneTime, TxnKind.income) => 'Algo extraordinario que no se repite: un premio, una venta grande, una devolución.',
    (Nature.fixed, TxnKind.expense) =>
      'Se repite con el mismo monto: renta, teléfono, suscripciones.',
    (Nature.fixed, TxnKind.income) =>
      'Se repite con el mismo monto: sueldo, una renta que cobras.',
  };

  String get _repeatHelp {
    final today = _state.today;
    final when = describeFrequency(_frequency, _date.day, _date);
    if (_date.isAfter(today)) {
      return '$when. El primer pago se registrará solo el ${_dateText(_date)}.';
    }
    if (_date.isBefore(today)) {
      final n = occurrencesBetween(
        _frequency,
        _date.day,
        _date,
        null,
        _date,
        today,
      ).length;
      return n == 1
          ? '$when. Como la fecha ya pasó, se registrará de una vez el pago del ${_dateText(_date)}.'
          : '$when. Como la fecha ya pasó, se registrarán de una vez $n pagos, desde el ${_dateText(_date)}.';
    }
    return '$when. Hoy se registra el primer pago.';
  }

  Future<void> _pickDate() async {
    final today = _state.today;
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(_date.year, _date.month, _date.day),
      firstDate: DateTime(2000),
      lastDate: DateTime(today.year + 5, 12, 31),
      helpText: 'Fecha del movimiento',
    );
    if (picked != null && mounted) setState(() => _date = dateOnly(picked));
  }

  Future<void> _save() async {
    if (_saving) return;
    final text = _amount.text.trim();
    final cents = parseMoney(text);
    final amountError = text.isEmpty
        ? 'Escribe el monto'
        : (cents == null || cents == 0)
        ? 'Monto no válido'
        : null;
    final missingCategory = _categoryId == null;
    if (amountError != null || missingCategory) {
      setState(() {
        _amountError = amountError;
        _showCategoryError = missingCategory;
      });
      return;
    }

    final note = _note.text.trim();
    final old = widget.txn;
    final txn = Txn(
      id: old?.id,
      date: _date,
      kind: _kind,
      nature: _nature,
      categoryId: _categoryId!,
      amountCents: cents!,
      note: note.isEmpty ? null : note,
      recurringId: old?.recurringId,
      createdAt: old?.createdAt ?? _state.clock(),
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
        message = switch (n) {
          0 =>
            'Fijo creado. El primer pago se registrará solo el ${_dateText(_date)}.',
          1 => 'Fijo creado y registrado su primer pago.',
          _ =>
            'Fijo creado. Se registraron $n pagos desde el ${_dateText(_date)}.',
        };
      } else {
        await _state.saveTxn(txn);
        final month = _state.month;
        final otherMonth =
            _date.year != month.year || _date.month != month.month;
        message = !_isNew
            ? 'Cambios guardados'
            : otherMonth
            ? '${_kind.label} registrado en ${formatMonthYear(_date.year, _date.month)}'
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

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = context.appColors;
    final mutedSmall = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final recurringId = widget.txn?.recurringId;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<TxnKind>(
                    segments: const [
                      ButtonSegment(
                        value: TxnKind.expense,
                        label: Text('Gasto'),
                      ),
                      ButtonSegment(
                        value: TxnKind.income,
                        label: Text('Ingreso'),
                      ),
                    ],
                    selected: {_kind},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => _setKind(s.first),
                  ),
                  const SizedBox(height: 8),
                  _amountField(theme, colors),
                  const SectionLabel('Categoría'),
                  _categoryChips(state),
                  if (_showCategoryError)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Elige una categoría',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ),
                  const SectionLabel('Tipo'),
                  SegmentedButton<Nature>(
                    segments: const [
                      ButtonSegment(
                        value: Nature.variable,
                        label: Text('Variable'),
                      ),
                      ButtonSegment(
                        value: Nature.oneTime,
                        label: Text('Único'),
                      ),
                      ButtonSegment(value: Nature.fixed, label: Text('Fijo')),
                    ],
                    selected: {_nature},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) =>
                        setState(() => _nature = s.first),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(_natureHelp, style: mutedSmall),
                  ),
                  if (_isNew && _nature == Nature.fixed) ...[
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Repetir automáticamente'),
                      subtitle: const Text(
                        'La app lo registrará sola cada vez que toque',
                      ),
                      value: _repeat,
                      onChanged: (v) => setState(() => _repeat = v),
                    ),
                    if (_repeat) ...[
                      DropdownButtonFormField<Frequency>(
                        initialValue: _frequency,
                        decoration: const InputDecoration(
                          labelText: 'Frecuencia',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          for (final f in Frequency.values)
                            DropdownMenuItem(value: f, child: Text(f.label)),
                        ],
                        onChanged: (f) =>
                            setState(() => _frequency = f ?? _frequency),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(_repeatHelp, style: mutedSmall),
                      ),
                    ],
                  ],
                  if (recurringId != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Row(
                        children: [
                          Icon(
                            Icons.event_repeat_rounded,
                            size: 18,
                            color: colors.fixed,
                          ),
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
                  const SectionLabel('Fecha'),
                  _dateChips(state.today),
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
                  if (_saveError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _saveError!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  if (!_isNew) ...[
                    TextButton.icon(
                      onPressed: _saving
                          ? null
                          : () =>
                                Navigator.of(context)
                                    .pop(_Deleted(widget.txn!)),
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
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _amountField(ThemeData theme, AppColors colors) {
    final style = theme.textTheme.displaySmall?.copyWith(
      color: colors.kind(_kind),
      fontWeight: FontWeight.w600,
      fontFeatures: kTabularFigures,
    );
    return TextField(
      key: const ValueKey('txn-amount'),
      controller: _amount,
      autofocus: _isNew,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9.,]'))],
      textInputAction: TextInputAction.done,
      style: style,
      decoration: InputDecoration(
        prefixText: r'$ ',
        prefixStyle: style,
        hintText: '0.00',
        errorText: _amountError,
      ),
      onChanged: (_) {
        if (_amountError != null) setState(() => _amountError = null);
      },
    );
  }

  Widget _categoryChips(AppState state) {
    final cats = state.categoriesFor(_kind, including: _categoryId);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final c in cats)
          ChoiceChip(
            avatar: Icon(
              categoryIcon(c.icon),
              color: categoryColor(context, c),
            ),
            label: Text(c.name, overflow: TextOverflow.ellipsis),
            selected: c.id == _categoryId,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onSelected: (_) => setState(() {
              _categoryId = c.id;
              _showCategoryError = false;
            }),
          ),
      ],
    );
  }

  Widget _dateChips(DateTime today) {
    final yesterday = addDays(today, -1);
    final isOther = _date != today && _date != yesterday;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ChoiceChip(
          label: const Text('Hoy'),
          selected: _date == today,
          onSelected: (_) => setState(() => _date = today),
        ),
        ChoiceChip(
          label: const Text('Ayer'),
          selected: _date == yesterday,
          onSelected: (_) => setState(() => _date = yesterday),
        ),
        ChoiceChip(
          avatar: const Icon(Icons.calendar_today_rounded),
          label: Text(isOther ? formatDateMedium(_date) : 'Otra fecha'),
          selected: isOther,
          showCheckmark: false,
          onSelected: (_) => _pickDate(),
        ),
      ],
    );
  }
}

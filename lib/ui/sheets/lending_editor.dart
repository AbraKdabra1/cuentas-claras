import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/text.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/lendings.dart';
import '../theme.dart';
import '../widgets/account_widgets.dart';
import '../widgets/common.dart';
import '../widgets/form_fields.dart';
import '../widgets/glass.dart';

typedef _LendingResult = ({String message, bool deleted});

/// Anota a alguien que le debe, o edita sus datos (§5af). Devuelve `true` si
/// se borró.
Future<bool> showLendingEditor(BuildContext context, {Lending? lending}) async {
  final messenger = ScaffoldMessenger.of(context);
  final result = await showGlassSheet<_LendingResult>(
    context: context,
    builder: (_) => LendingEditorSheet(lending: lending),
  );
  if (result == null) return false;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(result.message)));
  return result.deleted;
}

/// Qué cambia al prestar o cobrar con esa cuenta.
String lendingEffect(Account? account, {required bool lend}) {
  if (account?.type.isSaving ?? false) {
    return lend
        ? 'Sale de tu ahorro: no cambia lo libre para gastar.'
        : 'Regresa a tu ahorro: no cambia lo libre para gastar.';
  }
  return lend
      ? 'No cuenta como gasto, pero baja lo libre para gastar.'
      : 'No cuenta como ingreso, pero sube lo libre para gastar.';
}

class LendingEditorSheet extends StatefulWidget {
  const LendingEditorSheet({super.key, this.lending});

  final Lending? lending;

  @override
  State<LendingEditorSheet> createState() => _LendingEditorSheetState();
}

class _LendingEditorSheetState extends State<LendingEditorSheet> {
  late final AppState _state = AppScope.read(context);
  late final TextEditingController _name;
  late final TextEditingController _amount;
  late final TextEditingController _note;

  /// Se lo presta ahora (`true`) o ya le debía.
  bool _now = true;
  late DateTime _date = _state.today;
  late int? _accountId = _state.mainAccount?.id;
  DateTime? _due;

  String? _nameError;
  String? _amountError;
  String? _saveError;
  bool _saving = false;

  Lending? get _old => widget.lending;
  bool get _isNew => _old == null;

  /// Al editar solo se corrige lo que ya le debía; los préstamos, en su
  /// historial.
  bool get _hasAmount => _isNew || _old!.openingCents > 0;

  @override
  void initState() {
    super.initState();
    final l = _old;
    _name = TextEditingController(text: l?.name ?? '');
    _amount = TextEditingController(
      text: l == null || l.openingCents == 0
          ? ''
          : formatMoneyInput(l.openingCents),
    );
    _note = TextEditingController(text: l?.note ?? '');
    _due = l?.dueDate;
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDue() async {
    final today = _state.today;
    final d = await pickDate(
      context,
      initial: _due ?? addDays(today, 15),
      today: today,
      helpText: '¿Cuándo quedó de pagarte?',
    );
    if (d != null && mounted) setState(() => _due = d);
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    final folded = foldForSearch(name);
    final amount = _hasAmount
        ? readAmount(_amount.text)
        : (cents: 0, error: null);
    final nameError = name.isEmpty
        ? 'Escribe quién te debe'
        : _state.lendings.any(
            (l) => l.id != _old?.id && foldForSearch(l.name) == folded,
          )
        ? 'Ya lo tienes en «Me deben»: ábrelo y toca «Le presté más»'
        : null;
    var amountError = amount.error;
    final cents = amount.cents;
    if (!_isNew && cents != null && _hasAmount) {
      // Que no quede debiendo menos de lo que ya le pagó.
      final s = _state.lendingById(_old!.id!)!;
      final left =
          s.lentCents - s.paidCents - s.forgivenCents - _old!.openingCents;
      if (left + cents < 0) amountError = 'Ya te pagó más que eso';
    }
    if (nameError != null || amountError != null) {
      setState(() {
        _nameError = nameError;
        _amountError = amountError;
      });
      return;
    }
    final note = _note.text.trim();
    final nav = Navigator.of(context);
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final lending = Lending(
      id: _old?.id,
      name: name,
      openingCents: _isNew && _now ? 0 : cents!,
      openingDate: _old?.openingDate ?? (_now ? _date : _state.today),
      dueDate: _due,
      note: note.isEmpty ? null : note,
    );
    try {
      if (_isNew) {
        await _state.addLending(
          lending,
          first: !_now
              ? null
              : LendingMove(
                  lendingId: 0, // Lo pone el repositorio.
                  date: _date,
                  kind: LendingMoveKind.lend,
                  amountCents: cents!,
                  accountId: _accountId,
                  createdAt: _state.clock(),
                ),
        );
      } else {
        await _state.updateLending(lending);
      }
      nav.pop<_LendingResult>((
        message: _isNew
            ? 'Anotado: $name te debe ${formatMoneyShort(cents!)}'
            : 'Cambios guardados',
        deleted: false,
      ));
    } catch (e) {
      _failed('No se pudo guardar. Intenta de nuevo. ($e)');
    }
  }

  Future<void> _delete() async {
    final l = _old!;
    final nav = Navigator.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Eliminar a «${l.name}»?'),
        content: const Text(
          'Se borra todo su historial, como si no le hubieras prestado: lo '
          'libre para gastar y el saldo de tus cuentas se recalculan.\n\n'
          'Si ya no te va a pagar, mejor usa «Ya no me va a pagar».',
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
      await _state.deleteLending(l);
      nav.pop<_LendingResult>((message: 'Eliminado', deleted: true));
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
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final due = _due;
    return SheetBody(
      fields: [
        Text(_isNew ? 'Me deben' : 'Editar', style: theme.textTheme.titleLarge),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('lending-name'),
          controller: _name,
          autofocus: _isNew,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          maxLength: 40,
          decoration: InputDecoration(
            labelText: '¿Quién te debe?',
            errorText: _nameError,
            errorMaxLines: 3,
            border: const OutlineInputBorder(),
            counterText: '',
          ),
          onChanged: (_) {
            if (_nameError != null) setState(() => _nameError = null);
          },
        ),
        if (_hasAmount) ...[
          SectionLabel(_isNew ? '¿Cuánto?' : 'Lo que ya te debía'),
          AmountField(
            key: const ValueKey('lending-amount'),
            controller: _amount,
            color: theme.colorScheme.onSurface,
            errorText: _amountError,
            onChanged: (_) => setState(() => _amountError = null),
          ),
        ],
        if (_isNew) ...[
          const SizedBox(height: 16),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                value: true,
                label: Text('Se lo presto ahora', textAlign: TextAlign.center),
              ),
              ButtonSegment(value: false, label: Text('Ya me debía')),
            ],
            selected: {_now},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _now = s.first),
          ),
          const SizedBox(height: 8),
          Text(
            _now
                ? lendingEffect(state.accountById(_accountId), lend: true)
                : 'Solo lo anota: no cambia lo libre ni tus cuentas.',
            style: muted,
          ),
          if (_now) ...[
            const SectionLabel('¿Cuándo?'),
            DateChips(
              value: _date,
              today: state.today,
              onChanged: (d) => setState(() => _date = d),
            ),
            if (state.hasAccounts) ...[
              const SectionLabel('Sale de'),
              AccountChips(
                key: const ValueKey('lending-account'),
                accounts: state.activeAccounts,
                selectedId: _accountId,
                allowNone: true,
                onSelected: (id) => setState(() => _accountId = id),
              ),
            ],
          ],
        ],
        const SizedBox(height: 8),
        ListTile(
          key: const ValueKey('lending-due'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_rounded),
          title: const Text('¿Cuándo quedó de pagarte? (opcional)'),
          subtitle: Text(
            due == null
                ? 'Sin fecha. Con una, la app te avisa ese día.'
                : formatDateLong(due, state.today),
          ),
          trailing: due == null
              ? null
              : IconButton(
                  tooltip: 'Quitar la fecha',
                  onPressed: () => setState(() => _due = null),
                  icon: const Icon(Icons.close_rounded),
                ),
          onTap: () => unawaited(_pickDue()),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('lending-note'),
          controller: _note,
          textCapitalization: TextCapitalization.sentences,
          maxLength: 80,
          decoration: const InputDecoration(
            labelText: 'Nota (opcional)',
            border: OutlineInputBorder(),
            counterText: '',
          ),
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
            child: Text(_isNew ? 'Guardar' : 'Guardar cambios'),
          ),
        ),
      ],
    );
  }
}

/// "Me pagó" o "Le presté más" (con `kind`), o corregir uno ya anotado
/// (`move`).
Future<void> showLendingMoveSheet(
  BuildContext context, {
  required LendingStatus status,
  LendingMoveKind? kind,
  LendingMove? move,
}) async {
  assert((kind == null) != (move == null), 'kind o move, no ambos');
  final messenger = ScaffoldMessenger.of(context);
  final message = await showGlassSheet<String>(
    context: context,
    builder: (_) =>
        LendingMoveSheet(status: status, kind: kind ?? move!.kind, move: move),
  );
  if (message == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

class LendingMoveSheet extends StatefulWidget {
  const LendingMoveSheet({
    super.key,
    required this.status,
    required this.kind,
    this.move,
  });

  final LendingStatus status;
  final LendingMoveKind kind;
  final LendingMove? move;

  @override
  State<LendingMoveSheet> createState() => _LendingMoveSheetState();
}

class _LendingMoveSheetState extends State<LendingMoveSheet> {
  late final AppState _state = AppScope.read(context);
  late final TextEditingController _amount;
  late final TextEditingController _note;
  late DateTime _date;
  int? _accountId;

  String? _amountError;
  String? _dateError;
  String? _saveError;
  bool _saving = false;

  LendingStatus get _status => widget.status;
  Lending get _lending => _status.lending;
  LendingMove? get _move => widget.move;
  bool get _lend => widget.kind == LendingMoveKind.lend;

  /// Lo que dio por perdido no se corrige: se borra y vuelve a deber.
  bool get _readOnly => widget.kind == LendingMoveKind.forgive;

  /// Lo que debería sin este movimiento.
  int get _owedWithout =>
      _status.lentCents -
      _status.paidCents -
      _status.forgivenCents -
      (_move?.amountCents ?? 0);

  @override
  void initState() {
    super.initState();
    final m = _move;
    _amount = TextEditingController(
      text: m != null
          ? formatMoneyInput(m.amountCents.abs())
          : _lend
          ? ''
          : formatMoneyInput(_status.owedCents),
    );
    _note = TextEditingController(text: m?.note ?? '');
    _date = m?.date ?? _state.today;
    _accountId = m == null ? _state.mainAccount?.id : m.accountId;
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
    final cents = amount.cents;
    final signed = _lend ? (cents ?? 0) : -(cents ?? 0);
    final after = _owedWithout + signed;
    final amountError =
        amount.error ??
        (after >= 0
            ? null
            : _lend
            ? 'Ya te pagó más que eso'
            : 'Te debe ${formatMoneyShort(_owedWithout)}: no puede ser más');
    // Lo que "ya le debía" se anotó con lo de ese día.
    final dateError =
        _lending.openingCents > 0 && _date.isBefore(_lending.openingDate)
        ? 'No puede ser antes de que lo anotaras '
              '(${formatDateLong(_lending.openingDate, _state.today)})'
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
      final m = _move;
      await _state.saveLendingMove(
        m?.copyWith(
              date: _date,
              amountCents: signed,
              accountId: () => _accountId,
              note: () => note.isEmpty ? null : note,
            ) ??
            LendingMove(
              lendingId: _lending.id!,
              date: _date,
              kind: widget.kind,
              amountCents: signed,
              accountId: _accountId,
              note: note.isEmpty ? null : note,
              createdAt: _state.clock(),
            ),
      );
      nav.pop(
        after == 0
            ? '${_lending.name} ya te pagó todo'
            : '${_lending.name} te debe ${formatMoneyShort(after)}',
      );
    } catch (e) {
      _failed('No se pudo guardar. Intenta de nuevo. ($e)');
    }
  }

  Future<void> _delete() async {
    if (_owedWithout < 0) {
      setState(
        () => _saveError =
            'Ya te pagó parte de este préstamo: borra primero esos pagos.',
      );
      return;
    }
    final nav = Navigator.of(context);
    setState(() => _saving = true);
    try {
      await _state.deleteLendingMove(_move!);
      nav.pop('Eliminado');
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
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final m = _move;
    return SheetBody(
      fields: [
        Text(
          m != null
              ? m.kind.label
              : _lend
              ? 'Le presté más'
              : 'Me pagó',
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 4),
        Text(_lending.name, style: muted),
        if (_readOnly) ...[
          const SizedBox(height: 12),
          Text(
            '${formatMoney(m!.amountCents.abs())} el '
            '${formatDateLong(m.date, state.today)}.',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text('Si al final te va a pagar, elimínalo.', style: muted),
        ] else ...[
          SectionLabel(_lend ? 'Monto que le prestaste' : 'Monto que te pagó'),
          AmountField(
            key: const ValueKey('lending-move-amount'),
            controller: _amount,
            color: _lend
                ? theme.colorScheme.onSurface
                : context.appColors.income,
            autofocus: m == null,
            errorText: _amountError,
            onChanged: (_) => setState(() => _amountError = null),
          ),
          const SizedBox(height: 8),
          Text(
            lendingEffect(state.accountById(_accountId), lend: _lend),
            style: muted,
          ),
          const SectionLabel('Fecha'),
          DateChips(
            value: _date,
            today: state.today,
            onChanged: (d) => setState(() {
              _date = d;
              _dateError = null;
            }),
          ),
          if (_dateError != null) ErrorText(_dateError!),
          if (state.hasAccounts) ...[
            SectionLabel(_lend ? 'Sale de' : 'Entra a'),
            AccountChips(
              key: const ValueKey('lending-move-account'),
              accounts: [
                for (final a in state.accounts)
                  if (!a.archived || a.id == _accountId) a,
              ],
              selectedId: _accountId,
              allowNone: true,
              onSelected: (id) => setState(() => _accountId = id),
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('lending-move-note'),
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
        if (_saveError != null) ErrorText(_saveError!),
      ],
      actions: [
        if (m != null) ...[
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
          child: _readOnly
              ? OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cerrar'),
                )
              : FilledButton(
                  onPressed: _saving ? null : () => unawaited(_save()),
                  child: Text(m == null ? 'Guardar' : 'Guardar cambios'),
                ),
        ),
      ],
    );
  }
}

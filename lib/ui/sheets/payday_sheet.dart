import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/periods.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../screens/placement_screen.dart';
import '../theme.dart';
import '../widgets/account_widgets.dart';
import '../widgets/common.dart';
import '../widgets/form_fields.dart';
import '../widgets/glass.dart';

typedef _Registered = ({Period opened, Period? closed});

/// "Me pagaron" (CLAUDE.md §5f): pide monto y fecha y registra el cobro. Si
/// el periodo que se cerró tuvo sobrante, pregunta si pasa al nuevo o se
/// manda a ahorro; si faltó, avisa que se descuenta del nuevo. Después, si
/// hay dinero que repartir en varios lugares, abre Separa tu dinero (§5ai).
Future<void> showPaydaySheet(BuildContext context) async {
  final state = AppScope.read(context);
  final navigator = Navigator.of(context);
  final opened = await _registerPayday(context);
  // Un cobro viejo no: ese dinero ya se repartió.
  if (opened == null || state.openPeriod?.id != opened.id) return;
  final p = state.placementOf(state.quincena);
  if (p.pending == 0 || p.groups.length < 2 || !navigator.mounted) return;
  await openPlacement(navigator.context);
}

Future<Period?> _registerPayday(BuildContext context) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  // El botón que abrió la hoja puede desaparecer al guardar (el aviso "¿Ya
  // te pagaron?"): la pregunta del sobrante sale del Navigator.
  final navigator = Navigator.of(context);
  void say(String text) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  final result = await showGlassSheet<_Registered>(
    context: context,
    builder: (_) => const PaydaySheet(),
  );
  if (result == null) return null;
  final closed = result.closed;
  final carry = result.opened.carryCents;
  if (closed == null) {
    say('Cobro registrado: empieza tu periodo.');
    return result.opened;
  }
  if (carry < 0) {
    say(
      'Cobro registrado. Faltaron ${formatMoney(-carry)} del periodo '
      'anterior: se descuentan de este.',
    );
    return result.opened;
  }
  // Sin sobrante no hay nada que preguntar (y sin pregunta, se pasa).
  if (carry == 0 || !navigator.mounted) {
    say('Cobro registrado: empieza un periodo nuevo.');
    return result.opened;
  }
  final choice = await showDialog<_LeftoverChoice>(
    context: navigator.context,
    builder: (_) => _LeftoverDialog(
      cents: carry,
      closed: closed,
      savingCategories: state.categoriesFor(TxnKind.saving),
      savingAccounts: state.savingAccounts,
    ),
  );
  switch (choice) {
    case _ToSavings(:final categoryId, :final accountId):
      await state.sendLeftoverToSavings(
        closed,
        cents: carry,
        categoryId: categoryId,
        toAccountId: accountId,
      );
      say('Mandaste ${formatMoney(carry)} a tu ahorro.');
    case null || _Carry():
      await state.carryLeftover(closed);
      say('${formatMoney(carry)} pasaron a tu nuevo periodo.');
  }
  return result.opened;
}

/// Hoja para registrar un cobro: monto (sugiere el del último) y fecha.
class PaydaySheet extends StatefulWidget {
  const PaydaySheet({super.key});

  @override
  State<PaydaySheet> createState() => _PaydaySheetState();
}

class _PaydaySheetState extends State<PaydaySheet> {
  late final AppState _state = AppScope.read(context);
  late final int? _suggested = _state.suggestedPaydayCents;
  late final TextEditingController _amount = TextEditingController(
    text: _suggested == null ? '' : formatMoneyInput(_suggested),
  );
  late DateTime _date = _state.today;

  /// Cuenta a la que entra (§5o): la del fijo de cobro manual o la principal.
  late int? _accountId = _state.paydayAccountId;

  String? _amountError;
  String? _dateError;
  String? _saveError;
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  String? _checkDate(DateTime d) {
    if (d.isAfter(_state.today)) {
      return 'El cobro no puede tener fecha futura';
    }
    if (_state.hasPaydayOn(d)) {
      return 'Ya hay un cobro ese día; si cambió, edítalo en Movimientos';
    }
    return null;
  }

  String _help(DateTime today) {
    final open = _state.openPeriod;
    if (open == null) {
      return 'Con este cobro empieza tu periodo: de aquí a tu siguiente '
          'cobro verás cuánto tienes libre para gastar.';
    }
    if (_date.isBefore(open.startDate)) {
      return 'Esa fecha cae en un periodo que ya cerró: se parte en dos.';
    }
    return 'Se cierra el periodo que empezó el '
        '${formatDayMonthShort(open.startDate, today)} y empieza uno nuevo.';
  }

  Future<void> _save() async {
    if (_saving) return;
    final amount = readAmount(_amount.text);
    final dateError = _checkDate(_date);
    if (amount.error != null || dateError != null) {
      setState(() {
        _amountError = amount.error;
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
      final result = await _state.registerPayday(
        cents: amount.cents!,
        date: _date,
        accountId: _accountId,
      );
      nav.pop(result);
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
    final mutedSmall = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return SheetBody(
      fields: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text('Me pagaron', style: theme.textTheme.titleLarge),
        ),
        AmountField(
          key: const ValueKey('payday-amount'),
          controller: _amount,
          color: context.appColors.income,
          // Con monto sugerido basta con guardar: sin teclado encima.
          autofocus: _suggested == null,
          errorText: _amountError,
          onChanged: (_) {
            if (_amountError != null) setState(() => _amountError = null);
          },
        ),
        const SectionLabel('Fecha del cobro'),
        DateChips(
          value: _date,
          today: state.today,
          helpText: 'Fecha del cobro',
          onChanged: (d) => setState(() {
            _date = d;
            _dateError = null;
          }),
        ),
        if (_dateError != null) ErrorText(_dateError!),
        if (state.hasAccounts) ...[
          const SectionLabel('A la cuenta'),
          AccountChips(
            key: const ValueKey('payday-account'),
            accounts: state.activeAccounts,
            selectedId: _accountId,
            allowNone: state.mainAccount == null,
            onSelected: (id) => setState(() => _accountId = id),
          ),
        ],
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(_help(state.today), style: mutedSmall),
        ),
        if (_saveError != null) ErrorText(_saveError!),
      ],
      actions: [
        Expanded(
          child: FilledButton(
            onPressed: _saving ? null : _save,
            child: const Text('Guardar cobro'),
          ),
        ),
      ],
    );
  }
}

sealed class _LeftoverChoice {
  const _LeftoverChoice();
}

final class _Carry extends _LeftoverChoice {
  const _Carry();
}

final class _ToSavings extends _LeftoverChoice {
  const _ToSavings(this.categoryId, this.accountId);
  final int categoryId;

  /// Cuenta de ahorro a la que va (§5o); `null` = la primera.
  final int? accountId;
}

/// "Te sobraron $X. ¿Pasarlos al nuevo periodo o mandarlos a ahorro?"
class _LeftoverDialog extends StatefulWidget {
  const _LeftoverDialog({
    required this.cents,
    required this.closed,
    required this.savingCategories,
    this.savingAccounts = const [],
  });

  final int cents;
  final Period closed;
  final List<Category> savingCategories;
  final List<Account> savingAccounts;

  @override
  State<_LeftoverDialog> createState() => _LeftoverDialogState();
}

class _LeftoverDialogState extends State<_LeftoverDialog> {
  late int? _categoryId = widget.savingCategories.isEmpty
      ? null
      : widget.savingCategories.first.id;
  late int? _accountId = widget.savingAccounts.firstOrNull?.id;

  @override
  Widget build(BuildContext context) {
    final nav = Navigator.of(context);
    final closed = widget.closed;
    final categories = widget.savingCategories;
    final categoryId = _categoryId;
    return AlertDialog(
      title: Text('Te sobraron ${formatMoney(widget.cents)}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Del periodo del '
            '${periodRangeLabel(closed.startDate, closed.endDate!)}. '
            '¿Los pasas al nuevo periodo o los mandas a tu ahorro?',
          ),
          if (categories.length > 1) ...[
            const SizedBox(height: 16),
            DropdownButtonFormField<int>(
              initialValue: categoryId,
              decoration: const InputDecoration(
                labelText: 'Ahorro',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final c in categories)
                  DropdownMenuItem(value: c.id, child: Text(c.name)),
              ],
              onChanged: (id) => setState(() => _categoryId = id),
            ),
          ],
          if (widget.savingAccounts.length > 1) ...[
            const SizedBox(height: 16),
            DropdownButtonFormField<int>(
              initialValue: _accountId,
              decoration: const InputDecoration(
                labelText: 'A la cuenta',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final a in widget.savingAccounts)
                  DropdownMenuItem(value: a.id, child: Text(a.name)),
              ],
              onChanged: (id) => setState(() => _accountId = id),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => nav.pop(const _Carry()),
          child: const Text('Pasarlos al nuevo periodo'),
        ),
        if (categoryId != null)
          FilledButton(
            onPressed: () => nav.pop(_ToSavings(categoryId, _accountId)),
            child: const Text('Mandarlos a ahorro'),
          ),
      ],
    );
  }
}

/// "Sueles cobrar el 31 oct" / "… hoy".
String expectedPaydayText(DateTime expected, DateTime today) =>
    isSameDay(expected, today)
    ? 'Sueles cobrar hoy.'
    : 'Sueles cobrar el ${formatDayMonthShort(expected, today)}.';

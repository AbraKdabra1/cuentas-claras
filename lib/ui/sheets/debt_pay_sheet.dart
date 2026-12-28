import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/form_fields.dart';
import '../widgets/glass.dart';

/// Pregunta cuánto se le paga al mes a una deuda, para el plan (§5ab). En una
/// tarjeta, si se paga completa o solo una parte.
Future<void> showDebtPaySheet(BuildContext context, Debt debt) =>
    showGlassSheet<void>(
      context: context,
      builder: (_) => DebtPaySheet(debt: debt),
    );

class DebtPaySheet extends StatefulWidget {
  const DebtPaySheet({super.key, required this.debt});

  final Debt debt;

  @override
  State<DebtPaySheet> createState() => _DebtPaySheetState();
}

class _DebtPaySheetState extends State<DebtPaySheet> {
  late final AppState _state = AppScope.read(context);
  late final TextEditingController _amount;
  late bool _full;
  String? _error;
  bool _saving = false;

  Debt get _debt => widget.debt;
  bool get _isCard => _debt.type == DebtType.card;

  /// Pago mínimo del último estado de cuenta, si se capturó.
  int? get _minimum => _debt.isConfiguredCard
      ? _state.cardStatusOf(_debt).statement?.cycle.minCents
      : null;

  @override
  void initState() {
    super.initState();
    final pay = _debt.payCents;
    _full = _isCard && (pay == null || pay == 0);
    _amount = TextEditingController(
      text: pay != null && pay > 0 ? formatMoneyInput(pay) : '',
    );
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    var cents = 0;
    if (!_full) {
      final read = readAmount(_amount.text);
      if (read.cents == null) {
        setState(() => _error = read.error);
        return;
      }
      cents = read.cents!;
    }
    final nav = Navigator.of(context);
    setState(() => _saving = true);
    try {
      await _state.setDebtPay(_debt, cents);
      nav.pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'No se pudo guardar. Intenta de nuevo. ($e)';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final minimum = _minimum;
    return SheetBody(
      fields: [
        Text(
          _isCard
              ? '¿Cómo pagas «${_debt.name}»?'
              : '¿Cuánto le pagas al mes a «${_debt.name}»?',
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        if (_isCard) ...[
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Completa')),
              ButtonSegment(value: false, label: Text('Solo una parte')),
            ],
            selected: {_full},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => _full = v.single),
          ),
          const SizedBox(height: 12),
          Text(
            _full
                ? 'Cada mes pagas todo lo de tu estado de cuenta: no te cobra '
                      'intereses, así que no hace falta adelantarle.'
                : 'Lo que no pagas genera intereses: entra a tu plan para '
                      'terminarla.',
            style: muted,
          ),
        ] else
          Text(
            _debt.type == DebtType.store
                ? 'Lo que das aparte de los abonos de tus compras.'
                : 'Lo que le das normalmente, sin contar lo que des de más.',
            style: muted,
          ),
        if (!_full) ...[
          const SectionLabel('Le pagas al mes'),
          AmountField(
            key: const ValueKey('debt-pay-amount'),
            controller: _amount,
            color: theme.colorScheme.onSurface,
            autofocus: !_isCard,
            errorText: _error,
            onChanged: (_) => setState(() => _error = null),
          ),
          if (minimum != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Tu pago mínimo es de ${formatMoneyShort(minimum)}.',
                style: muted,
              ),
            ),
        ] else if (_error != null)
          ErrorText(_error!),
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

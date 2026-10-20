import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/quincena.dart';
import '../../core/recurrence.dart';
import '../../data/models.dart';
import '../../state/quincena_plan.dart';
import '../sheets/recurring_editor.dart';
import '../theme.dart';
import '../widgets/allowance.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/form_fields.dart';

/// Fijos > Quincena: cuánto apartar de la quincena para los fijos, palomitas
/// de lo ya apartado y lo que llevas para cada pago (CLAUDE.md §5d).
class QuincenaView extends StatelessWidget {
  const QuincenaView({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final q = state.quincena;
    final plan = state.planFor(q);
    final isCurrent = q == state.currentQuincena;
    final expenses = [
      for (final i in plan.items)
        if (i.recurring.kind == TxnKind.expense) i,
    ];
    final savings = [
      for (final i in plan.items)
        if (i.recurring.kind == TxnKind.saving) i,
    ];

    return Column(
      children: [
        _QuincenaSwitcher(quincena: q),
        Expanded(
          child: plan.items.isEmpty
              ? EmptyState(
                  icon: Icons.checklist_rounded,
                  title: 'Nada que apartar en esta quincena',
                  message:
                      'Agrega tus gastos fijos (renta, Canva, seguros) y aquí '
                      'verás cuánto apartar de cada quincena para cubrirlos: '
                      'la mitad de lo mensual, la parte de lo anual…',
                  action: FilledButton.tonalIcon(
                    onPressed: () => showRecurringEditor(context),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Agregar fijo'),
                  ),
                )
              : ListView(
                  // Espacio para que el botón + no tape el último.
                  padding: const EdgeInsets.only(bottom: 96),
                  children: [
                    _PlanSummary(
                      plan: plan,
                      isCurrent: isCurrent,
                      allowance: isCurrent ? state.allowanceFor(plan) : null,
                    ),
                    if (expenses.isNotEmpty) ...[
                      const _Header('Gastos fijos'),
                      for (final i in expenses) _ItemTile(item: i, quincena: q),
                    ],
                    if (savings.isNotEmpty) ...[
                      const _Header('Apartados fijos'),
                      for (final i in savings) _ItemTile(item: i, quincena: q),
                    ],
                    const _Footnote(),
                  ],
                ),
        ),
      ],
    );
  }
}

/// `‹ Quincena del 15 oct ›` con las fechas abajo. Tocar el título regresa
/// a la quincena actual.
class _QuincenaSwitcher extends StatelessWidget {
  const _QuincenaSwitcher({required this.quincena});

  final Quincena quincena;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            tooltip: 'Quincena anterior',
            onPressed: () => state.shiftQuincena(-1),
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Flexible(
            child: TextButton(
              onPressed: () => state.setQuincena(state.currentQuincena),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    quincena.title(state.today),
                    style: theme.textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    quincena.rangeLabel,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Quincena siguiente',
            onPressed: () => state.shiftQuincena(1),
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
    );
  }
}

class _PlanSummary extends StatelessWidget {
  const _PlanSummary({
    required this.plan,
    required this.isCurrent,
    required this.allowance,
  });

  final QuincenaPlan plan;
  final bool isCurrent;
  final DailyAllowance? allowance;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final needed = plan.needed;
    final pending = plan.pendingCount;
    final forVariables = plan.forVariables;

    return Card.filled(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isCurrent
                  ? 'Para tus fijos esta quincena'
                  : 'Para tus fijos en esta quincena',
              style: theme.textTheme.labelLarge?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                formatMoney(needed),
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ),
            const SizedBox(height: 10),
            RoundedProgress(
              value: needed == 0 ? 0 : plan.setAside / needed,
              color: colors.saving,
            ),
            const SizedBox(height: 6),
            Text(
              pending == 0
                  ? 'Ya apartaste todo para tus fijos'
                  : 'Apartado ${formatMoney(plan.setAside)} · '
                        '${pending == 1 ? 'falta 1' : 'faltan $pending'} '
                        'por palomear',
              style: muted,
            ),
            const Divider(height: 24),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: AmountStat(
                    label: 'Entra en la quincena',
                    cents: plan.income,
                    color: colors.income,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AmountStat(
                    label: 'Para variables',
                    cents: forVariables,
                    color: forVariables < 0 ? colors.expense : scheme.onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              plan.income == 0
                  ? 'Aún no hay ingresos en esta quincena.'
                  : plan.spentOutsideFixed == 0
                  ? 'Lo que entra menos lo de tus fijos. Aún no gastas fuera '
                        'de los fijos.'
                  : 'Gastado fuera de los fijos: '
                        '${formatMoney(plan.spentOutsideFixed)}. Te quedan '
                        '${formatMoney(plan.left)}.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: plan.income > 0 && plan.left < 0
                    ? colors.expense
                    : scheme.onSurfaceVariant,
              ),
            ),
            if (allowance case final a?) ...[
              const Divider(height: 24),
              AllowanceBlock(allowance: a),
            ],
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Pregunta cuánto se apartó de un fijo en la quincena. Devuelve los
/// centavos, 0 para quitar la palomita o `null` si se canceló.
Future<int?> _askAmount(BuildContext context, QuincenaItem item) =>
    showDialog<int>(
      context: context,
      builder: (_) => _AmountDialog(item: item),
    );

class _AmountDialog extends StatefulWidget {
  const _AmountDialog({required this.item});

  final QuincenaItem item;

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  late final QuincenaItem _item = widget.item;
  late final TextEditingController _amount = TextEditingController(
    text: formatMoneyInput(
      _item.mark?.amountCents ?? _item.progress?.catchUp ?? _item.share,
    ),
  );
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final a = readAmount(_amount.text);
    if (a.error != null) {
      setState(() => _error = a.error);
      return;
    }
    Navigator.of(context).pop(a.cents);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final catchUp = _item.progress?.catchUp;
    final nav = Navigator.of(context);
    return AlertDialog(
      title: Text('¿Cuánto apartaste para «${_item.recurring.name}»?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AmountField(
            key: const ValueKey('set-aside-amount'),
            controller: _amount,
            color: context.appColors.kind(_item.recurring.kind),
            autofocus: true,
            errorText: _error,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 8),
          Text(
            'Su parte normal es ${formatMoney(_item.share)}.'
            '${catchUp == null ? '' : ' Para llegar al pago: ${formatMoney(catchUp)}.'}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      actions: [
        if (_item.done)
          TextButton(onPressed: () => nav.pop(0), child: const Text('Quitar')),
        TextButton(onPressed: nav.pop, child: const Text('Cancelar')),
        FilledButton(onPressed: _save, child: const Text('Guardar')),
      ],
    );
  }
}

/// Un fijo con su palomita, su parte y lo que llevas para su pago. Tocar en
/// cualquier parte palomea o despalomea; mantener presionado anota otro
/// monto.
class _ItemTile extends StatelessWidget {
  const _ItemTile({required this.item, required this.quincena});

  final QuincenaItem item;
  final Quincena quincena;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = context.appColors;
    final r = item.recurring;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final p = item.progress;

    void toggle() => state.setSetAside(item, quincena, !item.done);

    Future<void> editAmount() async {
      final cents = await _askAmount(context, item);
      if (cents == null) return;
      await state.setSetAside(item, quincena, cents > 0, cents: cents);
    }

    return MergeSemantics(
      child: InkWell(
        onTap: toggle,
        onLongPress: editAmount,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 16, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(value: item.done, onChanged: (_) => toggle()),
              const SizedBox(width: 4),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.name,
                        style: theme.textTheme.bodyLarge,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '${formatMoneyShort(r.amountCents)} · '
                        '${describeFrequency(r.frequency, r.day, r.startDate, short: true)}',
                        style: muted,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (p != null) ..._progressLines(p, muted, colors),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  // Lo que se anotó, si fue otro monto.
                  formatMoney(item.mark?.amountCents ?? item.share),
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colors.kind(r.kind),
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _progressLines(
    PaymentProgress p,
    TextStyle? muted,
    AppColors colors,
  ) {
    final when = '${p.due.day} ${kMonthShort[p.due.month - 1]}';
    final complete = p.saved >= p.target;
    final catchUp = p.catchUp;
    return [
      Text(
        complete
            ? 'Ya juntaste ${formatMoneyShort(p.saved)} para el $when'
            : 'Llevas ${formatMoneyShort(p.saved)} de ${formatMoneyShort(p.target)} para el $when',
        style: complete ? muted?.copyWith(color: colors.saving) : muted,
      ),
      if (catchUp != null)
        Text(
          p.quincenasLeft == 1
              ? 'Para llegar: ${formatMoneyShort(catchUp)} en esta quincena'
              : 'Para llegar: ${formatMoneyShort(catchUp)} por quincena',
          style: muted?.copyWith(color: colors.variable),
        ),
    ];
  }
}

class _Footnote extends StatelessWidget {
  const _Footnote();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final pay = state.payDayInfo;
    final days = describeBiweeklyDays(pay.payDay);
    final source = pay.source;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Text(
        '${source == null ? 'Tus quincenas empiezan los $days. Si tu sueldo '
                  'es un ingreso fijo quincenal, se toman sus días.' : 'Tus quincenas empiezan los $days, como tu fijo '
                  '«${source.name}».'} '
        'Palomear solo lleva la cuenta de lo que separaste: no registra '
        'movimientos ni cambia tu disponible. Mantén presionado un fijo para '
        'anotar otro monto.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

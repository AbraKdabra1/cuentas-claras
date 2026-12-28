import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/quincena.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/quincena_plan.dart';
import '../../state/stats.dart';
import '../sheets/recurring_editor.dart';
import '../theme.dart';
import '../widgets/category_avatar.dart';
import '../widgets/charts.dart';
import '../widgets/collapsible_section.dart';
import '../widgets/common.dart';
import '../widgets/form_fields.dart';
import 'subscriptions_screen.dart';

/// Fijos (CLAUDE.md §5g; dentro de Movimientos desde la fase 18, §5o):
/// bandas plegables con la quincena y sus palomitas, los gastos, ingresos y
/// apartados fijos y los totales del mes. Las deudas están en Dinero. El
/// botón flotante crea un fijo.
class RecurringScreen extends StatelessWidget {
  const RecurringScreen({super.key, this.title});

  /// Título de la barra (en la pestaña, el selector Movimientos | Fijos).
  final Widget? title;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final today = state.today;
    final all = state.recurring;

    /// Los que siguen corriendo, por próximo pago; al final pausados y
    /// terminados, por nombre.
    List<({Recurring r, DateTime? next})> sortedOf(TxnKind kind) {
      final list = [
        for (final r in all)
          if (r.kind == kind) (r: r, next: _nextOf(r, today)),
      ];
      list.sort((a, b) {
        final an = a.next;
        final bn = b.next;
        if ((an == null) != (bn == null)) return an == null ? 1 : -1;
        if (an != null && bn != null) {
          final c = an.compareTo(bn);
          if (c != 0) return c;
        }
        return a.r.name.toLowerCase().compareTo(b.r.name.toLowerCase());
      });
      return list;
    }

    final incomes = sortedOf(TxnKind.income);
    final expenses = sortedOf(TxnKind.expense);
    final savings = sortedOf(TxnKind.saving);

    Widget band(
      String id,
      String title,
      List<({Recurring r, DateTime? next})> list, {
      Widget? last,
    }) => CollapsibleSection(
      id: id,
      title: title,
      padChild: false,
      child: Column(
        children: [
          for (final e in list) _RecurringTile(recurring: e.r, next: e.next),
          ?last,
        ],
      ),
    );
    final subs = state.subscriptions;

    return Column(
      children: [
        AppBar(title: title ?? const Text('Fijos')),
        Expanded(
          child: ListView(
            // Espacio para que el botón + no tape lo último.
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              if (all.isEmpty) const _NoFixed(),
              if (expenses.isNotEmpty || savings.isNotEmpty)
                const _QuincenaBand(),
              if (expenses.isNotEmpty)
                band(
                  Sections.fixedExpenses,
                  'Gastos fijos',
                  expenses,
                  // Cuánto suman y si alguna subió (§5ah).
                  last: subs.isEmpty
                      ? null
                      : ListTile(
                          key: const ValueKey('open-subscriptions'),
                          leading: const Icon(Icons.subscriptions_outlined),
                          title: Text(
                            'Suscripciones: '
                            '${formatMoneyShort(subs.monthlyCents)} al mes',
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => unawaited(openSubscriptions(context)),
                        ),
                ),
              if (incomes.isNotEmpty)
                band(Sections.fixedIncome, 'Ingresos fijos', incomes),
              if (savings.isNotEmpty)
                band(Sections.fixedSavings, 'Apartados fijos', savings),
              if (all.isNotEmpty)
                CollapsibleSection(
                  id: Sections.fixedMonthly,
                  title: 'Resumen de cada mes',
                  child: _FixedSummary(totals: fixedMonthlyTotals(all, today)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Sin fijos todavía.
class _NoFixed extends StatelessWidget {
  const _NoFixed();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 32, 32, 16),
      child: Column(
        children: [
          Icon(
            Icons.event_repeat_rounded,
            size: 56,
            color: theme.colorScheme.outline,
          ),
          const SizedBox(height: 12),
          Text('Aún no tienes fijos', style: theme.textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            'Agrega lo que se repite con el mismo monto: sueldo, renta, '
            'teléfono, suscripciones o tu ahorro de cada quincena. Los gastos '
            'se registran solos cada vez que toca, aunque no abras la app ese '
            'día.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: () => showRecurringEditor(context),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Agregar fijo'),
          ),
        ],
      ),
    );
  }
}

/// Próximo pago de un fijo: para los de cobro manual, el siguiente día en
/// que se suele cobrar (no se registran solos); `null` si está en pausa o ya
/// terminó.
DateTime? _nextOf(Recurring r, DateTime today) =>
    r.manual ? (r.active ? r.nextFrom(today) : null) : nextPayment(r, today);

/// La quincena con la parte de cada gasto fijo y apartado fijo y su
/// palomita: "ya aparté mi parte" (§5d). Tocar palomea; mantener presionado
/// anota otro monto.
class _QuincenaBand extends StatelessWidget {
  const _QuincenaBand();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = context.appColors;
    final q = state.quincena;
    final plan = state.planFor(q);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final needed = plan.needed;

    return CollapsibleSection(
      id: Sections.quincena,
      title: q.title(state.today),
      padChild: false,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Quincena anterior',
            visualDensity: VisualDensity.compact,
            onPressed: () => state.shiftQuincena(-1),
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          IconButton(
            tooltip: 'Quincena siguiente',
            visualDensity: VisualDensity.compact,
            onPressed: () => state.shiftQuincena(1),
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
      child: plan.items.isEmpty
          ? Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Nada que apartar para tus fijos en esta quincena.',
                style: muted,
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        plan.pendingCount == 0
                            ? 'Ya apartaste todo para tus fijos'
                            : 'Apartaste ${formatMoneyShort(plan.setAside)} '
                                  'de ${formatMoneyShort(needed)}',
                      ),
                      const SizedBox(height: 8),
                      RoundedProgress(
                        value: needed == 0 ? 1 : plan.setAside / needed,
                        color: colors.saving,
                        height: 8,
                      ),
                    ],
                  ),
                ),
                for (final item in plan.items)
                  _ItemTile(item: item, quincena: q),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: Text(
                    'Marca cada uno cuando apartes su parte. ¿Otro monto? '
                    'Mantenlo presionado.',
                    style: muted,
                  ),
                ),
              ],
            ),
    );
  }
}

/// Un fijo con su palomita y su parte de la quincena.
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

    void toggle() => unawaited(state.setSetAside(item, quincena, !item.done));

    Future<void> editAmount() async {
      final cents = await showDialog<int>(
        context: context,
        builder: (_) => _AmountDialog(item: item),
      );
      if (cents == null) return;
      await state.setSetAside(item, quincena, cents > 0, cents: cents);
    }

    return MergeSemantics(
      child: InkWell(
        onTap: toggle,
        onLongPress: editAmount,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 16, 2),
          child: Row(
            children: [
              Checkbox(value: item.done, onChanged: (_) => toggle()),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(
                      _dueText(r, item.due, state.today),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                // Lo que se anotó, si fue otro monto.
                formatMoneyShort(item.mark?.amountCents ?? item.share),
                style: theme.textTheme.titleSmall?.copyWith(
                  color: item.done ? colors.saving : null,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Se cobra mañana", "Se aparta el sáb 31 oct" o, si ya pasó, "Fue el jue
/// 15 oct".
String _dueText(Recurring r, DateTime due, DateTime today) {
  final when = relativeDayLabel(due, today).toLowerCase();
  if (due.isBefore(today)) return 'Fue el $when';
  final verb = r.kind == TxnKind.saving ? 'Se aparta' : 'Se cobra';
  return due == today || due == addDays(today, 1)
      ? '$verb $when'
      : '$verb el $when';
}

/// "¿Cuánto apartaste para «Canva»?". Devuelve los centavos (0 = quitar la
/// palomita) o `null` si se cancela.
class _AmountDialog extends StatefulWidget {
  const _AmountDialog({required this.item});

  final QuincenaItem item;

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  late final QuincenaItem _item = widget.item;
  late final TextEditingController _amount = TextEditingController(
    text: formatMoneyInput(_item.mark?.amountCents ?? _item.share),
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
            'Su parte normal es ${formatMoney(_item.share)}.',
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

/// Totales mensuales equivalentes (en una banda plegada al principio).
class _FixedSummary extends StatelessWidget {
  const _FixedSummary({required this.totals});

  final FlowTotals totals;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final left = totals.income - totals.expense - totals.saving;
    final muted = theme.colorScheme.onSurfaceVariant;
    final stats = [
      AmountStat(
        label: 'Ingresos fijos',
        cents: totals.income,
        color: colors.income,
      ),
      AmountStat(
        label: 'Gastos fijos',
        cents: totals.expense,
        color: theme.colorScheme.onSurface,
      ),
      if (totals.saving > 0)
        AmountStat(
          label: 'Apartados fijos',
          cents: totals.saving,
          color: colors.saving,
        ),
      AmountStat(
        label: 'Para variables',
        cents: left,
        color: left < 0 ? colors.expense : theme.colorScheme.onSurface,
      ),
    ];
    // Tres datos caben en un renglón; con apartados van de dos en dos.
    final rows = stats.length == 4
        ? [stats.sublist(0, 2), stats.sublist(2)]
        : [stats];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, row) in rows.indexed) ...[
          if (i > 0) const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (j, s) in row.indexed) ...[
                if (j > 0) const SizedBox(width: 8),
                Expanded(child: s),
              ],
            ],
          ),
        ],
        const SizedBox(height: 8),
        Text(
          left >= 0
              ? totals.saving > 0
                    ? 'Lo que te queda cada mes, ya con tu ahorro aparte, '
                          'para súper, salidas y demás gastos variables.'
                    : 'Lo que te queda cada mes para súper, salidas y demás '
                          'gastos variables.'
              : 'Lo fijo (gastos y apartados) es mayor que tus ingresos '
                    'fijos.',
          style: theme.textTheme.bodySmall?.copyWith(color: muted),
        ),
      ],
    );
  }
}

class _RecurringTile extends StatelessWidget {
  const _RecurringTile({required this.recurring, required this.next});

  final Recurring recurring;

  /// Próximo pago (ver [_nextOf]); `null` si está en pausa o terminó.
  final DateTime? next;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = context.appColors;
    final r = recurring;
    final next = this.next;
    // Cada cuánto y cuándo toca: "Mensual · mié 21 oct" (§5w). Los días
    // exactos están en su editor.
    final when = !r.active
        ? 'en pausa'
        : next == null
        ? 'ya terminó'
        : relativeDayLabel(next, state.today).toLowerCase();

    final tile = ListTile(
      onTap: () => showRecurringEditor(context, recurring: r),
      leading: CategoryAvatar(category: state.categoryById(r.categoryId)),
      title: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${r.frequency.label} · $when',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Text(
        formatMoneyShort(r.amountCents),
        style: theme.textTheme.titleMedium?.copyWith(
          color: r.kind == TxnKind.expense ? null : colors.kind(r.kind),
          fontFeatures: kTabularFigures,
        ),
      ),
    );
    return next == null ? Opacity(opacity: 0.5, child: tile) : tile;
  }
}

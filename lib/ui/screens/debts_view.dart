import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/periods.dart';
import '../../data/models.dart';
import '../../state/card_stats.dart';
import '../../state/debts.dart';
import '../sheets/debt_editor.dart';
import '../theme.dart';
import '../widgets/debt_widgets.dart';
import 'debt_plan_screen.dart';

/// Botón de la banda Deudas y tarjetas para agregar una.
class AddDebtButton extends StatelessWidget {
  const AddDebtButton({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => showDebtEditor(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Agregar tarjeta o deuda'),
      ),
    ),
  );
}

/// Banda Deudas y tarjetas de Dinero (CLAUDE.md §5w): un renglón por deuda
/// con lo que toca hacer y su avance. Las liquidadas van al final, plegadas.
class DebtsBand extends StatelessWidget {
  const DebtsBand({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final statuses = [for (final d in state.debts) state.statusOf(d)];
    if (statuses.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Sin deudas registradas. Aquí van tus tarjetas, préstamos o lo '
              'que le debes a alguien.',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ),
          const AddDebtButton(),
        ],
      );
    }
    final open = [
      for (final s in statuses)
        if (!s.debt.closed) s,
    ]..sort((a, b) => b.balanceCents.compareTo(a.balanceCents));
    final closed = [
      for (final s in statuses)
        if (s.debt.closed) s,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final s in open) DebtTile(status: s),
        const _PlanRow(),
        const AddDebtButton(),
        if (closed.isNotEmpty)
          ExpansionTile(
            title: Text('Liquidadas (${closed.length})'),
            children: [for (final s in closed) DebtTile(status: s)],
          ),
      ],
    );
  }
}

/// Lleva al plan para salir de deudas (§5ab) si hay alguna que adelantar.
class _PlanRow extends StatelessWidget {
  const _PlanRow();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = state.payoff();
    if (p.isEmpty) return const SizedBox.shrink();
    final end = state.debtExtraCents == null ? null : p.plan.end;
    return ListTile(
      key: const ValueKey('debts-plan'),
      leading: const Icon(Icons.flag_circle_outlined),
      title: const Text('Plan para salir de deudas'),
      subtitle: Text(
        end == null
            ? 'Cuándo terminas y cuál pagar primero.'
            : 'Terminas en ${formatMonthYear(end.year, end.month)}.',
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => unawaited(openDebtPlan(context)),
    );
  }
}

/// Lo que toca hacer con una tarjeta configurada (§5h): "Paga $1,850 antes
/// del 3 nov", "Venció el 3 nov: paga $1,850", "Pagada · corta el 12 nov" o
/// "Captura tu último estado de cuenta".
({String text, bool late}) cardTodoText(CardStatus status, DateTime today) {
  final st = status.statement;
  final open = status.open;
  if (st == null) return (text: 'Sin estado de cuenta', late: false);
  switch (st.state) {
    case CycleState.uncaptured:
      return (text: 'Captura tu último estado de cuenta', late: false);
    case CycleState.due:
      final pay = formatMoneyShort(st.pending);
      final due = formatDayMonthShort(st.dueDate, today);
      return st.dueDate.isBefore(today)
          ? (text: 'Venció el $due: paga $pay', late: true)
          : (text: 'Paga $pay antes del $due', late: false);
    case CycleState.paid || CycleState.included || CycleState.open:
      return (
        text: open == null
            ? 'Pagada'
            : 'Pagada · corta el ${formatDayMonthShort(open.cutDate, today)}',
        late: false,
      );
  }
}

/// Una deuda en un renglón (§5w): nombre, qué toca hacer, cuánto falta y su
/// barra. Tocarla abre su detalle (o la pantalla Tarjeta).
class DebtTile extends StatelessWidget {
  const DebtTile({super.key, required this.status});

  final DebtStatus status;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = context.appColors;
    final d = status.debt;
    final balance = status.balanceCents;
    final muted = theme.colorScheme.onSurfaceVariant;
    final todo = d.isConfiguredCard && !d.closed
        ? cardTodoText(state.cardStatusOf(d), state.today)
        : (text: debtProgressText(status), late: false);
    // Sin límite no hay barra en una tarjeta, ni en un crédito sin usar.
    final hasBar =
        !d.closed &&
        (d.type != DebtType.card || status.limitUsage != null) &&
        (d.type != DebtType.store || !status.isPaidOff);
    final tile = InkWell(
      onTap: () => openDebtDetail(context, d),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 24, 10),
        child: Row(
          children: [
            DebtAvatar(type: d.type),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          d.name,
                          style: theme.textTheme.bodyLarge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatMoneyShort(balance.abs()),
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: balance < 0 ? colors.income : null,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    balance < 0 ? '${todo.text} · a tu favor' : todo.text,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: todo.late ? colors.expense : muted,
                    ),
                  ),
                  if (hasBar) ...[
                    const SizedBox(height: 8),
                    DebtProgressBar(status: status),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return d.closed ? Opacity(opacity: 0.6, child: tile) : tile;
  }
}

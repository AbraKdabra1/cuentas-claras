import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/card_cycles.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/periods.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/card_stats.dart';
import '../../state/plans.dart';
import '../sheets/card_cycle_sheet.dart';
import '../sheets/debt_editor.dart';
import '../sheets/debt_move_sheet.dart';
import '../sheets/plan_sheet.dart';
import '../sheets/txn_editor.dart';
import '../theme.dart';
import '../widgets/category_avatar.dart';
import '../widgets/charts.dart';
import '../widgets/collapsible_section.dart';
import '../widgets/common.dart';
import '../widgets/glass.dart';
import 'debt_detail_screen.dart';

/// "El corte del 12 oct no se pagó a tiempo: ese saldo generó intereses".
String lateCardText(CardCycle late, DateTime today) =>
    'El corte del ${formatDayMonthShort(late.cutDate, today)} no se pagó a '
    'tiempo: ese saldo generó intereses.';

/// Pantalla Tarjeta (CLAUDE.md §5h), con pocas cifras: lo que hay que pagar
/// del último corte, lo que llevas en el ciclo abierto y cuántos días
/// tendrías para pagar una compra de hoy.
class CardScreen extends StatelessWidget {
  const CardScreen({super.key, required this.debtId});

  final int debtId;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final card = state.debtById(debtId);
    if (card == null) {
      return GlassScaffold(
        appBar: AppBar(),
        body: const EmptyState(
          icon: Icons.credit_card_off_rounded,
          title: 'Esta tarjeta ya no existe',
        ),
      );
    }
    final today = state.today;
    final s = state.cardStatusOf(card);
    final open = s.open;
    final days = s.daysToPayFrom(today);

    return GlassScaffold(
      appBar: AppBar(
        title: Text(card.name),
        actions: [
          IconButton(
            tooltip: 'Historial',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => DebtDetailScreen(debtId: debtId),
              ),
            ),
            icon: const Icon(Icons.receipt_long_rounded),
          ),
          IconButton(
            tooltip: 'Editar tarjeta',
            onPressed: () => showDebtEditor(context, debt: card),
            icon: const Icon(Icons.edit_rounded),
          ),
        ],
      ),
      body: !card.isConfiguredCard
          ? EmptyState(
              icon: Icons.credit_card_rounded,
              title: 'Falta el día de corte',
              message:
                  'Con el día de corte la app sabe a qué estado de cuenta '
                  'entra cada compra y te avisa antes de la fecha límite.',
              action: FilledButton.tonal(
                onPressed: () => showDebtEditor(context, debt: card),
                child: const Text('Configurar tarjeta'),
              ),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                _StatementCard(card: card, status: s, today: today),
                if (s.paymentDue) _InterestCard(card: card, status: s),
                if (open != null) _OpenCycleCard(open: open, today: today),
                if (days != null && open != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: Row(
                      children: [
                        Icon(
                          Icons.schedule_rounded,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            days == 1
                                ? 'Si compras hoy, tienes 1 día para pagar'
                                : 'Si compras hoy, tienes $days días para '
                                      'pagar',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                _PurchasesSection(card: card, status: s),
                _PlansSection(card: card),
                if (card.rateBp != null || card.catBp != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: Text(
                      [
                        if (card.rateBp != null)
                          'Tasa anual ${formatRate(card.rateBp!)}',
                        if (card.catBp != null)
                          'CAT ${formatRate(card.catBp!)} sin IVA',
                      ].join(' · '),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Arriba: el último corte. "Paga $X antes del 3 nov", "Pagado" o "Captura
/// tu último estado de cuenta", con "Registrar pago" siempre a la mano (los
/// pagos se pueden hacer en cualquier momento).
class _StatementCard extends StatelessWidget {
  const _StatementCard({
    required this.card,
    required this.status,
    required this.today,
  });

  final Debt card;
  final CardStatus status;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final st = status.statement;
    if (st == null) return const SizedBox.shrink();
    final cut = formatDayMonthShort(st.cutDate, today);
    final due = formatDayMonthShort(st.dueDate, today);

    void openCycle() =>
        unawaited(showCardCycleSheet(context, card: card, cycle: st));
    void pay() => unawaited(
      showDebtMoveSheet(
        context,
        debt: card,
        action: DebtAction.payment,
        initialCents: st.pending > 0 ? st.pending : null,
      ),
    );

    final List<Widget> lines;
    switch (st.state) {
      case CycleState.uncaptured:
        lines = [
          Text(
            'Captura tu último estado de cuenta',
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 4),
          Text(
            'Corte del $cut: el pago para no generar intereses que muestra '
            'la app de tu banco.',
            style: muted,
          ),
        ];
      case CycleState.due:
        lines = [
          Text(
            'Paga ${formatMoneyShort(st.pending)}',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w600,
              // Rojo solo si ya se venció (§5w).
              color: st.dueDate.isBefore(today) ? colors.expense : null,
              fontFeatures: kTabularFigures,
            ),
          ),
          Text('antes del $due', style: theme.textTheme.titleMedium),
          if (st.cycle.minCents != null)
            Text(
              'Mínimo: ${formatMoneyShort(st.cycle.minCents!)}',
              style: muted,
            ),
          const SizedBox(height: 4),
          Text(
            st.paidAfterCut > 0
                ? 'Ya pagaste ${formatMoneyShort(st.paidAfterCut)} de '
                      '${formatMoneyShort(st.statementCents)}'
                : st.hasReal
                ? 'Según tu estado de cuenta del $cut'
                : 'Estimado con tus compras · toca para capturar el real',
            style: muted,
          ),
        ];
      case CycleState.paid || CycleState.included || CycleState.open:
        lines = [
          Row(
            children: [
              Icon(Icons.check_circle_rounded, color: colors.income),
              const SizedBox(width: 8),
              Text('Pagado', style: theme.textTheme.titleLarge),
            ],
          ),
          const SizedBox(height: 4),
          Text('Corte del $cut', style: muted),
        ];
    }

    final late = st.lateFrom;
    return Card.filled(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: openCycle,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ...lines,
              if (late != null) ...[
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 20,
                      color: theme.colorScheme.error,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        lateCardText(late, today),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (st.state == CycleState.uncaptured)
                    FilledButton(
                      onPressed: openCycle,
                      child: const Text('Capturar'),
                    ),
                  if (st.state == CycleState.due)
                    FilledButton.icon(
                      onPressed: pay,
                      icon: const Icon(Icons.payments_rounded),
                      label: const Text('Registrar pago'),
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: pay,
                      icon: const Icon(Icons.payments_rounded),
                      label: const Text('Registrar pago'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// En medio: lo que llevas en el ciclo abierto y cuándo corta.
class _OpenCycleCard extends StatelessWidget {
  const _OpenCycleCard({required this.open, required this.today});

  final CycleStatus open;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Card.outlined(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Llevas ${formatMoneyShort(open.estimate)}',
              style: theme.textTheme.titleLarge?.copyWith(
                fontFeatures: kTabularFigures,
              ),
            ),
            Text(
              'corta el ${formatDayMonthShort(open.cutDate, today)}',
              style: muted,
            ),
            if (open.prepaid > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Adelantaste ${formatMoneyShort(open.prepaid)}',
                  style: muted,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Intereses aproximados si solo pagas el mínimo o no pagas (§5p).
class _InterestCard extends StatelessWidget {
  const _InterestCard({required this.card, required this.status});

  final Debt card;
  final CardStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final st = status.statement!;
    final rate = card.rateBp;
    final List<Widget> lines;
    if (rate == null || rate <= 0) {
      lines = [
        Text(
          'Agrega la tasa de interés de tu tarjeta para estimar intereses.',
          style: muted,
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => showDebtEditor(context, debt: card),
            child: const Text('Agregar tasa'),
          ),
        ),
      ];
    } else {
      final next = status.open?.cutDate ?? nextCut(st.cutDate, card.cutDay!);
      final days = daysBetween(st.cutDate, next);
      final min = st.cycle.minCents;
      lines = [
        if (min != null && min < st.pending)
          Text(
            'Si pagas solo el mínimo (${formatMoneyShort(min)}): ≈ '
            '${formatMoneyShort(estimatedInterest(st.pending - min, rate, days))}'
            ' de intereses',
            style: theme.textTheme.bodyLarge,
          ),
        Text(
          'Si no pagas nada: ≈ '
          '${formatMoneyShort(estimatedInterest(st.pending, rate, days))} de '
          'intereses, más la comisión por pago tardío',
          style: theme.textTheme.bodyLarge,
        ),
        const SizedBox(height: 4),
        Text('Aproximado, con la tasa de tu tarjeta.', style: muted),
      ];
    }
    return Card.outlined(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.percent_rounded,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: lines,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Compras del ciclo abierto y del último corte, con su estado (§5p).
class _PurchasesSection extends StatelessWidget {
  const _PurchasesSection({required this.card, required this.status});

  final Debt card;
  final CardStatus status;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final today = state.today;
    final open = status.open;
    final st = status.statement;
    String statementTitle(CycleStatus c) {
      final cut = formatDayMonthShort(c.cutDate, today);
      return switch (c.state) {
        CycleState.due =>
          'Por pagar antes del ${formatDayMonthShort(c.dueDate, today)}',
        CycleState.paid => 'Pagado · corte del $cut',
        CycleState.included =>
          'Incluido en el siguiente corte · corte del $cut',
        CycleState.uncaptured => 'Corte del $cut · por capturar',
        CycleState.open => 'Corte del $cut',
      };
    }

    return CollapsibleSection(
      id: Sections.cardPurchases,
      title: 'Compras',
      padChild: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (open != null)
            _CycleGroup(
              title:
                  'Ciclo actual · corta el '
                  '${formatDayMonthShort(open.cutDate, today)}',
              purchases: cyclePurchases(
                open,
                card: card,
                txns: state.txns,
                plans: state.planSchedulesAll,
              ),
            ),
          if (st != null)
            _CycleGroup(
              title: statementTitle(st),
              purchases: cyclePurchases(
                st,
                card: card,
                txns: state.txns,
                plans: state.planSchedulesAll,
              ),
            ),
        ],
      ),
    );
  }
}

class _CycleGroup extends StatelessWidget {
  const _CycleGroup({required this.title, required this.purchases});

  final String title;
  final List<CardPurchase> purchases;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(title, style: theme.textTheme.titleSmall),
        ),
        if (purchases.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('Sin compras', style: muted),
          ),
        for (final p in purchases)
          ListTile(
            dense: true,
            leading: CategoryAvatar(
              category: state.categoryById(p.categoryId),
              size: 32,
            ),
            title: Text(
              p.label?.isNotEmpty == true
                  ? p.label!
                  : state.categoryById(p.categoryId)?.name ?? 'Compra',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              p.installment != null
                  ? '${relativeDayLabel(p.date, state.today)} · mensualidad'
                  : relativeDayLabel(p.date, state.today),
            ),
            trailing: Text(
              formatMoneyShort(p.cents),
              style: const TextStyle(fontFeatures: kTabularFigures),
            ),
            onTap: () {
              final t = p.txn;
              final i = p.installment;
              if (t != null) {
                unawaited(showTxnEditor(context, txn: t));
              } else if (i != null) {
                unawaited(showPlanSheet(context, planId: i.schedule.plan.id!));
              }
            },
          ),
      ],
    );
  }
}

/// Compras a meses de la tarjeta: "3 de 12 · $500 al mes" (§5p).
class _PlansSection extends StatelessWidget {
  const _PlansSection({required this.card});

  final Debt card;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = context.appColors;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return CollapsibleSection(
      id: Sections.cardPlans,
      title: 'A meses',
      padChild: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final ps in state.schedulesOf(card.id!))
            InkWell(
              onTap: () => showPlanSheet(context, planId: ps.plan.id!),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ps.plan.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    Text(planEveryText(ps), style: muted),
                    const SizedBox(height: 6),
                    RoundedProgress(value: ps.progress, color: colors.income),
                    const SizedBox(height: 4),
                    Text(planRemainingText(ps), style: muted),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => showTxnEditor(
                  context,
                  initialDebtId: card.id,
                  installments: true,
                ),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Agregar compra a meses'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

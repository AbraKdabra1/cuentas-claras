import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/money.dart';
import '../../core/periods.dart';
import '../../data/models.dart';
import '../../state/card_stats.dart';
import '../sheets/card_cycle_sheet.dart';
import '../sheets/debt_editor.dart';
import '../sheets/debt_move_sheet.dart';
import '../theme.dart';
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
            'la app de BBVA.',
            style: muted,
          ),
        ];
      case CycleState.due:
        lines = [
          Text(
            'Paga ${formatMoney(st.pending)}',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: colors.expense,
              fontFeatures: kTabularFigures,
            ),
          ),
          Text('antes del $due', style: theme.textTheme.titleMedium),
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
              'Llevas ${formatMoney(open.estimate)}',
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

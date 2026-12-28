import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/periods.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/payoff.dart';
import '../sheets/debt_editor.dart';
import '../sheets/debt_move_sheet.dart';
import '../sheets/debt_pay_sheet.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/debt_widgets.dart';
import '../widgets/form_fields.dart';
import '../widgets/glass.dart';

/// Lo que se ofrece dar de más cada quincena.
const List<int> kDebtExtras = [20000, 50000, 100000];

Future<void> openDebtPlan(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const DebtPlanScreen()));

/// Plan para salir de deudas (CLAUDE.md §5ab): cuándo terminas, cuánto puedes
/// dar de más, qué toca esta quincena y en qué orden van.
class DebtPlanScreen extends StatelessWidget {
  const DebtPlanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = state.payoff();
    final Widget body;
    if (p.isEmpty && p.fullCards.isEmpty) {
      body = EmptyState(
        icon: Icons.sentiment_very_satisfied_rounded,
        title: 'No debes nada',
        message:
            'Cuando tengas una deuda, aquí verás cuándo la terminas y cómo '
            'acabar antes.',
        action: FilledButton.tonal(
          onPressed: () => unawaited(showDebtEditor(context)),
          child: const Text('Agregar tarjeta o deuda'),
        ),
      );
    } else {
      body = ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (p.isEmpty)
            const _NothingToPay()
          else ...[
            _Headline(plan: p),
            for (final d in p.unknown) _MissingPay(debt: d.debt),
            const _ExtraCard(),
            _NowCard(plan: p),
            _OrderCard(plan: p),
          ],
          if (p.fullCards.isNotEmpty) _FullCards(cards: p.fullCards),
          if (!p.isEmpty) _Footnote(plan: p),
        ],
      );
    }
    return GlassScaffold(
      appBar: AppBar(title: const Text('Plan de deudas')),
      body: body,
    );
  }
}

/// Solo hay tarjetas que se pagan completas.
class _NothingToPay extends StatelessWidget {
  const _NothingToPay();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Vas bien', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Pagas tu tarjeta completa cada mes y no te cobra intereses: no '
            'hay nada que adelantar.',
            style: theme.textTheme.bodyLarge,
          ),
        ],
      ),
    );
  }
}

/// La única cifra grande: cuándo termina.
class _Headline extends StatelessWidget {
  const _Headline({required this.plan});

  final PayoffPlan plan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final end = plan.plan.end;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            end == null ? 'Tu plan' : 'Terminas de pagar en',
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              end != null
                  ? formatMonthYear(end.year, end.month)
                  : plan.unknown.isEmpty
                  ? 'Así no terminas'
                  : 'Falta un dato',
              style: theme.textTheme.displaySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(payoffSummary(plan), style: theme.textTheme.bodyLarge),
        ],
      ),
    );
  }
}

class _MissingPay extends StatelessWidget {
  const _MissingPay({required this.debt});

  final Debt debt;

  @override
  Widget build(BuildContext context) => GlassCard(
    padding: EdgeInsets.zero,
    child: ListTile(
      key: ValueKey('debt-pay-${debt.id}'),
      leading: const Icon(Icons.help_outline_rounded),
      title: Text(
        debt.type == DebtType.card
            ? '¿Cómo pagas ${debt.name}?'
            : '¿Cuánto le pagas al mes a ${debt.name}?',
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => unawaited(showDebtPaySheet(context, debt)),
    ),
  );
}

/// ¿Cuánto más puedes dar cada quincena?
class _ExtraCard extends StatelessWidget {
  const _ExtraCard();

  Future<void> _other(BuildContext context, AppState state) async {
    final cents = await askAmount(
      context,
      title: '¿Cuánto más cada quincena?',
      fieldKey: const ValueKey('debt-extra'),
    );
    if (cents != null && cents > 0) await state.setDebtExtra(cents);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final extra = state.debtExtraCents ?? 0;
    final custom = extra != 0 && !kDebtExtras.contains(extra);
    final left = state.usualLeftover;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '¿Cuánto más puedes dar cada quincena?',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in [0, ...kDebtExtras])
                ChoiceChip(
                  key: ValueKey('debt-extra-$c'),
                  label: Text(c == 0 ? 'Nada' : formatMoneyShort(c)),
                  selected: extra == c,
                  showCheckmark: false,
                  onSelected: (_) => unawaited(state.setDebtExtra(c)),
                ),
              ChoiceChip(
                key: const ValueKey('debt-extra-other'),
                label: Text(custom ? formatMoneyShort(extra) : 'Otro'),
                selected: custom,
                showCheckmark: false,
                onSelected: (_) => unawaited(_other(context, state)),
              ),
            ],
          ),
          if (left != null && left.cents >= 10000) ...[
            const SizedBox(height: 8),
            Text(
              left.periods == 1
                  ? 'En tu último periodo te sobraron '
                        '${formatMoneyShort(left.cents ~/ 100 * 100)}.'
                  : 'En tus últimos ${left.periods} periodos te sobraron '
                        '≈ ${formatMoneyShort(left.cents ~/ 100 * 100)} en '
                        'cada uno.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Qué hacer con el dinero de esta quincena.
class _NowCard extends StatelessWidget {
  const _NowCard({required this.plan});

  final PayoffPlan plan;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final date = plan.plan.firstExtraDate;
    final to = [
      for (final e in plan.plan.firstExtra)
        if (plan.byId(e.debtId) case final d?) (debt: d.debt, cents: e.cents),
    ];
    final freed = plan.firstFreed;
    if (date == null || to.isEmpty) {
      if (freed == null) return const SizedBox.shrink();
      return GlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Qué toca', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Sigue con tus pagos de siempre. Cuando termines '
              '${freed.first.debt.name}, en '
              '${formatMonthYear(freed.date.year, freed.date.month)}, pasa lo '
              'que le pagabas a ${freed.next.debt.name}.',
              style: theme.textTheme.bodyLarge,
            ),
          ],
        ),
      );
    }
    final now = date == state.today;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            now
                ? 'Esta quincena, además de tus pagos'
                : 'Lo de esta quincena ya está',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            now
                ? 'Da ${_split(to)}.'
                : 'El ${formatDayMonthShort(date, state.today)} da ${_split(to)}.',
            style: theme.textTheme.bodyLarge,
          ),
          if (now) ...[
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: () => unawaited(
                showDebtMoveSheet(
                  context,
                  debt: to.first.debt,
                  action: DebtAction.payment,
                  initialCents: to.first.cents,
                ),
              ),
              icon: const Icon(Icons.payments_rounded),
              label: const Text('Registrar pago'),
            ),
          ],
        ],
      ),
    );
  }

  /// "$500 a BBVA Azul" o "$300 a Tío Juan y $200 a BBVA Azul".
  static String _split(List<({Debt debt, int cents})> to) =>
      [for (final e in to) '${formatMoneyShort(e.cents)} a ${e.debt.name}']
          .join(' y ');
}

/// Las deudas en su orden y cuándo termina cada una.
class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.plan});

  final PayoffPlan plan;

  /// Qué cambia al elegir ese orden contra el otro.
  static String _compare(PayoffPlan a, PayoffPlan b) {
    final mine = a.plan;
    final other = b.plan;
    if (mine.end == null || other.end == null) {
      return a.order == PayoffOrder.interest
          ? 'Primero la que más intereses te cobra.'
          : 'Primero la más chica, para terminar una pronto.';
    }
    final cents = ((other.paidCents - mine.paidCents) / 100).round() * 100;
    if (a.order == PayoffOrder.interest) {
      return cents >= 100
          ? 'Pagas ≈ ${formatMoneyShort(cents)} menos que empezando por la '
                'más chica.'
          : 'Primero la que más intereses te cobra.';
    }
    final first = a.firstFreed;
    final soon = first == null
        ? 'Terminas una pronto'
        : 'Terminas ${first.first.debt.name} en '
              '${formatMonthYear(first.date.year, first.date.month)}';
    return cents <= -100
        ? '$soon, pero pagas ≈ ${formatMoneyShort(-cents)} más de intereses.'
        : '$soon.';
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final other = state.payoff(
      plan.order == PayoffOrder.interest
          ? PayoffOrder.smallest
          : PayoffOrder.interest,
    );
    final ids = [for (final d in plan.debts) d.id];
    final otherIds = [for (final d in other.debts) d.id];
    var differs = false;
    for (var i = 0; i < ids.length; i++) {
      if (ids[i] != otherIds[i]) differs = true;
    }
    return GlassCard(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  plan.debts.length == 1 ? 'Tu deuda' : 'En este orden',
                  style: theme.textTheme.titleMedium,
                ),
                if (plan.debts.length > 1) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Lo que das de más va a la primera. Al terminarla, lo que '
                    'le pagabas pasa a la siguiente.',
                    style: muted,
                  ),
                ],
                if (differs) ...[
                  const SizedBox(height: 12),
                  SegmentedButton<PayoffOrder>(
                    segments: const [
                      ButtonSegment(
                        value: PayoffOrder.interest,
                        label: Text('Más intereses'),
                      ),
                      ButtonSegment(
                        value: PayoffOrder.smallest,
                        label: Text('Más chica'),
                      ),
                    ],
                    selected: {plan.order},
                    showSelectedIcon: false,
                    onSelectionChanged: (v) =>
                        unawaited(state.setDebtOrder(v.single)),
                  ),
                  const SizedBox(height: 8),
                  Text(_compare(plan, other), style: muted),
                ],
              ],
            ),
          ),
          const SizedBox(height: 4),
          for (final (i, d) in plan.debts.indexed)
            _DebtRow(plan: plan, debt: d, number: i + 1),
        ],
      ),
    );
  }
}

class _DebtRow extends StatelessWidget {
  const _DebtRow({
    required this.plan,
    required this.debt,
    required this.number,
  });

  final PayoffPlan plan;
  final PayoffDebt debt;
  final int number;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListTile(
      key: ValueKey('debt-plan-${debt.id}'),
      leading: plan.debts.length == 1
          ? DebtAvatar(type: debt.debt.type)
          : CircleAvatar(
              radius: 16,
              backgroundColor: scheme.secondaryContainer,
              foregroundColor: scheme.onSecondaryContainer,
              child: Text('$number'),
            ),
      title: Text(debt.debt.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(payoffDebtText(plan, debt)),
      trailing: Text(
        formatMoneyShort(debt.balanceCents),
        style: theme.textTheme.titleMedium?.copyWith(
          fontFeatures: kTabularFigures,
        ),
      ),
      // Lo que se registra solo se cambia en su fijo; lo demás, aquí.
      onTap: () => debt.mode == PayMode.auto
          ? openDebtDetail(context, debt.debt)
          : unawaited(showDebtPaySheet(context, debt.debt)),
    );
  }
}

/// Tarjetas que se pagan completas: no hace falta adelantarles.
class _FullCards extends StatelessWidget {
  const _FullCards({required this.cards});

  final List<PayoffDebt> cards;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GlassCard(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              cards.length == 1
                  ? 'La pagas completa cada mes'
                  : 'Las pagas completas cada mes',
              style: theme.textTheme.titleMedium,
            ),
          ),
          for (final d in cards)
            ListTile(
              key: ValueKey('debt-plan-${d.id}'),
              leading: DebtAvatar(type: d.debt.type),
              title: Text(
                d.debt.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(switch (d.lastCharge) {
                null => 'Sin intereses. Toca si solo pagas una parte.',
                final end =>
                  'Sin intereses. Tus compras a meses terminan en '
                      '${formatMonthYear(end.year, end.month)}.',
              }),
              onTap: () => unawaited(showDebtPaySheet(context, d.debt)),
            ),
        ],
      ),
    );
  }
}

class _Footnote extends StatelessWidget {
  const _Footnote({required this.plan});

  final PayoffPlan plan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasLoan = plan.debts.any((d) => d.debt.type == DebtType.loan);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final d in plan.withoutRate)
          ListTile(
            leading: const Icon(Icons.percent_rounded),
            title: Text('Agregar la tasa de ${d.debt.name}'),
            subtitle: const Text('Para calcular cuánto te ahorras.'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => unawaited(showDebtEditor(context, debt: d.debt)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(
            [
              'Es una estimación: supone que sigues pagando lo mismo y que no '
                  'agregas deudas nuevas.',
              if (hasLoan)
                'Al adelantar un préstamo, pide que tu pago se vaya a capital: '
                    'así te cobran menos intereses.',
            ].join(' '),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

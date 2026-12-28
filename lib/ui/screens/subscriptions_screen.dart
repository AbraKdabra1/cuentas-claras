import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/recurrence.dart';
import '../../data/models.dart';
import '../../state/stats.dart';
import '../../state/subscriptions.dart';
import '../sheets/recurring_editor.dart';
import '../theme.dart';
import '../widgets/category_avatar.dart';
import '../widgets/glass.dart';

Future<void> openSubscriptions(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const SubscriptionsScreen()));

/// Suscripciones (CLAUDE.md §5ah): cuánto suman al mes y al año, y si alguna
/// subió. Son gastos fijos: tocar una abre su editor.
class SubscriptionsScreen extends StatelessWidget {
  const SubscriptionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final s = state.subscriptions;
    final raised = s.raisedCents;

    void add() =>
        unawaited(showRecurringEditor(context, newSubscription: true));

    return GlassScaffold(
      appBar: AppBar(title: const Text('Suscripciones')),
      body: s.isEmpty
          ? _Empty(onAdd: add)
          : ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                GlassCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Pagas',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: muted,
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${formatMoneyShort(s.monthlyCents)} al mes',
                          key: const ValueKey('subscriptions-month'),
                          style: theme.textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '≈ ${formatMoneyShort(s.yearlyCents)} al año',
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: muted,
                        ),
                      ),
                      if (raised.abs() >= kPriceNoiseCents) ...[
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Icon(
                              raised > 0
                                  ? Icons.trending_up_rounded
                                  : Icons.trending_down_rounded,
                              size: 20,
                              color: raised > 0
                                  ? context.appColors.variable
                                  : context.appColors.income,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'En el último año '
                                '${raised > 0 ? 'subieron' : 'bajaron'} '
                                '${formatMoneyShort(raised.abs())} al mes',
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                for (final r in s.active) _SubscriptionTile(recurring: r),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: add,
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Agregar suscripción'),
                    ),
                  ),
                ),
                if (s.stopped.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                    child: Text(
                      'En pausa o terminadas',
                      style: theme.textTheme.titleSmall?.copyWith(color: muted),
                    ),
                  ),
                  for (final r in s.stopped) _SubscriptionTile(recurring: r),
                ],
              ],
            ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(32, 48, 32, 32),
      children: [
        Icon(
          Icons.subscriptions_outlined,
          size: 56,
          color: theme.colorScheme.outline,
        ),
        const SizedBox(height: 12),
        Text(
          'Aún no tienes suscripciones',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 6),
        Text(
          'Netflix, Spotify, el gimnasio… Agrégalas y aquí ves cuánto suman '
          'al mes y al año, y si alguna sube.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: FilledButton.tonalIcon(
            onPressed: onAdd,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Agregar suscripción'),
          ),
        ),
      ],
    );
  }
}

/// Una suscripción: cada cuánto y cuándo se cobra, cuánto cuesta y, si
/// cambió, desde cuándo.
class _SubscriptionTile extends StatelessWidget {
  const _SubscriptionTile({required this.recurring});

  final Recurring recurring;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final today = state.today;
    final r = recurring;
    final next = nextPayment(r, today);
    final change = next == null ? null : state.priceChangeOf(r);
    final when = !r.active
        ? 'en pausa'
        : next == null
        ? 'ya terminó'
        : relativeDayLabel(next, today).toLowerCase();
    final tile = ListTile(
      key: ValueKey('subscription-${r.id}'),
      onTap: () => unawaited(showRecurringEditor(context, recurring: r)),
      leading: CategoryAvatar(category: state.categoryById(r.categoryId)),
      title: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${r.frequency.label} · $when'),
          if (change != null)
            Text(
              priceChangeText(change, today),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface,
              ),
            ),
        ],
      ),
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            formatMoneyShort(r.amountCents),
            style: theme.textTheme.titleMedium?.copyWith(
              fontFeatures: kTabularFigures,
            ),
          ),
          if (r.frequency != Frequency.monthly && next != null)
            Text(
              '≈ ${formatMoneyShort(r.monthlyCents)} al mes',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
    return next == null ? Opacity(opacity: 0.5, child: tile) : tile;
  }
}

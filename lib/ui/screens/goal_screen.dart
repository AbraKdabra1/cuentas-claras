import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/goals.dart';
import '../sheets/goal_editor.dart';
import '../sheets/recurring_editor.dart';
import '../sheets/txn_editor.dart';
import '../theme.dart';
import '../widgets/charts.dart';
import '../widgets/glass.dart';

Future<void> openGoal(BuildContext context, Goal goal) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => GoalScreen(goalId: goal.id!)));

/// Una meta (§5aa): cuánto llevas, cuánto apartar, su apartado fijo y su
/// historial.
class GoalScreen extends StatelessWidget {
  const GoalScreen({super.key, required this.goalId});

  final int goalId;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final goal = state.goalById(goalId);
    if (goal == null) {
      return GlassScaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Esta meta ya no existe.')),
      );
    }
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final today = state.today;
    final status = state.goalStatusOf(goal);
    final fixed = state.recurringForGoal(goalId);
    final moves = [
      for (final t in state.txns)
        if (t.goalId == goalId) t,
    ];
    final date = goal.targetDate;
    // Ya juntada o vencida, terminarla es lo que sigue; si no, va al final.
    final canFinish = status.reached || status.overdue;
    final finish = TextButton(
      onPressed: () => unawaited(_finish(context, state, goal)),
      child: const Text('Terminar meta'),
    );

    return GlassScaffold(
      appBar: AppBar(
        title: Text(goal.name),
        actions: [
          IconButton(
            tooltip: 'Editar meta',
            onPressed: () => unawaited(_edit(context, goal)),
            icon: const Icon(Icons.edit_outlined),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Llevas',
                  style: theme.textTheme.labelLarge?.copyWith(color: muted),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    formatMoneyShort(status.savedCents),
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: context.appColors.saving,
                      fontWeight: FontWeight.w600,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ),
                Text(
                  'de ${formatMoneyShort(goal.targetCents)}'
                  '${date == null ? '' : ' para el ${formatDateLong(date, today)}'}',
                  style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                ),
                const SizedBox(height: 12),
                RoundedProgress(
                  value: status.ratio,
                  color: context.appColors.saving,
                  height: 12,
                ),
                const SizedBox(height: 10),
                Text(
                  goalAdvice(status, today),
                  style: theme.textTheme.bodyLarge,
                ),
                const SizedBox(height: 12),
                if (goal.closed)
                  OutlinedButton(
                    onPressed: () =>
                        unawaited(state.setGoalClosed(goal, false)),
                    child: const Text('Reabrir meta'),
                  )
                else ...[
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: () => unawaited(
                            showTxnEditor(
                              context,
                              initialKind: TxnKind.saving,
                              initialGoalId: goalId,
                              initialCents: status.reached
                                  ? null
                                  : status.suggestedCents,
                            ),
                          ),
                          icon: const Icon(Icons.savings_rounded),
                          label: const Text('Apartar'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => unawaited(
                            showTxnEditor(
                              context,
                              initialKind: TxnKind.withdrawal,
                              initialGoalId: goalId,
                            ),
                          ),
                          icon: const Icon(Icons.remove_circle_outline_rounded),
                          label: const Text('Retirar'),
                        ),
                      ),
                    ],
                  ),
                  if (canFinish) finish,
                ],
              ],
            ),
          ),
          for (final r in fixed)
            ListTile(
              leading: const Icon(Icons.event_repeat_rounded),
              title: Text(
                'Apartado fijo de ${formatMoneyShort(r.amountCents)}',
              ),
              subtitle: Text(_fixedText(r, today)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () =>
                  unawaited(showRecurringEditor(context, recurring: r)),
            ),
          if (fixed.isEmpty && !goal.closed && !status.reached)
            ListTile(
              leading: const Icon(Icons.event_repeat_rounded),
              title: const Text('Apartar en automático'),
              subtitle: const Text(
                'La app lo registra cada quincena, sin que te acuerdes.',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => unawaited(
                showRecurringEditor(context, draft: state.goalFixedDraft(goal)),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
            child: Text(
              'Historial',
              style: theme.textTheme.titleSmall?.copyWith(color: muted),
            ),
          ),
          for (final t in moves) _MoveTile(txn: t, today: today),
          if (goal.openingCents > 0)
            ListTile(
              leading: const Icon(Icons.flag_outlined),
              title: const Text('Ya tenías'),
              trailing: Text(
                formatMoneyShort(goal.openingCents),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontFeatures: kTabularFigures,
                ),
              ),
            )
          else if (moves.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Aún no apartas nada para esta meta.',
                style: theme.textTheme.bodyMedium?.copyWith(color: muted),
              ),
            ),
          if (!goal.closed && !canFinish) ...[
            const SizedBox(height: 16),
            Center(child: finish),
          ],
        ],
      ),
    );
  }

  static String _fixedText(Recurring r, DateTime today) {
    if (!r.active) return '${r.frequencyText} · en pausa';
    final next = r.nextFrom(addDays(today, 1));
    return next == null
        ? '${r.frequencyText} · ya terminó'
        : '${r.frequencyText} · próximo: '
              '${relativeDayLabel(next, today).toLowerCase()}';
  }

  Future<void> _edit(BuildContext context, Goal goal) async {
    final nav = Navigator.of(context);
    final deleted = await showGoalEditor(context, goal: goal);
    if (deleted) nav.pop();
  }

  /// Termina la meta: deja de pedir apartados; el dinero sigue en el ahorro.
  Future<void> _finish(BuildContext context, AppState state, Goal goal) async {
    final messenger = ScaffoldMessenger.of(context);
    final hasFixed = state.recurringForGoal(goal.id!).any((r) => r.active);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Terminar «${goal.name}»?'),
        content: Text(
          'Pasa a tus metas terminadas'
          '${hasFixed ? ' y se pausa su apartado fijo' : ''}. El dinero sigue '
          'en tu ahorro: si ya lo vas a usar, regístralo con Retirar.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Terminar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await state.setGoalClosed(goal, true);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Meta terminada')));
  }
}

/// Un apartado o retiro con su efecto en la meta: apartar suma.
class _MoveTile extends StatelessWidget {
  const _MoveTile({required this.txn, required this.today});

  final Txn txn;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final note = txn.note?.trim() ?? '';
    final date = relativeDayLabel(txn.date, today);
    final adds = txn.kind == TxnKind.saving;
    return ListTile(
      leading: Icon(
        adds ? Icons.savings_outlined : Icons.outbox_outlined,
        color: theme.colorScheme.onSurfaceVariant,
      ),
      title: Text(
        note.isEmpty ? txn.kind.label : note,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(note.isEmpty ? date : '$date · ${txn.kind.label}'),
      trailing: Text(
        formatMoneyShort(
          adds ? txn.amountCents : -txn.amountCents,
          signed: true,
        ),
        style: theme.textTheme.titleMedium?.copyWith(
          color: adds ? context.appColors.saving : null,
          fontFeatures: kTabularFigures,
        ),
      ),
      onTap: () => unawaited(showTxnEditor(context, txn: txn)),
    );
  }
}

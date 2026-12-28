import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/stats.dart';
import '../sheets/goal_editor.dart';
import '../sheets/txn_editor.dart';
import '../theme.dart';
import '../widgets/account_widgets.dart';
import '../widgets/category_avatar.dart';
import '../widgets/glass.dart';
import '../widgets/goal_widgets.dart';
import '../widgets/txn_tile.dart';
import 'account_screen.dart';
import 'goal_screen.dart';

/// Ahorros (CLAUDE.md §5f y §5o): lo ahorrado (cuentas de ahorro e inversión
/// más lo apartado sin cuenta), las metas (§5aa), por categoría de ahorro, y
/// los apartados y retiros. Apartar y Retirar abren la captura.
class SavingsScreen extends StatelessWidget {
  const SavingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = context.appColors;
    final muted = theme.colorScheme.onSurfaceVariant;
    final byCategory = savedByCategory(state.txns);
    final categories = [
      for (final c in state.categories)
        if (c.kind == TxnKind.saving &&
            (!c.archived || (byCategory[c.id] ?? 0) != 0))
          c,
    ];
    final moves = [
      for (final t in state.txns)
        if (t.kind.isSavings) t,
    ];
    final savingAccounts = state.savingAccounts;
    final unassigned = state.unassignedSavedCents;

    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(color: muted),
      ),
    );

    return GlassScaffold(
      appBar: AppBar(title: const Text('Ahorros')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Card.filled(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    savingAccounts.isEmpty
                        ? 'Llevas apartado'
                        : 'Tienes ahorrado',
                    style: theme.textTheme.labelLarge?.copyWith(color: muted),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      formatMoneyShort(
                        savingAccounts.isEmpty
                            ? state.savedBalance
                            : state.savingsTotal,
                      ),
                      style: theme.textTheme.displaySmall?.copyWith(
                        color: colors.saving,
                        fontWeight: FontWeight.w600,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'No cuenta como gasto, pero ya no está libre para gastar.',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: () => showTxnEditor(
                            context,
                            initialKind: TxnKind.saving,
                          ),
                          icon: const Icon(Icons.savings_rounded),
                          label: const Text('Apartar'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => showTxnEditor(
                            context,
                            initialKind: TxnKind.withdrawal,
                          ),
                          icon: const Icon(Icons.remove_circle_outline_rounded),
                          label: const Text('Retirar'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          header('Tus metas'),
          if (state.openGoals.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                '¿Ahorras para algo? Dile a la app cuánto necesitas y para '
                'cuándo, y te dice cuánto apartar cada quincena.',
                style: theme.textTheme.bodyMedium?.copyWith(color: muted),
              ),
            ),
          for (final g in state.openGoals)
            GoalTile(
              status: state.goalStatusOf(g),
              today: state.today,
              onTap: () => unawaited(openGoal(context, g)),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: TextButton.icon(
                onPressed: () => unawaited(showGoalEditor(context)),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Nueva meta'),
              ),
            ),
          ),
          if (state.goals.where((g) => g.closed).toList() case final done
              when done.isNotEmpty)
            ExpansionTile(
              title: Text('Metas terminadas (${done.length})'),
              shape: const Border(),
              children: [
                for (final g in done)
                  ListTile(
                    leading: const Icon(Icons.flag_outlined),
                    title: Text(g.name),
                    trailing: Text(formatMoneyShort(g.targetCents)),
                    onTap: () => unawaited(openGoal(context, g)),
                  ),
              ],
            ),
          if (savingAccounts.isNotEmpty) ...[
            header('En tus cuentas'),
            for (final a in savingAccounts)
              AccountTile(
                status: state.accountStatusOf(a),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => AccountScreen(accountId: a.id!),
                  ),
                ),
              ),
            if (unassigned > 0)
              ListTile(
                leading: const Icon(Icons.savings_outlined),
                title: const Text('Apartado sin cuenta'),
                trailing: Text(
                  formatMoneyShort(unassigned),
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colors.saving,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ),
          ],
          if (categories.length > 1) ...[
            header('Por categoría'),
            for (final c in categories)
              ListTile(
                leading: CategoryAvatar(category: c),
                title: Text(c.archived ? '${c.name} (archivada)' : c.name),
                trailing: Text(
                  formatMoneyShort(byCategory[c.id] ?? 0),
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colors.saving,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ),
          ],
          header('Apartados y retiros'),
          if (moves.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Aún no apartas nada. Toca Apartar cuando muevas dinero a tu '
                'ahorro.',
                style: theme.textTheme.bodyMedium?.copyWith(color: muted),
              ),
            )
          else
            for (final t in moves)
              TxnTile(
                txn: t,
                showDate: true,
                onTap: () => showTxnEditor(context, txn: t),
              ),
        ],
      ),
    );
  }
}

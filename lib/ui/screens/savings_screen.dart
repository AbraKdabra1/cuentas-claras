import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/stats.dart';
import '../sheets/txn_editor.dart';
import '../theme.dart';
import '../widgets/category_avatar.dart';
import '../widgets/glass.dart';
import '../widgets/txn_tile.dart';

/// Más > Ahorros (CLAUDE.md §5f): saldo apartado total y por categoría de
/// ahorro, y sus apartados y retiros. Apartar y Retirar abren la captura.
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
                    'Llevas apartado',
                    style: theme.textTheme.labelLarge?.copyWith(color: muted),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      formatMoney(state.savedBalance),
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
          if (categories.length > 1) ...[
            header('Por categoría'),
            for (final c in categories)
              ListTile(
                leading: CategoryAvatar(category: c),
                title: Text(c.archived ? '${c.name} (archivada)' : c.name),
                trailing: Text(
                  formatMoney(byCategory[c.id] ?? 0),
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

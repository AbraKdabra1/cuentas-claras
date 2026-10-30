import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/debts.dart';
import '../sheets/debt_editor.dart';
import '../theme.dart';
import '../widgets/debt_widgets.dart';

/// Botón + de la banda Deudas.
class AddDebtButton extends StatelessWidget {
  const AddDebtButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Nueva deuda',
      onPressed: () => showDebtEditor(context),
      icon: const Icon(Icons.add_rounded),
    );
  }
}

/// Banda Deudas de la pestaña Fijos (CLAUDE.md §5g): total adeudado y una
/// tarjeta por deuda con lo que falta por pagar y su avance. Las liquidadas
/// van al final, plegadas.
class DebtsBand extends StatelessWidget {
  const DebtsBand({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = context.appColors;
    final muted = theme.colorScheme.onSurfaceVariant;
    final statuses = [for (final d in state.debts) state.statusOf(d)];
    if (statuses.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Sin deudas registradas'),
            const SizedBox(height: 4),
            Text(
              'Préstamos, meses sin intereses, tarjetas o lo que le debes a '
              'alguien. Toca + para agregar una.',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ],
        ),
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
    const cardMargin = EdgeInsets.fromLTRB(12, 4, 12, 4);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (open.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text.rich(
              TextSpan(
                text: 'Debes en total ',
                style: TextStyle(color: muted),
                children: [
                  TextSpan(
                    text: formatMoney(totalOwed(open)),
                    style: TextStyle(
                      color: colors.expense,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        for (final s in open) DebtCard(status: s, margin: cardMargin),
        if (closed.isNotEmpty)
          ExpansionTile(
            title: Text('Liquidadas (${closed.length})'),
            children: [
              for (final s in closed) DebtCard(status: s, margin: cardMargin),
            ],
          ),
      ],
    );
  }
}

/// Tarjeta de una deuda; tocarla abre su detalle.
class DebtCard extends StatelessWidget {
  const DebtCard({
    super.key,
    required this.status,
    this.margin = const EdgeInsets.fromLTRB(16, 4, 16, 4),
  });

  final DebtStatus status;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final d = status.debt;
    final balance = status.balanceCents;
    final muted = theme.colorScheme.onSurfaceVariant;
    final card = Card.outlined(
      margin: margin,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openDebtDetail(context, d),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  DebtAvatar(type: d.type),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          d.name,
                          style: theme.textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          d.type.label,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        formatMoney(balance.abs()),
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: balance > 0 ? colors.expense : colors.income,
                          fontWeight: FontWeight.w600,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                      Text(
                        balance < 0
                            ? 'a tu favor'
                            : d.type == DebtType.card
                            ? 'saldo'
                            : 'por pagar',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              DebtProgressBar(status: status),
              const SizedBox(height: 8),
              Text(
                debtProgressText(status),
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
          ),
        ),
      ),
    );
    return d.closed ? Opacity(opacity: 0.6, child: card) : card;
  }
}

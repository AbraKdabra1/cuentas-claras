import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/debts.dart';
import '../sheets/debt_editor.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/debt_widgets.dart';

/// Más > Deudas, con su botón + para registrar una.
class DebtsScreen extends StatelessWidget {
  const DebtsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Deudas')),
      body: const DebtsView(),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Nueva deuda',
        onPressed: () => showDebtEditor(context),
        child: const Icon(Icons.add_rounded),
      ),
    );
  }
}

/// Deudas: total adeudado y una tarjeta por deuda con lo que falta por
/// pagar y su avance. Las liquidadas van al final, plegadas.
class DebtsView extends StatelessWidget {
  const DebtsView({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final statuses = [for (final d in state.debts) state.statusOf(d)];
    if (statuses.isEmpty) {
      return EmptyState(
        icon: Icons.account_balance_wallet_rounded,
        title: 'Sin deudas registradas',
        message:
            'Registra préstamos, compras a meses sin intereses, tarjetas de '
            'crédito o lo que le debes a alguien, y ve cuánto te falta por '
            'pagar.',
        action: FilledButton.tonalIcon(
          onPressed: () => showDebtEditor(context),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Agregar deuda'),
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

    return ListView(
      // Espacio para que el botón + no tape la última.
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        _DebtsSummary(open: open),
        for (final s in open) DebtCard(status: s),
        if (closed.isNotEmpty)
          ExpansionTile(
            title: Text('Liquidadas (${closed.length})'),
            children: [for (final s in closed) DebtCard(status: s)],
          ),
      ],
    );
  }
}

class _DebtsSummary extends StatelessWidget {
  const _DebtsSummary({required this.open});

  final List<DebtStatus> open;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final muted = theme.colorScheme.onSurfaceVariant;
    final monthly = open.fold(0, (sum, s) => sum + (s.plan?.monthlyCents ?? 0));
    final count = open.length == 1 ? '1 deuda' : '${open.length} deudas';
    return Card.filled(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Debes en total',
              style: theme.textTheme.labelLarge?.copyWith(color: muted),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                formatMoney(totalOwed(open)),
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: colors.expense,
                  fontWeight: FontWeight.w600,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              monthly == 0
                  ? '$count por pagar'
                  : '$count · pagos fijos ≈ '
                        '${formatMoney(monthly, withCents: false)} al mes',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tarjeta de una deuda; tocarla abre su detalle.
class DebtCard extends StatelessWidget {
  const DebtCard({super.key, required this.status});

  final DebtStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final d = status.debt;
    final balance = status.balanceCents;
    final muted = theme.colorScheme.onSurfaceVariant;
    final card = Card.outlined(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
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

import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../state/quincena_plan.dart';
import '../theme.dart';

/// "Hoy puedes gastar $380" con su detalle (CLAUDE.md §5e).
class AllowanceBlock extends StatelessWidget {
  const AllowanceBlock({super.key, required this.allowance});

  final DailyAllowance allowance;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final scheme = theme.colorScheme;
    final (:perDay, :spentToday, :daysLeft) = allowance;
    final left = perDay - spentToday;
    final days = daysLeft == 1
        ? 'hoy es el último día de la quincena'
        : 'quedan $daysLeft días de quincena';

    final String label;
    final int amount;
    final bool bad;
    final String detail;
    if (perDay <= 0) {
      label = 'Hoy puedes gastar';
      amount = 0;
      bad = true;
      detail = 'Ya no queda para variables en esta quincena.';
    } else if (spentToday == 0) {
      label = 'Hoy puedes gastar';
      amount = perDay;
      bad = false;
      detail = '${days[0].toUpperCase()}${days.substring(1)}.';
    } else if (left >= 0) {
      label = 'Hoy te quedan';
      amount = left;
      bad = false;
      detail =
          'Gastaste ${formatMoneyShort(spentToday)} de '
          '${formatMoneyShort(perDay)} · $days.';
    } else {
      label = 'Hoy te pasaste por';
      amount = -left;
      bad = true;
      detail =
          'Gastaste ${formatMoneyShort(spentToday)} de '
          '${formatMoneyShort(perDay)}. Lo que queda se reparte entre los '
          'días que faltan.';
    }

    final tone = bad ? colors.expense : colors.income;
    return Row(
      children: [
        // Como el `leading` de un ListTile: alinea con las tarjetas de abajo.
        CircleAvatar(
          backgroundColor: tone.withValues(alpha: 0.15),
          foregroundColor: tone,
          child: Icon(bad ? Icons.trending_down_rounded : Icons.today_rounded),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              Text(
                formatMoneyShort(amount),
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: bad ? colors.expense : scheme.onSurface,
                  fontWeight: FontWeight.w600,
                  fontFeatures: kTabularFigures,
                ),
              ),
              Text(
                detail,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

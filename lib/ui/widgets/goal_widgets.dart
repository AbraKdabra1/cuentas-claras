import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/goals.dart';
import '../theme.dart';
import 'charts.dart';

/// Una meta (§5aa): cuánto llevas de cuánto y qué toca hacer.
class GoalTile extends StatelessWidget {
  const GoalTile({
    super.key,
    required this.status,
    required this.today,
    required this.onTap,
  });

  final GoalStatus status;
  final DateTime today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    status.goal.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${status.percent} %',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            RoundedProgress(
              value: status.ratio,
              color: context.appColors.saving,
            ),
            const SizedBox(height: 6),
            Text(goalProgressText(status), style: theme.textTheme.bodyMedium),
            Text(goalAdvice(status, today), style: muted),
          ],
        ),
      ),
    );
  }
}

/// "$8,000 de $20,000"
String goalProgressText(GoalStatus s) =>
    '${formatMoneyShort(s.savedCents)} de '
    '${formatMoneyShort(s.goal.targetCents)}';

/// Elegir la meta de un apartado o un retiro.
class GoalDropdown extends StatelessWidget {
  const GoalDropdown({
    super.key,
    required this.label,
    required this.goals,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final List<Goal> goals;
  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<int?>(
      initialValue: goals.any((g) => g.id == value) ? value : null,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      items: [
        const DropdownMenuItem<int?>(value: null, child: Text('Ninguna')),
        for (final g in goals)
          DropdownMenuItem<int?>(
            value: g.id,
            child: Row(
              children: [
                const Icon(Icons.flag_rounded, size: 20),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    g.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

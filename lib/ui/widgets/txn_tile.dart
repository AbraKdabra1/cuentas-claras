import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/currency.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../theme.dart';
import 'category_avatar.dart';

/// Renglón de un movimiento: categoría, concepto, tipo y monto con signo.
class TxnTile extends StatelessWidget {
  const TxnTile({
    super.key,
    required this.txn,
    this.onTap,
    this.onLongPress,
    this.showDate = false,
  });

  final Txn txn;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Antepone "Hoy", "Ayer" o "Sáb 17 oct" (en listas sin encabezados por día).
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final state = AppScope.of(context);
    final cat = state.categoryById(txn.categoryId);
    final catName = cat?.name ?? 'Sin categoría';
    final note = txn.note?.trim() ?? '';
    final hasNote = note.isNotEmpty && note != catName;
    final debtId = txn.debtId;
    final debt = debtId == null ? null : state.debtById(debtId);

    return ListTile(
      onTap: onTap,
      onLongPress: onLongPress,
      leading: CategoryAvatar(category: cat),
      title: Text(
        hasNote ? note : catName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text.rich(
        TextSpan(
          children: [
            if (showDate)
              TextSpan(text: '${relativeDayLabel(txn.date, state.today)} · '),
            if (hasNote) TextSpan(text: '$catName · '),
            if (txn.kind == TxnKind.withdrawal)
              TextSpan(
                text: txn.kind.label,
                style: TextStyle(color: colors.saving),
              )
            else ...[
              if (txn.kind == TxnKind.saving)
                TextSpan(
                  text: '${txn.kind.label} · ',
                  style: TextStyle(color: colors.saving),
                ),
              TextSpan(
                text: txn.nature.label,
                style: TextStyle(color: colors.nature(txn.nature)),
              ),
            ],
            if (debt != null) TextSpan(text: ' · ${debt.name}'),
            // Capturado en otra moneda (§5t).
            if (txn.isForeign)
              TextSpan(
                text: ' · ${formatForeign(txn.foreignCents!, txn.currency!)}',
              ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Text(
        formatMoney(txn.signedCents, signed: true),
        style: theme.textTheme.titleMedium?.copyWith(
          color: colors.kind(txn.kind),
          fontFeatures: kTabularFigures,
        ),
      ),
    );
  }
}

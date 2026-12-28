import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/currency.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../theme.dart';
import 'category_avatar.dart';

/// Renglón de un movimiento: qué fue, su categoría y el monto con signo. Solo
/// dice lo que hace falta saber (§5w): "Fijo", "Único", la deuda o la moneda;
/// lo de todos los días no lleva etiqueta. El color es para lo que entra y lo
/// que se aparta.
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
    final details = [
      if (showDate) relativeDayLabel(txn.date, state.today),
      if (hasNote) catName,
      if (txn.kind.isSavings) txn.kind.label,
      if (!txn.kind.isSavings && txn.nature != Nature.variable)
        txn.nature.label,
      ?debt?.name,
      // Apartado para una meta, o retirado de ella (§5aa).
      ?state.goalById(txn.goalId)?.name,
      // Capturado en otra moneda (§5t).
      if (txn.isForeign) formatForeign(txn.foreignCents!, txn.currency!),
      // Una parte de un ticket dividido (§5ag).
      if (state.ticketTotalOf(txn) case final total?)
        'de un ticket de ${formatMoneyShort(total)}',
    ];

    return ListTile(
      onTap: onTap,
      onLongPress: onLongPress,
      leading: CategoryAvatar(category: cat),
      title: Text(
        hasNote ? note : catName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: details.isEmpty
          ? null
          : Text(
              details.join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
      trailing: Text(
        formatMoneyShort(txn.signedCents, signed: true),
        style: theme.textTheme.titleMedium?.copyWith(
          color: txn.kind == TxnKind.expense ? null : colors.kind(txn.kind),
          fontFeatures: kTabularFigures,
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../theme.dart';
import 'category_avatar.dart';

/// Renglón de un movimiento: categoría, concepto, tipo y monto con signo.
class TxnTile extends StatelessWidget {
  const TxnTile({super.key, required this.txn, this.onTap});

  final Txn txn;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final cat = AppScope.of(context).categoryById(txn.categoryId);
    final catName = cat?.name ?? 'Sin categoría';
    final note = txn.note?.trim() ?? '';
    final hasNote = note.isNotEmpty && note != catName;

    return ListTile(
      onTap: onTap,
      leading: CategoryAvatar(category: cat),
      title: Text(
        hasNote ? note : catName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text.rich(
        TextSpan(
          children: [
            if (hasNote) TextSpan(text: '$catName · '),
            TextSpan(
              text: txn.nature.label,
              style: TextStyle(color: colors.nature(txn.nature)),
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

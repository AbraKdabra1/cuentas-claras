import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/accounts.dart';
import '../theme.dart';

/// Ícono de cada tipo de cuenta (§5o). Constantes: no rompen el
/// tree-shaking de íconos.
IconData accountIcon(AccountType type) => switch (type) {
  AccountType.debit => Icons.account_balance_rounded,
  AccountType.cash => Icons.payments_rounded,
  AccountType.savings => Icons.savings_rounded,
  AccountType.investment => Icons.trending_up_rounded,
};

/// Color de cada tipo: las de ahorro con el de ahorro, las demás con el del
/// tema.
Color accountColor(BuildContext context, AccountType type) => type.isSaving
    ? context.appColors.saving
    : Theme.of(context).colorScheme.primary;

/// Círculo con el ícono de la cuenta.
class AccountAvatar extends StatelessWidget {
  const AccountAvatar({super.key, required this.type, this.size = 40});

  final AccountType type;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = accountColor(context, type);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        shape: BoxShape.circle,
      ),
      child: Icon(accountIcon(type), color: color, size: size * 0.55),
    );
  }
}

/// "Principal · Débito", "Ahorro · GAT 10.5 % · ≈ $87 al mes". Con `brief`
/// (en Dinero, donde la banda ya dice de qué son), lo que cabe en un
/// renglón: "Principal", "GAT 10.5 % · ≈ $87 al mes".
String accountSubtitle(AccountStatus s, {bool brief = false}) {
  final a = s.account;
  final hasGat = a.type.isSaving && (a.gatBp ?? 0) > 0;
  final parts = [
    if (a.main && !a.archived) 'Principal',
    if (!brief || !(a.main || hasGat)) a.type.label,
    if (a.gatBp case final gat? when a.type.isSaving && gat > 0) formatGat(gat),
    if (s.monthlyYieldCents case final y? when y > 0)
      '≈ ${formatMoneyShort(y)} al mes',
  ];
  return parts.join(' · ');
}

/// Una cuenta en una lista: ícono, nombre, tipo y saldo.
class AccountTile extends StatelessWidget {
  const AccountTile({super.key, required this.status, this.onTap});

  final AccountStatus status;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final a = status.account;
    final balance = status.balanceCents;
    final subtitle = accountSubtitle(status, brief: true);
    final tile = ListTile(
      leading: AccountAvatar(type: a.type),
      title: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      // "Efectivo" no se repite debajo de "Efectivo".
      subtitle: subtitle == a.name
          ? null
          : Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: Text(
        formatMoneyShort(balance),
        style: theme.textTheme.titleMedium?.copyWith(
          color: balance < 0 ? colors.expense : null,
          fontFeatures: kTabularFigures,
        ),
      ),
      onTap: onTap,
    );
    return a.archived ? Opacity(opacity: 0.6, child: tile) : tile;
  }
}

/// Chips para elegir una cuenta (captura, cobro, pagos). Con `allowNone`, al
/// final va "Sin cuenta".
class AccountChips extends StatelessWidget {
  const AccountChips({
    super.key,
    required this.accounts,
    required this.selectedId,
    required this.onSelected,
    this.allowNone = false,
  });

  final List<Account> accounts;
  final int? selectedId;
  final ValueChanged<int?> onSelected;
  final bool allowNone;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final a in accounts)
          ChoiceChip(
            avatar: Icon(accountIcon(a.type)),
            label: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 200),
              child: Text(a.name, overflow: TextOverflow.ellipsis),
            ),
            selected: a.id == selectedId,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => onSelected(a.id),
          ),
        if (allowNone)
          ChoiceChip(
            label: const Text('Sin cuenta'),
            selected: selectedId == null,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => onSelected(null),
          ),
      ],
    );
  }
}

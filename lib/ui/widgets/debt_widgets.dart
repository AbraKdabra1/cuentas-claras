import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../state/debts.dart';
import '../screens/card_screen.dart';
import '../screens/debt_detail_screen.dart';
import '../theme.dart';
import 'charts.dart';

IconData debtIcon(DebtType type) => switch (type) {
  DebtType.loan => Icons.account_balance_rounded,
  DebtType.msi => Icons.shopping_bag_rounded,
  DebtType.card => Icons.credit_card_rounded,
  DebtType.person => Icons.person_rounded,
  DebtType.store => Icons.storefront_rounded,
};

/// Qué significa ligar un gasto a esta deuda.
String debtLinkHelp(Debt d) => d.type.expenseIncreasesBalance
    ? 'Compra con la tarjeta: sube su saldo y cuenta como gasto.'
    : 'Abono: baja lo que debes y cuenta como gasto.';

/// Abre una deuda: una tarjeta configurada abre su pantalla Tarjeta (§5h);
/// las demás, su detalle.
void openDebtDetail(BuildContext context, Debt d) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => d.isConfiguredCard
        ? CardScreen(debtId: d.id!)
        : DebtDetailScreen(debtId: d.id!),
  ),
);

class DebtAvatar extends StatelessWidget {
  const DebtAvatar({super.key, required this.type, this.size = 40});

  final DebtType type;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        shape: BoxShape.circle,
      ),
      child: Icon(
        debtIcon(type),
        color: scheme.onTertiaryContainer,
        size: size * 0.55,
      ),
    );
  }
}

/// Barra de avance: lo pagado (verde) o, en tarjeta, lo usado del límite
/// (azul, ámbar desde 70 %, rojo desde 90 %). Sin límite no se dibuja.
class DebtProgressBar extends StatelessWidget {
  const DebtProgressBar({super.key, required this.status});

  final DebtStatus status;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final double value;
    final Color color;
    if (status.debt.type == DebtType.card) {
      final usage = status.limitUsage;
      if (usage == null) return const SizedBox.shrink();
      value = usage;
      color = usage < 0.7
          ? colors.fixed
          : usage < 0.9
          ? colors.variable
          : colors.expense;
    } else {
      value = status.progress;
      color = colors.income;
    }
    return RoundedProgress(value: value, color: color);
  }
}

/// Lista desplegable para ligar un gasto (o un fijo) a una deuda.
class DebtDropdown extends StatelessWidget {
  const DebtDropdown({
    super.key,
    required this.debts,
    required this.value,
    required this.onChanged,
  });

  final List<Debt> debts;
  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<int?>(
      initialValue: value,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Deuda (opcional)',
        border: OutlineInputBorder(),
      ),
      items: [
        const DropdownMenuItem<int?>(value: null, child: Text('Ninguna')),
        for (final d in debts)
          DropdownMenuItem<int?>(
            value: d.id,
            child: Row(
              children: [
                Icon(debtIcon(d.type), size: 20),
                const SizedBox(width: 8),
                Flexible(child: Text(d.name, overflow: TextOverflow.ellipsis)),
              ],
            ),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/stats.dart';
import '../theme.dart';

/// Un pago por venir (Próximos pagos y el calendario): ícono o círculo, nombre
/// con un detalle abajo y monto.
class PaymentRow extends StatelessWidget {
  const PaymentRow({
    super.key,
    required this.icon,
    required this.name,
    required this.when,
    this.amount,
    this.iconLabel,
    this.color,
    this.onTap,
  });

  final IconData icon;
  final String? iconLabel;
  final String name;
  final String when;
  final String? amount;

  /// Color del ícono y del monto; sin él, el normal del texto (§5w).
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(icon, color: color ?? muted, semanticLabel: iconLabel),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: theme.textTheme.bodyLarge,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    when,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ],
              ),
            ),
            if (amount case final a?) ...[
              const SizedBox(width: 8),
              Text(
                a,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: color,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// "¿Ya pagaste «Netflix»?": registra hoy un pago pendiente de un fijo ("Ya lo
/// pagué", §5f).
Future<void> confirmPayEarly(BuildContext context, UpcomingPayment p) async {
  final messenger = ScaffoldMessenger.of(context);
  final state = AppScope.read(context);
  final r = p.recurring;
  final saving = r.kind == TxnKind.saving;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        saving ? '¿Ya apartaste «${r.name}»?' : '¿Ya pagaste «${r.name}»?',
      ),
      content: Text(
        'Se registra hoy por ${formatMoney(r.amountCents)} y ya no se '
        'registrará solo el ${formatDateLong(p.date, state.today)}.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(saving ? 'Sí, ya lo aparté' : 'Sí, ya lo pagué'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  await state.payEarly(p);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('Registrado: ${r.name}')));
}

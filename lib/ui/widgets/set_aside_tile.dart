import 'package:flutter/material.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/quincena_plan.dart';
import '../theme.dart';
import 'form_fields.dart';

/// Un pago con su palomita "ya separé su dinero" (Fijos, §5d, y Separa tu
/// dinero, §5ai): nombre, cuándo y cuánto.
class SetAsideTile extends StatelessWidget {
  const SetAsideTile({
    super.key,
    required this.name,
    required this.detail,
    required this.cents,
    required this.done,
    required this.onToggle,
    this.onLongPress,
  });

  final String name;
  final String detail;
  final int cents;
  final bool done;

  /// `null` si no hay nada que palomear.
  final VoidCallback? onToggle;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final toggle = onToggle;
    return MergeSemantics(
      child: InkWell(
        onTap: toggle,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 16, 2),
          child: Row(
            children: [
              Checkbox(
                value: done,
                onChanged: toggle == null ? null : (_) => toggle(),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(
                      detail,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatMoneyShort(cents),
                style: theme.textTheme.titleSmall?.copyWith(
                  color: done ? context.appColors.saving : null,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Se cobra mañana", "Se aparta el sáb 31 oct" o, si ya pasó, "Fue el jue
/// 15 oct".
String fixedDueText(Recurring r, DateTime due, DateTime today) {
  final when = relativeDayLabel(due, today).toLowerCase();
  if (due.isBefore(today)) return 'Fue el $when';
  final verb = r.kind == TxnKind.saving ? 'Se aparta' : 'Se cobra';
  return due == today || due == addDays(today, 1)
      ? '$verb $when'
      : '$verb el $when';
}

/// "¿Cuánto apartaste para «Canva»?". Devuelve los centavos (0 = quitar la
/// palomita) o `null` si se cancela.
Future<int?> askSetAsideAmount(BuildContext context, QuincenaItem item) =>
    showDialog<int>(
      context: context,
      builder: (_) => _AmountDialog(item: item),
    );

class _AmountDialog extends StatefulWidget {
  const _AmountDialog({required this.item});

  final QuincenaItem item;

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  late final QuincenaItem _item = widget.item;
  late final TextEditingController _amount = TextEditingController(
    text: formatMoneyInput(_item.mark?.amountCents ?? _item.share),
  );
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final a = readAmount(_amount.text);
    if (a.error != null) {
      setState(() => _error = a.error);
      return;
    }
    Navigator.of(context).pop(a.cents);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final nav = Navigator.of(context);
    return AlertDialog(
      title: Text('¿Cuánto apartaste para «${_item.recurring.name}»?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AmountField(
            key: const ValueKey('set-aside-amount'),
            controller: _amount,
            color: context.appColors.kind(_item.recurring.kind),
            autofocus: true,
            errorText: _error,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
          ),
          const SizedBox(height: 8),
          Text(
            'Su parte normal es ${formatMoney(_item.share)}.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      actions: [
        if (_item.done)
          TextButton(onPressed: () => nav.pop(0), child: const Text('Quitar')),
        TextButton(onPressed: nav.pop, child: const Text('Cancelar')),
        FilledButton(onPressed: _save, child: const Text('Guardar')),
      ],
    );
  }
}

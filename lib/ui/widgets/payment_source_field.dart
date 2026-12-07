import 'package:flutter/material.dart';

/// Una opción de "Pagado con", "Entra a", "De" o "A" (CLAUDE.md §5p).
typedef PaymentOption = ({String value, String label, IconData icon});

/// Valor de una cuenta en la lista.
String accountOption(int id) => 'a:$id';

/// Valor de una tarjeta o crédito de tienda en la lista.
String debtOption(int id) => 'd:$id';

/// "Sin cuenta".
const String kNoAccountOption = 'none';

/// Lee una opción: `(account: id)`, `(debt: id)` o los dos `null` (sin
/// cuenta).
({int? account, int? debt}) parsePaymentOption(String value) {
  if (value.startsWith('a:')) {
    return (account: int.tryParse(value.substring(2)), debt: null);
  }
  if (value.startsWith('d:')) {
    return (account: null, debt: int.tryParse(value.substring(2)));
  }
  return (account: null, debt: null);
}

/// Lista desplegable compacta para elegir con qué se pagó (o a dónde entra
/// o de cuál a cuál va el dinero).
class PaymentSourceField extends StatelessWidget {
  const PaymentSourceField({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final List<PaymentOption> options;

  /// Debe estar entre las opciones; si no, se usa la primera.
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final current = options.any((o) => o.value == value)
        ? value
        : options.first.value;
    return DropdownButtonFormField<String>(
      // `initialValue` solo se lee al crearse: si el valor cambia desde
      // fuera (otro tipo de movimiento), se vuelve a crear.
      key: ValueKey('$label-$current'),
      initialValue: current,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      items: [
        for (final o in options)
          DropdownMenuItem<String>(
            value: o.value,
            child: Row(
              children: [
                Icon(o.icon, size: 20),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    o.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
      ],
      onChanged: (v) {
        if (v != null && v != current) onChanged(v);
      },
    );
  }
}

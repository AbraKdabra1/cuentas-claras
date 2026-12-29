import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/periods.dart' show formatDayMonthShort;
import '../../core/recurrence.dart';
import '../theme.dart';
import 'option_pill.dart';

/// Lee el monto escrito. Devuelve los centavos o el mensaje de error.
({int? cents, String? error}) readAmount(String text) {
  final t = text.trim();
  if (t.isEmpty) return (cents: null, error: 'Escribe el monto');
  final cents = parseMoney(t);
  if (cents == null || cents == 0) {
    return (cents: null, error: 'Monto no válido');
  }
  return (cents: cents, error: null);
}

/// Pregunta un monto en un diálogo ("Otro" en AFORE y en el plan de deudas).
/// Devuelve los centavos, o `null` si se cancela o no es válido.
Future<int?> askAmount(
  BuildContext context, {
  required String title,
  required Key fieldKey,
}) {
  var text = '';
  return showDialog<int>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        key: fieldKey,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(
          prefixText: r'$ ',
          border: OutlineInputBorder(),
        ),
        onChanged: (v) => text = v,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(readAmount(text).cents),
          child: const Text('Calcular'),
        ),
      ],
    ),
  );
}

/// Campo grande de monto con teclado numérico. Acepta "1234.5", "1,234.50" o
/// "12,5" (ver [parseMoney]).
class AmountField extends StatelessWidget {
  const AmountField({
    super.key,
    required this.controller,
    required this.color,
    this.autofocus = false,
    this.errorText,
    this.onChanged,
    this.prefix = r'$',
  });

  final TextEditingController controller;
  final Color color;

  /// Lo que va antes del monto: "$" o, en otra moneda, su código (§5t).
  final String prefix;
  final bool autofocus;
  final String? errorText;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.displaySmall?.copyWith(
      color: color,
      fontWeight: FontWeight.w600,
      fontFeatures: kTabularFigures,
    );
    return TextField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9.,]'))],
      textInputAction: TextInputAction.done,
      style: style,
      decoration: InputDecoration(
        // prefixIcon (no prefixText) para que el "$" se vea aunque el campo
        // esté vacío y sin foco.
        prefixIcon: Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Text(prefix, style: style),
        ),
        prefixIconConstraints: const BoxConstraints(),
        hintText: '0.00',
        errorText: errorText,
      ),
      onChanged: onChanged,
    );
  }
}

/// Lista desplegable de frecuencias (Semanal… Anual).
class FrequencyField extends StatelessWidget {
  const FrequencyField({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final Frequency value;
  final ValueChanged<Frequency> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<Frequency>(
      initialValue: value,
      decoration: const InputDecoration(
        labelText: 'Frecuencia',
        border: OutlineInputBorder(),
      ),
      items: [
        for (final f in Frequency.values)
          DropdownMenuItem(value: f, child: Text(f.label)),
      ],
      onChanged: (f) {
        if (f != null) onChanged(f);
      },
    );
  }
}

/// Cinta de pastillas "Hoy", "Ayer" y "Otra fecha" (abre el calendario; ya
/// elegida dice cuál, "15 oct"). `trailing` agrega otras opciones al final.
class DateChips extends StatelessWidget {
  const DateChips({
    super.key,
    required this.value,
    required this.today,
    required this.onChanged,
    this.helpText,
    this.trailing = const [],
  });

  final DateTime value;
  final DateTime today;
  final ValueChanged<DateTime> onChanged;
  final String? helpText;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final yesterday = addDays(today, -1);
    final isOther = value != today && value != yesterday;
    return Wrap(
      // Con el concepto, las cuatro caben en un renglón de 360 dp.
      spacing: 6,
      runSpacing: 8,
      children: [
        OptionPill(
          label: 'Hoy',
          selected: value == today,
          onTap: () => onChanged(today),
        ),
        OptionPill(
          label: 'Ayer',
          selected: value == yesterday,
          onTap: () => onChanged(yesterday),
        ),
        OptionPill(
          label: isOther ? formatDayMonthShort(value, today) : 'Otra fecha',
          selected: isOther,
          onTap: () async {
            final d = await pickDate(
              context,
              initial: value,
              today: today,
              helpText: helpText,
            );
            if (d != null) onChanged(d);
          },
        ),
        ...trailing,
      ],
    );
  }
}

/// Selector de fecha en español. Devuelve la fecha "solo día" o `null`.
Future<DateTime?> pickDate(
  BuildContext context, {
  required DateTime initial,
  required DateTime today,
  String? helpText,
  DateTime? firstDate,
}) async {
  final picked = await showDatePicker(
    context: context,
    initialDate: DateTime(initial.year, initial.month, initial.day),
    firstDate: firstDate ?? DateTime(2000),
    lastDate: DateTime(today.year + 10, 12, 31),
    helpText: helpText,
  );
  return picked == null ? null : dateOnly(picked);
}

/// Explica cuándo se registrará un fijo nuevo, p. ej. "Mensual · día 15.
/// Como la fecha ya pasó, se registrarán de una vez 3 pagos, desde el 15 de
/// agosto."
String recurringScheduleHelp({
  required Frequency frequency,
  required DateTime start,
  DateTime? end,
  required DateTime today,
}) {
  final when = describeFrequency(frequency, start.day, start);
  final ends = end == null ? '' : ' Termina el ${formatDateLong(end, today)}.';
  final first = nextOccurrence(frequency, start.day, start, end, start);
  if (first == null) return '$when. Con esas fechas no habrá ningún pago.';
  final firstText = formatDateLong(first, today);
  if (first.isAfter(today)) {
    return '$when. El primer pago se registrará solo el $firstText.$ends';
  }
  final n = occurrencesBetween(
    frequency,
    start.day,
    start,
    end,
    start,
    today,
  ).length;
  if (n == 1 && first == today) {
    return '$when. Hoy se registra el primer pago.$ends';
  }
  return n == 1
      ? '$when. Como la fecha ya pasó, se registrará de una vez el pago del '
            '$firstText.$ends'
      : '$when. Como la fecha ya pasó, se registrarán de una vez $n pagos, '
            'desde el $firstText.$ends';
}

/// Aviso al crear un fijo: cuántos pagos se registraron o cuándo será el
/// primero.
String recurringCreatedMessage(int created, DateTime? first, DateTime today) =>
    switch (created) {
      0 when first != null =>
        'Fijo creado. El primer pago se registrará solo el '
            '${formatDateLong(first, today)}.',
      0 => 'Fijo creado.',
      1 => 'Fijo creado y registrado su primer pago.',
      _ => 'Fijo creado. Se registraron $created pagos.',
    };

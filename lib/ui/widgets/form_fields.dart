import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/recurrence.dart';
import '../../data/models.dart';
import '../theme.dart';
import 'category_avatar.dart';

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
  });

  final TextEditingController controller;
  final Color color;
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
          child: Text(r'$', style: style),
        ),
        prefixIconConstraints: const BoxConstraints(),
        hintText: '0.00',
        errorText: errorText,
      ),
      onChanged: onChanged,
    );
  }
}

/// Chips de categorías con ícono para elegir una.
class CategoryChips extends StatelessWidget {
  const CategoryChips({
    super.key,
    required this.categories,
    required this.selectedId,
    required this.onSelected,
    this.showError = false,
  });

  final List<Category> categories;
  final int? selectedId;
  final ValueChanged<int> onSelected;
  final bool showError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in categories)
              ChoiceChip(
                avatar: Icon(
                  categoryIcon(c.icon),
                  color: categoryColor(context, c),
                ),
                label: Text(c.name, overflow: TextOverflow.ellipsis),
                selected: c.id == selectedId,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onSelected: (_) => onSelected(c.id!),
              ),
          ],
        ),
        if (showError)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Elige una categoría',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
      ],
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

/// Chips "Hoy", "Ayer" y "Otra fecha" (abre el calendario).
class DateChips extends StatelessWidget {
  const DateChips({
    super.key,
    required this.value,
    required this.today,
    required this.onChanged,
    this.helpText,
  });

  final DateTime value;
  final DateTime today;
  final ValueChanged<DateTime> onChanged;
  final String? helpText;

  @override
  Widget build(BuildContext context) {
    final yesterday = addDays(today, -1);
    final isOther = value != today && value != yesterday;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ChoiceChip(
          label: const Text('Hoy'),
          selected: value == today,
          onSelected: (_) => onChanged(today),
        ),
        ChoiceChip(
          label: const Text('Ayer'),
          selected: value == yesterday,
          onSelected: (_) => onChanged(yesterday),
        ),
        ChoiceChip(
          avatar: const Icon(Icons.calendar_today_rounded),
          label: Text(isOther ? formatDateMedium(value) : 'Otra fecha'),
          selected: isOther,
          showCheckmark: false,
          onSelected: (_) async {
            final d = await pickDate(
              context,
              initial: value,
              today: today,
              helpText: helpText,
            );
            if (d != null) onChanged(d);
          },
        ),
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
}) async {
  final picked = await showDatePicker(
    context: context,
    initialDate: DateTime(initial.year, initial.month, initial.day),
    firstDate: DateTime(2000),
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

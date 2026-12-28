/// Reglas de los movimientos fijos (recurrentes). Funciones puras.
library;

import 'dates.dart';

enum Frequency {
  weekly('weekly', 'Semanal'),
  biweekly('biweekly', 'Quincenal'),
  monthly('monthly', 'Mensual'),
  bimonthly('bimonthly', 'Bimestral'),
  quarterly('quarterly', 'Trimestral'),
  semiannual('semiannual', 'Semestral'),
  annual('annual', 'Anual');

  const Frequency(this.code, this.label);

  /// Valor guardado en la BD.
  final String code;

  /// Texto en la interfaz.
  final String label;

  static Frequency fromCode(String code) => Frequency.values.firstWhere(
    (f) => f.code == code,
    orElse: () => throw FormatException('Frecuencia desconocida', code),
  );

  /// Cada cuántos meses se repite (solo frecuencias mensuales o mayores).
  int? get monthStep => switch (this) {
    Frequency.monthly => 1,
    Frequency.bimonthly => 2,
    Frequency.quarterly => 3,
    Frequency.semiannual => 6,
    Frequency.annual => 12,
    Frequency.weekly || Frequency.biweekly => null,
  };
}

/// Días de pago de una quincena en el mes indicado (siempre dos).
/// `a = day > 15 ? day - 15 : day`; si `a >= 15` → 15 y último día; si no,
/// `a` y `a + 15` topado al último día.
List<DateTime> biweeklyDaysInMonth(int day, int year, int month) {
  final last = daysInMonth(year, month);
  final a = day > 15 ? day - 15 : day;
  if (a >= 15) {
    return [DateTime.utc(year, month, 15), DateTime.utc(year, month, last)];
  }
  final b = a + 15 > last ? last : a + 15;
  return [DateTime.utc(year, month, a), DateTime.utc(year, month, b)];
}

/// Fechas de pago dentro de `[max(from, start), min(to, end)]`, ambos
/// extremos inclusivos, en orden ascendente.
List<DateTime> occurrencesBetween(
  Frequency frequency,
  int day,
  DateTime start,
  DateTime? end,
  DateTime from,
  DateTime to,
) {
  start = dateOnly(start);
  final lo = maxDate(start, dateOnly(from));
  var hi = dateOnly(to);
  if (end != null) hi = minDate(hi, dateOnly(end));
  if (lo.isAfter(hi)) return const [];

  final out = <DateTime>[];
  bool inRange(DateTime d) => !d.isBefore(lo) && !d.isAfter(hi);

  switch (frequency) {
    case Frequency.weekly:
      var k = daysBetween(start, lo) ~/ 7;
      while (true) {
        final d = addDays(start, k * 7);
        if (d.isAfter(hi)) break;
        if (inRange(d)) out.add(d);
        k++;
      }
    case Frequency.biweekly:
      for (var m = monthIndex(lo); m <= monthIndex(hi); m++) {
        for (final d in biweeklyDaysInMonth(day, m ~/ 12, m % 12 + 1)) {
          if (inRange(d)) out.add(d);
        }
      }
    case Frequency.monthly ||
        Frequency.bimonthly ||
        Frequency.quarterly ||
        Frequency.semiannual ||
        Frequency.annual:
      final step = frequency.monthStep!;
      final base = monthIndex(start);
      // Primer múltiplo de `step` que puede caer en el rango.
      var k = (monthIndex(lo) - base) ~/ step;
      if (k < 0) k = 0;
      while (true) {
        final m = base + k * step;
        if (m > monthIndex(hi)) break;
        final d = clampedDate(m ~/ 12, m % 12 + 1, day);
        if (inRange(d)) out.add(d);
        k++;
      }
  }
  return out;
}

/// Primer pago en `[from, end]`, o `null` si ya no habrá más.
DateTime? nextOccurrence(
  Frequency frequency,
  int day,
  DateTime start,
  DateTime? end,
  DateTime from,
) {
  // Cualquier frecuencia tiene un pago en un intervalo de 13 meses.
  final to = DateTime.utc(from.year + 1, from.month + 1, from.day);
  final list = occurrencesBetween(frequency, day, start, end, from, to);
  return list.isEmpty ? null : list.first;
}

/// El pago número `n` (1 = el primero) a partir de `from`, o `null` si antes
/// se acaban los pagos.
DateTime? nthOccurrence(
  Frequency frequency,
  int day,
  DateTime start,
  DateTime? end,
  DateTime from,
  int n,
) {
  DateTime? d = nextOccurrence(frequency, day, start, end, from);
  for (var i = 1; i < n && d != null; i++) {
    d = nextOccurrence(frequency, day, start, end, addDays(d, 1));
  }
  return d;
}

/// Las primeras `n` fechas desde `first` con la frecuencia, con las reglas
/// de los fijos (el día sale de `first`). Sirve para los abonos de una
/// tienda (§5p).
List<DateTime> firstOccurrences(Frequency frequency, DateTime first, int n) {
  final out = <DateTime>[];
  var from = dateOnly(first);
  while (out.length < n) {
    final d = nextOccurrence(frequency, first.day, first, null, from);
    if (d == null) break;
    out.add(d);
    from = addDays(d, 1);
  }
  return out;
}

/// Monto mensual equivalente (para totales de "Fijos"), redondeado al centavo.
int monthlyEquivalent(int amountCents, Frequency frequency) =>
    switch (frequency) {
      Frequency.weekly => (amountCents * 52 / 12).round(),
      Frequency.biweekly => amountCents * 2,
      Frequency.monthly => amountCents,
      Frequency.bimonthly => (amountCents / 2).round(),
      Frequency.quarterly => (amountCents / 3).round(),
      Frequency.semiannual => (amountCents / 6).round(),
      Frequency.annual => (amountCents / 12).round(),
    };

/// Lo que suma en un año.
int yearlyEquivalent(int amountCents, Frequency frequency) =>
    amountCents *
    switch (frequency) {
      Frequency.weekly => 52,
      Frequency.biweekly => 24,
      Frequency.monthly => 12,
      Frequency.bimonthly => 6,
      Frequency.quarterly => 4,
      Frequency.semiannual => 2,
      Frequency.annual => 1,
    };

/// "días 15 y último" o "días 4 y 19": los dos días de una regla quincenal.
String describeBiweeklyDays(int day) {
  final a = day > 15 ? day - 15 : day;
  return a >= 15 ? 'días 15 y último' : 'días $a y ${a + 15}';
}

/// Parte de un pago que toca apartar cada quincena (CLAUDE.md §5d): semanal
/// ×13/6, quincenal ×1, mensual ÷2… anual ÷24. Redondea hacia arriba al
/// centavo para no quedarse corto.
int perQuincena(int amountCents, Frequency frequency) {
  final (num, den) = switch (frequency) {
    Frequency.weekly => (13, 6),
    Frequency.biweekly => (1, 1),
    Frequency.monthly => (1, 2),
    Frequency.bimonthly => (1, 4),
    Frequency.quarterly => (1, 6),
    Frequency.semiannual => (1, 12),
    Frequency.annual => (1, 24),
  };
  return (amountCents * num + den - 1) ~/ den;
}

/// "Quincenal · días 15 y último", "Anual · 5 de marzo", "Mensual · día 10",
/// "Bimestral · día 12 desde septiembre". Con `short`, sin el "desde…" (para
/// listas, donde ya se ve el próximo pago).
String describeFrequency(
  Frequency frequency,
  int day,
  DateTime start, {
  bool short = false,
}) {
  final detail = switch (frequency) {
    Frequency.bimonthly ||
    Frequency.quarterly ||
    Frequency.semiannual when short => 'día $day',
    Frequency.weekly => 'cada ${kWeekdayNames[start.weekday - 1]}',
    Frequency.biweekly => describeBiweeklyDays(day),
    Frequency.monthly => day >= 31 ? 'último día' : 'día $day',
    Frequency.annual => formatDayOfMonth(start),
    Frequency.bimonthly ||
    Frequency.quarterly ||
    Frequency.semiannual => 'día $day desde ${kMonthNames[start.month - 1]}',
  };
  return '${frequency.label} · $detail';
}

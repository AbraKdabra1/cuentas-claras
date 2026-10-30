/// Quincenas: del día de pago al día antes del siguiente pago (CLAUDE.md
/// §5d). Funciones puras.
library;

import 'dates.dart';
import 'recurrence.dart';

/// Día de pago cuando no hay sueldo quincenal: 15 y último.
const int kDefaultPayDay = 15;

/// Una quincena. `payDay` es el día de la regla quincenal (como
/// `Recurring.day`): 15 da los días 15 y último; 4 da los días 4 y 19.
class Quincena {
  const Quincena._(
    this.year,
    this.month,
    this.half,
    this.start,
    this.end,
    this.payDay,
  );

  /// La 1.ª (`half == 1`) o 2.ª quincena que empieza en el mes indicado.
  factory Quincena.at(
    int year,
    int month,
    int half, {
    int payDay = kDefaultPayDay,
  }) {
    // Normaliza meses fuera de rango (13 = enero del año siguiente).
    final m = DateTime.utc(year, month);
    final days = biweeklyDaysInMonth(payDay, m.year, m.month);
    if (half == 1) {
      return Quincena._(
        m.year,
        m.month,
        1,
        days[0],
        addDays(days[1], -1),
        payDay,
      );
    }
    final n = DateTime.utc(m.year, m.month + 1);
    final next = biweeklyDaysInMonth(payDay, n.year, n.month);
    return Quincena._(
      m.year,
      m.month,
      2,
      days[1],
      addDays(next[0], -1),
      payDay,
    );
  }

  /// La quincena que contiene `date`.
  factory Quincena.of(DateTime date, {int payDay = kDefaultPayDay}) {
    final d = dateOnly(date);
    final days = biweeklyDaysInMonth(payDay, d.year, d.month);
    if (!d.isBefore(days[1])) {
      return Quincena.at(d.year, d.month, 2, payDay: payDay);
    }
    if (!d.isBefore(days[0])) {
      return Quincena.at(d.year, d.month, 1, payDay: payDay);
    }
    return Quincena.at(d.year, d.month - 1, 2, payDay: payDay);
  }

  /// Lee una clave `yyyy-MM-1` / `yyyy-MM-2`; `null` si no es válida.
  static Quincena? fromKey(String key, {int payDay = kDefaultPayDay}) {
    final m = RegExp(r'^(\d{4})-(\d{2})-([12])$').firstMatch(key);
    if (m == null) return null;
    final month = int.parse(m[2]!);
    if (month < 1 || month > 12) return null;
    return Quincena.at(
      int.parse(m[1]!),
      month,
      int.parse(m[3]!),
      payDay: payDay,
    );
  }

  /// Año y mes en que empieza, y si es la 1.ª o la 2.ª de ese mes.
  final int year;
  final int month;
  final int half;

  /// Primer y último día (inclusivos).
  final DateTime start;
  final DateTime end;

  final int payDay;

  /// Se guarda en la BD: no depende del día de pago.
  String get key => '$year-${month.toString().padLeft(2, '0')}-$half';

  Quincena get next => half == 1
      ? Quincena.at(year, month, 2, payDay: payDay)
      : Quincena.at(year, month + 1, 1, payDay: payDay);

  Quincena get previous => half == 2
      ? Quincena.at(year, month, 1, payDay: payDay)
      : Quincena.at(year, month - 1, 2, payDay: payDay);

  bool contains(DateTime d) => !d.isBefore(start) && !d.isAfter(end);

  /// "Quincena del 15 oct" (con el año si no es el de `today`).
  String title(DateTime today) {
    final base = 'Quincena del ${start.day} ${kMonthShort[start.month - 1]}';
    return start.year == today.year ? base : '$base ${start.year}';
  }

  /// "15 al 30 de octubre" o "31 de octubre al 14 de noviembre".
  String get rangeLabel => start.month == end.month
      ? '${start.day} al ${formatDayOfMonth(end)}'
      : '${formatDayOfMonth(start)} al ${formatDayOfMonth(end)}';

  @override
  bool operator ==(Object other) =>
      other is Quincena && other.key == key && other.payDay == payDay;

  @override
  int get hashCode => Object.hash(key, payDay);

  @override
  String toString() => 'Quincena($key, ${toYmd(start)}..${toYmd(end)})';
}

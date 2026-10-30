/// Periodos de cobro a cobro (CLAUDE.md §5f). Funciones puras.
library;

import 'dates.dart';

/// Duración estimada de un periodo cuando todavía no hay ninguno cerrado.
const int kDefaultPeriodDays = 15;

/// Cuántos periodos cerrados (los más recientes) se promedian.
const int kPeriodsToAverage = 6;

/// Un cobro registrado hace menos de estos días ya cuenta como el de la
/// fecha habitual (pagaron antes): no se pregunta "¿Ya te pagaron?".
const int kEarlyPaydayDays = 5;

/// Primer y último día de un periodo; `end == null` = abierto.
typedef PeriodBounds = ({DateTime start, DateTime? end});

/// Límites de los periodos que abren estos cobros: cada uno va del día de su
/// cobro al día antes del siguiente y el último queda abierto. No se enciman
/// ni dejan huecos. Devuelve uno por cobro, en orden de fecha.
List<PeriodBounds> periodBounds(Iterable<DateTime> paydays) {
  final days = [for (final d in paydays) dateOnly(d)]..sort();
  return [
    for (var i = 0; i < days.length; i++)
      (
        start: days[i],
        end: i + 1 < days.length ? addDays(days[i + 1], -1) : null,
      ),
  ];
}

/// Días que dura un periodo cerrado, contando el primero y el último.
int periodLength(DateTime start, DateTime end) => daysBetween(start, end) + 1;

/// Duración estimada en días: promedio de los últimos [kPeriodsToAverage]
/// periodos cerrados, redondeado; [kDefaultPeriodDays] si no hay ninguno.
int estimatedPeriodDays(Iterable<PeriodBounds> periods) {
  final closed = [
    for (final p in periods)
      if (p.end case final end?) periodLength(p.start, end),
  ];
  if (closed.isEmpty) return kDefaultPeriodDays;
  final last = closed.length > kPeriodsToAverage
      ? closed.sublist(closed.length - kPeriodsToAverage)
      : closed;
  final days = (last.reduce((a, b) => a + b) / last.length).round();
  return days < 1 ? 1 : days;
}

/// "15 al 30 de octubre" o "31 de octubre al 14 de noviembre".
String periodRangeLabel(DateTime start, DateTime end) =>
    start.month == end.month && start.year == end.year
    ? '${start.day} al ${formatDayOfMonth(end)}'
    : '${formatDayOfMonth(start)} al ${formatDayOfMonth(end)}';

/// "15 oct" (con el año si no es el de `today`).
String formatDayMonthShort(DateTime d, DateTime today) {
  final base = '${d.day} ${kMonthShort[d.month - 1]}';
  return d.year == today.year ? base : '$base ${d.year}';
}

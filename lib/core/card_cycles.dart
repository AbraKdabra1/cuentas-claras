/// Fechas de los ciclos de una tarjeta de crédito (CLAUDE.md §5h). Funciones
/// puras.
library;

import 'dates.dart';

/// Fecha de corte de un mes: el día de corte o, si el mes no lo tiene, su
/// último día. `month` puede salirse de 1..12.
DateTime cutDateIn(int year, int month, int cutDay) =>
    clampedDate(year, month, cutDay);

/// Corte del ciclo al que entra una compra de `date`: el de ese mes si es el
/// día de corte o antes; si no, el del mes siguiente.
DateTime cycleCutFor(DateTime date, int cutDay) {
  final d = dateOnly(date);
  final thisMonth = cutDateIn(d.year, d.month, cutDay);
  return d.isAfter(thisMonth)
      ? cutDateIn(d.year, d.month + 1, cutDay)
      : thisMonth;
}

DateTime previousCut(DateTime cut, int cutDay) =>
    cutDateIn(cut.year, cut.month - 1, cutDay);

DateTime nextCut(DateTime cut, int cutDay) =>
    cutDateIn(cut.year, cut.month + 1, cutDay);

/// Fecha límite sugerida: corte + `dueDays`; si cae en sábado o domingo, el
/// lunes siguiente. Los inhábiles bancarios se corrigen a mano.
DateTime suggestedDueDate(DateTime cut, int dueDays) {
  var d = addDays(dateOnly(cut), dueDays);
  while (d.weekday == DateTime.saturday || d.weekday == DateTime.sunday) {
    d = addDays(d, 1);
  }
  return d;
}

/// Cortes de los ciclos que faltan hasta el que está abierto hoy (el que
/// corta hoy o después), empezando después de `lastCut`; sin `lastCut`
/// (tarjeta recién configurada), desde el último corte antes de hoy.
List<DateTime> missingCuts({
  required int cutDay,
  required DateTime today,
  DateTime? lastCut,
}) {
  final open = cycleCutFor(today, cutDay);
  final out = <DateTime>[];
  var c = lastCut == null
      ? previousCut(open, cutDay)
      : nextCut(lastCut, cutDay);
  while (!c.isAfter(open)) {
    out.add(c);
    c = nextCut(c, cutDay);
  }
  return out;
}

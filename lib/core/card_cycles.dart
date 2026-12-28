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

/// Corte al que entra una compra de `date`: el del ciclo guardado que la
/// contiene (`cuts`, en orden; cada ciclo va del día siguiente al corte
/// anterior a su corte) o, fuera de ellos, el que toca por el día de corte.
DateTime cutForDate(DateTime date, int cutDay, List<DateTime> cuts) {
  final d = dateOnly(date);
  for (var i = 0; i < cuts.length; i++) {
    if (d.isAfter(cuts[i])) continue;
    final start = addDays(
      i == 0 ? previousCut(cuts[0], cutDay) : cuts[i - 1],
      1,
    );
    if (!d.isBefore(start)) return cuts[i];
    break;
  }
  return cycleCutFor(d, cutDay);
}

/// Los `n` cortes en que caen las mensualidades de una compra a meses de
/// `purchase` (§5p): el de su ciclo y los siguientes (los guardados en
/// `cuts`, en orden, y después los que tocan por el día de corte).
List<DateTime> installmentCuts({
  required DateTime purchase,
  required int cutDay,
  required List<DateTime> cuts,
  required int n,
}) {
  if (n <= 0) return const [];
  var c = cutForDate(purchase, cutDay, cuts);
  final out = [c];
  while (out.length < n) {
    final stored = cuts.where((x) => x.isAfter(c)).firstOrNull;
    final next = nextCut(c, cutDay);
    // Antes del primer ciclo guardado también hubo cortes: una compra vieja
    // no se los salta.
    final before =
        stored != null &&
        stored == cuts.first &&
        !next.isAfter(previousCut(stored, cutDay));
    c = stored == null || before ? next : stored;
    out.add(c);
  }
  return out;
}

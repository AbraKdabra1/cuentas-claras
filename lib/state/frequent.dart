/// Gastos frecuentes (CLAUDE.md §5x): lo que Abraham repite ("Café, $45")
/// para registrarlo con un toque desde la captura. Funciones puras.
library;

import '../core/dates.dart';
import '../core/text.dart';
import '../data/models.dart';

/// Un gasto que se repite: el último registrado y cuántas veces van.
typedef FrequentExpense = ({Txn last, int times});

/// Se busca lo repetido en estos días; lo que se deja de comprar se va solo.
const int kFrequentDays = 60;

/// Veces que hay que anotar lo mismo para que sea frecuente.
const int kFrequentTimes = 2;

/// Cuántos se ofrecen a lo más.
const int kFrequentShown = 6;

/// Los gastos anotados a mano al menos [kFrequentTimes] veces con la misma
/// categoría, el mismo concepto (sin acentos ni mayúsculas) y el mismo monto
/// en los últimos [kFrequentDays] días; primero los más repetidos y, entre
/// iguales, el más reciente. No cuentan los fijos, las mensualidades, las
/// partes de un ticket ni lo pagado en otra moneda. `usable` descarta los que
/// ya no se pueden capturar (categoría archivada, tarjeta cerrada…).
List<FrequentExpense> frequentExpenses(
  Iterable<Txn> txns,
  DateTime today, {
  required bool Function(Txn t) usable,
  int limit = kFrequentShown,
}) {
  final from = addDays(today, -kFrequentDays);
  final groups = <(int, String, int), FrequentExpense>{};
  for (final t in txns) {
    if (!t.isExpense ||
        t.nature == Nature.fixed ||
        t.recurringId != null ||
        t.planId != null ||
        t.splitId != null ||
        t.isForeign ||
        !t.date.isAfter(from) ||
        t.date.isAfter(today)) {
      continue;
    }
    final key = (
      t.categoryId,
      foldForSearch(t.note?.trim() ?? ''),
      t.amountCents,
    );
    final seen = groups[key];
    groups[key] = seen == null
        ? (last: t, times: 1)
        : (last: _isNewer(t, seen.last) ? t : seen.last, times: seen.times + 1);
  }
  final out = [
    for (final f in groups.values)
      if (f.times >= kFrequentTimes && usable(f.last)) f,
  ];
  out.sort((a, b) {
    final c = b.times.compareTo(a.times);
    return c != 0 ? c : (_isNewer(a.last, b.last) ? -1 : 1);
  });
  return out.take(limit).toList();
}

bool _isNewer(Txn a, Txn b) {
  final c = a.date.compareTo(b.date);
  return c != 0 ? c > 0 : (a.id ?? 0) > (b.id ?? 0);
}

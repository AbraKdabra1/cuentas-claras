/// Comparar un mes con los anteriores (CLAUDE.md §5z). Funciones puras.
library;

import '../core/dates.dart';
import '../data/models.dart';

/// Lo que cambió una categoría principal (con sus subcategorías).
typedef CategoryChange = ({Category category, int current, int previous});

/// El gasto de un mes contra el del mes anterior.
class MonthComparison {
  const MonthComparison({
    required this.soFar,
    required this.previousMonth,
    required this.current,
    required this.previous,
    required this.average,
    required this.changes,
  });

  /// Mes en curso: los dos se cuentan solo hasta el día de hoy.
  final bool soFar;

  /// Primer día del mes con el que se compara.
  final DateTime previousMonth;

  final int current;
  final int previous;

  /// Promedio de los [kAverageMonths] meses anteriores hasta el mismo día;
  /// `null` si no hay tantos.
  final int? average;

  /// Donde más cambió, de mayor a menor.
  final List<CategoryChange> changes;

  /// Positivo = más gasto que el mes anterior.
  int get difference => current - previous;
}

/// Cuántos meses se promedian.
const int kAverageMonths = 3;

/// Cuántas categorías se enseñan.
const int kChangesShown = 3;

/// Cambios más chicos que esto ($50) no dicen nada.
const int kMinChangeCents = 5000;

/// Un mes sirve para comparar si ya se anotaba a más tardar este día; el mes
/// en que se empezó a usar la app saldría barato sin serlo.
const int kLatestStartDay = 5;

/// Compara el gasto del mes (`year`, `month`) con el del anterior. En el mes
/// en curso cuenta los dos hasta el día de hoy ("a estas alturas"); los
/// pasados, completos. `null` en meses futuros, o si el mes anterior no se
/// anotó completo o ninguno de los dos tuvo gastos.
MonthComparison? compareMonth(
  Iterable<Txn> txns,
  Category? Function(int id) lookup, {
  required DateTime today,
  required int year,
  required int month,
}) {
  final start = DateTime.utc(year, month, 1);
  if (start.isAfter(today)) return null;

  // Desde cuándo anota: lo que registran solos los fijos con fechas pasadas no
  // cuenta como haber anotado ese mes.
  DateTime? since;
  for (final t in txns) {
    if (t.recurringId != null || t.planId != null) continue;
    if (since == null || t.date.isBefore(since)) since = t.date;
  }
  if (since == null) return null;
  final startedOn = since;
  bool complete(DateTime first) => !startedOn.isAfter(
    DateTime.utc(first.year, first.month, kLatestStartDay),
  );

  final previousMonth = DateTime.utc(year, month - 1, 1);
  if (!complete(previousMonth)) return null;

  final isCurrent = year == today.year && month == today.month;
  final soFar = isCurrent && today.day < daysInMonth(year, month);
  // Hasta qué día se cuenta cada mes (los cortos, completos).
  final lastDay = soFar ? today.day : 31;

  Map<int, int> spending(DateTime first) {
    final out = <int, int>{};
    for (final t in txns) {
      if (!t.isExpense ||
          t.date.year != first.year ||
          t.date.month != first.month ||
          t.date.day > lastDay) {
        continue;
      }
      final parent = lookup(t.categoryId)?.parentId;
      final top = parent != null && lookup(parent) != null
          ? parent
          : t.categoryId;
      out[top] = (out[top] ?? 0) + t.amountCents;
    }
    return out;
  }

  int total(Map<int, int> byCategory) =>
      byCategory.values.fold(0, (sum, c) => sum + c);

  final now = spending(start);
  final before = spending(previousMonth);
  final current = total(now);
  final previous = total(before);
  if (current == 0 && previous == 0) return null;

  final changes = <CategoryChange>[
    for (final id in {...now.keys, ...before.keys})
      if (lookup(id) case final category?)
        if (((now[id] ?? 0) - (before[id] ?? 0)).abs() >= kMinChangeCents)
          (
            category: category,
            current: now[id] ?? 0,
            previous: before[id] ?? 0,
          ),
  ];
  int size(CategoryChange c) => (c.current - c.previous).abs();
  changes.sort((a, b) {
    final c = size(b).compareTo(size(a));
    return c != 0 ? c : a.category.sort.compareTo(b.category.sort);
  });

  final oldest = DateTime.utc(year, month - kAverageMonths, 1);
  final average = !complete(oldest)
      ? null
      : ([
                  for (var i = 1; i <= kAverageMonths; i++)
                    total(spending(DateTime.utc(year, month - i, 1))),
                ].fold(0, (sum, c) => sum + c) /
                kAverageMonths)
            .round();

  return MonthComparison(
    soFar: soFar,
    previousMonth: previousMonth,
    current: current,
    previous: previous,
    average: average,
    changes: changes.take(kChangesShown).toList(),
  );
}

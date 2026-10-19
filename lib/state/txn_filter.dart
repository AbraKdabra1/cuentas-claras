/// Filtros, búsqueda y agrupación de la pantalla Movimientos. Funciones puras.
library;

import '../core/money.dart';
import '../core/text.dart';
import '../data/models.dart';

/// Filtro por tipo (gasto/ingreso) y categoría. `null` = sin filtro.
class TxnFilter {
  const TxnFilter({this.kind, this.categoryId});

  final TxnKind? kind;
  final int? categoryId;

  bool get isEmpty => kind == null && categoryId == null;

  TxnFilter withKind(TxnKind? kind) =>
      TxnFilter(kind: kind, categoryId: categoryId);

  TxnFilter withCategory(int? categoryId) =>
      TxnFilter(kind: kind, categoryId: categoryId);

  /// El filtro "Ahorro" (`TxnKind.saving`) incluye también los retiros.
  bool matches(Txn t) =>
      (kind == null || t.kind == kind || t.kind.categoryKind == kind) &&
      (categoryId == null || t.categoryId == categoryId);

  @override
  bool operator ==(Object other) =>
      other is TxnFilter &&
      other.kind == kind &&
      other.categoryId == categoryId;

  @override
  int get hashCode => Object.hash(kind, categoryId);
}

Iterable<Txn> txnsInMonth(Iterable<Txn> txns, int year, int month) =>
    txns.where((t) => t.date.year == year && t.date.month == month);

/// `true` si todas las palabras de `terms` (ver [searchTerms]) aparecen en el
/// concepto, la categoría o el monto, sin distinguir mayúsculas ni acentos.
bool matchesSearch(Txn t, List<String> terms, {String categoryName = ''}) {
  if (terms.isEmpty) return true;
  final haystack = foldForSearch(
    [
      t.note ?? '',
      categoryName,
      formatMoney(t.amountCents),
      formatMoneyInput(t.amountCents),
    ].join(' '),
  );
  return terms.every(haystack.contains);
}

/// Movimientos de un mismo día.
class DayGroup {
  const DayGroup(this.date, this.txns);

  final DateTime date;
  final List<Txn> txns;

  /// Efecto del día en lo disponible: ingresos y retiros de ahorro menos
  /// gastos y apartados.
  int get netCents => txns.fold(0, (sum, t) => sum + t.signedCents);
}

/// Agrupa por día, del más reciente al más antiguo; dentro de cada día, el
/// último registrado primero.
List<DayGroup> groupByDay(Iterable<Txn> txns) {
  final byDay = <DateTime, List<Txn>>{};
  for (final t in txns) {
    (byDay[t.date] ??= []).add(t);
  }
  final days = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
  return [
    for (final d in days)
      DayGroup(d, byDay[d]!..sort((a, b) => (b.id ?? 0).compareTo(a.id ?? 0))),
  ];
}

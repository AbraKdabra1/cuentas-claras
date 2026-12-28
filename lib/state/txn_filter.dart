/// Filtros, búsqueda y agrupación de la pantalla Movimientos. Funciones puras.
library;

import '../core/dates.dart';
import '../core/money.dart';
import '../core/text.dart';
import '../data/models.dart';

/// Filtro por tipo (gasto/ingreso) y categoría. `null` = sin filtro. Con una
/// categoría principal, `includeIds` trae sus subcategorías para que también
/// cuenten (§5n); lo arma `AppState.categoryFilter`.
class TxnFilter {
  const TxnFilter({this.kind, this.categoryId, this.includeIds = const {}});

  final TxnKind? kind;
  final int? categoryId;
  final Set<int> includeIds;

  bool get isEmpty => kind == null && categoryId == null;

  TxnFilter withKind(TxnKind? kind) =>
      TxnFilter(kind: kind, categoryId: categoryId, includeIds: includeIds);

  /// Sin subcategorías: para una principal usa `AppState.categoryFilter`.
  TxnFilter withCategory(int? categoryId) =>
      TxnFilter(kind: kind, categoryId: categoryId);

  /// El filtro "Ahorro" (`TxnKind.saving`) incluye también los retiros.
  bool matches(Txn t) =>
      (kind == null || t.kind == kind || t.kind.categoryKind == kind) &&
      (categoryId == null ||
          t.categoryId == categoryId ||
          includeIds.contains(t.categoryId));

  @override
  bool operator ==(Object other) =>
      other is TxnFilter &&
      other.kind == kind &&
      other.categoryId == categoryId &&
      other.includeIds.length == includeIds.length &&
      other.includeIds.containsAll(includeIds);

  @override
  int get hashCode => Object.hash(kind, categoryId, includeIds.length);
}

Iterable<Txn> txnsInMonth(Iterable<Txn> txns, int year, int month) =>
    txns.where((t) => t.date.year == year && t.date.month == month);

/// Dónde se busca un movimiento (§5x): concepto, categoría, monto y con qué
/// se pagó, sin mayúsculas ni acentos.
String searchText(Txn t, {String categoryName = '', String paidWith = ''}) =>
    foldForSearch(
      [
        t.note ?? '',
        categoryName,
        formatMoney(t.amountCents),
        formatMoneyInput(t.amountCents),
        paidWith,
      ].join(' '),
    );

/// `true` si todas las palabras de `terms` (ver [searchTerms]) aparecen en
/// `text` (ver [searchText]) o son su mes o su año completos: "gasolina
/// octubre", "llantas 2025".
bool matchesSearch(Txn t, List<String> terms, {required String text}) =>
    terms.every(
      (w) =>
          text.contains(w) ||
          w == kMonthNames[t.date.month - 1] ||
          w == '${t.date.year}',
    );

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

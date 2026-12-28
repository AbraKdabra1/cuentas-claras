import 'package:cuentas_claras/core/text.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/stats.dart';
import 'package:cuentas_claras/state/txn_filter.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int day) => DateTime.utc(y, m, day);

Txn t(
  int id,
  DateTime date,
  int cents, {
  TxnKind kind = TxnKind.expense,
  int category = 1,
  String? note,
}) => Txn(
  id: id,
  date: date,
  kind: kind,
  nature: Nature.variable,
  categoryId: category,
  amountCents: cents,
  note: note,
  createdAt: DateTime(2026),
);

void main() {
  final txns = [
    t(1, d(2026, 10, 17), 4500, category: 4, note: 'Café de olla'),
    t(2, d(2026, 10, 17), 2000000, kind: TxnKind.income, category: 16),
    t(3, d(2026, 10, 18), 85000, category: 5, note: 'Gasolina'),
    t(4, d(2026, 9, 30), 12000, category: 4, note: 'Tacos'),
    t(5, d(2026, 10, 18), 15050, category: 4, note: 'Pizza'),
  ];

  test('txnsInMonth', () {
    expect(txnsInMonth(txns, 2026, 10).map((x) => x.id), [1, 2, 3, 5]);
    expect(txnsInMonth(txns, 2026, 9).map((x) => x.id), [4]);
    expect(txnsInMonth(txns, 2025, 10), isEmpty);
  });

  test('TxnFilter por tipo y categoría', () {
    expect(txns.where(const TxnFilter().matches), hasLength(5));
    expect(
      txns
          .where(const TxnFilter(kind: TxnKind.income).matches)
          .map((x) => x.id),
      [2],
    );
    expect(
      txns.where(const TxnFilter(categoryId: 4).matches).map((x) => x.id),
      [1, 4, 5],
    );
    expect(
      txns
          .where(const TxnFilter(kind: TxnKind.income, categoryId: 4).matches)
          .toList(),
      isEmpty,
    );
    expect(
      const TxnFilter(kind: TxnKind.expense).withCategory(4),
      const TxnFilter(kind: TxnKind.expense, categoryId: 4),
    );
  });

  group('matchesSearch', () {
    bool m(Txn x, String q, [String cat = '']) => matchesSearch(
      x,
      searchTerms(q),
      text: searchText(x, categoryName: cat),
    );

    test('sin distinguir acentos ni mayúsculas', () {
      expect(m(txns[0], 'cafe'), isTrue);
      expect(m(txns[0], 'CAFÉ'), isTrue);
      expect(m(txns[2], 'gasolína'), isTrue);
    });

    test('busca también en la categoría y en el monto', () {
      expect(m(txns[1], 'sueldo', 'Sueldo'), isTrue);
      expect(m(txns[0], 'comida', 'Comida fuera'), isTrue);
      expect(m(txns[1], '20,000'), isTrue);
      expect(m(txns[1], '20000'), isTrue);
      expect(m(txns[4], '150.50'), isTrue);
    });

    test('con qué se pagó, y el mes y el año completos (§5x)', () {
      final bbva = searchText(txns[2], paidWith: 'BBVA débito');
      bool q(String words) =>
          matchesSearch(txns[2], searchTerms(words), text: bbva);
      expect(q('bbva'), isTrue);
      expect(q('gasolina octubre'), isTrue);
      expect(q('gasolina 2026'), isTrue);
      expect(q('gasolina septiembre'), isFalse);
      expect(q('gasolina 2025'), isFalse);
      // A medias no es un mes: "mar" busca "mariscos", no todo marzo.
      expect(q('oct'), isFalse);
    });

    test('todas las palabras deben aparecer', () {
      expect(m(txns[0], 'cafe olla'), isTrue);
      expect(m(txns[0], 'cafe tacos'), isFalse);
      expect(m(txns[0], ''), isTrue);
    });
  });

  test('groupByDay: días del más reciente al más antiguo, con neto', () {
    final groups = groupByDay(txnsInMonth(txns, 2026, 10));
    expect(groups.map((g) => g.date), [d(2026, 10, 18), d(2026, 10, 17)]);
    expect(groups[0].txns.map((x) => x.id), [5, 3]);
    expect(groups[0].netCents, -(85000 + 15050));
    expect(groups[1].netCents, 2000000 - 4500);
  });

  test('sumByKind', () {
    final s = sumByKind(txnsInMonth(txns, 2026, 10));
    expect(s.income, 2000000);
    expect(s.expense, 4500 + 85000 + 15050);
  });
}

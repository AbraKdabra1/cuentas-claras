import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/compare.dart';
import 'package:cuentas_claras/ui/screens/month_view.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

Category cat(int id, String name, {int? parent}) => Category(
  id: id,
  name: name,
  kind: TxnKind.expense,
  icon: 'other',
  color: 0xFF000000,
  sort: id,
  parentId: parent,
);

final categories = {
  for (final c in [
    cat(1, 'Comida'),
    cat(2, 'Restaurantes', parent: 1),
    cat(3, 'Antojos y café', parent: 1),
    cat(4, 'Transporte'),
    cat(5, 'Regalos'),
    cat(6, 'Mascotas'),
  ])
    c.id!: c,
};

var _id = 0;
Txn t(
  DateTime date,
  int cents,
  int category, {
  TxnKind kind = TxnKind.expense,
  int? recurringId,
}) => Txn(
  id: ++_id,
  date: date,
  kind: kind,
  nature: Nature.variable,
  categoryId: category,
  amountCents: cents,
  recurringId: recurringId,
  createdAt: DateTime(2026),
);

MonthComparison? compare(
  List<Txn> txns, {
  required DateTime today,
  int year = 2026,
  int month = 12,
}) => compareMonth(
  txns,
  (id) => categories[id],
  today: today,
  year: year,
  month: month,
);

/// Fase 29 (CLAUDE.md §5z): comparar con los meses anteriores.
void main() {
  // Anota desde el 2 de noviembre.
  final base = [
    t(d(2026, 11, 2), 100000, 2), // Comida
    t(d(2026, 11, 15), 30000, 3), // Comida
    t(d(2026, 11, 28), 500000, 5), // Regalos, al final de noviembre
    t(d(2026, 12, 3), 160000, 2),
    t(d(2026, 12, 10), 30000, 3),
    t(d(2026, 12, 12), 20000, 4),
    t(d(2026, 12, 12), 1000, 6),
  ];

  test('el mes en curso, hasta el mismo día; por categoría principal', () {
    final c = compare(base, today: d(2026, 12, 20))!;
    expect(c.soFar, isTrue);
    expect(c.previousMonth, d(2026, 11, 1));
    expect(c.current, 211000);
    // Sin los $5,000 de regalos del 28.
    expect(c.previous, 130000);
    expect(
      [for (final x in c.changes) (x.category.name, x.current, x.previous)],
      // Mascotas cambió $10: no se dice.
      [('Comida', 190000, 130000), ('Transporte', 20000, 0)],
    );
    expect(
      comparisonText(c),
      r'Llevas $810 más que en noviembre a estas alturas.',
    );
  });

  test('el último día del mes y los meses cerrados se comparan completos', () {
    for (final today in [d(2026, 12, 31), d(2027, 1, 9)]) {
      final c = compare(base, today: today)!;
      expect(c.soFar, isFalse);
      expect(c.previous, 630000);
      expect(c.changes.first.category.name, 'Regalos');
      expect(comparisonText(c), r'Gastaste $4,190 menos que en noviembre.');
    }
  });

  test('de enero contra diciembre y de marzo 30 contra febrero completo', () {
    final jan = compare(
      [...base, t(d(2027, 1, 4), 211000, 2)],
      today: d(2027, 1, 15),
      year: 2027,
      month: 1,
    )!;
    expect(jan.previousMonth, d(2026, 12, 1));
    expect(jan.previous, 211000);
    expect(
      comparisonText(jan),
      'Llevas lo mismo que en diciembre a estas alturas.',
    );

    final march = compare(
      [
        t(d(2027, 2, 1), 1000, 2),
        t(d(2027, 2, 28), 9000, 2),
        t(d(2027, 3, 1), 5000, 2),
      ],
      today: d(2027, 3, 30),
      year: 2027,
      month: 3,
    )!;
    expect(march.previous, 10000);
  });

  test('sin un mes anterior completo no se compara', () {
    // Empezó el 18 de noviembre.
    final late = [t(d(2026, 11, 18), 5000, 2), t(d(2026, 12, 1), 5000, 2)];
    expect(compare(late, today: d(2026, 12, 20)), isNull);
    // Un fijo con fechas pasadas no es haber anotado noviembre.
    expect(
      compare([
        ...late,
        t(d(2026, 11, 1), 90000, 5, recurringId: 1),
      ], today: d(2026, 12, 20)),
      isNull,
    );
    expect(compare(const [], today: d(2026, 12, 20)), isNull);
    // Mes futuro.
    expect(compare(base, today: d(2026, 12, 20), year: 2027, month: 1), isNull);
  });

  test('ingresos y apartados no cuentan', () {
    final c = compare([
      ...base,
      t(d(2026, 12, 1), 999999, 1, kind: TxnKind.income),
      t(d(2026, 12, 1), 999999, 1, kind: TxnKind.saving),
    ], today: d(2026, 12, 20))!;
    expect(c.current, 211000);
  });

  test('promedio de tres meses, solo si los hay', () {
    expect(compare(base, today: d(2026, 12, 20))!.average, isNull);
    final c = compare([
      ...base,
      t(d(2026, 9, 1), 10000, 2),
      t(d(2026, 10, 5), 40000, 2),
      t(d(2026, 10, 25), 70000, 2), // después del 20: no cuenta
    ], today: d(2026, 12, 20))!;
    expect(c.average, 60000); // (100 + 400 + 1,300) ÷ 3
  });

  test('a lo más tres categorías, de la que más cambió a la que menos', () {
    final c = compare([
      t(d(2026, 11, 1), 10000, 1),
      t(d(2026, 11, 1), 20000, 4),
      t(d(2026, 12, 1), 30000, 5),
      t(d(2026, 12, 1), 40000, 6),
    ], today: d(2026, 12, 20))!;
    expect(
      [for (final x in c.changes) x.category.name],
      ['Mascotas', 'Regalos', 'Transporte'],
    );
  });
}

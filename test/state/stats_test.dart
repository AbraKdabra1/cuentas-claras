import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/stats.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int day) => DateTime.utc(y, m, day);

Recurring rec(
  int cents,
  Frequency f, {
  TxnKind kind = TxnKind.expense,
  DateTime? start,
  DateTime? end,
  bool active = true,
  DateTime? generatedUntil,
  String name = 'x',
}) {
  final s = start ?? d(2026, 1, 15);
  return Recurring(
    id: 1,
    name: name,
    kind: kind,
    categoryId: 1,
    amountCents: cents,
    frequency: f,
    day: s.day,
    startDate: s,
    endDate: end,
    active: active,
    generatedUntil: generatedUntil,
  );
}

void main() {
  final today = d(2026, 10, 19);

  group('fixedMonthlyTotals', () {
    test('suma equivalentes mensuales por tipo', () {
      final t = fixedMonthlyTotals([
        rec(1250000, Frequency.biweekly, kind: TxnKind.income),
        rec(850000, Frequency.monthly),
        rec(120000, Frequency.annual),
        rec(30000, Frequency.weekly),
      ], today);
      expect(t.income, 2500000);
      expect(t.expense, 850000 + 10000 + 130000);
    });

    test('ignora pausados y los que ya terminaron', () {
      final t = fixedMonthlyTotals([
        rec(100, Frequency.monthly, active: false),
        rec(200, Frequency.monthly, end: d(2026, 10, 18)),
        rec(400, Frequency.monthly, end: d(2026, 10, 19)),
      ], today);
      expect(t.expense, 400);
    });
  });

  group('nextPayment', () {
    test('el siguiente después de lo ya registrado', () {
      final r = rec(1, Frequency.monthly, generatedUntil: today);
      expect(nextPayment(r, today), d(2026, 11, 15));
    });

    test('si nunca se generó, el primer pago', () {
      final r = rec(1, Frequency.monthly, start: d(2026, 12, 1));
      expect(nextPayment(r, today), d(2026, 12, 1));
    });

    test('pausado o terminado no tiene próximo pago', () {
      expect(
        nextPayment(
          rec(1, Frequency.monthly, active: false, generatedUntil: today),
          today,
        ),
        isNull,
      );
      expect(
        nextPayment(
          rec(1, Frequency.monthly, end: d(2026, 11, 1), generatedUntil: today),
          today,
        ),
        isNull,
      );
    });
  });

  group('monthSummary', () {
    Txn t(
      DateTime date,
      int cents, {
      TxnKind kind = TxnKind.expense,
      Nature nature = Nature.variable,
      int category = 1,
    }) => Txn(
      date: date,
      kind: kind,
      nature: nature,
      categoryId: category,
      amountCents: cents,
      createdAt: DateTime(2026),
    );

    final txns = [
      t(d(2026, 10, 15), 1500000, kind: TxnKind.income, category: 20),
      t(d(2026, 10, 1), 850000, nature: Nature.fixed, category: 1),
      t(d(2026, 10, 17), 45000, category: 4),
      t(d(2026, 10, 18), 12000, category: 4),
      t(d(2026, 10, 19), 80000, nature: Nature.oneTime, category: 13),
      t(d(2026, 9, 30), 99999, category: 4), // otro mes
    ];

    test('totales del mes por tipo y por categoría', () {
      final s = monthSummary(txns, 2026, 10);
      expect(s.income, 1500000);
      expect(s.expense, 987000);
      expect(s.available, 513000);
      expect(s.expenseByNature, {
        Nature.fixed: 850000,
        Nature.variable: 57000,
        Nature.oneTime: 80000,
      });
      expect(s.expenseByCategory, {1: 850000, 4: 57000, 13: 80000});
    });

    test('% de ahorro y parte gastada', () {
      final s = monthSummary(txns, 2026, 10);
      expect(s.savingsRate, closeTo(0.342, 0.001));
      expect(s.spentRatio, closeTo(0.658, 0.001));
      final noIncome = monthSummary(txns, 2026, 9);
      expect(noIncome.savingsRate, isNull);
      expect(noIncome.spentRatio, isNull);
      expect(noIncome.expenseByNature[Nature.fixed], 0);
    });
  });

  group('pagos por venir', () {
    final rent = rec(
      850000,
      Frequency.monthly,
      start: d(2026, 1, 1),
      generatedUntil: today,
      name: 'Renta',
    );
    final pay = rec(
      1250000,
      Frequency.biweekly,
      kind: TxnKind.income,
      start: d(2026, 1, 15),
      generatedUntil: today,
      name: 'Sueldo',
    );
    final netflix = rec(
      21900,
      Frequency.monthly,
      start: d(2026, 10, 20),
      generatedUntil: today,
      name: 'Netflix',
    );

    test('solo lo que no se ha registrado, por fecha', () {
      final list = upcomingPayments(
        [rent, pay, netflix],
        today,
        d(2026, 11, 18),
      );
      expect(list.map((p) => (p.recurring.name, p.date)), [
        ('Netflix', d(2026, 10, 20)),
        ('Sueldo', d(2026, 10, 31)),
        ('Renta', d(2026, 11, 1)),
        ('Sueldo', d(2026, 11, 15)),
      ]);
    });

    test('ignora pausados y respeta la fecha de fin', () {
      final paused = rec(
        100,
        Frequency.monthly,
        start: d(2026, 10, 25),
        active: false,
      );
      final ending = rec(
        100,
        Frequency.monthly,
        start: d(2026, 10, 25),
        end: d(2026, 10, 31),
        generatedUntil: today,
      );
      expect(
        upcomingPayments(
          [paused, ending],
          today,
          d(2026, 12, 31),
        ).map((p) => p.date),
        [d(2026, 10, 25)],
      );
    });

    test('pendientes del mes: actual, futuro y pasado', () {
      final all = [rent, pay, netflix];
      expect(pendingFixedInMonth(all, today, 2026, 10), (
        income: 1250000,
        expense: 21900,
        saving: 0,
      ));
      expect(pendingFixedInMonth(all, today, 2026, 11), (
        income: 2500000,
        expense: 850000 + 21900,
        saving: 0,
      ));
      expect(pendingFixedInMonth(all, today, 2026, 9), (
        income: 0,
        expense: 0,
        saving: 0,
      ));
    });
  });

  group('categorías y presupuesto', () {
    Category cat(int id, {int? budget, bool archived = false, int sort = 0}) =>
        Category(
          id: id,
          name: 'c$id',
          kind: TxnKind.expense,
          icon: 'more',
          color: 0,
          budgetCents: budget,
          archived: archived,
          sort: sort,
        );

    test('con gasto o con presupuesto, de mayor a menor gasto', () {
      const s = MonthSummary(
        income: 0,
        expense: 0,
        expenseByNature: {},
        expenseByCategory: {1: 500, 2: 9000, 5: 100},
      );
      final rows = categorySpending(s, [
        cat(1),
        cat(2, budget: 10000),
        cat(3, budget: 2000, sort: 3), // presupuesto sin gasto: sí aparece
        cat(4), // sin gasto ni presupuesto: no
        cat(5, archived: true), // archivada con gasto: sí
        cat(6, budget: 100, archived: true), // archivada sin gasto: no
      ]);
      expect(rows.map((r) => (r.category.id, r.spent)), [
        (2, 9000),
        (1, 500),
        (5, 100),
        (3, 0),
      ]);
    });

    test('nivel: verde hasta 80 %, ámbar hasta 100 %, rojo si se pasa', () {
      expect(budgetLevel(7999, 10000), BudgetLevel.ok);
      expect(budgetLevel(8000, 10000), BudgetLevel.warning);
      expect(budgetLevel(10000, 10000), BudgetLevel.warning);
      expect(budgetLevel(10001, 10000), BudgetLevel.over);
    });
  });

  group('año', () {
    Txn t(
      int m,
      int cents, {
      TxnKind kind = TxnKind.expense,
      int category = 1,
      int year = 2026,
    }) => Txn(
      date: d(year, m, 10),
      kind: kind,
      nature: Nature.variable,
      categoryId: category,
      amountCents: cents,
      createdAt: DateTime(2026),
    );

    final txns = [
      t(9, 1500000, kind: TxnKind.income, category: 20),
      t(9, 1150000),
      t(10, 1500000, kind: TxnKind.income, category: 20),
      t(10, 1000000, category: 1),
      t(10, 231530, category: 2),
      t(3, 999999, year: 2025), // otro año
    ];

    test('totales, promedio entre meses con datos y mes más caro', () {
      final y = yearSummary(txns, 2026);
      expect(y.income, 3000000);
      expect(y.expense, 2381530);
      expect(y.savings, 618470);
      expect(y.savingsRate, closeTo(0.206, 0.001));
      expect(y.monthsWithData, 2);
      // Entre 2 meses, no entre 12.
      expect(y.averageMonthlyExpense, 1190765);
      expect(y.mostExpensiveMonth, 10);
      expect(y.firstMonthWithData, 9);
      expect(yearSummary(txns, 2024).firstMonthWithData, isNull);
      expect(y.expenseByCategory, {1: 2150000, 2: 231530});
      expect(y.hasData, isTrue);
      expect(yearSummary(txns, 2024).hasData, isFalse);
      expect(yearSummary(txns, 2024).averageMonthlyExpense, isNull);
      expect(yearSummary(txns, 2024).mostExpensiveMonth, isNull);
    });

    test('ahorro acumulado mes a mes', () {
      final y = yearSummary(txns, 2026);
      expect(y.cumulativeSavings(10), [0, 0, 0, 0, 0, 0, 0, 0, 350000, 618470]);
      expect(y.cumulativeSavings(0), isEmpty);
    });

    test('hasta qué mes se grafica', () {
      expect(lastMonthToChart(2025, today), 12);
      expect(lastMonthToChart(2026, today), 10);
      expect(lastMonthToChart(2027, today), 0);
    });

    test('las 7 categorías mayores y "Otras"', () {
      Category cat(int id) => Category(
        id: id,
        name: 'c$id',
        kind: TxnKind.expense,
        icon: 'more',
        color: 0,
      );
      final byCat = {for (var i = 1; i <= 10; i++) i: i * 100, 99: 50};
      final slices = topCategories(byCat, (id) => id == 99 ? null : cat(id));
      expect(slices.map((s) => (s.category?.id, s.cents)), [
        (10, 1000),
        (9, 900),
        (8, 800),
        (7, 700),
        (6, 600),
        (5, 500),
        (4, 400),
        (null, 300 + 200 + 100 + 50), // las demás y la desconocida
      ]);
      expect(topCategories({1: 100}, cat).map((s) => s.category?.id), [1]);
      expect(topCategories({}, cat), isEmpty);
    });
  });
}

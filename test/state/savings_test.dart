import 'dart:convert';

import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/backup.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/state/stats.dart';
import 'package:cuentas_claras/state/txn_filter.dart';
import 'package:cuentas_claras/ui/screens/month_view.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

Txn t(
  TxnKind kind,
  int cents, {
  int day = 10,
  int category = 1,
  int month = 10,
}) => Txn(
  date: d(2026, month, day),
  kind: kind,
  nature: Nature.variable,
  categoryId: category,
  amountCents: cents,
  createdAt: DateTime(2026),
);

void main() {
  // El ejemplo de la explicación: entran 30,000; se gastan 20,000; se
  // apartan 4,000 y luego se retiran 500.
  final month = [
    t(TxnKind.income, 3000000),
    t(TxnKind.expense, 2000000),
    t(TxnKind.saving, 400000, category: 30),
    t(TxnKind.withdrawal, 50000, category: 30),
  ];

  group('cálculos', () {
    test('apartados y retiros no son gasto ni ingreso', () {
      expect(sumByKind(month), (income: 3000000, expense: 2000000));
      final s = monthSummary(month, 2026, 10);
      expect(s.income, 3000000);
      expect(s.expense, 2000000);
      expect(s.saved, 400000);
      expect(s.withdrawn, 50000);
      expect(s.netSaved, 350000);
    });

    test('el % de ahorro no cambia; lo disponible sí', () {
      final s = monthSummary(month, 2026, 10);
      expect(s.balance, 1000000, reason: 'ahorro del mes = 30,000 − 20,000');
      expect(s.savingsRate, closeTo(1 / 3, 0.0001));
      expect(s.available, 650000, reason: '10,000 − 3,500 apartados');
      expect(s.expenseByCategory, {1: 2000000});
      expect(s.txnCount, 4);
    });

    test('efecto de cada tipo en lo disponible', () {
      expect(month.map((x) => x.signedCents), [
        3000000,
        -2000000,
        -400000,
        50000,
      ]);
      expect(groupByDay(month).single.netCents, 650000);
    });

    test('saldo apartado total y por categoría', () {
      expect(netSaved(month), 350000);
      final more = [...month, t(TxnKind.saving, 100000, category: 31)];
      expect(savedByCategory(more), {30: 350000, 31: 100000});
    });

    test(
      'el año suma apartados y la línea de ahorro usa ingresos − gastos',
      () {
        final y = yearSummary([
          ...month,
          t(TxnKind.saving, 200000, month: 9),
        ], 2026);
        expect(y.netSaved, 550000);
        expect(y.savings, 1000000);
        expect(y.cumulativeSavings(10).last, 1000000);
      },
    );

    test('el filtro "Ahorro" incluye retiros; "Gastos" no incluye ahorro', () {
      const saving = TxnFilter(kind: TxnKind.saving);
      expect(month.where(saving.matches).map((x) => x.kind), [
        TxnKind.saving,
        TxnKind.withdrawal,
      ]);
      const expense = TxnFilter(kind: TxnKind.expense);
      expect(month.where(expense.matches), hasLength(1));
    });

    test('la proyección resta los apartados fijos pendientes', () {
      expect(
        projectionText(
          (income: 1500000, expense: 21900, saving: 200000),
          388470,
          futureMonth: false,
        ),
        r'Faltan fijos: entran $15,000.00, salen $219.00 y apartas '
        r'$2,000.00. Al cerrar el mes quedarían $16,665.70.',
      );
      expect(
        projectionText(
          (income: 0, expense: 0, saving: 200000),
          100000,
          futureMonth: true,
        ),
        r'Fijos del mes: apartas $2,000.00. Al cerrar el mes quedarían '
        r'-$1,000.00.',
      );
    });
  });

  group('con base de datos', () {
    late DateTime now;
    late AppState s;

    setUp(() async {
      now = DateTime(2026, 10, 19, 10);
      s = await openTestState(clock: () => now);
    });
    tearDown(() => s.repo.close());

    int ahorro() => categoryId(s, 'Ahorro');

    test('hay una categoría de ahorro y los retiros usan esas', () {
      expect(s.categoriesFor(TxnKind.saving).single.name, 'Ahorro');
      expect(s.categoriesFor(TxnKind.withdrawal).single.id, ahorro());
      expect(
        s.categoriesFor(TxnKind.expense).any((c) => c.id == ahorro()),
        isFalse,
      );
    });

    test('apartado fijo quincenal: se registra solo y baja lo disponible', () {
      return () async {
        final n = await s.createRecurringFromTxn(
          Txn(
            date: d(2026, 10, 15),
            kind: TxnKind.saving,
            nature: Nature.fixed,
            categoryId: ahorro(),
            amountCents: 200000,
            createdAt: s.clock(),
          ),
          frequency: Frequency.biweekly,
          name: 'Ahorro quincenal',
        );
        expect(n, 1, reason: 'el del 15 de octubre');
        expect(s.txns.single.kind, TxnKind.saving);
        expect(s.savedBalance, 200000);
        expect(fixedMonthlyTotals(s.recurring, s.today).saving, 400000);
        expect(pendingFixedInMonth(s.recurring, s.today, 2026, 10), (
          income: 0,
          expense: 0,
          saving: 200000,
        ));

        now = DateTime(2026, 10, 31, 9);
        await s.onResumed();
        expect(s.savedBalance, 400000);
        final october = monthSummary(s.txns, 2026, 10);
        expect(october.expense, 0, reason: 'apartar no es gastar');
        expect(october.available, -400000);
      }();
    });

    test('el CSV marca apartados y retiros sin monto con signo', () async {
      await s.saveTxn(
        Txn(
          date: d(2026, 10, 15),
          kind: TxnKind.saving,
          nature: Nature.fixed,
          categoryId: ahorro(),
          amountCents: 200000,
          createdAt: s.clock(),
        ),
      );
      await s.saveTxn(
        Txn(
          date: d(2026, 10, 18),
          kind: TxnKind.withdrawal,
          nature: Nature.oneTime,
          categoryId: ahorro(),
          amountCents: 50000,
          createdAt: s.clock(),
        ),
      );
      final lines = CsvExport.build(
        txns: s.txns,
        debtMoves: s.debtMoves,
        categories: s.categories,
        recurring: s.recurring,
        debts: s.debts,
      ).split('\r\n');
      expect(lines, contains('2026-10-15,Apartado,Fijo,Ahorro,,,2000.00,,,,'));
      expect(
        lines,
        contains('2026-10-18,Retiro de ahorro,Único,Ahorro,,,500.00,,,,'),
      );
    });

    test('restaurar un respaldo de antes de los apartados deja "Ahorro"', () {
      return () async {
        final snap = await s.repo.exportSnapshot();
        snap['categories'] = [
          for (final r in snap['categories']! as List<Object?>)
            if ((r! as Map)['kind'] != 'saving') r,
        ];
        snap['db_version'] = 2;
        await Backup.restoreFromJsonBytes(
          s.repo,
          utf8.encode(jsonEncode(snap)),
        );
        await s.reload();
        expect(s.categoriesFor(TxnKind.saving).single.name, 'Ahorro');
      }();
    });
  });
}

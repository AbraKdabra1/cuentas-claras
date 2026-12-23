import 'package:cuentas_claras/core/money.dart';
import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/stats.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

/// Fase 26 (CLAUDE.md §5w): los dos arreglos de cálculo y el formato corto.
void main() {
  test('los montos cerrados van sin .00; los demás, completos', () {
    expect(formatMoneyShort(125000), r'$1,250');
    expect(formatMoneyShort(125050), r'$1,250.50');
    expect(formatMoneyShort(0), r'$0');
    expect(formatMoneyShort(-20000), r'-$200');
    expect(formatMoneyShort(1500000, signed: true), r'+$15,000');
    expect(formatMoneyShort(-6550, signed: true), r'-$65.50');
  });

  group('la proyección del mes no suma dos veces el sueldo', () {
    Recurring salary({required bool manual}) => Recurring(
      id: 1,
      name: 'Sueldo',
      kind: TxnKind.income,
      categoryId: 1,
      amountCents: 1500000,
      frequency: Frequency.biweekly,
      day: 15,
      startDate: d(2026, 10, 15),
      manual: manual,
    );
    int pendingIncome(DateTime today, {int month = 10}) =>
        pendingFixedInMonth([salary(manual: true)], today, 2026, month).income;

    test('el cobro del 15 ya no está pendiente el 19; el del 31, sí', () {
      expect(pendingIncome(d(2026, 10, 19)), 1500000);
    });

    test('antes del 15 faltan los dos; el mismo día 31, ninguno', () {
      expect(pendingIncome(d(2026, 10, 14)), 3000000);
      expect(pendingIncome(d(2026, 10, 31)), 0);
    });

    test('un mes futuro cuenta completo', () {
      expect(pendingIncome(d(2026, 10, 19), month: 11), 3000000);
    });

    test(
      'con un cobro registrado el 15, el mes cierra con dos sueldos',
      () async {
        final s = await openTestState();
        addTearDown(s.repo.close);
        await s.saveRecurring(
          Recurring(
            name: 'Sueldo',
            kind: TxnKind.income,
            categoryId: categoryId(s, 'Sueldo'),
            amountCents: 1500000,
            frequency: Frequency.biweekly,
            day: 15,
            startDate: d(2026, 10, 15),
            manual: true,
          ),
        );
        await s.registerPayday(cents: 1500000, date: d(2026, 10, 15));
        final pending = pendingFixedInMonth(s.recurring, s.today, 2026, 10);
        final month = monthSummary(s.txns, 2026, 10);
        expect(month.available + pending.income, 3000000);
      },
    );
  });

  test(
    'la barra de una principal solo cuenta lo que tiene presupuesto',
    () async {
      final s = await openTestState();
      addTearDown(s.repo.close);
      Category cat(String name) =>
          s.categories.firstWhere((c) => c.name == name);
      await s.saveCategory(cat('Despensa').copyWith(budgetCents: () => 200000));
      for (final (name, cents) in [('Renta', 850000), ('Despensa', 124530)]) {
        await s.saveTxn(
          txn(s, date: d(2026, 10, 16), cents: cents, category: name),
        );
      }
      CategoryGroupSpend hogar() => categoryGroupSpending(
        monthSummary(s.txns, 2026, 10),
        s.categories,
      ).firstWhere((g) => g.category.name == 'Hogar');
      expect(hogar().spent, 974530);
      expect(hogar().budget, 200000);
      expect(hogar().budgetedSpent, 124530, reason: 'la renta no tiene tope');

      // Una archivada tampoco: su presupuesto ya no suma.
      await s.saveCategory(cat('Luz').copyWith(budgetCents: () => 50000));
      await s.saveTxn(
        txn(s, date: d(2026, 10, 17), cents: 60000, category: 'Luz'),
      );
      expect((hogar().budget, hogar().budgetedSpent), (250000, 184530));
      await s.saveCategory(cat('Luz').copyWith(archived: true));
      expect((hogar().budget, hogar().budgetedSpent), (200000, 124530));
    },
  );
}

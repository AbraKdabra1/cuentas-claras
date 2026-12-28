import 'dart:convert';

import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/state/debts.dart';
import 'package:cuentas_claras/state/plans.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

/// Fase 33 (CLAUDE.md §5ac): compras a meses desde la captura y el crédito de
/// Mercado Libre, que solo cuenta si se usa.

Future<Debt> seedMercado(AppState s, {int? limit = 1000000}) async {
  final id = await s.saveDebt(
    Debt(
      name: 'Mercado Libre',
      type: DebtType.store,
      openingCents: 0,
      openingDate: s.today,
      limitCents: limit,
    ),
  );
  return s.debtById(id)!;
}

Future<Debt> seedCard(AppState s, {int cutDay = 12}) async {
  final id = await s.saveDebt(
    Debt(
      name: 'BBVA Azul',
      type: DebtType.card,
      openingCents: 0,
      openingDate: s.today,
      cutDay: cutDay,
    ),
    lastStatement: (due: d(2026, 11, 3), realCents: 0),
  );
  return s.debtById(id)!;
}

Plan buy(
  AppState s,
  Debt credit, {
  String name = 'Celular',
  required DateTime on,
  int total = 600000,
  int count = 6,
  Frequency frequency = Frequency.monthly,
}) {
  final store = credit.type == DebtType.store;
  return Plan(
    debtId: credit.id!,
    name: name,
    categoryId: categoryId(s, 'Otros'),
    purchaseDate: on,
    totalCents: total,
    installments: count,
    frequency: store ? frequency : null,
    firstDate: store ? suggestedFirstInstallment(on, frequency) : null,
    createdAt: s.clock(),
  );
}

void main() {
  group('crédito de Mercado Libre', () {
    test('sin usarlo no es deuda ni entra al plan de deudas', () async {
      final s = await openTestState();
      final ml = await seedMercado(s);
      final status = s.statusOf(ml);
      expect(status.balanceCents, 0);
      expect(status.availableCents, 1000000);
      expect(debtProgressText(status), r'No debes nada · disponible $10,000');
      expect(s.totalDebts, 0);
      expect(s.payoff().isEmpty, isTrue);
      expect(
        debtProgressText(s.statusOf(await seedMercado(s, limit: null))),
        'No debes nada',
      );
      await s.repo.close();
    });

    test('una compra a meses ocupa el crédito y se paga sola', () async {
      var now = testNow();
      final s = await openTestState(clock: () => now);
      await s.saveAccount(
        Account(
          name: 'BBVA débito',
          type: AccountType.debit,
          openingCents: 1000000,
          openingDate: s.today,
        ),
      );
      final ml = await seedMercado(s);
      final plan = buy(s, ml, on: s.today, total: 300000);
      expect(
        newPlanText(s.previewPlan(plan), s.today),
        r'6 mensualidades de $500 · la primera el 19 nov',
      );
      expect(await s.addPlan(plan), 0);
      expect(s.txns, isEmpty, reason: 'la compra completa no es gasto');
      var status = s.statusOf(ml);
      expect(status.balanceCents, 300000);
      expect(status.availableCents, 700000);
      expect(
        debtProgressText(status),
        'Faltan 6 pagos · termina en abril 2027',
      );
      expect(s.totalDebts, 300000);

      now = DateTime(2026, 11, 19, 9);
      await s.onResumed();
      final paid = s.txns.single;
      expect(
        (paid.note, paid.amountCents, s.accountById(paid.accountId)?.name),
        ('Celular (1 de 6)', 50000, 'BBVA débito'),
      );
      status = s.statusOf(ml);
      expect(status.balanceCents, 250000);
      expect(status.availableCents, 750000, reason: 'cada pago lo libera');
      await s.repo.close();
    });

    test('el aviso de un día antes dice mensualidad, no abono', () async {
      final s = await openTestState();
      final ml = await seedMercado(s);
      await s.addPlan(buy(s, ml, on: d(2026, 10, 1), total: 300000));
      expect(
        s.pendingReminders.map((r) => r.title),
        contains(r'Mañana se cobra mensualidad de Celular: $500'),
      );
      await s.repo.close();
    });
  });

  group('compra que ya se venía pagando', () {
    test('solo cuenta lo que falta y sigue sola', () async {
      var now = testNow();
      final s = await openTestState(clock: () => now);
      final ml = await seedMercado(s);
      final plan = buy(s, ml, on: d(2026, 7, 10), total: 600000, count: 12);
      final all = s.previewPlan(plan);
      // 10 ago, 10 sep y 10 oct.
      expect(elapsedInstallments(all, s.today), 3);
      final rest = plan.withPrior(3);
      expect(
        newPlanText(s.previewPlan(rest), s.today),
        r'Faltan 9 de 12 mensualidades de $500 · la siguiente el 10 nov',
      );
      expect(await s.addPlan(rest), 0);
      expect(s.txns, isEmpty);
      final status = s.statusOf(ml);
      expect(status.balanceCents, 450000);
      expect(status.paymentsLeft, 9);
      expect(s.schedulesOf(ml.id!).single.countText, '3 de 12');

      now = DateTime(2026, 11, 10, 9);
      await s.onResumed();
      expect(s.txns.single.note, 'Celular (4 de 12)');
      expect(s.statusOf(ml).balanceCents, 400000);
      await s.repo.close();
    });

    test('con tarjeta: a su corte solo entran las que faltan', () async {
      final s = await openTestState();
      final card = await seedCard(s);
      // Cortes del 12 ago, 12 sep y 12 oct ya pasados.
      final plan = buy(s, card, on: d(2026, 8, 1), total: 1200000, count: 12);
      expect(elapsedInstallments(s.previewPlan(plan), s.today), 3);
      expect(
        newPlanText(s.previewPlan(plan.withPrior(3)), s.today),
        r'Faltan 9 de 12 mensualidades de $1,000 · la siguiente en el corte '
        'del 12 nov',
      );
      await s.addPlan(plan.withPrior(3));
      expect(s.txns, isEmpty);
      expect(s.cardStatusOf(card).open!.estimate, 100000);
      expect(s.statusOf(card).balanceCents, 900000);
      await s.repo.close();
    });

    test('la de hoy no cuenta como pasada', () async {
      final s = await openTestState();
      final card = await seedCard(s, cutDay: 19);
      final plan = buy(s, card, on: s.today);
      expect(elapsedInstallments(s.previewPlan(plan), s.today), 0);
      expect(await s.addPlan(plan), 1);
      await s.repo.close();
    });
  });

  test('cambiar a meses un gasto de contado lo reemplaza', () async {
    final s = await openTestState();
    final card = await seedCard(s);
    await s.saveTxn(
      txn(s, date: s.today, cents: 600000, category: 'Otros', note: 'Celular'),
    );
    final old = s.txns.single;
    await s.addPlan(buy(s, card, on: s.today), replacing: old);
    expect(s.txns, isEmpty);
    expect(s.plans.single.totalCents, 600000);
    await s.repo.close();
  });

  test('se sugiere el crédito y la frecuencia de la última compra', () async {
    var now = testNow();
    final s = await openTestState(clock: () => now);
    expect(s.usualCredit, isNull);
    final card = await seedCard(s);
    final ml = await seedMercado(s);
    expect(s.usualCredit!.id, card.id, reason: 'la primera que haya');
    expect(s.storeFrequencyOf(ml.id!), Frequency.monthly);
    await s.addPlan(buy(s, ml, on: s.today, frequency: Frequency.weekly));
    expect(s.usualCredit!.id, ml.id);
    expect(s.storeFrequencyOf(ml.id!), Frequency.weekly);
    now = now.add(const Duration(minutes: 1));
    await s.addPlan(buy(s, card, on: s.today));
    expect(s.usualCredit!.id, card.id);
    await s.repo.close();
  });

  test('el respaldo guarda lo ya pagado; uno v12 se restaura igual', () async {
    final s = await openTestState();
    final ml = await seedMercado(s);
    await s.addPlan(buy(s, ml, on: d(2026, 7, 10), count: 12).withPrior(3));
    final snap = await s.repo.exportSnapshot();
    final other = await openTestState();
    await other.restoreBackup(utf8.encode(jsonEncode(snap)));
    expect((other.plans.single.generated, other.plans.single.prior), (3, 3));
    expect(other.debts.single.limitCents, 1000000);
    expect(other.totalDebts, 450000);

    final row = Map<String, Object?>.of(
      (snap['plans']! as List).single as Map<String, Object?>,
    )..remove('prior');
    final old = Map<String, Object?>.of(snap)
      ..['plans'] = [row]
      ..['db_version'] = 12;
    await other.restoreBackup(utf8.encode(jsonEncode(old)));
    expect((other.plans.single.generated, other.plans.single.prior), (3, 0));
    await s.repo.close();
    await other.repo.close();
  });
}

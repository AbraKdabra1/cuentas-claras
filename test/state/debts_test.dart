import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/backup.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/data/repository.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/state/debts.dart';
import 'package:cuentas_claras/state/stats.dart';
import 'package:cuentas_claras/state/txn_filter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/test_state.dart';

void main() {
  group('cálculos', () {
    test('mensualidad de MSI redondeada hacia arriba', () {
      expect(msiInstallment(1200000, 12), 100000);
      expect(msiInstallment(1000000, 3), 333334);
    });

    test('pagos necesarios', () {
      expect(paymentsNeeded(1000, 300), 4);
      expect(paymentsNeeded(900, 300), 3);
      expect(paymentsNeeded(0, 300), 0);
      expect(paymentsNeeded(-5, 300), 0);
    });

    test('n-ésimo pago', () {
      final s = d(2026, 11, 5);
      expect(nthOccurrence(Frequency.monthly, 5, s, null, s, 1), s);
      expect(nthOccurrence(Frequency.monthly, 5, s, null, s, 3), d(2027, 1, 5));
      expect(
        nthOccurrence(Frequency.monthly, 5, s, d(2026, 12, 31), s, 3),
        isNull,
      );
    });
  });

  group('saldos', () {
    late DateTime now;
    late AppState s;

    setUp(() async {
      now = DateTime(2026, 10, 19, 10);
      s = await openTestState(clock: () => now);
    });
    tearDown(() => s.repo.close());

    Future<Debt> create(
      DebtType type,
      int cents, {
      String name = 'X',
      int? limit,
      DebtPlan? plan,
    }) async {
      final id = await s.saveDebt(
        Debt(
          name: name,
          type: type,
          openingCents: cents,
          openingDate: s.today,
          limitCents: limit,
        ),
        plan: plan,
      );
      return s.debtById(id)!;
    }

    DebtStatus status(Debt debt) => s.statusOf(s.debtById(debt.id!)!);
    int octoberExpense() => sumByKind(txnsInMonth(s.txns, 2026, 10)).expense;

    test('préstamo: un abono baja el saldo y cuenta como gasto', () async {
      final moto = await create(DebtType.loan, 2400000, name: 'Moto');
      await s.addDebtPayment(
        moto,
        cents: 200000,
        date: s.today,
        countsAsExpense: true,
      );
      expect(status(moto).balanceCents, 2200000);
      expect(octoberExpense(), 200000);
      final t = s.txns.single;
      expect(t.debtId, moto.id);
      expect(t.categoryId, categoryId(s, 'Deudas y tarjetas'));
      expect(t.note, 'Pago de Moto');
      expect(status(moto).paymentsMade, 1);
      expect(debtProgressText(status(moto)), 'Pagado 8 %');
    });

    test('persona: pago sin gasto y préstamo adicional', () async {
      final tio = await create(DebtType.person, 500000, name: 'Tío Juan');
      await s.addDebtPayment(
        tio,
        cents: 100000,
        date: s.today,
        countsAsExpense: false,
      );
      await s.addDebtCharge(tio, cents: 30000, date: s.today);
      final st = status(tio);
      expect(st.balanceCents, 430000);
      expect(st.paidCents, 100000);
      expect(st.chargedCents, 30000);
      expect(st.paymentsMade, 1);
      expect(s.txns, isEmpty, reason: 'nada de esto es gasto');
      expect(st.history.map((e) => e.effectCents), [30000, -100000]);
    });

    test('tarjeta: compra sube y cuenta como gasto; pago baja y no', () async {
      final card = await create(
        DebtType.card,
        300000,
        name: 'BBVA',
        limit: 2000000,
      );
      await s.saveTxn(
        txn(
          s,
          date: s.today,
          cents: 120000,
          category: 'Súper y despensa',
        ).copyWith(debtId: () => card.id),
      );
      expect(status(card).balanceCents, 420000);
      expect(octoberExpense(), 120000);
      expect(debtProgressText(status(card)), 'Usado 21 % de tu límite');

      // En tarjeta el pago nunca es gasto, aunque se pida.
      await s.addDebtPayment(
        card,
        cents: 420000,
        date: s.today,
        countsAsExpense: true,
      );
      expect(status(card).balanceCents, 0);
      expect(status(card).isPaidOff, isTrue);
      expect(octoberExpense(), 120000, reason: 'pagar la tarjeta no es gasto');
      expect(s.debtMoves.single.kind, DebtMoveKind.payment);
    });

    test('actualizar saldo crea un ajuste por la diferencia', () async {
      final card = await create(DebtType.card, 300000);
      expect(await s.adjustDebtBalance(card, 350000, date: s.today), 50000);
      expect(status(card).balanceCents, 350000);
      expect(await s.adjustDebtBalance(card, 350000, date: s.today), 0);
      expect(s.debtMoves, hasLength(1));
      expect(await s.adjustDebtBalance(card, 100000, date: s.today), -250000);
      expect(status(card).balanceCents, 100000);
    });

    test('solo cuenta lo fechado desde el saldo inicial', () async {
      final moto = await create(DebtType.loan, 1000000);
      await s.saveTxn(
        txn(
          s,
          date: d(2026, 10, 18),
          cents: 50000,
          category: 'Deudas y tarjetas',
        ).copyWith(debtId: () => moto.id),
      );
      expect(status(moto).balanceCents, 1000000);
      expect(status(moto).history, isEmpty);
    });

    test('MSI con fijo ligado: cada pago generado baja el saldo', () async {
      final tv = await create(
        DebtType.msi,
        1000000,
        name: 'Pantalla',
        plan: (
          amountCents: msiInstallment(1000000, 3),
          frequency: Frequency.monthly,
          firstPayment: d(2026, 11, 5),
          payments: 3,
        ),
      );
      final plan = s.recurring.single;
      expect(plan.name, 'Pago de Pantalla');
      expect(plan.debtId, tv.id);
      expect(plan.amountCents, 333334);
      expect(plan.endDate, d(2027, 1, 5));
      expect(plan.categoryId, categoryId(s, 'Deudas y tarjetas'));

      var st = status(tv);
      expect(st.plan?.id, plan.id);
      expect(st.paymentsLeft, 3);
      expect(st.nextPaymentDate, d(2026, 11, 5));
      expect(st.estimatedEnd, d(2027, 1, 5));
      expect(debtProgressText(st), 'Faltan 3 pagos · termina en enero 2027');

      now = DateTime(2026, 11, 5, 9);
      await s.onResumed();
      st = status(tv);
      expect(st.balanceCents, 1000000 - 333334);
      expect(st.paymentsLeft, 2);
      expect(s.txns.single.debtId, tv.id);

      now = DateTime(2027, 2, 1, 9);
      await s.onResumed();
      st = status(tv);
      expect(s.txns, hasLength(3), reason: 'el fijo termina en el último pago');
      expect(st.isPaidOff, isTrue);
      expect(st.paymentsLeft, 0);
      expect(
        debtProgressText(st),
        '¡Ya la cubriste! Puedes marcarla como liquidada',
      );

      await s.setDebtClosed(tv, true);
      expect(debtProgressText(status(tv)), 'Liquidada');
    });

    test('liquidar pausa el fijo ligado; borrar desliga sin borrar', () async {
      final moto = await create(
        DebtType.loan,
        2400000,
        plan: (
          amountCents: 200000,
          frequency: Frequency.monthly,
          firstPayment: s.today,
          payments: 12,
        ),
      );
      expect(s.txns.single.debtId, moto.id, reason: 'el pago de hoy');
      expect(status(moto).balanceCents, 2200000);
      expect(status(moto).paymentsLeft, 11);
      await s.addDebtPayment(
        moto,
        cents: 1000,
        date: s.today,
        countsAsExpense: false,
      );

      await s.setDebtClosed(moto, true);
      expect(s.recurring.single.active, isFalse);

      await s.deleteDebt(moto);
      expect(s.debts, isEmpty);
      expect(s.debtMoves, isEmpty);
      expect(s.txns.single.debtId, isNull);
      expect(s.recurring.single.debtId, isNull);
    });

    test('total adeudado suma solo las abiertas con saldo', () async {
      final a = await create(DebtType.loan, 100000);
      await create(DebtType.person, 50000);
      final c = await create(DebtType.card, 0);
      await s.adjustDebtBalance(c, -2000, date: s.today); // saldo a favor
      await s.setDebtClosed(a, true);
      expect(totalOwed(s.debts.map(s.statusOf)), 50000);
    });

    test('el respaldo incluye deudas y sus movimientos', () async {
      final card = await create(DebtType.card, 300000, limit: 2000000);
      await s.addDebtPayment(
        card,
        cents: 50000,
        date: s.today,
        countsAsExpense: false,
      );
      await s.saveTxn(
        txn(
          s,
          date: s.today,
          cents: 12000,
          category: 'Comida fuera',
        ).copyWith(debtId: () => card.id),
      );
      final bytes = await Backup.toJsonBytes(s.repo);

      final other = await Repository.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      addTearDown(other.close);
      await Backup.restoreFromJsonBytes(other, bytes);
      final debts = await other.getDebts();
      expect(debts.single.limitCents, 2000000);
      final restored = debtStatus(
        debts.single,
        txns: await other.getAllTxns(),
        moves: await other.getDebtMoves(),
        recurring: await other.getRecurring(),
        today: s.today,
      );
      expect(restored.balanceCents, 300000 - 50000 + 12000);
    });

    test('un respaldo de la v1 (sin deudas) se restaura', () async {
      final snap = await s.repo.exportSnapshot();
      snap
        ..remove('debts')
        ..remove('debt_moves')
        ..['db_version'] = 1;
      await s.repo.restoreSnapshot(snap);
      await s.reload();
      expect(s.debts, isEmpty);
      expect(s.categories, isNotEmpty);
    });
  });
}

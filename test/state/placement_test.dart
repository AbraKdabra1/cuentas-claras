import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/state/placement.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

Future<Account> addAccount(
  AppState s,
  String name,
  AccountType type, {
  int cents = 0,
}) async {
  final id = await s.saveAccount(
    Account(
      name: name,
      type: type,
      openingCents: cents,
      openingDate: d(2026, 9, 1),
    ),
  );
  return s.accountById(id)!;
}

Future<Recurring> addFixed(
  AppState s,
  String name,
  int cents,
  DateTime start, {
  Frequency frequency = Frequency.monthly,
  TxnKind kind = TxnKind.expense,
  int? accountId,
  int? toAccountId,
  int? debtId,
}) async {
  await s.saveRecurring(
    Recurring(
      name: name,
      kind: kind,
      categoryId: categoryId(
        s,
        kind == TxnKind.saving
            ? 'Ahorro'
            : kind == TxnKind.income
            ? 'Sueldo'
            : 'Renta',
      ),
      amountCents: cents,
      frequency: frequency,
      day: start.day,
      startDate: start,
      accountId: accountId,
      toAccountId: toAccountId,
      debtId: debtId,
      manual: kind == TxnKind.income,
    ),
  );
  return s.recurring.firstWhere((r) => r.name == name);
}

/// Tarjeta con corte el 12 y su último estado de cuenta (límite 3 nov).
Future<Debt> addCard(AppState s, {int realCents = 185000}) async {
  final id = await s.saveDebt(
    Debt(
      name: 'BBVA Azul',
      type: DebtType.card,
      openingCents: 0,
      openingDate: s.today,
      cutDay: 12,
    ),
    lastStatement: (due: d(2026, 11, 3), realCents: realCents),
  );
  return s.debtById(id)!;
}

/// "Lugar: total" en orden.
List<String> places(Placement p) => [
  for (final g in p.groups) '${g.account?.name}: ${g.total}',
];

PlacedItem itemOf(Placement p, String name) =>
    p.groups.expand((g) => g.items).firstWhere((i) => i.name == name);

/// Fase 39 (CLAUDE.md §5ai). Hoy: lun 19 oct 2026; quincena 15–30 oct.
void main() {
  late AppState s;
  setUp(() async => s = await openTestState());
  tearDown(() => s.repo.close());

  group('reparto', () {
    test('cada fijo va a su lugar, con la parte de la quincena; lo que no '
        'dice, a la principal', () async {
      final bbva = await addAccount(s, 'BBVA', AccountType.debit);
      final cash = await addAccount(s, 'Efectivo', AccountType.cash);
      final nu = await addAccount(s, 'Nu', AccountType.debit);
      final caja = await addAccount(s, 'Caja', AccountType.savings);
      await addFixed(s, 'Renta', 500000, d(2026, 11, 1), accountId: cash.id);
      await addFixed(s, 'Internet', 50000, d(2026, 10, 25));
      await addFixed(s, 'Gym', 40000, d(2026, 10, 28), accountId: nu.id);
      await addFixed(
        s,
        'Ahorro quincenal',
        100000,
        d(2026, 10, 30),
        frequency: Frequency.biweekly,
        kind: TxnKind.saving,
        toAccountId: caja.id,
      );
      final p = s.placementOf(s.quincena);
      expect(places(p), [
        'BBVA: 25000',
        'Efectivo: 250000',
        'Nu: 20000',
        'Caja: 100000',
      ]);
      expect(p.groups.first.home, isTrue);
      expect(p.groups.first.account!.id, bbva.id);
      expect(p.groups.last.onlySavings, isTrue);
      expect(p.total, 395000);
      expect(p.pending, 395000);
      // Lo mismo que pide Fijos.
      expect(p.total, s.planFor(s.quincena).needed);
      expect(
        placementSummaryText(p),
        r'BBVA $250 · Efectivo $2,500 · Nu $200 · Caja $1,000',
      );
    });

    test(
      'sin cuentas de ahorro, lo apartado va aparte de los gastos',
      () async {
        await addAccount(s, 'BBVA', AccountType.debit);
        await addFixed(s, 'Internet', 50000, d(2026, 10, 25));
        await addFixed(
          s,
          'Ahorro',
          100000,
          d(2026, 10, 30),
          frequency: Frequency.biweekly,
          kind: TxnKind.saving,
        );
        expect(places(s.placementOf(s.quincena)), [
          'BBVA: 25000',
          'null: 100000',
        ]);
      },
    );

    test('donde le pagan va primero, aunque no sea la principal', () async {
      await addAccount(s, 'BBVA', AccountType.debit);
      final nomina = await addAccount(s, 'Nómina', AccountType.debit);
      await addFixed(
        s,
        'Sueldo',
        1000000,
        d(2026, 10, 15),
        frequency: Frequency.biweekly,
        kind: TxnKind.income,
        accountId: nomina.id,
      );
      await addFixed(s, 'Internet', 50000, d(2026, 10, 25));
      await addFixed(s, 'Luz', 60000, d(2026, 10, 26), accountId: nomina.id);
      final p = s.placementOf(s.quincena);
      expect(places(p), ['Nómina: 30000', 'BBVA: 25000']);
      expect(p.groups.first.home, isTrue);
      expect(p.groups.last.home, isFalse);
    });

    test('una cuenta archivada ya no cuenta: pasa a la principal', () async {
      await addAccount(s, 'BBVA', AccountType.debit);
      final nu = await addAccount(s, 'Nu', AccountType.debit);
      await addFixed(s, 'Gym', 40000, d(2026, 10, 28), accountId: nu.id);
      final card = await addCard(s);
      await s.setCardAccount(card, nu.id);
      await s.addPlan(
        Plan(
          debtId: await s.saveDebt(
            Debt(
              name: 'Coppel',
              type: DebtType.store,
              openingCents: 0,
              openingDate: s.today,
            ),
          ),
          name: 'Silla',
          categoryId: categoryId(s, 'Renta'),
          purchaseDate: s.today,
          totalCents: 60000,
          installments: 3,
          frequency: Frequency.monthly,
          firstDate: d(2026, 10, 29),
          accountId: nu.id,
          createdAt: s.clock(),
        ),
      );
      await s.deleteOrArchiveAccount(nu);
      expect(s.recurring.single.accountId, isNull);
      expect(s.debtById(card.id!)!.accountId, isNull);
      expect(s.plans.single.accountId, isNull);
      expect(places(s.placementOf(s.quincena)), ['BBVA: 40000']);
    });
  });

  group('palomitas', () {
    test('marcar un lugar palomea sus pagos, los mismos de Fijos', () async {
      await addAccount(s, 'BBVA', AccountType.debit);
      final cash = await addAccount(s, 'Efectivo', AccountType.cash);
      await addFixed(s, 'Renta', 500000, d(2026, 11, 1), accountId: cash.id);
      await addFixed(s, 'Agua', 20000, d(2026, 10, 29), accountId: cash.id);
      await addFixed(s, 'Internet', 50000, d(2026, 10, 25));
      final q = s.quincena;
      final before = s.txns.length;

      await s.markSeparated(s.placementOf(q).groups.last.items, q);
      var p = s.placementOf(q);
      expect(p.groups.last.done, isTrue);
      expect(p.separated, 260000);
      expect(p.pending, 25000);
      expect(s.planFor(q).setAside, 260000);
      expect(s.txns.length, before, reason: 'solo es un registro');

      await s.toggleSeparated(itemOf(p, 'Agua'), q);
      p = s.placementOf(q);
      expect(p.groups.last.pending, 10000);
      expect(s.planFor(q).setAside, 250000);

      // Otro monto anotado en Fijos: es lo que se separó.
      final water = s
          .planFor(q)
          .items
          .firstWhere((i) => i.recurring.name == 'Agua');
      await s.setSetAside(water, q, true, cents: 15000);
      expect(s.placementOf(q).groups.last.total, 265000);
      expect(s.placementOf(q).groups.last.done, isTrue);
    });

    test(
      'un estado de cuenta se palomea; si sube, falta la diferencia',
      () async {
        final bbva = await addAccount(s, 'BBVA', AccountType.debit);
        final nu = await addAccount(s, 'Nu', AccountType.debit);
        final card = await addCard(s);
        // Se paga el 3 de noviembre: es de la quincena del 31 de octubre.
        expect(s.placementOf(s.quincena).isEmpty, isTrue);
        s.shiftQuincena(1);
        final q = s.quincena;
        expect(places(s.placementOf(q)), ['BBVA: 185000']);

        await s.setCardAccount(card, nu.id);
        expect(places(s.placementOf(q)), ['Nu: 185000']);
        await s.setCardAccount(s.debtById(card.id!)!, bbva.id);

        await s.toggleSeparated(itemOf(s.placementOf(q), 'BBVA Azul'), q);
        expect(s.placementOf(q).pending, 0);

        final cycle = s.cardStatusOf(card).statement!.cycle;
        await s.saveCardCycle(cycle.copyWith(realCents: () => 200000));
        expect(s.placementOf(q).pending, 15000);
        await s.toggleSeparated(itemOf(s.placementOf(q), 'BBVA Azul'), q);
        expect(s.placementOf(q).pending, 0);
        await s.toggleSeparated(itemOf(s.placementOf(q), 'BBVA Azul'), q);
        expect(s.placementOf(q).pending, 200000);

        // Pagado: ya no hay nada que separar.
        await s.addDebtPayment(
          card,
          cents: 200000,
          date: s.today,
          countsAsExpense: false,
          accountId: bbva.id,
        );
        expect(s.placementOf(q).isEmpty, isTrue);
      },
    );

    test(
      'los abonos de tienda que caen en la quincena, con su cuenta',
      () async {
        await addAccount(s, 'BBVA', AccountType.debit);
        final cash = await addAccount(s, 'Efectivo', AccountType.cash);
        final store = await s.saveDebt(
          Debt(
            name: 'Coppel',
            type: DebtType.store,
            openingCents: 0,
            openingDate: s.today,
          ),
        );
        await s.addPlan(
          Plan(
            debtId: store,
            name: 'Silla',
            categoryId: categoryId(s, 'Renta'),
            purchaseDate: s.today,
            totalCents: 150000,
            installments: 10,
            frequency: Frequency.weekly,
            firstDate: d(2026, 10, 22),
            createdAt: s.clock(),
          ),
        );
        await s.setPlanAccount(s.plans.single, cash.id);
        final q = s.quincena;
        final p = s.placementOf(q);
        // 22 y 29 de octubre.
        expect(places(p), ['Efectivo: 30000']);
        expect(itemOf(p, 'Silla').count, 2);

        await s.toggleSeparated(itemOf(p, 'Silla'), q);
        expect(s.placementOf(q).pending, 0);
        // Es de esa quincena: la siguiente sigue sin separar.
        expect(s.placementOf(q.next).pending, 30000);
        await s.deletePlan(s.plans.single);
        expect(await s.repo.getPaymentMarks(), isEmpty);
      },
    );
  });

  group('tarjeta de crédito', () {
    test(
      'un fijo que se le carga se guarda en la cuenta con la que se paga',
      () async {
        await addAccount(s, 'BBVA', AccountType.debit);
        final nu = await addAccount(s, 'Nu', AccountType.debit);
        final card = await addCard(s, realCents: 0);
        final r = await addFixed(s, 'Netflix', 20000, d(2026, 10, 25));
        await s.setCardAccount(card, nu.id);
        await s.setRecurringSource(r, cardId: card.id);
        expect(s.recurring.single.debtId, card.id);
        expect(s.recurring.single.accountId, isNull);
        final p = s.placementOf(s.quincena);
        expect(places(p), ['Nu: 10000']);
        expect(itemOf(p, 'Netflix').card!.id, card.id);

        // De vuelta a una cuenta: ya no se carga a la tarjeta.
        await s.setRecurringSource(s.recurring.single, accountId: nu.id);
        expect(s.recurring.single.debtId, isNull);
        expect(s.recurring.single.accountId, nu.id);
      },
    );

    test('lo que abona a un préstamo lo sigue abonando', () async {
      final nu = await addAccount(s, 'Nu', AccountType.debit);
      final loan = await s.saveDebt(
        Debt(
          name: 'Moto',
          type: DebtType.loan,
          openingCents: 900000,
          openingDate: s.today,
        ),
      );
      final r = await addFixed(
        s,
        'Pago de Moto',
        100000,
        d(2026, 10, 25),
        debtId: loan,
      );
      await s.setRecurringSource(r, accountId: nu.id);
      expect(s.recurring.single.debtId, loan);
      expect(s.recurring.single.accountId, nu.id);
    });

    test('lo ya apartado con las palomitas no se pide otra vez con el estado '
        'de cuenta', () async {
      var now = DateTime(2026, 10, 1, 10);
      s = await openTestState(clock: () => now);
      await addAccount(s, 'BBVA', AccountType.debit);
      final id = await s.saveDebt(
        Debt(
          name: 'BBVA Azul',
          type: DebtType.card,
          openingCents: 0,
          openingDate: s.today,
          cutDay: 12,
        ),
        lastStatement: (due: d(2026, 10, 3), realCents: 0),
      );
      await addFixed(s, 'Netflix', 20000, d(2026, 10, 5), debtId: id);
      // La quincena del 30 de septiembre: aparta la mitad.
      final sep = s.quincena;
      await s.markSeparated(s.placementOf(sep).groups.single.items, sep);
      await s.saveTxn(
        txn(
          s,
          date: d(2026, 10, 2),
          cents: 50000,
          category: 'Restaurantes',
        ).copyWith(debtId: () => id),
      );

      // Ya cortó: $700, de los que $100 ya estaban apartados.
      now = DateTime(2026, 10, 31, 10);
      await s.onResumed();
      final item = itemOf(s.placementOf(s.quincena), 'BBVA Azul');
      expect(s.cardStatusOf(s.debts.single).statement!.pending, 70000);
      expect(item.already, 10000);
      expect(item.share, 60000);

      // Un pago parcial se toma primero de lo apartado.
      await s.addDebtPayment(
        s.debts.single,
        cents: 15000,
        date: s.today,
        countsAsExpense: false,
      );
      expect(itemOf(s.placementOf(s.quincena), 'BBVA Azul').share, 55000);
    });
  });

  group('la quincena que toca', () {
    test('si le pagan hasta 5 días antes, la siguiente', () async {
      var now = DateTime(2026, 10, 29, 10);
      s = await openTestState(clock: () => now);
      expect(s.quincena.key, '2026-10-1');
      await s.registerPayday(cents: 1000000, date: s.today);
      expect(s.payQuincena.key, '2026-10-2');
      expect(s.quincena.key, '2026-10-2');
      now = DateTime(2026, 11, 2, 10);
      expect(s.quincena.key, '2026-10-2');
    });

    test(
      'con 6 días o más, la actual; al cobrar vuelve a la que toca',
      () async {
        s = await openTestState(clock: () => DateTime(2026, 10, 25, 10));
        s.shiftQuincena(-2);
        await s.registerPayday(cents: 1000000, date: s.today);
        expect(s.quincena.key, '2026-10-1');
      },
    );

    test(
      'lo vencido y sin pagar sale en la que toca, no en las demás',
      () async {
        s = await openTestState(clock: () => DateTime(2026, 11, 16, 10));
        await addAccount(s, 'BBVA', AccountType.debit);
        await s.saveDebt(
          Debt(
            name: 'BBVA Azul',
            type: DebtType.card,
            openingCents: 0,
            openingDate: s.today,
            cutDay: 12,
          ),
          lastStatement: (due: d(2026, 11, 14), realCents: 90000),
        );
        expect(s.placementOf(s.quincena).pending, 90000);
        expect(s.placementOf(s.quincena.next).isEmpty, isTrue);
        // Una quincena que ya pasó solo muestra sus fijos.
        expect(s.placementOf(s.quincena.previous).isEmpty, isTrue);
      },
    );
  });

  group('datos', () {
    test('el respaldo lleva las palomitas y la cuenta de la tarjeta; uno v16 '
        'se restaura igual', () async {
      final bbva = await addAccount(s, 'BBVA', AccountType.debit);
      final card = await addCard(s);
      await s.setCardAccount(card, bbva.id);
      final q = s.quincena.next;
      await s.markSeparated(s.placementOf(q).groups.single.items, q);
      final snap = await s.repo.exportSnapshot();

      final other = await openTestState();
      addTearDown(other.repo.close);
      await other.repo.restoreSnapshot(snap);
      await other.reload();
      expect(other.placementOf(q).pending, 0);
      expect(other.debts.single.accountId, bbva.id);

      final old = {...snap, 'db_version': 16}..remove('payment_marks');
      old['debts'] = [
        for (final row in snap['debts']! as List)
          {...row as Map<String, Object?>}..remove('account_id'),
      ];
      await other.repo.restoreSnapshot(old);
      await other.reload();
      expect(other.placementOf(q).pending, 185000);
      expect(other.debts.single.accountId, isNull);
    });

    test('borrar la tarjeta o todo borra sus palomitas', () async {
      await addAccount(s, 'BBVA', AccountType.debit);
      final card = await addCard(s);
      final q = s.quincena.next;
      await s.markSeparated(s.placementOf(q).groups.single.items, q);
      expect(await s.repo.getPaymentMarks(), hasLength(1));
      await s.deleteDebt(card);
      expect(await s.repo.getPaymentMarks(), isEmpty);

      await addCard(s);
      await s.markSeparated(s.placementOf(q).groups.single.items, q);
      await s.resetAll();
      expect(await s.repo.getPaymentMarks(), isEmpty);
    });
  });
}

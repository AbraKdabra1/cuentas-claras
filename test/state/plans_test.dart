import 'dart:convert';

import 'package:cuentas_claras/core/card_cycles.dart';
import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/state/debts.dart';
import 'package:cuentas_claras/state/plans.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

/// Fase 19 (CLAUDE.md §5p): compras a meses con tarjeta, a abonos en tienda,
/// intereses y varias tarjetas.

Plan plan({
  int debtId = 1,
  String name = 'Celular',
  int categoryId = 1,
  required DateTime purchase,
  required int total,
  required int count,
  Frequency? frequency,
  DateTime? first,
  int generated = 0,
}) => Plan(
  id: 7,
  debtId: debtId,
  name: name,
  categoryId: categoryId,
  purchaseDate: purchase,
  totalCents: total,
  installments: count,
  frequency: frequency,
  firstDate: first,
  generated: generated,
  createdAt: DateTime(2026, 10, 1),
);

/// BBVA Azul con corte día 12, configurada hoy con el último estado de
/// cuenta (por defecto, el del 12 oct pagado con $0.00).
Future<Debt> seedCard(
  AppState s, {
  String name = 'BBVA Azul',
  int cutDay = 12,
  DateTime? due,
  int? real = 0,
}) async {
  final id = await s.saveDebt(
    Debt(
      name: name,
      type: DebtType.card,
      openingCents: 0,
      openingDate: s.today,
      cutDay: cutDay,
    ),
    lastStatement: (due: due ?? d(2026, 11, 3), realCents: real),
  );
  return s.debtById(id)!;
}

void main() {
  group('puras', () {
    test('mensualidades: la primera en el corte del ciclo de la compra', () {
      List<DateTime> cuts(DateTime purchase, {List<DateTime> stored = const []}) =>
          installmentCuts(
            purchase: purchase,
            cutDay: 12,
            cuts: stored,
            n: 3,
          );
      // El día de corte entra a ese corte; al día siguiente, al del mes que
      // sigue (diciembre pasa a enero).
      expect(cuts(d(2026, 11, 12)), [
        d(2026, 11, 12),
        d(2026, 12, 12),
        d(2027, 1, 12),
      ]);
      expect(cuts(d(2026, 11, 13)).first, d(2026, 12, 12));
      expect(cuts(d(2026, 12, 13)).first, d(2027, 1, 12));
      // Con ciclos guardados se usan sus cortes y después los calculados.
      expect(
        cuts(
          d(2026, 10, 20),
          stored: [d(2026, 10, 12), d(2026, 11, 12)],
        ),
        [d(2026, 11, 12), d(2026, 12, 12), d(2027, 1, 12)],
      );
      // Una compra vieja no se salta los cortes de antes del primer ciclo
      // guardado.
      expect(
        installmentCuts(
          purchase: d(2026, 8, 1),
          cutDay: 12,
          cuts: [d(2026, 10, 12), d(2026, 11, 12)],
          n: 5,
        ),
        [
          d(2026, 8, 12),
          d(2026, 9, 12),
          d(2026, 10, 12),
          d(2026, 11, 12),
          d(2026, 12, 12),
        ],
      );
      // Día 31: topado al último día del mes.
      expect(
        installmentCuts(purchase: d(2027, 1, 31), cutDay: 31, cuts: [], n: 3),
        [d(2027, 1, 31), d(2027, 2, 28), d(2027, 3, 31)],
      );
    });

    test('abonos: semanal, quincenal y mensual', () {
      expect(firstOccurrences(Frequency.weekly, d(2026, 10, 12), 3), [
        d(2026, 10, 12),
        d(2026, 10, 19),
        d(2026, 10, 26),
      ]);
      expect(firstOccurrences(Frequency.biweekly, d(2026, 10, 15), 3), [
        d(2026, 10, 15),
        d(2026, 10, 31),
        d(2026, 11, 15),
      ]);
      expect(firstOccurrences(Frequency.monthly, d(2027, 1, 31), 3), [
        d(2027, 1, 31),
        d(2027, 2, 28),
        d(2027, 3, 31),
      ]);
      expect(
        suggestedFirstInstallment(d(2026, 10, 19), Frequency.weekly),
        d(2026, 10, 26),
      );
      expect(
        suggestedFirstInstallment(d(2027, 1, 31), Frequency.monthly),
        d(2027, 2, 28),
      );
    });

    test('montos: el último es lo que falta', () {
      final p = plan(purchase: d(2026, 10, 20), total: 100000, count: 3);
      expect([for (var k = 0; k < 3; k++) p.installmentCents(k)], [
        33334,
        33334,
        33332,
      ]);
      expect(p.remainingCents, 100000);
      expect(p.copyWith(generated: 2).remainingCents, 33332);
      expect(
        planSummaryText(totalCents: 1200000, installments: 12),
        r'12 mensualidades de $1,000',
      );
      expect(
        planSummaryText(
          totalCents: 780000,
          installments: 52,
          frequency: Frequency.weekly,
        ),
        r'52 abonos semanales de $150',
      );
    });

    test('lo que viene: desde la siguiente sin registrar y en el rango', () {
      final s = PlanSchedule(
        plan(
          purchase: d(2026, 10, 5),
          total: 400000,
          count: 4,
          frequency: Frequency.weekly,
          first: d(2026, 10, 12),
          generated: 1,
        ),
        [d(2026, 10, 12), d(2026, 10, 19), d(2026, 10, 26), d(2026, 11, 2)],
      );
      expect(s.countText, '1 de 4');
      expect(s.nextDate, d(2026, 10, 19));
      final list = upcomingInstallments([s], d(2026, 10, 1), d(2026, 10, 31));
      expect([for (final i in list) i.date], [d(2026, 10, 19), d(2026, 10, 26)]);
      expect(installmentLabel(list.first), 'Celular · 2 de 4');
      expect(
        upcomingInstallments(
          [s],
          d(2026, 10, 1),
          d(2026, 10, 31),
          skipDebts: {1},
        ),
        isEmpty,
      );
    });

    test('intereses estimados, tasa y CAT', () {
      // $10,000 al 52 % por 30 días: 10,000 × 0.52 ÷ 360 × 30 × 1.16 = 502.67.
      expect(estimatedInterest(1000000, 5200, 30), 50300);
      expect(estimatedInterest(0, 5200, 30), 0);
      expect(estimatedInterest(1000000, 0, 30), 0);
      expect(formatRate(5200), '52 %');
      expect(formatRate(7450), '74.5 %');
      expect(formatRate(7425), '74.25 %');
      expect(parseRate('74,5 %'), 7450);
      expect(parseRate('120'), 12000);
      expect(parseRate('abc'), isNull);
      expect(parseRate('1000'), isNull);
    });
  });

  group('a meses con tarjeta', () {
    test('la mensualidad del ciclo abierto suma en Llevas, las demás en lo '
        'que debes; se registran solas en su corte', () async {
      var now = DateTime(2026, 10, 31, 10);
      final s = await openTestState(clock: () => now);
      addTearDown(s.repo.close);
      final card = await seedCard(s);
      final created = await s.addPlan(
        Plan(
          debtId: card.id!,
          name: 'Celular',
          categoryId: categoryId(s, 'Mascotas'),
          purchaseDate: d(2026, 10, 20),
          totalCents: 1200000,
          installments: 3,
          createdAt: s.clock(),
        ),
      );
      expect(created, 0);
      final ps = s.schedulesOf(card.id!).single;
      expect(ps.dates, [d(2026, 11, 12), d(2026, 12, 12), d(2027, 1, 12)]);
      var st = s.cardStatusOf(card);
      expect(st.open!.estimate, 400000);
      expect(st.laterInstallments, 800000);
      expect(st.owedTotal, 1200000);
      expect(s.statusOf(card).balanceCents, 1200000);
      expect(s.totalDebts, 1200000);
      // La compra no es gasto.
      expect(s.txns.where((t) => t.isExpense), isEmpty);

      // El día del corte se registra la primera, sin cuenta (es a crédito).
      now = DateTime(2026, 11, 12, 10);
      await s.onResumed();
      final first = s.txns.single;
      expect(first.date, d(2026, 11, 12));
      expect(first.amountCents, 400000);
      expect(first.note, 'Celular (1 de 3)');
      expect(first.nature, Nature.fixed);
      expect((first.debtId, first.accountId), (card.id, null));
      expect(first.planId, ps.plan.id);
      expect(s.planById(ps.plan.id!)!.generated, 1);
      st = s.cardStatusOf(card);
      expect(st.open!.estimate, 400000, reason: 'ya no la cuenta dos veces');
      expect(st.laterInstallments, 800000);

      // Volver a generar no duplica; borrar una no la vuelve a crear.
      await s.onResumed();
      expect(s.txns, hasLength(1));
      await s.deleteTxn(first);
      await s.onResumed();
      expect(s.txns, isEmpty);

      now = DateTime(2027, 1, 15, 10);
      await s.onResumed();
      expect([for (final t in s.txns) t.note], [
        'Celular (3 de 3)',
        'Celular (2 de 3)',
      ]);
      expect(s.schedulesOf(card.id!).single.finished, isTrue);
    });

    test('pendientes de Libre y Próximos pagos con mensualidades', () async {
      final s = await openTestState(clock: () => DateTime(2026, 11, 5, 10));
      addTearDown(s.repo.close);
      final card = await seedCard(s);
      await s.registerPayday(cents: 1000000, date: d(2026, 11, 5));
      await s.addPlan(
        Plan(
          debtId: card.id!,
          name: 'Pantalla',
          categoryId: categoryId(s, 'Mascotas'),
          purchaseDate: d(2026, 11, 1),
          totalCents: 600000,
          installments: 6,
          createdAt: s.clock(),
        ),
      );
      final summary = s.periodNow!;
      // Próximo cobro estimado: 20 nov; la mensualidad del 12 nov entra.
      expect([for (final i in summary.installments) i.date], [
        d(2026, 11, 12),
      ]);
      expect(summary.free, 1000000 - 100000);
      expect(
        s.installmentsBetween(d(2026, 11, 6), d(2026, 12, 5)),
        hasLength(1),
      );
    });
  });

  group('crédito de tienda', () {
    test('abonos que se registran solos con la principal, saldo, Libre y '
        'avisos', () async {
      final s = await openTestState();
      addTearDown(s.repo.close);
      await s.saveAccount(
        Account(
          name: 'BBVA',
          type: AccountType.debit,
          openingCents: 0,
          openingDate: s.today,
        ),
      );
      final storeId = await s.saveDebt(
        Debt(
          name: 'Coppel',
          type: DebtType.store,
          openingCents: 0,
          openingDate: s.today,
        ),
      );
      final store = s.debtById(storeId)!;
      expect(debtProgressText(s.statusOf(store)), 'No debes nada');
      // Compra de antes del saldo inicial: cuenta igual (§5p).
      final created = await s.addPlan(
        Plan(
          debtId: storeId,
          name: 'Refri',
          categoryId: categoryId(s, 'Despensa'),
          purchaseDate: d(2026, 10, 5),
          totalCents: 520000,
          installments: 4,
          frequency: Frequency.weekly,
          firstDate: d(2026, 10, 12),
          createdAt: s.clock(),
        ),
      );
      expect(created, 2);
      final bbva = s.mainAccount!;
      expect([for (final t in s.txns) (t.note, t.accountId, t.debtId)], [
        ('Refri (2 de 4)', bbva.id, storeId),
        ('Refri (1 de 4)', bbva.id, storeId),
      ]);
      final status = s.statusOf(store);
      expect(status.balanceCents, 520000 - 260000);
      expect(status.paymentsLeft, 2);
      expect(status.nextPaymentDate, d(2026, 10, 26));
      expect(status.estimatedEnd, d(2026, 11, 2));
      expect(debtProgressText(status), startsWith('Faltan 2 abonos'));

      // Libre descuenta los abonos que vienen antes del próximo cobro.
      await s.registerPayday(cents: 1000000, date: d(2026, 10, 19));
      final summary = s.periodNow!;
      expect(summary.installments, hasLength(2));
      expect(summary.free, 1000000 - 130000 - 260000);

      // Aviso un día antes del abono.
      expect(
        s.pendingReminders.map((r) => r.title),
        contains(r'Mañana se cobra abono de Refri: $1,300'),
      );

      // Borrar la tienda borra sus compras; sus abonos quedan desligados.
      await s.deleteDebt(store);
      expect(s.plans, isEmpty);
      expect(s.txns.every((t) => t.planId == null && t.debtId == null), isTrue);
    });

    test('borrar una compra con o sin sus abonos registrados', () async {
      final s = await openTestState();
      addTearDown(s.repo.close);
      final storeId = await s.saveDebt(
        Debt(
          name: 'Coppel',
          type: DebtType.store,
          openingCents: 0,
          openingDate: s.today,
        ),
      );
      Future<Plan> add() async {
        await s.addPlan(
          Plan(
            debtId: storeId,
            name: 'Sala',
            categoryId: categoryId(s, 'Despensa'),
            purchaseDate: d(2026, 10, 1),
            totalCents: 300000,
            installments: 3,
            frequency: Frequency.weekly,
            firstDate: d(2026, 10, 8),
            createdAt: s.clock(),
          ),
        );
        return s.plans.last;
      }

      var p = await add();
      expect(s.txnCountForPlan(p.id!), 2);
      await s.deletePlan(p);
      expect(s.txns, hasLength(2), reason: 'se conservan');
      p = await add();
      await s.deletePlan(p, deleteTxns: true);
      expect(s.txns, hasLength(2), reason: 'solo los de la primera');
    });
  });

  group('intereses, mínimo y varias tarjetas', () {
    test('los intereses son un gasto del corte que se edita y se borra',
        () async {
      final s = await openTestState(clock: () => DateTime(2026, 11, 30, 10));
      addTearDown(s.repo.close);
      final card = await seedCard(s, due: d(2026, 12, 2), real: 100000);
      CardCycle cycle() => s.cardStatusOf(card).statement!.cycle;
      expect(cycle().cutDate, d(2026, 11, 12));

      await s.saveCardCycle(
        cycle().copyWith(minCents: () => 20000),
        setInterest: true,
        interestCents: 15000,
      );
      final t = s.txns.single;
      expect(t.date, d(2026, 11, 12));
      expect((t.kind, t.nature, t.debtId, t.accountId), (
        TxnKind.expense,
        Nature.oneTime,
        card.id,
        null,
      ));
      expect(t.note, 'Intereses y comisiones · corte 12 nov');
      expect(t.categoryId, s.debtCategoryId);
      expect(cycle().minCents, 20000);
      expect(cycle().interestTxnId, t.id);
      // El monto real manda.
      expect(s.cardStatusOf(card).statement!.pending, 100000);

      await s.saveCardCycle(cycle(), setInterest: true, interestCents: 25000);
      expect(s.txns.single.id, t.id);
      expect(s.interestOf(cycle())!.amountCents, 25000);

      await s.saveCardCycle(cycle(), setInterest: true);
      expect(s.txns, isEmpty);
      expect(cycle().interestTxnId, isNull);
    });

    test(r'un aviso por cada tarjeta con estado de cuenta pendiente', () async {
      final s = await openTestState(clock: () => DateTime(2026, 11, 30, 10));
      addTearDown(s.repo.close);
      await seedCard(s, due: d(2026, 12, 2), real: 100000);
      await seedCard(
        s,
        name: 'Liverpool',
        cutDay: 20,
        due: d(2026, 12, 10),
        real: 50000,
      );
      await s.registerPayday(cents: 1500000, date: d(2026, 11, 30));
      expect([for (final c in s.cardNotices) c.card.name], [
        'BBVA Azul',
        'Liverpool',
      ]);
      expect(s.cardNotice!.card.name, 'BBVA Azul');
    });

    test('tasa y CAT se guardan con la tarjeta', () async {
      final s = await openTestState();
      addTearDown(s.repo.close);
      final card = await seedCard(s);
      await s.saveDebt(card.copyWith(rateBp: () => 5200, catBp: () => 7450));
      final saved = s.debtById(card.id!)!;
      expect((saved.rateBp, saved.catBp), (5200, 7450));
    });
  });

  group('respaldo y borrar', () {
    test('el respaldo incluye las compras; uno v8 sin ellas se restaura', () async {
      final s = await openTestState();
      addTearDown(s.repo.close);
      final storeId = await s.saveDebt(
        Debt(
          name: 'Coppel',
          type: DebtType.store,
          openingCents: 0,
          openingDate: s.today,
        ),
      );
      await s.addPlan(
        Plan(
          debtId: storeId,
          name: 'Refri',
          categoryId: categoryId(s, 'Despensa'),
          purchaseDate: d(2026, 10, 19),
          totalCents: 520000,
          installments: 4,
          frequency: Frequency.monthly,
          firstDate: d(2026, 11, 19),
          createdAt: s.clock(),
        ),
      );
      final snap = await s.repo.exportSnapshot();
      expect(snap['plans'], hasLength(1));

      final other = await openTestState();
      addTearDown(other.repo.close);
      await other.restoreBackup(utf8.encode(jsonEncode(snap)));
      final p = other.plans.single;
      expect((p.name, p.totalCents, p.installments, p.frequency), (
        'Refri',
        520000,
        4,
        Frequency.monthly,
      ));

      final old = Map<String, Object?>.of(snap)
        ..remove('plans')
        ..['db_version'] = 8;
      await other.restoreBackup(utf8.encode(jsonEncode(old)));
      expect(other.plans, isEmpty);
      expect(other.debts.single.name, 'Coppel');

      await s.resetAll();
      expect(s.plans, isEmpty);
      expect(await s.repo.getPlans(), isEmpty);
    });
  });
}

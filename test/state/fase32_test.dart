import 'dart:convert';

import 'package:cuentas_claras/core/dates.dart';
import 'package:cuentas_claras/core/quincena.dart';
import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/backup.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/state/payoff.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

/// Fase 32 (CLAUDE.md §5ab): plan para salir de deudas.

final today = d(2026, 10, 19);
final quincena = Quincena.of(today);

/// Una deuda para el cálculo, con pagos mensuales desde `first`.
PayoffDebt debt(
  int id, {
  String? name,
  DebtType type = DebtType.person,
  required int balance,
  required int pay,
  DateTime? first,
  int? rateBp,
  double? start,
}) => PayoffDebt(
  debt: Debt(
    id: id,
    name: name ?? 'Deuda $id',
    type: type,
    openingCents: balance,
    openingDate: today,
    rateBp: rateBp,
  ),
  balanceCents: balance,
  mode: pay == 0 ? PayMode.unknown : PayMode.monthly,
  streams: [
    if (pay > 0)
      PayStream(
        firstOccurrences(Frequency.monthly, first ?? d(2026, 10, 31), 500),
        pay,
      ),
  ],
  startCents: start ?? balance.toDouble(),
  rateBp: rateBp,
  monthlyCents: pay,
);

PayoffPlan planOf(
  List<PayoffDebt> debts, {
  int extra = 0,
  PayoffOrder order = PayoffOrder.interest,
  int settled = 0,
}) => payoffPlan(
  debts,
  today: today,
  quincena: quincena,
  extraCents: extra,
  order: order,
  settledCents: settled,
);

Future<Debt> addDebt(
  AppState s,
  String name,
  DebtType type,
  int cents, {
  int? payCents,
  int? rateBp,
  int? cutDay,
  int? real,
  DateTime? due,
  DebtPlan? plan,
}) async {
  final id = await s.saveDebt(
    Debt(
      name: name,
      type: type,
      openingCents: cents,
      openingDate: s.today,
      payCents: payCents,
      rateBp: rateBp,
      cutDay: cutDay,
    ),
    plan: plan,
    lastStatement: cutDay == null
        ? null
        : (due: due ?? d(2026, 11, 3), realCents: real),
  );
  return s.debtById(id)!;
}

/// Tío Juan: $3,000 a $1,000 al mes (a mano, fin de mes). Refri: 6 pagos de
/// $1,000 desde el 5 de noviembre.
Future<({Debt juan, Debt refri})> seedTwo(AppState s) async => (
  juan: await addDebt(s, 'Tío Juan', DebtType.person, 300000, payCents: 100000),
  refri: await addDebt(
    s,
    'Refri',
    DebtType.msi,
    600000,
    plan: (
      amountCents: 100000,
      frequency: Frequency.monthly,
      firstPayment: d(2026, 11, 5),
      payments: 6,
    ),
  ),
);

void main() {
  group('cálculo', () {
    test('sin dar de más: lo que se libera pasa a la siguiente', () {
      final p = planOf([
        debt(1, balance: 300000, pay: 100000),
        debt(2, balance: 600000, pay: 100000, first: d(2026, 11, 5)),
      ]);
      // Cada una por su lado: 31 dic y 5 abr.
      expect(p.current.finish, {1: d(2026, 12, 31), 2: d(2027, 4, 5)});
      // Desde enero los $1,000 de la primera también van a la segunda: 5 y
      // 31 ene, 5 y 28 feb.
      expect(p.plan.finish, {1: d(2026, 12, 31), 2: d(2027, 2, 28)});
      expect(p.monthsSooner, 2);
      expect(p.current.paidCents, 900000);
      expect(p.plan.paidCents, 900000);
      expect(p.savedCents, 0);
      expect(p.plan.firstExtraDate, isNull);
      expect(p.firstFreed!.first.id, 1);
      expect(p.firstFreed!.next.id, 2);
      expect(payoffSummary(p), '2 meses antes que como vas.');
    });

    test('con \$500 más cada quincena', () {
      final p = planOf([
        debt(1, balance: 300000, pay: 100000),
        debt(2, balance: 600000, pay: 100000, first: d(2026, 11, 5)),
      ], extra: 50000);
      // Hoy, 31 oct, 15 nov y 30 nov; lo que sobra ese día va a la otra.
      expect(p.plan.finish, {1: d(2026, 11, 30), 2: d(2027, 1, 5)});
      expect(p.plan.firstExtraDate, today);
      expect(p.plan.firstExtra, [(debtId: 1, cents: 50000)]);
      expect(p.monthsSooner, 3);
    });

    test('un extra mayor que la primera se reparte', () {
      final p = planOf([
        debt(1, balance: 30000, pay: 10000),
        debt(2, balance: 600000, pay: 100000),
      ], extra: 50000);
      expect(p.plan.firstExtra, [
        (debtId: 1, cents: 30000),
        (debtId: 2, cents: 20000),
      ]);
      expect(p.plan.finish[1], today);
    });

    test('los intereses se cobran sobre lo que se debe', () {
      // $10,000 al 36 % anual, $2,000 al mes. A mano, mes por mes.
      const daily = 0.36 / 360 * 1.16;
      var owed = 1000000.0;
      var paid = 0.0;
      var last = today;
      late DateTime end;
      for (final day in firstOccurrences(
        Frequency.monthly,
        d(2026, 10, 31),
        12,
      )) {
        owed *= 1 + daily * daysBetween(last, day);
        last = day;
        final pay = owed < 200000 ? owed : 200000.0;
        owed -= pay;
        paid += pay;
        if (owed < 0.5) {
          end = day;
          break;
        }
      }
      final p = planOf([
        debt(
          1,
          type: DebtType.card,
          balance: 1000000,
          pay: 200000,
          rateBp: 3600,
        ),
      ]);
      expect(p.current.finish[1], end);
      expect(p.current.paidCents, paid.round());
      expect(p.current.paidCents, greaterThan(1000000));
      // Una sola y sin dar de más: no hay nada que ganar.
      expect(p.plan.paidCents, p.current.paidCents);
      expect(payoffSummary(p), contains('Es lo mismo que como vas hoy'));

      final more = planOf([
        debt(
          1,
          type: DebtType.card,
          balance: 1000000,
          pay: 200000,
          rateBp: 3600,
        ),
      ], extra: 100000);
      expect(more.savedCents, greaterThan(0));
      expect(
        more.savedCents,
        ((more.current.paidCents - more.plan.paidCents) / 100).round() * 100,
      );
      expect(payoffSummary(more), contains('menos de intereses'));
    });

    test('un pago que no cubre los intereses no termina nunca', () {
      final card = debt(
        1,
        name: 'BBVA Azul',
        type: DebtType.card,
        balance: 10000000,
        pay: 100000,
        rateBp: 6000,
      );
      final stuck = planOf([card]);
      expect(stuck.plan.end, isNull);
      expect(stuck.monthsSooner, 0);
      expect(stuck.savedCents, 0);
      expect(payoffSummary(stuck), contains('no alcanza para sus intereses'));
      expect(payoffDebtText(stuck, card), '\$1,000 al mes · así no termina');

      final better = planOf([card], extra: 500000);
      expect(better.current.end, isNull);
      expect(better.plan.end, isNotNull);
      expect(payoffSummary(better), contains('Como vas hoy no terminarías'));
    });

    test('un préstamo con tasa: adelantar quita intereses', () {
      // 12 pagos de $1,000 (con intereses) al 30 %.
      final dates = firstOccurrences(Frequency.monthly, d(2026, 11, 5), 12);
      final principal = loanPrincipal(
        balanceCents: 1200000,
        paymentCents: 100000,
        dates: dates,
        today: today,
        rateBp: 3000,
      )!;
      expect(principal, lessThan(1050000));
      PayoffDebt loan() => debt(
        1,
        type: DebtType.loan,
        balance: 1200000,
        pay: 100000,
        first: d(2026, 11, 5),
        rateBp: 3000,
        start: principal,
      );
      // Como va: los mismos 12 pagos que ya se saben, ni uno más.
      final p = planOf([loan()], extra: 50000);
      expect(p.current.finish[1], dates.last);
      expect(p.current.paidCents, 1200000);
      // Dando de más, paga menos y termina antes.
      expect(p.plan.end!.isBefore(dates.last), isTrue);
      expect(p.plan.paidCents, lessThan(1150000));
      expect(p.plan.paidCents, greaterThan(principal.round()));
    });

    test('el último pago de un préstamo puede ser más chico', () {
      final dates = firstOccurrences(Frequency.monthly, d(2026, 11, 5), 3);
      final principal = loanPrincipal(
        balanceCents: 250000,
        paymentCents: 100000,
        dates: dates,
        today: today,
        rateBp: 3000,
      )!;
      final p = planOf([
        debt(
          1,
          type: DebtType.loan,
          balance: 250000,
          pay: 100000,
          first: d(2026, 11, 5),
          rateBp: 3000,
          start: principal,
        ),
      ]);
      expect(p.current.paidCents, 250000);
      expect(p.current.end, dates.last);
    });

    test('orden: la de más intereses o la más chica', () {
      final debts = [
        debt(1, balance: 100000, pay: 50000),
        debt(
          2,
          type: DebtType.loan,
          balance: 900000,
          pay: 100000,
          rateBp: 2400,
        ),
        debt(
          3,
          type: DebtType.card,
          balance: 1500000,
          pay: 200000,
          rateBp: 6000,
        ),
        debt(4, balance: 50000, pay: 0),
      ];
      List<int> ids(PayoffOrder o) => [
        for (final d in planOf(debts, order: o).debts) d.id,
      ];
      expect(ids(PayoffOrder.interest), [3, 2, 4, 1]);
      expect(ids(PayoffOrder.smallest), [4, 1, 2, 3]);
      // Empezar por la de más intereses nunca cuesta más.
      expect(
        planOf(debts, extra: 50000).plan.paidCents,
        lessThan(
          planOf(
            debts,
            extra: 50000,
            order: PayoffOrder.smallest,
          ).plan.paidCents,
        ),
      );
      // Una tarjeta que no se paga completa y sin tasa va primero.
      final noRate = debt(5, type: DebtType.card, balance: 100, pay: 50);
      expect(planOf([...debts, noRate]).debts.first.id, 5);
      expect(planOf([...debts, noRate]).withoutRate.single.id, 5);
    });

    test('sin saber cuánto le paga', () {
      final juan = debt(1, name: 'Tío Juan', balance: 300000, pay: 0);
      final p = planOf([juan]);
      expect(p.plan.end, isNull);
      expect(payoffSummary(p), 'Falta saber cuánto le pagas a Tío Juan.');
      expect(payoffDebtText(p, juan), 'Toca para decir cuánto le pagas');
      // Con lo que da de más sí se termina: seis veces $500.
      final more = planOf([juan], extra: 50000);
      expect(more.plan.end, d(2026, 12, 31));
      expect(payoffSummary(more), contains('Tío Juan se quedaría igual'));
    });

    test('textos de tiempo', () {
      expect(monthsLabel(1), '1 mes');
      expect(monthsLabel(7), '7 meses');
      expect(monthsLabel(12), '1 año');
      expect(monthsLabel(27), '2 años y 3 meses');
    });
  });

  group('con tus deudas', () {
    test('un fijo ligado y un pago a mano', () async {
      final s = await openTestState();
      final (:juan, :refri) = await seedTwo(s);
      final p = s.payoff(PayoffOrder.smallest);
      expect([for (final d in p.debts) d.debt.name], ['Tío Juan', 'Refri']);
      expect(p.debts.first.mode, PayMode.monthly);
      expect(p.debts.last.mode, PayMode.auto);
      expect(p.current.finish, {
        juan.id!: d(2026, 12, 31),
        refri.id!: d(2027, 4, 5),
      });
      expect(p.plan.finish[refri.id], d(2027, 2, 28));
      expect(
        payoffDebtText(p, p.debts.last),
        '\$1,000 al mes · termina en febrero 2027',
      );
      await s.repo.close();
    });

    test('lo que ya dio de más esta quincena no se vuelve a pedir', () async {
      final s = await openTestState();
      final (:juan, :refri) = await seedTwo(s);
      await s.setDebtOrder(PayoffOrder.smallest);
      await s.setDebtExtra(50000);
      expect(s.payoff().plan.firstExtraDate, s.today);

      // A mano y en la que se paga sola: es lo de más.
      await s.addDebtPayment(
        refri,
        cents: 20000,
        date: s.today,
        countsAsExpense: true,
      );
      expect(s.payoff().plan.firstExtra.single.cents, 30000);
      // En Tío Juan, los primeros $1,000 son su pago de siempre.
      await s.addDebtPayment(
        juan,
        cents: 100000,
        date: s.today,
        countsAsExpense: false,
      );
      expect(s.payoff().plan.firstExtra.single.cents, 30000);
      expect(s.payoff().plan.firstExtraDate, s.today);
      // Y ya no le toca el de octubre: termina con noviembre y diciembre.
      expect(s.payoff().current.finish[juan.id], d(2026, 12, 31));
      await s.addDebtPayment(
        juan,
        cents: 30000,
        date: s.today,
        countsAsExpense: false,
      );
      expect(s.payoff().plan.firstExtraDate, d(2026, 10, 31));
      expect(s.payoff().plan.firstExtra.single.cents, 50000);
      await s.repo.close();
    });

    test('terminar una con el extra también cuenta como dado', () async {
      final s = await openTestState();
      await addDebt(s, 'Refri', DebtType.msi, 600000, payCents: 100000);
      final ana = await addDebt(s, 'Ana', DebtType.person, 50000);
      await s.setDebtExtra(50000);
      await s.addDebtPayment(
        ana,
        cents: 50000,
        date: s.today,
        countsAsExpense: true,
      );
      final p = s.payoff();
      expect([for (final d in p.debts) d.debt.name], ['Refri']);
      expect(p.plan.firstExtraDate, d(2026, 10, 31));
      await s.repo.close();
    });

    test('tarjeta: completa, por capturar y solo una parte', () async {
      final s = await openTestState();
      var card = await addDebt(
        s,
        'BBVA Azul',
        DebtType.card,
        0,
        cutDay: 12,
        real: 185000,
        rateBp: 5200,
      );
      // Al corriente: se da por hecho que la paga completa.
      expect(s.payoff().isEmpty, isTrue);
      expect(s.payoff().fullCards.single.lastCharge, isNull);

      // Una compra a meses: no entra al plan, pero dice cuándo termina.
      await s.addPlan(
        Plan(
          debtId: card.id!,
          name: 'Celular',
          categoryId: categoryId(s, 'Otros'),
          purchaseDate: s.today,
          totalCents: 60000,
          installments: 3,
          createdAt: s.clock(),
        ),
      );
      expect(s.payoff().fullCards.single.lastCharge, d(2027, 1, 12));

      // Solo una parte: entra con sus intereses y sus fechas límite. Las
      // mensualidades se suman en sus cortes.
      await s.setDebtPay(card, 100000);
      card = s.debtById(card.id!)!;
      var p = s.payoff();
      final row = p.debts.single;
      expect(p.fullCards, isEmpty);
      expect(row.mode, PayMode.monthly);
      expect(row.balanceCents, 245000);
      expect(row.startCents, 205000);
      expect(row.charges, [
        (date: d(2026, 12, 12), cents: 20000),
        (date: d(2027, 1, 12), cents: 20000),
      ]);
      expect(row.streams.single.dates.take(3), [
        d(2026, 11, 3),
        d(2026, 12, 2),
        d(2027, 1, 1),
      ]);
      expect(p.plan.end!.isAfter(d(2027, 1, 12)), isTrue);
      expect(p.current.paidCents, greaterThan(245000));

      // Ya pagó este estado de cuenta: el siguiente pago es en el que sigue.
      await s.addDebtPayment(
        card,
        cents: 100000,
        date: s.today,
        countsAsExpense: false,
      );
      p = s.payoff();
      expect(p.debts.single.streams.single.dates.first, d(2026, 12, 2));

      // Completa a propósito.
      await s.setDebtPay(card, 0);
      expect(s.payoff().isEmpty, isTrue);
      await s.repo.close();
    });

    test('tarjeta atrasada o sin configurar: hay que preguntar', () async {
      final s = await openTestState();
      await addDebt(
        s,
        'Vencida',
        DebtType.card,
        0,
        cutDay: 12,
        real: 185000,
        due: d(2026, 10, 16),
      );
      await addDebt(s, 'Vieja', DebtType.card, 500000);
      final p = s.payoff();
      expect([for (final d in p.unknown) d.debt.name], ['Vencida', 'Vieja']);
      expect(p.fullCards, isEmpty);
      await s.repo.close();
    });

    test('tienda: sus abonos se pagan solos y luego quedan libres', () async {
      final s = await openTestState();
      final coppel = await addDebt(s, 'Coppel', DebtType.store, 0);
      await s.addPlan(
        Plan(
          debtId: coppel.id!,
          name: 'Licuadora',
          categoryId: categoryId(s, 'Otros'),
          purchaseDate: s.today,
          totalCents: 40000,
          installments: 4,
          frequency: Frequency.weekly,
          firstDate: d(2026, 10, 26),
          createdAt: s.clock(),
        ),
      );
      await addDebt(s, 'Ana', DebtType.person, 100000);
      final p = s.payoff(PayoffOrder.smallest);
      expect([for (final d in p.debts) d.debt.name], ['Coppel', 'Ana']);
      final store = p.debts.first;
      expect(store.mode, PayMode.auto);
      expect(store.monthlyCents, 43333);
      expect(p.plan.finish[coppel.id], d(2026, 11, 16));
      // Diez semanas de $100 después: del 23 nov al 25 ene.
      expect(p.plan.end, d(2027, 1, 25));
      expect(p.current.end, isNull);

      // Lo que ya debía aparte no tiene abonos: hay que preguntar.
      final other = await addDebt(s, 'Elektra', DebtType.store, 30000);
      expect(s.payoff().byId(other.id!)!.mode, PayMode.unknown);
      await s.setDebtPay(other, 10000);
      expect(s.payoff().byId(other.id!)!.mode, PayMode.monthly);
      await s.repo.close();
    });

    test('un préstamo sin fijo reparte lo que falta en sus pagos', () async {
      final s = await openTestState();
      final id = await s.saveDebt(
        Debt(
          name: 'Moto',
          type: DebtType.loan,
          openingCents: 1000000,
          openingDate: s.today,
          installments: 10,
          rateBp: 2400,
        ),
      );
      final row = s.payoff().byId(id)!;
      expect(row.mode, PayMode.monthly);
      expect(row.monthlyCents, 100000);
      expect(row.rateBp, 2400);
      expect(row.startCents, lessThan(1000000));
      expect(s.payoff().current.paidCents, 1000000);
      await s.repo.close();
    });

    test('liquidar una dice cuánto se libera por quincena', () async {
      final s = await openTestState();
      final (:juan, :refri) = await seedTwo(s);
      // Sin usar el plan no se ofrece nada.
      expect(s.freedPerQuincena(refri), 0);
      await s.setDebtExtra(0);
      expect(s.freedPerQuincena(refri), 50000);
      expect(s.freedPerQuincena(juan), 50000);
      await s.setDebtClosed(refri, true);
      // Ya no queda otra a la que sumárselo.
      expect(s.freedPerQuincena(juan), 0);
      await s.repo.close();
    });

    test('lo que suele sobrar por periodo', () async {
      final s = await openTestState();
      expect(s.usualLeftover, isNull);
      await s.registerPayday(cents: 1000000, date: d(2026, 9, 30));
      expect(s.usualLeftover, isNull, reason: 'aún no se cierra ninguno');
      await s.saveTxn(
        txn(s, date: d(2026, 10, 2), cents: 700000, category: 'Renta'),
      );
      await s.registerPayday(cents: 1000000, date: d(2026, 10, 15));
      await s.saveTxn(
        txn(s, date: d(2026, 10, 16), cents: 50000, category: 'Despensa'),
      );
      expect(s.usualLeftover, (cents: 300000, periods: 1));
      await s.repo.close();
    });

    test('se guarda, va en el respaldo y "Borrar todo" lo quita', () async {
      final s = await openTestState();
      final (:juan, :refri) = await seedTwo(s);
      await s.setDebtExtra(75000);
      await s.setDebtOrder(PayoffOrder.smallest);
      await s.reload();
      expect(s.debtExtraCents, 75000);
      expect(s.debtOrder, PayoffOrder.smallest);

      final bytes = await Backup.toJsonBytes(s.repo);
      final other = await openTestState();
      await other.restoreBackup(bytes);
      expect(other.debtExtraCents, 75000);
      expect(other.debtById(juan.id!)!.payCents, 100000);
      expect(other.payoff().plan.finish, s.payoff().plan.finish);
      await other.repo.close();

      // Un respaldo de antes de la v12 no trae la columna.
      final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      final tables = (json['tables'] ?? json) as Map<String, dynamic>;
      for (final row in tables['debts'] as List) {
        (row as Map).remove('pay_cents');
      }
      final old = await openTestState();
      await old.restoreBackup(utf8.encode(jsonEncode(json)));
      expect(old.debtById(juan.id!)!.payCents, isNull);
      await old.repo.close();

      await s.resetAll();
      expect(s.debtExtraCents, isNull);
      expect(s.debtOrder, PayoffOrder.interest);
      expect(s.payoff().isEmpty, isTrue);
      expect(refri.id, isNotNull);
      await s.repo.close();
    });
  });
}

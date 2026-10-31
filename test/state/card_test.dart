import 'package:cuentas_claras/core/card_cycles.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/state/card_stats.dart';
import 'package:cuentas_claras/state/reminders.dart';
import 'package:cuentas_claras/state/stats.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

/// Tarjeta de crédito (CLAUDE.md §5h). Hoy empieza el sábado 31 de octubre
/// de 2026, como cuando Abraham configuró su BBVA Azul (corte día 12).
void main() {
  late DateTime now;
  late AppState s;

  setUp(() async {
    now = DateTime(2026, 10, 31, 10);
    s = await openTestState(clock: () => now);
  });
  tearDown(() => s.repo.close());

  /// Configura la tarjeta con su último estado de cuenta (por omisión, el
  /// del 12 oct: límite 3 nov y $0.00, ya pagado).
  Future<Debt> addCard({
    int? real = 0,
    DateTime? due,
    int unregistered = 0,
  }) async {
    final today = s.today;
    final lastCut = previousCut(cycleCutFor(today, 12), 12);
    final id = await s.saveDebt(
      Debt(
        name: 'BBVA Azul',
        type: DebtType.card,
        openingCents: unregistered,
        openingDate: today,
        cutDay: 12,
      ),
      lastStatement: (
        due:
            due ??
            (lastCut == d(2026, 10, 12)
                ? d(2026, 11, 3)
                : suggestedDueDate(lastCut, 20)),
        realCents: real,
      ),
    );
    return s.debtById(id)!;
  }

  Future<void> buy(Debt card, DateTime date, int cents) => s.saveTxn(
    txn(
      s,
      date: date,
      cents: cents,
      category: 'Súper y despensa',
    ).copyWith(debtId: () => card.id),
  );

  Future<void> pay(Debt card, DateTime date, int cents) =>
      s.addDebtPayment(card, cents: cents, date: date, countsAsExpense: false);

  CardStatus status(Debt card) => s.cardStatusOf(s.debtById(card.id!)!);

  Future<void> captureReal(Debt card, DateTime cut, int? cents) {
    final c = s.cardCycles.firstWhere(
      (c) => c.debtId == card.id && c.cutDate == cut,
    );
    return s.saveCardCycle(c.copyWith(realCents: () => cents));
  }

  Future<void> goTo(DateTime day) async {
    now = DateTime(day.year, day.month, day.day, 10);
    await s.onResumed();
  }

  List<Reminder> cardReminders() => [
    for (final r in s.pendingReminders)
      if (cardIdFromPayload(r.payload) != null) r,
  ];

  test('tus datos iniciales: el corte del 12 oct pagado y el ciclo del 13 '
      'oct al 12 nov abierto', () async {
    final card = await addCard();
    final st = status(card);
    expect(
      [for (final c in st.cycles) (c.cutDate, c.dueDate, c.state)],
      [
        (d(2026, 10, 12), d(2026, 11, 3), CycleState.paid),
        (d(2026, 11, 12), d(2026, 12, 2), CycleState.open),
      ],
    );
    expect(st.cycles.first.cycle.dueManual, isTrue, reason: 'sugería el 2');
    expect(st.cycles.first.cycle.realCents, 0);
    expect(st.open!.start, d(2026, 10, 13));
    expect(st.paymentDue, isFalse);
    // Una compra de hoy se paga hasta el 2 dic.
    expect(st.daysToPayFrom(s.today), 32);
    expect(s.cardCutOn(card, s.today), d(2026, 11, 12));

    // Sin avisos de pago para el corte de octubre; sí el del corte de nov.
    final reminders = cardReminders();
    expect(reminders.single.when, DateTime(2026, 11, 12, 9));
    expect(reminders.single.title, 'Hoy corta tu tarjeta BBVA Azul');
    expect(reminders.single.payload, cardPayload(card.id!));
  });

  test('la compra del día de corte entra a ese ciclo; la del día siguiente, '
      'al otro', () async {
    final card = await addCard();
    await buy(card, d(2026, 11, 12), 100000);
    await buy(card, d(2026, 11, 13), 200000);
    expect(status(card).open!.estimate, 100000);
    expect(s.cardCutOn(card, d(2026, 11, 13)), d(2026, 12, 12));

    await goTo(d(2026, 11, 14));
    final st = status(card);
    expect(st.statement!.cutDate, d(2026, 11, 12));
    expect(st.statement!.pending, 100000);
    expect(st.statement!.state, CycleState.due);
    expect(st.open!.cutDate, d(2026, 12, 12));
    expect(st.open!.estimate, 200000);
  });

  test('cambio de año: de diciembre a enero', () async {
    now = DateTime(2026, 12, 20, 10);
    final card = await addCard(real: null);
    final st = status(card);
    expect(
      [for (final c in st.cycles) c.cutDate],
      [d(2026, 12, 12), d(2027, 1, 12)],
    );
    expect(st.statement!.state, CycleState.uncaptured);
    await buy(card, d(2026, 12, 13), 50000);
    expect(status(card).open!.estimate, 50000);
    expect(s.cardCutOn(card, d(2026, 12, 12)), d(2026, 12, 12));
    expect(status(card).open!.dueDate, suggestedDueDate(d(2027, 1, 12), 20));
  });

  test('el monto real manda; un pago parcial no marca pagado y uno completo '
      'sí', () async {
    final card = await addCard();
    await buy(card, d(2026, 11, 5), 300000);
    await goTo(d(2026, 11, 13));
    expect(status(card).statement!.pending, 300000);
    expect(status(card).statement!.hasReal, isFalse);

    await captureReal(card, d(2026, 11, 12), 250000);
    expect(status(card).statement!.pending, 250000);

    await pay(card, d(2026, 11, 20), 100000);
    expect(status(card).statement!.pending, 150000);
    expect(status(card).statement!.state, CycleState.due);
    expect(status(card).statement!.paidAfterCut, 100000);

    await pay(card, d(2026, 11, 25), 150000);
    expect(status(card).statement!.state, CycleState.paid);
    expect(status(card).paymentDue, isFalse);
  });

  test('pago adelantado con solo estimado: se resta y lo que sobra pasa al '
      'siguiente', () async {
    final card = await addCard();
    await buy(card, d(2026, 11, 5), 250000);
    await pay(card, d(2026, 11, 8), 300000);
    expect(status(card).open!.prepaid, 300000);

    await goTo(d(2026, 11, 13));
    var st = status(card);
    expect(st.statement!.state, CycleState.paid, reason: 'el adelanto cubrió');
    expect(st.open!.prepaid, 50000);
    await buy(card, d(2026, 11, 20), 100000);
    expect(status(card).owed, 50000);

    await goTo(d(2026, 12, 13));
    st = status(card);
    expect(st.statement!.pending, 50000);
    expect(st.statement!.state, CycleState.due);
  });

  test(r'adelanto $1,000, compras $2,500 y monto real $1,500: debes $1,500, '
      r'no $500', () async {
    final card = await addCard();
    await pay(card, d(2026, 11, 5), 100000);
    await buy(card, d(2026, 11, 6), 250000);
    await goTo(d(2026, 11, 13));
    expect(status(card).statement!.pending, 150000, reason: 'solo estimado');

    await captureReal(card, d(2026, 11, 12), 150000);
    expect(status(card).statement!.pending, 150000);
    expect(status(card).statement!.prepaid, 0);
  });

  test(r'ciclo A con monto real de $2,500 y pago de $3,000 después de su '
      'corte: B debe su monto real completo', () async {
    final card = await addCard();
    await buy(card, d(2026, 11, 5), 200000);
    await goTo(d(2026, 11, 13));
    await captureReal(card, d(2026, 11, 12), 250000);
    await pay(card, d(2026, 11, 20), 300000);
    var st = status(card);
    expect(st.statement!.state, CycleState.paid);
    expect(st.open!.prepaid, 50000);

    await buy(card, d(2026, 11, 25), 380000);
    await goTo(d(2026, 12, 13));
    // Solo con estimado el sobrante sí se resta.
    expect(status(card).statement!.pending, 330000);
    await captureReal(card, d(2026, 12, 12), 400000);
    st = status(card);
    expect(st.statement!.pending, 400000);
    expect(st.cycles.first.state, CycleState.paid);
    expect(st.cycles[1].state, CycleState.paid);
  });

  group('un ciclo que llega al siguiente corte sin pagarse', () {
    late Debt card;

    setUp(() async {
      card = await addCard();
      await buy(card, d(2026, 11, 5), 100000);
      await goTo(d(2026, 11, 13));
      await buy(card, d(2026, 11, 20), 200000);
      await goTo(d(2026, 12, 13));
    });

    test('si el nuevo solo tiene estimado, se suman, con alerta', () {
      final st = status(card);
      expect(st.statement!.cutDate, d(2026, 12, 12));
      expect(st.statement!.carried, 100000);
      expect(st.statement!.pending, 300000);
      expect(st.cycles[1].state, CycleState.included);
      expect(st.statement!.lateFrom!.cutDate, d(2026, 11, 12));
    });

    test('con el monto real del nuevo, el anterior queda incluido y ya no '
        'se suma, con alerta', () async {
      await captureReal(card, d(2026, 12, 12), 320000);
      final st = status(card);
      expect(st.statement!.pending, 320000);
      expect(st.statement!.carried, 0);
      expect(st.cycles[1].state, CycleState.included);
      expect(st.cycles[1].pending, 0);
      expect(st.statement!.lateFrom!.cutDate, d(2026, 11, 12));
    });

    test('un pago va al ciclo cortado y lo que sobra, al abierto', () async {
      await pay(card, d(2026, 12, 14), 350000);
      final st = status(card);
      expect(st.statement!.state, CycleState.paid);
      expect(st.open!.prepaid, 50000);
    });
  });

  test(
    r'monto real de $0.00: pagado de inmediato y sin avisos de pago',
    () async {
      final card = await addCard();
      await buy(card, d(2026, 11, 5), 100000);
      await goTo(d(2026, 11, 13));
      expect(cardReminders().map((r) => (r.when, r.title)), [
        (
          DateTime(2026, 11, 29, 9),
          r'Paga $1,000 de tu tarjeta antes del 2 dic',
        ),
        (DateTime(2026, 12, 2, 9), r'Hoy es el límite de tu tarjeta: $1,000'),
        (DateTime(2026, 12, 12, 9), 'Hoy corta tu tarjeta BBVA Azul'),
      ]);

      await captureReal(card, d(2026, 11, 12), 0);
      expect(status(card).statement!.state, CycleState.paid);
      expect(cardReminders().map((r) => r.title), [
        'Hoy corta tu tarjeta BBVA Azul',
      ]);
    },
  );

  test('los avisos de la tarjeta se apagan con su interruptor', () async {
    await addCard();
    expect(cardReminders(), isNotEmpty);
    await s.setRemindCard(false);
    expect(cardReminders(), isEmpty);
  });

  test('un gasto ya registrado se puede pasar a la tarjeta y entra a su '
      'ciclo por fecha', () async {
    final card = await addCard();
    await s.saveTxn(
      txn(s, date: d(2026, 10, 20), cents: 80000, category: 'Comida fuera'),
    );
    await s.saveTxn(
      txn(s, date: d(2026, 10, 5), cents: 30000, category: 'Comida fuera'),
    );
    expect(status(card).open!.estimate, 0);

    for (final t in [...s.txns]) {
      await s.saveTxn(t.copyWith(debtId: () => card.id));
    }
    final st = status(card);
    expect(st.open!.estimate, 80000);
    // El del 5 oct es del corte del 12 oct: cuenta en su estimado, pero el
    // monto real ($0.00) manda.
    expect(st.cycles.first.estimate, 30000);
    expect(st.cycles.first.state, CycleState.paid);
  });

  test('un primer ciclo sin monto real queda por capturar aunque se le '
      'liguen compras', () async {
    final card = await addCard(real: null);
    await s.saveTxn(
      txn(
        s,
        date: d(2026, 10, 5),
        cents: 30000,
        category: 'Comida fuera',
      ).copyWith(debtId: () => card.id),
    );
    final st = status(card);
    expect(st.statement!.state, CycleState.uncaptured);
    expect(st.statement!.estimate, 30000);
    expect(st.paymentDue, isFalse);
  });

  test('las compras del ciclo sin registrar suman al estimado y no cuentan '
      'como gasto', () async {
    final card = await addCard(unregistered: 150000);
    expect(status(card).open!.estimate, 150000);
    expect(status(card).owed, 150000);
    expect(s.statusOf(s.debtById(card.id!)!).balanceCents, 150000);
    expect(monthSummary(s.txns, 2026, 10).expense, 0);
    expect(s.txns, isEmpty);
  });

  test('el pago a la tarjeta no es gasto: ni en totales, ni en gráficas, ni '
      'en lo libre', () async {
    final card = await addCard();
    await goTo(d(2026, 11, 1));
    await s.registerPayday(cents: 1000000, date: d(2026, 11, 1));
    await buy(card, d(2026, 11, 5), 100000);
    await goTo(d(2026, 11, 13));
    await pay(card, d(2026, 11, 13), 100000);
    expect(status(card).statement!.state, CycleState.paid);

    final month = monthSummary(s.txns, 2026, 11);
    expect(month.expense, 100000, reason: 'solo la compra');
    expect(month.expenseByCategory.values.single, 100000);
    expect(yearSummary(s.txns, 2026).expense, 100000);
    expect(sumByKind(s.txns).expense, 100000);
    expect(s.periodNow!.expense, 100000);
    expect(s.periodNow!.free, 1000000 - 100000);
    expect(s.debtMoves.single.amountCents, -100000);
  });

  test('cambiar los días o el día de corte rehace solo los ciclos abiertos; '
      'una fecha límite editada no se pisa', () async {
    var card = await addCard();
    final open = s.cardCycles.last;
    await s.saveCardCycle(
      open.copyWith(dueDate: d(2026, 12, 4), dueManual: true),
    );

    await s.saveDebt(card.copyWith(dueDays: 25));
    expect(s.cardCycles.last.dueDate, d(2026, 12, 4), reason: 'editada');
    expect(s.cardCycles.first.dueDate, d(2026, 11, 3), reason: 'ya cortó');

    await s.saveCardCycle(
      s.cardCycles.last.copyWith(dueDate: d(2026, 12, 7), dueManual: false),
    );
    card = s.debtById(card.id!)!;
    await s.saveDebt(card.copyWith(dueDays: 20));
    expect(s.cardCycles.last.dueDate, d(2026, 12, 2));

    card = s.debtById(card.id!)!;
    await s.saveDebt(card.copyWith(cutDay: () => 20));
    expect(
      [for (final c in s.cardCycles) (c.cutDate, c.dueDate, c.realCents)],
      [
        (d(2026, 10, 12), d(2026, 11, 3), 0),
        (d(2026, 11, 20), suggestedDueDate(d(2026, 11, 20), 20), null),
      ],
    );
  });

  test('en Deudas, la tarjeta configurada debe lo de sus ciclos', () async {
    final card = await addCard();
    await buy(card, d(2026, 10, 31), 120000);
    expect(s.statusOf(s.debtById(card.id!)!).balanceCents, 120000);
    await pay(card, d(2026, 10, 31), 20000);
    expect(s.statusOf(s.debtById(card.id!)!).balanceCents, 100000);
  });

  test('el aviso de Inicio sale si el límite cae dentro de los 16 días del '
      'cobro', () async {
    final card = await addCard();
    await buy(card, d(2026, 11, 5), 100000);
    await goTo(d(2026, 11, 15));
    await s.registerPayday(cents: 1000000, date: d(2026, 11, 15));
    // Límite 2 dic: más de 16 días después del 15 nov.
    expect(s.cardNotice, isNull);

    await goTo(d(2026, 11, 30));
    await s.registerPayday(cents: 1000000, date: d(2026, 11, 30));
    expect(s.cardNotice!.statement!.pending, 100000);

    await pay(card, d(2026, 11, 30), 100000);
    expect(s.cardNotice, isNull);
  });
}

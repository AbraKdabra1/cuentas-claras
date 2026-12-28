import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/state/calendar.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

Future<void> _fixed(
  AppState s,
  String name,
  int cents,
  DateTime start, {
  TxnKind kind = TxnKind.expense,
  String category = 'Streaming',
  Frequency frequency = Frequency.monthly,
  bool manual = false,
}) => s.saveRecurring(
  Recurring(
    name: name,
    kind: kind,
    categoryId: categoryId(s, category),
    amountCents: cents,
    frequency: frequency,
    day: start.day,
    startDate: start,
    manual: manual,
  ),
);

/// Fase 35 (CLAUDE.md §5ae). Hoy es lunes 19 de octubre; cobró $10,000 el 15,
/// así que el próximo cobro estimado es el 30.
void main() {
  late AppState s;
  setUp(() async {
    s = await openTestState();
    await s.registerPayday(cents: 1000000, date: d(2026, 10, 15));
  });
  tearDown(() => s.repo.close());

  test('cada día resta lo que se paga y el último es igual a Libre', () async {
    await s.saveTxn(txn(s, date: s.today, cents: 100000, category: 'Despensa'));
    await _fixed(s, 'Netflix', 21900, d(2026, 10, 21));
    await _fixed(s, 'Renta', 500000, d(2026, 10, 28));
    await _fixed(
      s,
      'Caja',
      50000,
      d(2026, 10, 28),
      kind: TxnKind.saving,
      category: 'Ahorro',
    );
    // Después del próximo cobro: ya no baja la proyección.
    await _fixed(s, 'Teléfono', 30000, d(2026, 11, 3));

    final c = s.calendarFor(d(2026, 10, 1));
    expect(c.start, 900000);
    expect(c.leftOn(s.today), 900000);
    expect(c.leftOn(d(2026, 10, 20)), 900000);
    expect(c.leftOn(d(2026, 10, 21)), 878100);
    expect(c.leftOn(d(2026, 10, 28)), 328100);
    expect(c.outOn(d(2026, 10, 28)), 550000);
    expect(c.atPayday, s.periodNow!.free);
    expect(c.leftOn(d(2026, 10, 30)), isNull);
    expect(c.firstShortDay, isNull);
    expect(c.outInMonth(2026, 10), 571900);

    // El siguiente mes trae lo suyo, y no cambia con cuánto llega.
    final nov = s.calendarFor(d(2026, 11, 1));
    expect(nov.outInMonth(2026, 11), 21900 + 500000 + 50000 + 30000);
    expect(nov.atPayday, c.atPayday);
  });

  test('un ingreso que entra solo la sube; avisa el primer día en que '
      'faltaría', () async {
    await _fixed(s, 'Renta', 1200000, d(2026, 10, 22));
    await _fixed(
      s,
      'Cuarto que rento',
      400000,
      d(2026, 10, 25),
      kind: TxnKind.income,
      category: 'Otros ingresos',
    );
    final c = s.calendarFor(d(2026, 10, 1));
    expect(c.leftOn(d(2026, 10, 22)), -200000);
    expect(c.leftOn(d(2026, 10, 25)), 200000);
    expect(c.firstShortDay, d(2026, 10, 22));
    expect(c.atPayday, 200000);
    expect(c.itemsOn(d(2026, 10, 25)).single.kind, CalendarKind.income);
  });

  test('el próximo cobro es el que dice Inicio; los habituales siguen después '
      'sin repetirlo', () async {
    await _fixed(
      s,
      'Sueldo',
      1000000,
      d(2026, 10, 15),
      kind: TxnKind.income,
      category: 'Sueldo',
      frequency: Frequency.biweekly,
      manual: true,
    );
    List<DateTime> paydays(DateTime month) {
      final c = s.calendarFor(month);
      return [
        for (var i = 1; i <= 31; i++)
          if (c
              .itemsOn(DateTime.utc(month.year, month.month, i))
              .any((x) => x.kind == CalendarKind.payday))
            DateTime.utc(month.year, month.month, i),
      ];
    }

    // Quincenal 15 y último: el 31 es el mismo cobro estimado para el 30.
    expect(paydays(d(2026, 10, 1)), [d(2026, 10, 30)]);
    expect(paydays(d(2026, 11, 1)), [d(2026, 11, 15), d(2026, 11, 30)]);
    final next = s.calendarFor(d(2026, 10, 1)).itemsOn(d(2026, 10, 30)).single;
    expect(next.cents, 1000000);
    expect(s.calendarFor(d(2026, 10, 1)).atPayday, s.periodNow!.free);
  });

  test('la tarjeta informa su límite y su corte sin bajar la proyección; lo '
      'vencido sale hoy', () async {
    final id = await s.saveDebt(
      Debt(
        name: 'BBVA Azul',
        type: DebtType.card,
        openingCents: 0,
        openingDate: s.today,
        cutDay: 12,
      ),
      lastStatement: (due: d(2026, 11, 3), realCents: 185000),
    );
    await s.saveTxn(
      txn(
        s,
        date: s.today,
        cents: 60000,
        category: 'Restaurantes',
      ).copyWith(debtId: () => id),
    );
    final before = s.calendarFor(d(2026, 10, 1)).atPayday;
    expect(before, s.periodNow!.free);

    final nov = s.calendarFor(d(2026, 11, 1));
    final due = nov.itemsOn(d(2026, 11, 3)).single;
    expect((due.kind, due.cents, due.out), (CalendarKind.cardDue, 185000, 0));
    expect(nov.itemsOn(d(2026, 11, 12)).single.kind, CalendarKind.cardCut);
    expect(nov.outInMonth(2026, 11), 0);
    // El ciclo abierto: lo que lleva, en su propia fecha límite.
    final dec = s.calendarFor(d(2026, 12, 1));
    expect(dec.itemsOn(d(2026, 12, 2)).single.cents, 60000);

    // Pasó la fecha sin pagar.
    await s.repo.close();
    s = await openTestState(clock: () => DateTime(2026, 11, 5, 9));
    await s.saveDebt(
      Debt(
        name: 'BBVA Azul',
        type: DebtType.card,
        openingCents: 0,
        openingDate: s.today,
        cutDay: 12,
      ),
      lastStatement: (due: d(2026, 11, 3), realCents: 185000),
    );
    final late = s.calendarFor(d(2026, 11, 1)).itemsOn(s.today).single;
    expect((late.kind, late.dueDate), (CalendarKind.cardDue, d(2026, 11, 3)));
  });

  test('las mensualidades y abonos bajan la proyección', () async {
    final store = await s.saveDebt(
      Debt(
        name: 'Mercado Libre',
        type: DebtType.store,
        openingCents: 0,
        openingDate: s.today,
      ),
    );
    await s.addPlan(
      Plan(
        debtId: store,
        name: 'Audífonos',
        categoryId: categoryId(s, 'Otros'),
        purchaseDate: s.today,
        totalCents: 60000,
        installments: 6,
        frequency: Frequency.weekly,
        firstDate: d(2026, 10, 26),
        createdAt: s.clock(),
      ),
    );
    final c = s.calendarFor(d(2026, 10, 1));
    final item = c.itemsOn(d(2026, 10, 26)).single;
    expect(item.name, 'Audífonos · 1 de 6');
    expect(c.leftOn(d(2026, 10, 26)), 990000);
    expect(c.atPayday, s.periodNow!.free);
  });

  test('sin periodos salen los pagos, sin proyección; con el cobro atrasado, '
      'solo hoy', () async {
    await _fixed(s, 'Netflix', 21900, d(2026, 10, 21));
    await s.deleteTxn(s.txns.firstWhere((t) => t.kind == TxnKind.income));
    final c = s.calendarFor(d(2026, 10, 1));
    expect(c.leftOn(s.today), isNull);
    expect(c.atPayday, isNull);
    expect(c.outOn(d(2026, 10, 21)), 21900);

    await s.registerPayday(cents: 1000000, date: d(2026, 10, 1));
    final late = s.calendarFor(d(2026, 10, 1));
    expect(late.projectedUntil, s.today);
    expect(late.atPayday, 1000000);
    expect(late.leftOn(d(2026, 10, 20)), isNull);
  });
}

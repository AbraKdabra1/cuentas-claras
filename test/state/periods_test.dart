import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

/// Periodos de cobro a cobro (CLAUDE.md §5f). Hoy empieza en el lunes 19 de
/// octubre de 2026 y cada prueba lo puede mover.
void main() {
  late DateTime now;
  late AppState s;

  setUp(() async {
    now = DateTime(2026, 10, 19, 10);
    s = await openTestState(clock: () => now);
  });
  tearDown(() => s.repo.close());

  Future<void> spend(DateTime date, int cents) =>
      s.saveTxn(txn(s, date: date, cents: cents, category: 'Comida fuera'));

  Future<({Period opened, Period? closed})> pay(DateTime date, int cents) =>
      s.registerPayday(cents: cents, date: date);

  Txn paydayTxn(Period p) => s.txns.firstWhere((t) => t.id == p.incomeTxnId);

  Recurring fixed(
    String name,
    String category,
    int cents,
    Frequency frequency,
    DateTime start, {
    TxnKind kind = TxnKind.expense,
    bool manual = false,
  }) => Recurring(
    name: name,
    kind: kind,
    categoryId: categoryId(s, category),
    amountCents: cents,
    frequency: frequency,
    day: start.day,
    startDate: start,
    manual: manual,
  );

  group('cierre y apertura', () {
    test('"Me pagaron" cierra el periodo abierto el día anterior y abre uno '
        'nuevo', () async {
      final first = await pay(d(2026, 10, 15), 1000000);
      expect(first.closed, isNull);
      expect(first.opened.startDate, d(2026, 10, 15));
      expect(first.opened.isOpen, isTrue);
      expect(first.opened.carryCents, 0);

      await spend(d(2026, 10, 16), 300000);
      now = DateTime(2026, 10, 31, 10);
      final second = await pay(d(2026, 10, 31), 1000000);
      expect(second.closed!.startDate, d(2026, 10, 15));
      expect(second.closed!.endDate, d(2026, 10, 30));
      expect(second.opened.startDate, d(2026, 10, 31));
      expect(second.opened.isOpen, isTrue);
      // Sobraron $7,000: pasan al nuevo.
      expect(second.opened.carryCents, 700000);
      expect(s.periods, hasLength(2));
      expect(s.openPeriod!.id, second.opened.id);

      final income = paydayTxn(second.opened);
      expect(
        (income.kind, income.nature, income.amountCents, income.date),
        (TxnKind.income, Nature.fixed, 1000000, d(2026, 10, 31)),
      );
      expect(income.categoryId, categoryId(s, 'Sueldo'));
      expect(s.suggestedPaydayCents, 1000000);
    });

    test(
      'un cobro con fecha pasada se lleva los movimientos desde ese día',
      () async {
        await pay(d(2026, 10, 1), 1000000);
        await spend(d(2026, 10, 10), 200000);
        await spend(d(2026, 10, 16), 100000);
        // Hoy es 19, pero le pagaron el 15.
        final r = await pay(d(2026, 10, 15), 1000000);
        expect(r.closed!.endDate, d(2026, 10, 14));
        expect(r.opened.carryCents, 800000);
        final p = s.periodNow!;
        expect(p.income, 1000000);
        expect(p.expense, 100000, reason: 'el gasto del 16 es del nuevo');
        expect(p.free, 1000000 + 800000 - 100000);
      },
    );

    test('un cobro dentro de un periodo ya cerrado lo parte en dos', () async {
      await pay(d(2026, 10, 1), 1000000);
      await pay(d(2026, 10, 15), 1000000);
      await spend(d(2026, 10, 5), 100000);
      await spend(d(2026, 10, 10), 200000);
      // Se le olvidó un pago extra del 8.
      await pay(d(2026, 10, 8), 50000);
      expect(
        [for (final p in s.periods) (p.startDate, p.endDate, p.carryCents)],
        [
          (d(2026, 10, 1), d(2026, 10, 7), 0),
          (d(2026, 10, 8), d(2026, 10, 14), 900000),
          (d(2026, 10, 15), null, 900000 + 50000 - 200000),
        ],
      );
    });

    test('no puede haber dos cobros el mismo día', () async {
      final r = await pay(d(2026, 10, 15), 1000000);
      expect(s.hasPaydayOn(d(2026, 10, 15)), isTrue);
      expect(s.hasPaydayOn(d(2026, 10, 16)), isFalse);
      // Al editar ese mismo cobro, su propia fecha no cuenta.
      expect(
        s.hasPaydayOn(d(2026, 10, 15), exceptTxnId: r.opened.incomeTxnId),
        isFalse,
      );
    });

    test('otros ingresos se suman al periodo abierto sin cerrarlo', () async {
      await pay(d(2026, 10, 15), 1000000);
      await s.saveTxn(
        txn(
          s,
          date: d(2026, 10, 17),
          cents: 250000,
          category: 'Honorarios / freelance',
          kind: TxnKind.income,
        ),
      );
      expect(s.periods, hasLength(1));
      expect(s.periodNow!.income, 1250000);
    });
  });

  group('sobrante y faltante', () {
    test('el sobrante pasa al nuevo periodo', () async {
      await pay(d(2026, 10, 1), 1000000);
      await spend(d(2026, 10, 5), 300000);
      final r = await pay(d(2026, 10, 15), 1000000);
      await s.carryLeftover(r.closed!);
      expect(s.periods.first.leftover, Leftover.carry);
      expect(s.openPeriod!.carryCents, 700000);
      expect(s.periodNow!.free, 1700000);
    });

    test(
      'el sobrante a ahorro crea un apartado y deja en 0 lo que pasa',
      () async {
        await pay(d(2026, 10, 1), 1000000);
        await spend(d(2026, 10, 5), 300000);
        final r = await pay(d(2026, 10, 15), 1000000);
        await s.sendLeftoverToSavings(
          r.closed!,
          cents: r.opened.carryCents,
          categoryId: categoryId(s, 'Ahorro'),
        );
        final apartado = s.txns.singleWhere((t) => t.kind == TxnKind.saving);
        expect(
          (apartado.date, apartado.amountCents, apartado.nature),
          (d(2026, 10, 14), 700000, Nature.oneTime),
        );
        expect(s.periods.first.leftover, Leftover.saving);
        expect(s.openPeriod!.carryCents, 0);
        expect(s.savedBalance, 700000);
        expect(s.periodNow!.free, 1000000);
      },
    );

    test('el faltante se descuenta del nuevo periodo', () async {
      await pay(d(2026, 10, 1), 500000);
      await spend(d(2026, 10, 5), 800000);
      final r = await pay(d(2026, 10, 15), 1000000);
      expect(r.opened.carryCents, -300000);
      expect(s.periodNow!.available, 700000);
      expect(s.periodNow!.free, 700000);
    });

    test(
      'lo que pasa se recalcula en cadena al cambiar un periodo cerrado',
      () async {
        await pay(d(2026, 9, 15), 1000000);
        await pay(d(2026, 10, 1), 1000000);
        await pay(d(2026, 10, 15), 1000000);
        expect(
          [for (final p in s.periods) p.carryCents],
          [0, 1000000, 2000000],
        );

        // Un gasto olvidado del 20 de septiembre baja los dos siguientes.
        await spend(d(2026, 9, 20), 400000);
        expect([for (final p in s.periods) p.carryCents], [0, 600000, 1600000]);
        final forgotten = s.txns.firstWhere((t) => t.kind == TxnKind.expense);
        await s.saveTxn(forgotten.copyWith(amountCents: 100000));
        expect(s.openPeriod!.carryCents, 1900000);
        await s.deleteTxn(forgotten);
        expect(s.openPeriod!.carryCents, 2000000);
      },
    );
  });

  group('editar y borrar el cobro', () {
    test('cambiar su fecha mueve los límites', () async {
      await pay(d(2026, 10, 1), 1000000);
      final r = await pay(d(2026, 10, 15), 1000000);
      await spend(d(2026, 10, 12), 100000);
      expect(s.openPeriod!.carryCents, 900000);

      await s.saveTxn(paydayTxn(r.opened).copyWith(date: d(2026, 10, 10)));
      expect(s.periods.first.endDate, d(2026, 10, 9));
      expect(s.openPeriod!.startDate, d(2026, 10, 10));
      expect(s.openPeriod!.carryCents, 1000000);
      expect(s.periodNow!.expense, 100000);
    });

    test('borrarlo reabre el anterior; deshacer lo devuelve', () async {
      await pay(d(2026, 10, 1), 1000000);
      final r = await pay(d(2026, 10, 15), 1000000);
      final income = paydayTxn(r.opened);

      await s.deleteTxn(income);
      expect(s.periods, hasLength(1));
      expect(s.openPeriod!.startDate, d(2026, 10, 1));
      expect(s.openPeriod!.isOpen, isTrue);

      await s.restoreTxn(income);
      expect(s.periods, hasLength(2));
      expect(s.openPeriod!.startDate, d(2026, 10, 15));
      expect(s.periodOpenedBy(income.id!), isNotNull);
    });
  });

  group('Libre para gastar', () {
    test('ingresos + lo que pasó − gastos − apartados − fijos antes del '
        'próximo cobro', () async {
      for (final r in [
        fixed(
          'Netflix',
          'Suscripciones',
          21900,
          Frequency.monthly,
          d(2026, 10, 20),
        ),
        fixed(
          'Ahorro mensual',
          'Ahorro',
          100000,
          Frequency.monthly,
          d(2026, 10, 25),
          kind: TxnKind.saving,
        ),
        fixed('Renta', 'Vivienda', 850000, Frequency.monthly, d(2026, 11, 1)),
      ]) {
        await s.saveRecurring(r);
      }
      await pay(d(2026, 10, 15), 1500000);
      await spend(d(2026, 10, 16), 45000);
      await s.saveTxn(
        txn(
          s,
          date: d(2026, 10, 17),
          cents: 50000,
          category: 'Ahorro',
          kind: TxnKind.saving,
        ),
      );
      await s.saveTxn(
        txn(
          s,
          date: d(2026, 10, 18),
          cents: 20000,
          category: 'Ahorro',
          kind: TxnKind.withdrawal,
        ),
      );

      final p = s.periodNow!;
      // Sin historial: 15 días desde el 15.
      expect(p.nextPayday, d(2026, 10, 30));
      // La renta del 1 nov es después del próximo cobro.
      expect(
        [for (final x in p.pending) x.recurring.name],
        ['Netflix', 'Ahorro mensual'],
      );
      expect(p.netSaved, 30000);
      expect(p.pendingCents, 121900);
      expect(p.free, 1500000 - 45000 - 30000 - 121900);
      expect(p.spentRatio, closeTo(0.03, 0.001));
    });

    test('el próximo cobro sale del promedio de los periodos', () async {
      await pay(d(2026, 9, 1), 1000000);
      await pay(d(2026, 9, 15), 1000000);
      await pay(d(2026, 10, 1), 1000000);
      await pay(d(2026, 10, 8), 1000000);
      // 14, 16 y 7 días: (37 / 3) = 12.3 → 12.
      expect(s.periodNow!.nextPayday, d(2026, 10, 20));
    });

    test('si el cobro estimado ya pasó no hay pendientes', () async {
      await s.saveRecurring(
        fixed(
          'Netflix',
          'Suscripciones',
          21900,
          Frequency.monthly,
          d(2026, 10, 20),
        ),
      );
      await pay(d(2026, 10, 1), 1000000);
      // 1 + 15 = 16 de octubre, antes de hoy.
      expect(s.periodNow!.nextPayday, d(2026, 10, 16));
      expect(s.periodNow!.pending, isEmpty);
    });
  });

  group('"Ya lo pagué"', () {
    test('registra hoy el pago y no se repite en su fecha', () async {
      await s.saveRecurring(
        fixed(
          'Netflix',
          'Suscripciones',
          21900,
          Frequency.monthly,
          d(2026, 10, 25),
        ),
      );
      await pay(d(2026, 10, 15), 1000000);
      final before = s.periodNow!.free;
      final p = s.periodNow!.pending.single;
      await s.payEarly(p);

      final paid = s.txns.singleWhere((t) => t.isExpense);
      expect(
        (paid.date, paid.amountCents, paid.note),
        (d(2026, 10, 19), 21900, 'Netflix'),
      );
      expect(paid.recurringId, p.recurring.id);
      expect(paid.nature, Nature.fixed);
      expect(s.periodNow!.pending, isEmpty);
      expect(s.periodNow!.free, before, reason: 'pasa de pendiente a gasto');

      // Pausar y reactivar antes de la fecha no lo vuelve a cobrar.
      final r = s.recurring.single;
      await s.saveRecurring(r.copyWith(active: false));
      await s.saveRecurring(s.recurring.single.copyWith(active: true));
      now = DateTime(2026, 10, 26, 10);
      await s.onResumed();
      expect(s.txns.where((t) => t.isExpense), hasLength(1));

      // El siguiente sí se registra solo.
      now = DateTime(2026, 11, 25, 10);
      await s.onResumed();
      expect(
        [
          for (final t in s.txns)
            if (t.isExpense) t.date,
        ],
        [d(2026, 11, 25), d(2026, 10, 19)],
      );
    });
  });

  group('cobro manual', () {
    test('no se registra solo; al quitarlo empieza desde hoy', () async {
      await s.saveRecurring(
        fixed(
          'Sueldo',
          'Sueldo',
          1500000,
          Frequency.biweekly,
          d(2026, 9, 15),
          kind: TxnKind.income,
          manual: true,
        ),
      );
      expect(s.txns, isEmpty);
      now = DateTime(2026, 10, 31, 10);
      await s.onResumed();
      expect(s.txns, isEmpty);

      await s.saveRecurring(s.recurring.single.copyWith(manual: false));
      // Solo el del 31 (hoy), no los de septiembre y octubre.
      expect([for (final t in s.txns) t.date], [d(2026, 10, 31)]);
    });

    test(
      '"¿Ya te pagaron?" en la fecha habitual, salvo que ya pagaron',
      () async {
        await s.saveRecurring(
          fixed(
            'Sueldo',
            'Sueldo',
            1500000,
            Frequency.biweekly,
            d(2026, 1, 15),
            kind: TxnKind.income,
            manual: true,
          ),
        );
        // Sin periodos no hay a quién preguntar.
        expect(s.nextExpectedPayday, isNull);
        expect(s.suggestedPaydayCents, 1500000);

        await pay(d(2026, 10, 15), 1500000);
        final income = paydayTxn(s.openPeriod!);
        expect(income.recurringId, s.recurring.single.id);
        expect(income.note, 'Sueldo');
        expect(s.nextExpectedPayday, d(2026, 10, 31));
        expect(s.paydayDue, isFalse);

        now = DateTime(2026, 10, 31, 8);
        expect(s.paydayDue, isTrue);

        // Le pagaron un día antes: el 31 ya quedó cubierto.
        await pay(d(2026, 10, 30), 1500000);
        expect(s.nextExpectedPayday, d(2026, 11, 15));
        expect(s.paydayDue, isFalse);
      },
    );
  });
}

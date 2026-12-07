import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

void main() {
  late AppState state;

  setUp(() async => state = await openTestState());
  tearDown(() => state.repo.close());

  test('arranca en el mes actual con las categorías sembradas', () {
    expect(state.today, d(2026, 10, 19));
    expect(state.month, d(2026, 10, 1));
    expect(state.categories, isNotEmpty);
    expect(state.txns, isEmpty);
  });

  test('cambiar de mes cruza el año', () {
    state.shiftMonth(3);
    expect(state.month, d(2027, 1, 1));
    state.shiftMonth(-4);
    expect(state.month, d(2026, 9, 1));
    state.setMonth(d(2024, 2, 29));
    expect(state.month, d(2024, 2, 1));
  });

  test('guardar un movimiento nuevo y luego editarlo', () async {
    await state.saveTxn(
      txn(state, date: d(2026, 10, 19), cents: 12345, category: 'Restaurantes'),
    );
    expect(state.txns, hasLength(1));
    final saved = state.txns.single;
    expect(saved.id, isNotNull);

    await state.saveTxn(
      saved.copyWith(amountCents: 20000, note: () => 'Tacos'),
    );
    expect(state.txns.single.amountCents, 20000);
    expect(state.txns.single.note, 'Tacos');
    expect(state.txns.single.id, saved.id);
  });

  test('borrar quita el movimiento de memoria antes de tocar la BD', () async {
    await state.saveTxn(
      txn(state, date: d(2026, 10, 19), cents: 5000, category: 'Transporte público'),
    );
    final t = state.txns.single;

    final pending = state.deleteTxn(t);
    // Síncrono: Dismissible necesita que desaparezca ya de la lista.
    expect(state.txns, isEmpty);
    await pending;
    expect(await state.repo.getAllTxns(), isEmpty);

    await state.restoreTxn(t);
    expect(state.txns.single.id, t.id);
    expect(state.txns.single.amountCents, 5000);
  });

  test('categoriesFor oculta archivadas salvo la elegida', () async {
    final id = categoryId(state, 'Mascotas');
    await state.saveTxn(
      txn(state, date: d(2026, 10, 1), cents: 100, category: 'Mascotas'),
    );
    await state.repo.deleteOrArchiveCategory(id);
    await state.reload();

    final visible = state.categoriesFor(TxnKind.expense);
    expect(visible.any((c) => c.id == id), isFalse);
    expect(visible.every((c) => c.kind == TxnKind.expense), isTrue);
    expect(
      state
          .categoriesFor(TxnKind.expense, including: id)
          .any((c) => c.id == id),
      isTrue,
    );
  });

  group('fijo desde la captura', () {
    Future<int> create(DateTime date, Frequency f) =>
        state.createRecurringFromTxn(
          txn(
            state,
            date: date,
            cents: 850000,
            category: 'Renta',
            nature: Nature.fixed,
          ),
          frequency: f,
          name: 'Renta',
        );

    test('con fecha de hoy registra el primer pago', () async {
      expect(await create(d(2026, 10, 19), Frequency.monthly), 1);
      expect(state.recurring.single.name, 'Renta');
      expect(state.recurring.single.day, 19);
      final t = state.txns.single;
      expect(t.nature, Nature.fixed);
      expect(t.recurringId, state.recurring.single.id);
      expect(t.note, 'Renta');
    });

    test('con fecha pasada registra los pagos desde entonces', () async {
      expect(await create(d(2026, 8, 15), Frequency.monthly), 3);
      expect(state.txns.map((t) => t.date), [
        d(2026, 10, 15),
        d(2026, 9, 15),
        d(2026, 8, 15),
      ]);
      // Volver a abrir la app el mismo día no duplica.
      await state.init();
      expect(state.txns, hasLength(3));
    });

    test('con fecha futura no registra nada todavía', () async {
      expect(await create(d(2026, 11, 1), Frequency.monthly), 0);
      expect(state.recurring, hasLength(1));
      expect(state.txns, isEmpty);
    });
  });

  group('fijos', () {
    // Reloj que se puede adelantar.
    late DateTime now;
    late AppState s;

    setUp(() async {
      now = DateTime(2026, 10, 19, 10);
      s = await openTestState(clock: () => now);
    });
    tearDown(() => s.repo.close());

    Recurring renta({DateTime? start}) => Recurring(
      name: 'Renta',
      kind: TxnKind.expense,
      categoryId: categoryId(s, 'Renta'),
      amountCents: 850000,
      frequency: Frequency.monthly,
      day: (start ?? d(2026, 8, 15)).day,
      startDate: start ?? d(2026, 8, 15),
    );

    test('nuevo con fecha pasada registra los pagos desde entonces', () async {
      expect(await s.saveRecurring(renta()), 3);
      expect(s.txnCountFor(s.recurring.single.id!), 3);
      expect(s.recurring.single.generatedUntil, d(2026, 10, 19));
    });

    test('editar solo afecta pagos futuros', () async {
      await s.saveRecurring(renta());
      final r = s.recurring.single;
      expect(
        await s.saveRecurring(r.copyWith(amountCents: 900000, name: 'Depa')),
        0,
      );
      expect(s.txns.every((t) => t.amountCents == 850000), isTrue);
      expect(s.txns.every((t) => t.note == 'Renta'), isTrue);

      now = DateTime(2026, 11, 15, 8);
      await s.onResumed();
      expect(s.txns.first.date, d(2026, 11, 15));
      expect(s.txns.first.amountCents, 900000);
      expect(s.txns.first.note, 'Depa');
    });

    test('pausar y reactivar no cobra lo que pasó en pausa', () async {
      await s.saveRecurring(renta());
      final r = s.recurring.single;
      await s.saveRecurring(r.copyWith(active: false));
      expect(s.recurring.single.active, isFalse);

      now = DateTime(2026, 12, 20, 9);
      await s.onResumed();
      expect(s.txns, hasLength(3), reason: 'en pausa no genera');

      await s.saveRecurring(s.recurring.single.copyWith(active: true));
      expect(s.txns, hasLength(3), reason: 'no cobra nov ni dic');

      now = DateTime(2027, 1, 15, 9);
      await s.onResumed();
      expect(s.txns, hasLength(4));
      expect(s.txns.first.date, d(2027, 1, 15));
    });

    test('al volver a primer plano registra lo que venció', () async {
      expect(await s.saveRecurring(renta(start: d(2026, 10, 20))), 0);
      expect(s.txns, isEmpty);
      await s.onResumed();
      expect(s.txns, isEmpty, reason: 'mismo día, nada nuevo');

      now = DateTime(2026, 10, 20, 7);
      await s.onResumed();
      expect(s.txns.single.date, d(2026, 10, 20));
      expect(s.today, d(2026, 10, 20));
    });

    test('borrar conserva sus movimientos salvo que se pida', () async {
      await s.saveRecurring(renta());
      await s.deleteRecurring(s.recurring.single);
      expect(s.recurring, isEmpty);
      expect(s.txns, hasLength(3));
      expect(s.txns.every((t) => t.recurringId == null), isTrue);

      await s.saveRecurring(renta());
      await s.deleteRecurring(s.recurring.single, deleteTxns: true);
      expect(s.txns, hasLength(3), reason: 'solo quedan los del primero');
    });
  });
}

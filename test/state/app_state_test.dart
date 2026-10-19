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
      txn(state, date: d(2026, 10, 19), cents: 12345, category: 'Comida fuera'),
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
      txn(state, date: d(2026, 10, 19), cents: 5000, category: 'Transporte'),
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
            category: 'Vivienda',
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
}

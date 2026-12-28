import 'dart:convert';

import 'package:cuentas_claras/data/backup.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

/// Fase 37 (CLAUDE.md §5ag). Hoy es lunes 19 de octubre.
void main() {
  late AppState s;
  late int food, meds, clothes;
  setUp(() async {
    s = await openTestState();
    food = categoryId(s, 'Despensa');
    meds = categoryId(s, 'Medicinas');
    clothes = categoryId(s, 'Ropa');
  });
  tearDown(() => s.repo.close());

  Txn part(int category, int cents, {int? id, int? debtId}) => Txn(
    id: id,
    date: s.today,
    kind: TxnKind.expense,
    nature: Nature.variable,
    categoryId: category,
    amountCents: cents,
    note: 'Walmart',
    createdAt: s.clock(),
    debtId: debtId,
  );

  Future<List<Txn>> ticket({int? debtId}) async {
    await s.saveSplit([
      part(food, 85000, debtId: debtId),
      part(meds, 20000, debtId: debtId),
      part(clothes, 15000, debtId: debtId),
    ]);
    return s.ticketOf(s.txns.first);
  }

  int spent(int category) => s.txns
      .where((t) => t.categoryId == category)
      .fold(0, (sum, t) => sum + t.amountCents);

  test('cada parte cuenta en su categoría y juntas son el total', () async {
    final parts = await ticket();
    expect([for (final p in parts) p.categoryId], [food, meds, clothes]);
    expect(parts.map((p) => p.splitId).toSet(), {parts.first.id});
    expect(s.ticketTotalOf(parts.last), 120000);
    expect((spent(food), spent(meds), spent(clothes)), (85000, 20000, 15000));
    // Uno suelto es él solo.
    await s.saveTxn(part(food, 5000));
    final loose = s.txns.firstWhere((t) => t.splitId == null);
    expect(s.ticketOf(loose), [loose]);
    expect(s.ticketTotalOf(loose), isNull);
  });

  test('editarlo conserva las partes que siguen y borra las que se quitan; '
      'con una sola vuelve a ser normal', () async {
    final parts = await ticket();
    await s.saveSplit([
      part(food, 90000, id: parts[0].id),
      part(clothes, 30000, id: parts[2].id),
      part(meds, 1000),
    ], replacing: parts);
    final after = s.ticketOf(s.txns.firstWhere((t) => t.id == parts[0].id));
    expect(after.map((p) => p.amountCents), [90000, 30000, 1000]);
    expect(after[1].id, parts[2].id);
    expect(s.txns, hasLength(3));

    await s.saveSplit([part(food, 121000, id: parts[0].id)], replacing: after);
    expect(s.txns.single.splitId, isNull);
    expect(s.txns.single.amountCents, 121000);
  });

  test(
    'borrar una parte borra el ticket; "Deshacer" lo regresa igual',
    () async {
      final parts = await ticket();
      await s.deleteTxn(parts[1]);
      expect(s.txns, isEmpty);
      await s.restoreTxns(parts);
      expect(
        [
          for (final p in s.ticketOf(s.txns.first))
            (p.id, p.splitId, p.amountCents),
        ],
        [for (final p in parts) (p.id, p.splitId, p.amountCents)],
      );
    },
  );

  test('las partes no son gastos frecuentes', () async {
    await ticket();
    await ticket();
    expect(s.frequent, isEmpty);
  });

  test('con tarjeta, todo el ticket entra al corte', () async {
    await s.saveDebt(
      Debt(
        name: 'BBVA Azul',
        type: DebtType.card,
        openingCents: 0,
        openingDate: d(2026, 10, 13),
        cutDay: 12,
      ),
    );
    final card = s.debts.single;
    await ticket(debtId: card.id);
    expect(s.cardStatusOf(card).open!.estimate, 120000);
  });

  test('respaldo: ida y vuelta, y uno de la v14 sin la columna', () async {
    await ticket();
    final bytes = await Backup.toJsonBytes(s.repo);
    final other = await openTestState();
    await other.restoreBackup(bytes);
    expect(other.ticketTotalOf(other.txns.first), 120000);

    final old = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
    old['db_version'] = 14;
    for (final row in old['txns']! as List) {
      (row as Map).remove('split_id');
    }
    await other.restoreBackup(utf8.encode(jsonEncode(old)));
    expect(other.txns, hasLength(3));
    expect(other.ticketTotalOf(other.txns.first), isNull);
    await other.repo.close();
  });
}

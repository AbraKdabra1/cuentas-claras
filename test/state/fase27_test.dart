import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/state/frequent.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

final today = d(2026, 10, 19);
var _id = 0;

Txn t(
  DateTime date,
  int cents, {
  int category = 1,
  String? note,
  TxnKind kind = TxnKind.expense,
  Nature nature = Nature.variable,
  int? recurringId,
  int? planId,
  String? currency,
}) => Txn(
  id: ++_id,
  date: date,
  kind: kind,
  nature: nature,
  categoryId: category,
  amountCents: cents,
  note: note,
  recurringId: recurringId,
  planId: planId,
  currency: currency,
  foreignCents: currency == null ? null : 100,
  rateE4: currency == null ? null : 178500,
  createdAt: DateTime(2026),
);

List<(String?, int, int)> frequent(
  List<Txn> txns, {
  bool Function(Txn)? usable,
}) => [
  for (final f in frequentExpenses(txns, today, usable: usable ?? (_) => true))
    (f.last.note, f.last.amountCents, f.times),
];

/// Fase 27 (CLAUDE.md §5x): gastos frecuentes.
void main() {
  group('frequentExpenses', () {
    test('mismo concepto (sin acentos), categoría y monto, al menos dos '
        'veces; primero lo más repetido', () {
      expect(
        frequent([
          t(d(2026, 10, 18), 4500, note: 'Café'),
          t(d(2026, 10, 17), 50000, category: 2),
          t(d(2026, 10, 16), 4500, note: 'cafe '),
          t(d(2026, 10, 10), 4500, note: 'CAFÉ'),
          t(d(2026, 10, 9), 6000, note: 'Café'), // otro monto
          t(d(2026, 10, 8), 4500, category: 2, note: 'Café'), // otra categoría
          t(d(2026, 9, 30), 50000, category: 2),
        ]),
        [('Café', 4500, 3), (null, 50000, 2)],
      );
    });

    test('entre iguales, el más reciente', () {
      expect(
        frequent([
          for (final day in [2, 9]) t(d(2026, 10, day), 1000, note: 'Metro'),
          for (final day in [3, 10]) t(d(2026, 10, day), 2000, note: 'Pan'),
        ]).map((f) => f.$1),
        ['Pan', 'Metro'],
      );
    });

    test('no cuentan ingresos, fijos, mensualidades, otra moneda, lo de hace '
        'más de 60 días ni lo de fecha futura', () {
      List<Txn> twice(Txn Function(DateTime) make) => [
        make(d(2026, 10, 18)),
        make(d(2026, 10, 17)),
      ];
      expect(
        frequent([
          ...twice((x) => t(x, 100, kind: TxnKind.income)),
          ...twice((x) => t(x, 200, nature: Nature.fixed)),
          ...twice((x) => t(x, 300, recurringId: 1)),
          ...twice((x) => t(x, 400, planId: 1)),
          ...twice((x) => t(x, 500, currency: 'USD')),
          t(d(2026, 10, 18), 600),
          t(d(2026, 8, 20), 600), // hace 60 días
          t(d(2026, 10, 18), 700),
          t(d(2026, 10, 20), 700),
        ]),
        isEmpty,
      );
      expect(
        frequent([t(d(2026, 10, 18), 600), t(d(2026, 8, 21), 600)]),
        hasLength(1),
      );
    });

    test('a lo más seis, y sin los que ya no se pueden capturar', () {
      final many = [
        for (var i = 1; i <= 8; i++)
          for (var k = 0; k < 2; k++)
            t(d(2026, 10, 10 + k), i * 100, category: i),
      ];
      expect(frequent(many), hasLength(6));
      expect(frequent(many, usable: (x) => x.categoryId <= 2), hasLength(2));
    });
  });

  group('en la app', () {
    Future<AppState> withTwo({
      int? Function(AppState)? account,
      int? Function(AppState)? debt,
    }) async {
      final s = await openTestState();
      await s.saveAccount(
        Account(
          name: 'BBVA débito',
          type: AccountType.debit,
          openingCents: 100000,
          openingDate: d(2026, 10, 1),
        ),
      );
      await s.saveAccount(
        Account(
          name: 'Efectivo',
          type: AccountType.cash,
          openingCents: 50000,
          openingDate: d(2026, 10, 1),
        ),
      );
      await s.saveDebt(
        Debt(
          name: 'BBVA Azul',
          type: DebtType.card,
          openingCents: 0,
          openingDate: d(2026, 10, 1),
          cutDay: 12,
        ),
      );
      for (final day in [15, 17]) {
        await s.saveTxn(
          txn(
            s,
            date: d(2026, 10, day),
            cents: 4500,
            category: 'Antojos y café',
            note: 'Café',
          ).copyWith(
            accountId: () => account?.call(s),
            debtId: () => debt?.call(s),
          ),
        );
      }
      return s;
    }

    int cash(AppState s) =>
        s.accounts.firstWhere((a) => a.name == 'Efectivo').id!;

    test(
      'registrar uno copia todo con la fecha de hoy y mueve la cuenta',
      () async {
        final s = await withTwo(account: cash);
        final f = s.frequent.single;
        final saved = await s.registerFrequent(f, s.today);
        expect(s.txns.first.id, saved.id);
        expect(saved.date, s.today);
        expect(saved.note, 'Café');
        expect(saved.amountCents, 4500);
        expect(saved.nature, Nature.variable);
        expect(saved.accountId, cash(s));
        expect(s.frequent.single.times, 3);
        expect(
          s
              .accountStatusOf(s.accounts.firstWhere((a) => a.id == cash(s)))
              .balanceCents,
          50000 - 3 * 4500,
        );
        // "Deshacer".
        await s.deleteTxn(saved);
        expect(s.txns, hasLength(2));
        await s.repo.close();
      },
    );

    test(
      'si su cuenta ya no está, usa la principal; con tarjeta, ninguna',
      () async {
        final s = await withTwo(account: cash);
        await s.saveAccount(
          s.accounts
              .firstWhere((a) => a.id == cash(s))
              .copyWith(archived: true),
        );
        expect(s.frequentAccount(s.frequent.single), s.mainAccount!.id);
        await s.repo.close();

        final c = await withTwo(debt: (s) => s.debts.single.id);
        final saved = await c.registerFrequent(c.frequent.single, c.today);
        expect(saved.debtId, c.debts.single.id);
        expect(saved.accountId, isNull);
        await c.repo.close();
      },
    );

    test('una categoría archivada deja de ofrecerse', () async {
      final s = await withTwo();
      expect(s.frequent, hasLength(1));
      final id = categoryId(s, 'Antojos y café');
      await s.repo.db.update(
        'categories',
        {'archived': 1},
        where: 'id = ?',
        whereArgs: [id],
      );
      await s.reload();
      expect(s.frequent, isEmpty);
      await s.repo.close();
    });
  });

  test('searchTexts: categoría completa y con qué se pagó', () async {
    final s = await openTestState();
    await s.saveAccount(
      Account(
        name: 'Mercado Pago',
        type: AccountType.debit,
        openingCents: 0,
        openingDate: d(2026, 1, 1),
      ),
    );
    await s.saveTxn(
      txn(
        s,
        date: d(2026, 3, 2),
        cents: 320000,
        category: 'Mantenimiento y refacciones',
        note: 'Llantas',
      ).copyWith(accountId: () => s.accounts.single.id),
    );
    final text = s.searchTexts[s.txns.single.id]!;
    for (final word in ['llantas', 'vehiculo', 'mercado', '3,200']) {
      expect(text, contains(word));
    }
    await s.repo.close();
  });
}

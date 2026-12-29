import 'dart:io';

import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/database.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/data/repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Columnas de cada tabla, para comparar esquemas.
Future<Map<String, List<String>>> schemaOf(Database db) async {
  final tables = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type = 'table' "
    "AND name NOT LIKE 'sqlite_%' ORDER BY name",
  );
  return {
    for (final t in tables)
      t['name']! as String: [
        for (final c in await db.rawQuery('PRAGMA table_info(${t['name']})'))
          '${c['name']} ${c['type']}',
      ],
  };
}

void main() {
  sqfliteFfiInit();

  late Directory dir;
  late String path;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('cuentas_claras_');
    path = p.join(dir.path, 'cc.db');
  });
  tearDown(() => dir.delete(recursive: true));

  test('migrar v1 → v5 conserva los datos', () async {
    // BD como la dejaría la versión 1 de la app.
    final v1 = await openAppDatabase(
      factory: databaseFactoryFfi,
      path: path,
      version: 1,
    );
    expect(await v1.getVersion(), 1);
    final incomeCount = (await v1.query(
      'categories',
      where: "kind = 'income'",
    )).length;
    // La primera de la v1 es "Vivienda".
    final catId = (await v1.query('categories', limit: 1)).first['id'];
    await v1.insert('txns', {
      'date': '2026-10-01',
      'kind': 'expense',
      'nature': 'variable',
      'category_id': catId,
      'amount_cents': 12345,
      'note': 'Antes de migrar',
      'created_at': '2026-10-01T10:00:00.000',
    });
    await v1.insert('recurring', {
      'name': 'Renta',
      'kind': 'expense',
      'category_id': catId,
      'amount_cents': 850000,
      'frequency': 'monthly',
      'day': 1,
      'start_date': '2026-01-01',
      'generated_until': '2026-10-01',
    });
    await v1.insert('settings', {'key': 'savings_goal', 'value': '25'});
    await v1.close();

    final repo = await Repository.open(factory: databaseFactoryFfi, path: path);
    expect(await repo.db.getVersion(), kDbVersion);
    // Las de ingresos igual, "Ahorro" (tipo apartado) de la v3 y, en la v7,
    // "Vivienda" (con su movimiento y su fijo) pasa a ser Hogar › Renta.
    final cats = await repo.getCategories();
    expect(cats.where((c) => c.kind == TxnKind.income), hasLength(incomeCount));
    expect(cats.where((c) => c.kind == TxnKind.saving).single.name, 'Ahorro');
    final renta = cats.firstWhere((c) => c.id == catId);
    expect(renta.name, 'Renta');
    expect(cats.firstWhere((c) => c.id == renta.parentId).name, 'Hogar');
    final t = (await repo.getAllTxns()).single;
    expect(t.amountCents, 12345);
    expect(t.note, 'Antes de migrar');
    expect(t.debtId, isNull);
    final r = (await repo.getRecurring()).single;
    expect(r.generatedUntil, DateTime.utc(2026, 10, 1));
    expect(r.debtId, isNull);
    expect(await repo.getSetting('savings_goal'), '25');

    // Las tablas nuevas ya se pueden usar.
    expect(await repo.getDebts(), isEmpty);
    final id = await repo.insertDebt(
      Debt(
        name: 'Moto',
        type: DebtType.loan,
        openingCents: 100000,
        openingDate: DateTime.utc(2026, 10, 19),
      ),
    );
    expect((await repo.getDebts()).single.id, id);
    expect(await repo.db.query('set_asides'), isEmpty);
    // Sin ingresos de sueldo no hay periodos; la renta no es cobro manual.
    expect(await repo.getPeriods(), isEmpty);
    expect(r.manual, isFalse);
    await repo.close();
  });

  test('migrar v3 → v4 solo agrega las palomitas', () async {
    final v3 = await openAppDatabase(
      factory: databaseFactoryFfi,
      path: path,
      version: 3,
    );
    final catCount = (await v3.query('categories')).length;
    await v3.close();
    final v4 = await openAppDatabase(
      factory: databaseFactoryFfi,
      path: path,
      version: 4,
    );
    expect(await v4.query('categories'), hasLength(catCount));
    expect(await v4.query('set_asides'), isEmpty);
    await v4.close();
  });

  /// Sumas de control de una BD: cuántas filas y cuántos centavos. Sin
  /// categorías: la v7 reagrupa las de gastos (§5n, su prueba va aparte).
  Future<Map<String, Object?>> totals(Database db) async => {
    for (final t in ['recurring', 'txns', 'set_asides'])
      t: (await db.query(t)).length,
    'cents': (await db.rawQuery('SELECT SUM(amount_cents) AS s FROM txns'))
        .first['s'],
  };

  test('migrar v4 → v5: el sueldo quincenal pasa a cobro manual y el primer '
      'periodo empieza en el último sueldo, sin perder nada', () async {
    final v4 = await openAppDatabase(
      factory: databaseFactoryFfi,
      path: path,
      version: 4,
    );
    Future<int> cat(String name) async =>
        (await v4.query(
              'categories',
              where: 'name = ?',
              whereArgs: [name],
            )).first['id']!
            as int;
    final sueldoCat = await cat('Sueldo');
    final comida = await cat('Comida fuera');
    final sueldo = await v4.insert('recurring', {
      'name': 'Sueldo',
      'kind': 'income',
      'category_id': sueldoCat,
      'amount_cents': 1500000,
      'frequency': 'biweekly',
      'day': 15,
      'start_date': '2026-10-01',
      'generated_until': '2026-10-19',
    });
    await v4.insert('recurring', {
      'name': 'Renta',
      'kind': 'expense',
      'category_id': await cat('Vivienda'),
      'amount_cents': 850000,
      'frequency': 'monthly',
      'day': 1,
      'start_date': '2026-10-01',
      'generated_until': '2026-10-19',
    });
    Future<int> addTxn(
      String date,
      String kind,
      int category,
      int cents, {
      int? recurringId,
    }) => v4.insert('txns', {
      'date': date,
      'kind': kind,
      'nature': recurringId == null ? 'variable' : 'fixed',
      'category_id': category,
      'amount_cents': cents,
      'recurring_id': recurringId,
      'created_at': '${date}T10:00:00.000',
    });
    await addTxn(
      '2026-09-30',
      'income',
      sueldoCat,
      1500000,
      recurringId: sueldo,
    );
    final oct15 = await addTxn(
      '2026-10-15',
      'income',
      sueldoCat,
      1500000,
      recurringId: sueldo,
    );
    await addTxn('2026-10-16', 'expense', comida, 45000);
    // Un ingreso de sueldo con fecha futura no abre el periodo.
    await addTxn('2026-11-30', 'income', sueldoCat, 99900);
    await v4.insert('set_asides', {
      'recurring_id': sueldo,
      'quincena': '2026-10-1',
      'amount_cents': 75,
      'created_at': '2026-10-15T10:00:00.000',
    });
    final before = await totals(v4);
    await v4.close();

    final repo = await Repository.open(
      factory: databaseFactoryFfi,
      path: path,
      clock: () => DateTime(2026, 10, 19, 10),
    );
    expect(await repo.db.getVersion(), kDbVersion);
    expect(await totals(repo.db), before);
    final recurring = await repo.getRecurring();
    expect(
      {for (final r in recurring) r.name: r.manual},
      {'Sueldo': true, 'Renta': false},
    );
    final period = (await repo.getPeriods()).single;
    expect(
      (period.startDate, period.endDate, period.incomeTxnId, period.carryCents),
      (DateTime.utc(2026, 10, 15), null, oct15, 0),
    );

    // Ya no se genera el sueldo solo; la renta sí.
    expect(await repo.generateDue(DateTime.utc(2026, 11, 1)), 1);
    await repo.close();
  });

  test(
    'restaurar un respaldo de la v4 lo pone al día como la migración',
    () async {
      final repo = await Repository.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
        clock: () => DateTime(2026, 10, 19, 10),
      );
      final sueldoCat = (await repo.getCategories())
          .firstWhere((c) => c.name == 'Sueldo')
          .id!;
      await repo.insertRecurring(
        Recurring(
          name: 'Sueldo',
          kind: TxnKind.income,
          categoryId: sueldoCat,
          amountCents: 1500000,
          frequency: Frequency.biweekly,
          day: 15,
          startDate: DateTime.utc(2026, 9, 15),
        ),
      );
      expect(await repo.generateDue(DateTime.utc(2026, 10, 19)), 3);
      final snap = await repo.exportSnapshot();
      // Así se veía un respaldo de la v4: sin periodos ni `manual`.
      final old = {
        ...snap,
        'db_version': 4,
        'recurring': [
          for (final r in snap['recurring']! as List)
            {...(r as Map<String, Object?>)}..remove('manual'),
        ],
      }..remove('periods');
      await repo.restoreSnapshot(old);

      expect((await repo.getRecurring()).single.manual, isTrue);
      final period = (await repo.getPeriods()).single;
      expect(period.startDate, DateTime.utc(2026, 10, 15));
      expect(await repo.getAllTxns(), hasLength(3));
      await repo.close();
    },
  );

  test(
    'migrar v5 → v6: la tarjeta queda sin configurar y no se pierde nada',
    () async {
      final v5 = await openAppDatabase(
        factory: databaseFactoryFfi,
        path: path,
        version: 5,
        clock: () => DateTime(2026, 10, 31, 10),
      );
      final cat = (await v5.query('categories', limit: 1)).first['id'];
      final card = await v5.insert('debts', {
        'name': 'BBVA Azul',
        'type': 'card',
        'opening_cents': 450000,
        'opening_date': '2026-10-01',
        'limit_cents': 3000000,
        'closed': 0,
      });
      await v5.insert('txns', {
        'date': '2026-10-20',
        'kind': 'expense',
        'nature': 'variable',
        'category_id': cat,
        'amount_cents': 120000,
        'created_at': '2026-10-20T10:00:00.000',
        'debt_id': card,
      });
      await v5.insert('debt_moves', {
        'debt_id': card,
        'date': '2026-10-25',
        'kind': 'payment',
        'amount_cents': -450000,
        'created_at': '2026-10-25T10:00:00.000',
      });
      final before = await totals(v5);
      final moves = await v5.query('debt_moves');
      await v5.close();

      final repo = await Repository.open(
        factory: databaseFactoryFfi,
        path: path,
        clock: () => DateTime(2026, 10, 31, 10),
      );
      expect(await repo.db.getVersion(), kDbVersion);
      expect(await totals(repo.db), before);
      // La v8 agrega la cuenta (vacía) a los pagos.
      expect([
        for (final m in await repo.db.query('debt_moves'))
          {...m}..remove('account_id'),
      ], moves);
      final debt = (await repo.getDebts()).single;
      expect(
        (
          debt.name,
          debt.openingCents,
          debt.limitCents,
          debt.cutDay,
          debt.dueDays,
        ),
        ('BBVA Azul', 450000, 3000000, null, 20),
      );
      expect(debt.isConfiguredCard, isFalse);
      // Sin día de corte no se crean ciclos.
      await repo.ensureCardCycles(DateTime.utc(2026, 10, 31));
      expect(await repo.getCardCycles(), isEmpty);

      // Un respaldo de la v5 (sin ciclos ni columnas nuevas) se restaura.
      final snap = await repo.exportSnapshot();
      final old = {
        ...snap,
        'db_version': 5,
        'debts': [
          for (final d in snap['debts']! as List)
            {...(d as Map<String, Object?>)}
              ..remove('cut_day')
              ..remove('due_days'),
        ],
      }..remove('card_cycles');
      await repo.restoreSnapshot(old);
      expect((await repo.getDebts()).single.dueDays, 20);
      expect(await repo.getCardCycles(), isEmpty);
      expect(await totals(repo.db), before);
      await repo.close();
    },
  );

  test('migrar v7 → v8: sin cuentas y sin perder nada', () async {
    final v7 = await openAppDatabase(
      factory: databaseFactoryFfi,
      path: path,
      version: 7,
    );
    final cat = (await v7.query(
      'categories',
      where: "name = 'Despensa'",
    )).first['id'];
    await v7.insert('txns', {
      'date': '2026-12-01',
      'kind': 'expense',
      'nature': 'variable',
      'category_id': cat,
      'amount_cents': 124530,
      'created_at': '2026-12-01T10:00:00.000',
    });
    await v7.insert('txns', {
      'date': '2026-12-02',
      'kind': 'saving',
      'nature': 'variable',
      'category_id': (await v7.query(
        'categories',
        where: "kind = 'saving'",
      )).first['id'],
      'amount_cents': 300000,
      'created_at': '2026-12-02T10:00:00.000',
    });
    final before = await totals(v7);
    await v7.close();

    final repo = await Repository.open(factory: databaseFactoryFfi, path: path);
    expect(await repo.db.getVersion(), kDbVersion);
    expect(await totals(repo.db), before);
    expect(await repo.getAccounts(), isEmpty);
    expect(await repo.getAccountMoves(), isEmpty);
    final txns = await repo.getAllTxns();
    expect(
      txns.every((t) => t.accountId == null && t.toAccountId == null),
      isTrue,
    );
    await repo.close();
  });

  test('migrar v8 → v9: tarjeta sin tasa ni compras a meses, sin perder '
      'nada', () async {
    final v8 = await openAppDatabase(
      factory: databaseFactoryFfi,
      path: path,
      version: 8,
    );
    final debtId = await v8.insert('debts', {
      'name': 'BBVA Azul',
      'type': 'card',
      'opening_cents': 0,
      'opening_date': '2026-10-31',
      'closed': 0,
      'cut_day': 12,
      'due_days': 20,
    });
    await v8.insert('card_cycles', {
      'debt_id': debtId,
      'cut_date': '2026-10-12',
      'due_date': '2026-11-03',
      'due_manual': 1,
      'real_cents': 0,
    });
    final cat = (await v8.query(
      'categories',
      where: "name = 'Despensa'",
    )).first['id'];
    await v8.insert('txns', {
      'date': '2026-12-01',
      'kind': 'expense',
      'nature': 'variable',
      'category_id': cat,
      'amount_cents': 124530,
      'created_at': '2026-12-01T10:00:00.000',
      'debt_id': debtId,
    });
    final before = await totals(v8);
    await v8.close();

    final repo = await Repository.open(factory: databaseFactoryFfi, path: path);
    expect(await repo.db.getVersion(), kDbVersion);
    expect(await totals(repo.db), before);
    final card = (await repo.getDebts()).single;
    expect((card.cutDay, card.rateBp, card.catBp), (12, null, null));
    final cycle = (await repo.getCardCycles()).single;
    expect(
      (cycle.realCents, cycle.minCents, cycle.interestTxnId),
      (0, null, null),
    );
    expect(await repo.getPlans(), isEmpty);
    expect((await repo.getAllTxns()).single.planId, isNull);
    await repo.close();
  });

  test(
    'migrar v9 → v10: los movimientos quedan en pesos, sin moneda',
    () async {
      final v9 = await openAppDatabase(
        factory: databaseFactoryFfi,
        path: path,
        version: 9,
      );
      final cat = (await v9.query(
        'categories',
        where: "name = 'Despensa'",
      )).first['id'];
      await v9.insert('txns', {
        'date': '2026-12-01',
        'kind': 'expense',
        'nature': 'variable',
        'category_id': cat,
        'amount_cents': 124530,
        'created_at': '2026-12-01T10:00:00.000',
      });
      final before = await totals(v9);
      await v9.close();

      final repo = await Repository.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      expect(await repo.db.getVersion(), kDbVersion);
      expect(await totals(repo.db), before);
      final t = (await repo.getAllTxns()).single;
      expect(
        (t.amountCents, t.currency, t.foreignCents, t.rateE4, t.isForeign),
        (124530, null, null, null, false),
      );
      await repo.close();
    },
  );

  test('migrar v10 → v11: sin metas y con los apartados de siempre', () async {
    final v10 = await openAppDatabase(
      factory: databaseFactoryFfi,
      path: path,
      version: 10,
    );
    final cat = (await v10.query(
      'categories',
      where: "kind = 'saving'",
    )).first['id'];
    await v10.insert('txns', {
      'date': '2026-12-15',
      'kind': 'saving',
      'nature': 'variable',
      'category_id': cat,
      'amount_cents': 200000,
      'created_at': '2026-12-15T10:00:00.000',
    });
    await v10.insert('recurring', {
      'name': 'Ahorro',
      'kind': 'saving',
      'category_id': cat,
      'amount_cents': 200000,
      'frequency': 'biweekly',
      'day': 15,
      'start_date': '2026-12-31',
    });
    final before = await totals(v10);
    await v10.close();

    final repo = await Repository.open(factory: databaseFactoryFfi, path: path);
    expect(await repo.db.getVersion(), kDbVersion);
    expect(await totals(repo.db), before);
    expect(await repo.getGoals(), isEmpty);
    expect((await repo.getAllTxns()).single.goalId, isNull);
    expect((await repo.getRecurring()).single.goalId, isNull);
    await repo.close();
  });

  test('migrar v11 → v12: las deudas siguen igual, sin pago al mes', () async {
    final v11 = await openAppDatabase(
      factory: databaseFactoryFfi,
      path: path,
      version: 11,
    );
    await v11.insert('debts', {
      'name': 'Moto',
      'type': 'loan',
      'opening_cents': 1800000,
      'opening_date': '2026-12-01',
      'installments': 10,
    });
    final before = await totals(v11);
    await v11.close();

    final repo = await Repository.open(factory: databaseFactoryFfi, path: path);
    expect(await repo.db.getVersion(), kDbVersion);
    expect(await totals(repo.db), before);
    final moto = (await repo.getDebts()).single;
    expect(moto.openingCents, 1800000);
    expect(moto.installments, 10);
    expect(moto.payCents, isNull);
    await repo.close();
  });

  test('migrar v12 → v13: las compras a meses siguen igual', () async {
    final v12 = await openAppDatabase(
      factory: databaseFactoryFfi,
      path: path,
      version: 12,
    );
    final cat = (await v12.query(
      'categories',
      where: "kind = 'expense'",
    )).first['id'];
    final debt = await v12.insert('debts', {
      'name': 'Coppel',
      'type': 'store',
      'opening_cents': 0,
      'opening_date': '2026-10-01',
    });
    await v12.insert('plans', {
      'debt_id': debt,
      'name': 'Refri',
      'category_id': cat,
      'purchase_date': '2026-10-05',
      'total_cents': 1200000,
      'installments': 12,
      'frequency': 'monthly',
      'first_date': '2026-11-05',
      'generated': 2,
      'created_at': '2026-10-05T10:00:00.000',
    });
    final before = await totals(v12);
    await v12.close();

    final repo = await Repository.open(factory: databaseFactoryFfi, path: path);
    expect(await repo.db.getVersion(), kDbVersion);
    expect(await totals(repo.db), before);
    final refri = (await repo.getPlans()).single;
    expect((refri.generated, refri.prior), (2, 0));
    expect(refri.remainingCents, 1000000);
    await repo.close();
  });

  test('migrar v13 → v14: todo sigue igual y nadie le debe', () async {
    final v13 = await openAppDatabase(
      factory: databaseFactoryFfi,
      path: path,
      version: 13,
    );
    final cat = (await v13.query(
      'categories',
      where: "kind = 'income'",
    )).first['id'];
    final txn = await v13.insert('txns', {
      'date': '2026-12-15',
      'kind': 'income',
      'nature': 'fixed',
      'category_id': cat,
      'amount_cents': 1000000,
      'created_at': '2026-12-15T10:00:00.000',
    });
    await v13.insert('periods', {
      'start_date': '2026-12-15',
      'income_txn_id': txn,
    });
    final before = await totals(v13);
    await v13.close();

    final repo = await Repository.open(factory: databaseFactoryFfi, path: path);
    expect(await repo.db.getVersion(), kDbVersion);
    expect(await totals(repo.db), before);
    expect(await repo.getLendings(), isEmpty);
    expect(await repo.getLendingMoves(), isEmpty);
    await repo.recalcPeriods();
    expect((await repo.getPeriods()).single.carryCents, 0);
    await repo.close();
  });

  test('migrar v14 → v15: los movimientos siguen sueltos', () async {
    final v14 = await openAppDatabase(
      factory: databaseFactoryFfi,
      path: path,
      version: 14,
    );
    await v14.insert('txns', {
      'date': '2026-12-20',
      'kind': 'expense',
      'nature': 'variable',
      'category_id': 1,
      'amount_cents': 135000,
      'created_at': '2026-12-20T10:00:00.000',
    });
    final before = await totals(v14);
    await v14.close();

    final repo = await Repository.open(factory: databaseFactoryFfi, path: path);
    expect(await repo.db.getVersion(), kDbVersion);
    expect(await totals(repo.db), before);
    expect((await repo.getAllTxns()).single.splitId, isNull);
    await repo.close();
  });

  test('migrar v15 → v16: marca los gastos fijos de Suscripciones', () async {
    final v15 = await openAppDatabase(
      factory: databaseFactoryFfi,
      path: path,
      version: 15,
    );
    Future<Object?> idOf(String name) async => (await v15.query(
      'categories',
      where: "name = ? AND kind = 'expense'",
      whereArgs: [name],
    )).first['id'];
    for (final (name, category) in [
      ('Netflix', 'Streaming'),
      ('Club', 'Suscripciones'),
      ('Renta', 'Renta'),
    ]) {
      await v15.insert('recurring', {
        'name': name,
        'kind': 'expense',
        'category_id': await idOf(category),
        'amount_cents': 21900,
        'frequency': 'monthly',
        'day': 5,
        'start_date': '2026-12-05',
      });
    }
    final before = await totals(v15);
    await v15.close();

    final repo = await Repository.open(factory: databaseFactoryFfi, path: path);
    expect(await repo.db.getVersion(), kDbVersion);
    expect(await totals(repo.db), before);
    expect(
      {for (final r in await repo.getRecurring()) r.name: r.subscription},
      {'Netflix': true, 'Club': true, 'Renta': false},
    );
    await repo.close();
  });

  test('migrar v16 → v17: deudas y palomitas siguen igual', () async {
    final v16 = await openAppDatabase(
      factory: databaseFactoryFfi,
      path: path,
      version: 16,
    );
    await v16.insert('debts', {
      'name': 'BBVA Azul',
      'type': 'card',
      'opening_cents': 0,
      'opening_date': '2026-10-31',
      'cut_day': 12,
    });
    await v16.insert('set_asides', {
      'recurring_id': 1,
      'quincena': '2026-12-1',
      'amount_cents': 25000,
      'created_at': '2026-12-15T10:00:00.000',
    });
    final before = await totals(v16);
    await v16.close();

    final repo = await Repository.open(factory: databaseFactoryFfi, path: path);
    expect(await repo.db.getVersion(), kDbVersion);
    expect(await totals(repo.db), before);
    final card = (await repo.getDebts()).single;
    expect((card.cutDay, card.accountId), (12, null));
    expect((await repo.getSetAsides()).single.amountCents, 25000);
    expect(await repo.getPaymentMarks(), isEmpty);
    await repo.close();
  });

  test('una BD nueva y una migrada tienen el mismo esquema', () async {
    final old = await openAppDatabase(
      factory: databaseFactoryFfi,
      path: path,
      version: 1,
    );
    await old.close();
    final migrated = await openAppDatabase(
      factory: databaseFactoryFfi,
      path: path,
    );
    final fresh = await openAppDatabase(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    expect(await schemaOf(migrated), await schemaOf(fresh));
    await migrated.close();
    await fresh.close();
  });
}

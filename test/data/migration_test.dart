import 'dart:io';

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

  test('migrar v1 → v4 conserva los datos', () async {
    // BD como la dejaría la versión 1 de la app.
    final v1 = await openAppDatabase(
      factory: databaseFactoryFfi,
      path: path,
      version: 1,
    );
    expect(await v1.getVersion(), 1);
    final catCount = (await v1.query('categories')).length;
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
    // Las de antes, más "Ahorro" (tipo apartado) que agrega la v3.
    final cats = await repo.getCategories();
    expect(cats, hasLength(catCount + 1));
    expect(cats.where((c) => c.kind == TxnKind.saving).single.name, 'Ahorro');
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
    expect(await repo.getSetAsides(), isEmpty);
    await repo.markSetAside(
      SetAside(
        recurringId: r.id!,
        quincena: '2026-10-1',
        amountCents: 425000,
        createdAt: DateTime(2026, 10, 19),
      ),
    );
    expect((await repo.getSetAsides()).single.amountCents, 425000);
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
    final repo = await Repository.open(factory: databaseFactoryFfi, path: path);
    expect(await repo.getCategories(), hasLength(catCount));
    expect(await repo.getSetAsides(), isEmpty);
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

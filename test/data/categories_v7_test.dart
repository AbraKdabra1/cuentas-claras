import 'dart:io';

import 'package:cuentas_claras/data/database.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/data/repository.dart';
import 'package:cuentas_claras/data/seed.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Fase 17 (CLAUDE.md §5n): categorías con subcategorías, esquema v7.

/// "Hogar › Despensa" para una subcategoría; el nombre para una principal.
String label(List<Category> all, Category c) {
  final parent = c.parentId == null
      ? null
      : all.firstWhere((x) => x.id == c.parentId);
  return parent == null ? c.name : '${parent.name} › ${c.name}';
}

List<String> expenseLabels(List<Category> all) => [
  for (final c in all)
    if (c.kind == TxnKind.expense) label(all, c),
];

Category named(List<Category> all, String name, {String? parent}) =>
    all.firstWhere(
      (c) =>
          c.name == name &&
          (parent == null || label(all, c) == '$parent › $name'),
    );

void main() {
  sqfliteFfiInit();

  test('nombre de una general que se queda como subcategoría', () {
    expect(keptSubcategoryName('Salud', 'Salud'), 'Otros');
    expect(keptSubcategoryName('Vehículo (moto/auto)', 'Vehículo'), 'Otros');
    expect(
      keptSubcategoryName('Servicios (luz, agua, gas, internet)', 'Hogar'),
      'Servicios',
    );
    expect(keptSubcategoryName('Escuela', 'Educación'), 'Escuela');
  });

  test('una instalación nueva trae los grupos con sus subcategorías', () async {
    final repo = await Repository.open(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    addTearDown(repo.close);
    final cats = await repo.getCategories();
    final expense = [
      for (final c in cats)
        if (c.kind == TxnKind.expense) c,
    ];
    final tops = [
      for (final c in expense)
        if (c.parentId == null) c,
    ]..sort((a, b) => a.sort.compareTo(b.sort));
    // Los grupos en orden y, después, las que no tienen subcategorías.
    expect(tops.map((c) => c.name), [
      for (final g in kCategoryGroupsV7) g.name,
      'Mascotas',
      'Regalos',
      'Deudas y tarjetas',
      'Otros',
    ]);
    for (final g in kCategoryGroupsV7) {
      final group = named(cats, g.name);
      final subs = [
        for (final c in expense)
          if (c.parentId == group.id) c,
      ]..sort((a, b) => a.sort.compareTo(b.sort));
      expect(subs.map((c) => c.name), [for (final s in g.subs) s.name]);
      // Cada subcategoría con el color de su grupo.
      expect(subs.every((c) => c.color == g.color), isTrue);
    }
    // Las generales sin movimientos se repartieron y ya no están.
    for (final old in [
      'Vivienda',
      'Servicios (luz, agua, gas, internet)',
      'Comida fuera',
      'Escuela',
      'Entretenimiento',
      'Ropa y cuidado personal',
      'Vehículo (moto/auto)',
      'Servicios',
    ]) {
      expect(expense.any((c) => c.name == old), isFalse, reason: old);
    }
    expect(expense.where((c) => c.name == 'Otros'), hasLength(1));
    // Ingresos sin cambios ni subcategorías; sin presupuestos precargados.
    expect(
      [
        for (final c in cats)
          if (c.kind == TxnKind.income) c.name,
      ],
      [for (final c in kSeedIncomeCategories) c.name],
    );
    expect(cats.every((c) => c.budgetCents == null), isTrue);
    expect(
      cats
          .where((c) => c.parentId != null)
          .every((c) => c.kind == TxnKind.expense),
      isTrue,
    );

    // Volver a agrupar no hace nada.
    await applyCategoryGroupsV7(repo.db);
    expect(await repo.getCategories(), hasLength(cats.length));
  });

  group('migrar v6 → v7', () {
    late Directory dir;
    late String path;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('cuentas_claras_v7_');
      path = p.join(dir.path, 'cc.db');
    });
    tearDown(() => dir.delete(recursive: true));

    test('agrupa sin perder movimientos, fijos ni presupuestos', () async {
      final v6 = await openAppDatabase(
        factory: databaseFactoryFfi,
        path: path,
        version: 6,
      );
      Future<int> cat(String name) async =>
          (await v6.query(
                'categories',
                where: 'name = ?',
                whereArgs: [name],
              )).first['id']!
              as int;
      final vivienda = await cat('Vivienda');
      final comida = await cat('Comida fuera');
      final transporte = await cat('Transporte');
      final servicios = await cat('Servicios (luz, agua, gas, internet)');
      final vehiculo = await cat('Vehículo (moto/auto)');
      final salud = await cat('Salud');
      final sueldo = await cat('Sueldo');
      // Una categoría propia de Abraham.
      final cafe = await v6.insert('categories', {
        'name': 'Café',
        'kind': 'expense',
        'icon': 'coffee',
        'color': 0xFF6D4C41,
        'sort': 15,
        'archived': 0,
      });
      await v6.update(
        'categories',
        {'budget_cents': 300000},
        where: 'id = ?',
        whereArgs: [comida],
      );
      await v6.update(
        'categories',
        {'budget_cents': 90000},
        where: 'id = ?',
        whereArgs: [servicios],
      );
      Future<void> addTxn(int category, int cents, {String kind = 'expense'}) =>
          v6.insert('txns', {
            'date': '2026-11-20',
            'kind': kind,
            'nature': 'variable',
            'category_id': category,
            'amount_cents': cents,
            'created_at': '2026-11-20T10:00:00.000',
          });
      await addTxn(vivienda, 850000);
      await addTxn(comida, 45000);
      await addTxn(transporte, 3000);
      await addTxn(cafe, 6000);
      await addTxn(sueldo, 1500000, kind: 'income');
      await v6.insert('recurring', {
        'name': 'Seguro de la moto',
        'kind': 'expense',
        'category_id': vehiculo,
        'amount_cents': 120000,
        'frequency': 'annual',
        'day': 5,
        'start_date': '2027-03-05',
        'manual': 0,
      });
      final txnsBefore = await v6.query('txns', orderBy: 'id');
      final recurringBefore = await v6.query('recurring', orderBy: 'id');
      await v6.close();

      final repo = await Repository.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      addTearDown(repo.close);
      expect(await repo.db.getVersion(), kDbVersion);
      // Movimientos y fijos tal cual: mismas categorías (por id). La v8 les
      // agrega columnas de cuenta (vacías).
      Future<List<Map<String, Object?>>> rows(String table) async => [
        for (final r in await repo.db.query(table, orderBy: 'id'))
          {...r}
            ..remove('account_id')
            ..remove('to_account_id')
            ..remove('plan_id')
            ..remove('currency')
            ..remove('foreign_cents')
            ..remove('rate_e4')
            ..remove('goal_id')
            ..remove('subscription')
            ..remove('split_id'),
      ];
      expect(await rows('txns'), txnsBefore);
      expect(await rows('recurring'), recurringBefore);

      final cats = await repo.getCategories();
      Category byId(int id) => cats.firstWhere((c) => c.id == id);
      // Las que se vuelven subcategoría conservan id, movimientos y
      // presupuesto, con el color de su grupo.
      expect(label(cats, byId(vivienda)), 'Hogar › Renta');
      expect(label(cats, byId(comida)), 'Comida › Restaurantes');
      expect(byId(comida).budgetCents, 300000);
      expect(byId(comida).color, named(cats, 'Comida').color);
      // Las generales que se usaban se quedan dentro de su grupo.
      expect(label(cats, byId(transporte)), 'Transporte › Otros');
      expect(label(cats, byId(vehiculo)), 'Vehículo › Otros');
      expect(label(cats, byId(servicios)), 'Hogar › Servicios');
      expect(byId(servicios).budgetCents, 90000);
      // Después de las subcategorías nuevas.
      expect(
        byId(transporte).sort,
        greaterThan(named(cats, 'Gasolina', parent: 'Transporte').sort),
      );
      // Las que no se usaban se borran.
      expect(cats.any((c) => c.id == salud), isFalse);
      // La propia queda como principal, después de los grupos.
      final tops = [
        for (final c in cats)
          if (c.kind == TxnKind.expense && c.parentId == null) c,
      ]..sort((a, b) => a.sort.compareTo(b.sort));
      expect(tops.last.name, 'Café');
      expect(byId(cafe).parentId, isNull);
      expect(byId(sueldo).parentId, isNull);
      // Cada movimiento sigue con una categoría que existe.
      final ids = {for (final c in cats) c.id};
      for (final t in await repo.getAllTxns()) {
        expect(ids, contains(t.categoryId));
      }
    });
  });

  test('restaurar un respaldo de la v6 agrupa como la migración', () async {
    // Las categorías como venían en un respaldo de la v6.
    final v6 = await openAppDatabase(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
      version: 6,
    );
    final oldCats = await v6.query('categories');
    await v6.close();
    int oldId(String name) =>
        oldCats.firstWhere((c) => c['name'] == name)['id']! as int;

    final repo = await Repository.open(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    addTearDown(repo.close);
    final snap = await repo.exportSnapshot();
    snap
      ..['db_version'] = 6
      ..['categories'] = oldCats
      ..['txns'] = [
        for (final (i, (name, cents)) in [
          ('Súper y despensa', 124530),
          ('Salud', 30000),
        ].indexed)
          {
            'id': i + 1,
            'date': '2026-11-2${i + 1}',
            'kind': 'expense',
            'nature': 'variable',
            'category_id': oldId(name),
            'amount_cents': cents,
            'created_at': '2026-11-21T10:00:00.000',
          },
      ];
    await repo.restoreSnapshot(snap);

    final cats = await repo.getCategories();
    final txns = await repo.getAllTxns();
    String txnLabel(int cents) => label(
      cats,
      cats.firstWhere(
        (c) =>
            c.id == txns.firstWhere((t) => t.amountCents == cents).categoryId,
      ),
    );
    expect(txnLabel(124530), 'Hogar › Despensa');
    expect(txnLabel(30000), 'Salud › Otros');
    expect(cats.any((c) => c.name == 'Vivienda'), isFalse);
    expect(expenseLabels(cats), contains('Hogar › Renta'));
  });

  test('borrar todo deja las categorías de una instalación nueva', () async {
    final repo = await Repository.open(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    addTearDown(repo.close);
    final fresh = expenseLabels(await repo.getCategories());
    await repo.resetAll();
    expect(expenseLabels(await repo.getCategories()), fresh);
  });
}

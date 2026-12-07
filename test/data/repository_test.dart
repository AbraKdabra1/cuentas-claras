import 'package:cuentas_claras/core/dates.dart';
import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/backup.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/data/repository.dart';
import 'package:cuentas_claras/data/seed.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

DateTime d(int y, int m, int day) => DateTime.utc(y, m, day);

Future<Repository> openMemoryRepo() => Repository.open(
  factory: databaseFactoryFfi,
  path: inMemoryDatabasePath,
  clock: () => DateTime(2026, 10, 18, 9),
);

Future<int> firstCategory(Repository repo, TxnKind kind) async =>
    (await repo.getCategories()).firstWhere((c) => c.kind == kind).id!;

void main() {
  sqfliteFfiInit();

  late Repository repo;

  setUp(() async => repo = await openMemoryRepo());
  tearDown(() => repo.close());

  test('siembra las categorías iniciales sin "Ahorro" como gasto', () async {
    final cats = await repo.getCategories();
    final expense = cats.where((c) => c.kind == TxnKind.expense);
    // Los grupos de la v7 con sus subcategorías y las 4 sin subcategorías
    // (Mascotas, Regalos, Deudas y tarjetas y Otros); detalle en
    // categories_v7_test.dart.
    final subs = kCategoryGroupsV7.fold(0, (n, g) => n + g.subs.length);
    expect(expense, hasLength(kCategoryGroupsV7.length + subs + 4));
    expect(
      cats.where((c) => c.kind == TxnKind.income),
      hasLength(kSeedIncomeCategories.length),
    );
    // Lo que no se gasta es el ahorro: "Ahorro" no es un gasto, sino la
    // única categoría de apartados (la crea la migración v3).
    expect(
      expense.any((c) => c.name.toLowerCase().contains('ahorro')),
      isFalse,
    );
    final saving = cats.where((c) => c.kind == TxnKind.saving).single;
    expect(saving.name, 'Ahorro');
    expect(saving.icon, 'savings');
    expect(cats.every((c) => c.budgetCents == null), isTrue);
  });

  group('generateDue', () {
    late int rentId;

    setUp(() async {
      final cat = await firstCategory(repo, TxnKind.expense);
      rentId = await repo.insertRecurring(
        Recurring(
          name: 'Renta',
          kind: TxnKind.expense,
          categoryId: cat,
          amountCents: 850000,
          frequency: Frequency.monthly,
          day: 15,
          startDate: d(2026, 1, 15),
        ),
      );
    });

    test('mensual desde 15-ene con hoy = 18-oct genera 10', () async {
      expect(await repo.generateDue(d(2026, 10, 18)), 10);
      final txns = await repo.getAllTxns();
      expect(txns, hasLength(10));
      expect(txns.every((t) => t.nature == Nature.fixed), isTrue);
      expect(txns.every((t) => t.recurringId == rentId), isTrue);
      expect(txns.every((t) => t.note == 'Renta'), isTrue);
      expect(txns.map((t) => t.date).toSet(), {
        for (var m = 1; m <= 10; m++) d(2026, m, 15),
      });
      final r = (await repo.getRecurring()).single;
      expect(r.generatedUntil, d(2026, 10, 18));
    });

    test('volver a generar no duplica', () async {
      await repo.generateDue(d(2026, 10, 18));
      expect(await repo.generateDue(d(2026, 10, 18)), 0);
      expect(await repo.generateDue(d(2026, 11, 14)), 0);
      expect(await repo.getAllTxns(), hasLength(10));
    });

    test('avanzar a 16-nov agrega 1', () async {
      await repo.generateDue(d(2026, 10, 18));
      expect(await repo.generateDue(d(2026, 11, 16)), 1);
      final txns = await repo.getAllTxns();
      expect(txns, hasLength(11));
      expect(txns.first.date, d(2026, 11, 15));
    });

    test('pausar y reactivar no cobra lo pausado', () async {
      await repo.generateDue(d(2026, 10, 18));
      await repo.setRecurringActive(rentId, false, d(2026, 10, 18));
      // Mientras está pausado no genera (15-nov y 15-dic).
      expect(await repo.generateDue(d(2026, 12, 19)), 0);
      await repo.setRecurringActive(rentId, true, d(2026, 12, 20));
      expect(await repo.generateDue(d(2026, 12, 20)), 0);
      expect(await repo.getAllTxns(), hasLength(10));
      // Sigue normal después de reactivar.
      expect(await repo.generateDue(d(2027, 1, 15)), 1);
      expect(await repo.getAllTxns(), hasLength(11));
    });

    test('editar un fijo solo afecta pagos futuros', () async {
      await repo.generateDue(d(2026, 10, 18));
      final r = (await repo.getRecurring()).single;
      await repo.updateRecurring(r.copyWith(amountCents: 900000));
      expect(
        (await repo.getRecurring()).single.generatedUntil,
        d(2026, 10, 18),
      );
      await repo.generateDue(d(2026, 11, 15));
      final txns = await repo.getAllTxns();
      expect(txns.first.amountCents, 900000);
      expect(txns.skip(1).every((t) => t.amountCents == 850000), isTrue);
    });

    test('respeta la fecha de fin', () async {
      final r = (await repo.getRecurring()).single;
      await repo.updateRecurring(r.copyWith(endDate: () => d(2026, 3, 31)));
      expect(await repo.generateDue(d(2026, 10, 18)), 3);
    });

    test(
      'borrar un fijo conserva sus movimientos (o los borra si se pide)',
      () async {
        await repo.generateDue(d(2026, 10, 18));
        await repo.deleteRecurring(rentId);
        final txns = await repo.getAllTxns();
        expect(txns, hasLength(10));
        expect(txns.every((t) => t.recurringId == null), isTrue);
        expect(await repo.getRecurring(), isEmpty);

        final cat = await firstCategory(repo, TxnKind.income);
        final salaryId = await repo.insertRecurring(
          Recurring(
            name: 'Sueldo',
            kind: TxnKind.income,
            categoryId: cat,
            amountCents: 1500000,
            frequency: Frequency.biweekly,
            day: 15,
            startDate: d(2026, 10, 15),
          ),
        );
        expect(await repo.generateDue(d(2026, 10, 31)), 2);
        await repo.deleteRecurring(salaryId, deleteTxns: true);
        expect(await repo.getAllTxns(), hasLength(10));
      },
    );
  });

  test('categoría con movimientos se archiva; sin ellos se borra', () async {
    final cats = await repo.getCategories();
    final used = cats[0].id!;
    final unused = cats[1].id!;
    await repo.insertTxn(
      Txn(
        date: d(2026, 10, 18),
        kind: TxnKind.expense,
        nature: Nature.variable,
        categoryId: used,
        amountCents: 12000,
        createdAt: DateTime(2026, 10, 18),
      ),
    );
    expect(await repo.deleteOrArchiveCategory(used), isTrue);
    expect(await repo.deleteOrArchiveCategory(unused), isFalse);
    final after = await repo.getCategories();
    expect(after.firstWhere((c) => c.id == used).archived, isTrue);
    expect(after.any((c) => c.id == unused), isFalse);
    expect(
      (await repo.getCategories(includeArchived: false))
          .any((c) => c.id == used),
      isFalse,
    );
  });

  test('deshacer un borrado conserva el id', () async {
    final cat = await firstCategory(repo, TxnKind.expense);
    final id = await repo.insertTxn(
      Txn(
        date: d(2026, 10, 18),
        kind: TxnKind.expense,
        nature: Nature.oneTime,
        categoryId: cat,
        amountCents: 450050,
        note: 'Lavadora',
        createdAt: DateTime(2026, 10, 18),
      ),
    );
    final t = (await repo.getAllTxns()).single;
    await repo.deleteTxn(id);
    expect(await repo.getAllTxns(), isEmpty);
    await repo.insertTxn(t);
    final back = (await repo.getAllTxns()).single;
    expect(back.id, id);
    expect(back.note, 'Lavadora');
    expect(back.nature, Nature.oneTime);
  });

  test('ajustes', () async {
    expect(await repo.getSetting(SettingKeys.savingsGoal), isNull);
    await repo.setSetting(SettingKeys.savingsGoal, '25');
    await repo.setSetting(SettingKeys.savingsGoal, '30');
    expect(await repo.getSetting(SettingKeys.savingsGoal), '30');
  });

  group('respaldo JSON', () {
    test('restaurar en BD nueva conserva conteos y totales', () async {
      final exp = await firstCategory(repo, TxnKind.expense);
      final inc = await firstCategory(repo, TxnKind.income);
      await repo.insertCategory(
        const Category(
          name: 'Café ☕ y más',
          kind: TxnKind.expense,
          icon: 'restaurant',
          color: 0xFF795548,
          budgetCents: 80000,
        ),
      );
      await repo.insertRecurring(
        Recurring(
          name: 'Sueldo',
          kind: TxnKind.income,
          categoryId: inc,
          amountCents: 1800000,
          frequency: Frequency.biweekly,
          day: 15,
          startDate: d(2026, 1, 15),
        ),
      );
      await repo.insertRecurring(
        Recurring(
          name: 'Netflix',
          kind: TxnKind.expense,
          categoryId: exp,
          amountCents: 29900,
          frequency: Frequency.monthly,
          day: 3,
          startDate: d(2026, 2, 3),
          active: false,
        ),
      );
      await repo.generateDue(d(2026, 10, 18));
      for (var i = 0; i < 25; i++) {
        await repo.insertTxn(
          Txn(
            date: d(2026, 1 + i % 10, 1 + i),
            kind: TxnKind.expense,
            nature: i.isEven ? Nature.variable : Nature.oneTime,
            categoryId: exp,
            amountCents: 1000 + i * 137,
            note: i == 3 ? 'Señal "rara", con comas\ny salto' : null,
            createdAt: DateTime(2026, 10, 18, 10, i),
          ),
        );
      }
      await repo.deleteTxn((await repo.getAllTxns()).last.id!);
      await repo.setSetting(SettingKeys.savingsGoal, '20');

      Future<Map<String, Object>> summary(Repository r) async {
        final txns = await r.getAllTxns();
        return {
          'cats': (await r.getCategories()).length,
          'recurring': (await r.getRecurring()).length,
          'txns': txns.length,
          'total': txns.fold<int>(0, (s, t) => s + t.signedCents),
          'settings': await r.getAllSettings(),
          'gu': (await r.getRecurring()).map((x) => x.generatedUntil).toList(),
        };
      }

      final before = await summary(repo);
      final bytes = await Backup.toJsonBytes(repo);

      final fresh = await openMemoryRepo();
      addTearDown(fresh.close);
      expect(await fresh.getAllTxns(), isEmpty, reason: 'debe ser otra BD');
      await Backup.restoreFromJsonBytes(fresh, bytes);
      // Igual, más el último respaldo = día del respaldo (reloj: 18-oct).
      expect(await summary(fresh), {
        ...before,
        'settings': {
          ...before['settings']! as Map<String, String>,
          SettingKeys.lastBackup: '2026-10-18',
        },
      });

      // Mismos movimientos campo por campo (ids incluidos).
      final a = (await repo.getAllTxns()).map((t) => t.toMap()).toList();
      final b = (await fresh.getAllTxns()).map((t) => t.toMap()).toList();
      expect(b, a);

      // Un nuevo id después de restaurar no choca con los restaurados.
      final newId = await fresh.insertTxn(
        Txn(
          date: d(2026, 10, 18),
          kind: TxnKind.income,
          nature: Nature.variable,
          categoryId: inc,
          amountCents: 100,
          createdAt: DateTime(2026, 10, 18),
        ),
      );
      expect(a.any((m) => m['id'] == newId), isFalse);

      // Y generar ese mismo día no duplica los fijos restaurados.
      expect(await fresh.generateDue(d(2026, 10, 18)), 0);
    });

    test('rechaza archivos que no son respaldo y no borra nada', () async {
      await repo.insertTxn(
        Txn(
          date: d(2026, 10, 18),
          kind: TxnKind.expense,
          nature: Nature.variable,
          categoryId: await firstCategory(repo, TxnKind.expense),
          amountCents: 100,
          createdAt: DateTime(2026, 10, 18),
        ),
      );
      for (final bad in ['no es json', '[1,2]', '{"format":"otra"}']) {
        await expectLater(
          Backup.restoreFromJsonBytes(repo, bad.codeUnits),
          throwsA(isA<BackupException>()),
        );
      }
      await expectLater(
        repo.restoreSnapshot({
          'format': Repository.backupFormat,
          'db_version': 1,
          'categories': [
            {'name': 'Sin campos'},
          ],
        }),
        throwsA(isA<BackupException>()),
      );
      expect(await repo.getAllTxns(), hasLength(1));
    });

    test('nombre sugerido', () {
      expect(
        Backup.suggestedFileName(DateTime(2026, 10, 18)),
        'CuentasClaras-respaldo-2026-10-18.json',
      );
      expect(toYmd(d(2026, 10, 18)), '2026-10-18');
    });
  });
}

import 'dart:convert';

import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/backup.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/data/repository.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

/// Datos de todo tipo: movimientos, fijos (uno en pausa), una categoría
/// nueva, otra con presupuesto, otra archivada, deudas con movimientos y la
/// meta de ahorro.
Future<void> seedEverything(AppState s) async {
  await s.saveRecurring(
    Recurring(
      name: 'Renta',
      kind: TxnKind.expense,
      categoryId: categoryId(s, 'Renta'),
      amountCents: 850000,
      frequency: Frequency.monthly,
      day: 1,
      startDate: d(2026, 8, 1),
    ),
  );
  await s.saveRecurring(
    Recurring(
      name: 'Gym',
      kind: TxnKind.expense,
      categoryId: categoryId(s, 'Consultas'),
      amountCents: 59900,
      frequency: Frequency.monthly,
      day: 5,
      startDate: d(2026, 9, 5),
      active: false,
    ),
  );
  await s.saveCategory(
    const Category(
      name: 'Café',
      kind: TxnKind.expense,
      icon: 'coffee',
      color: 0xFF6D4C41,
      budgetCents: 40000,
    ),
  );
  for (final (day, cents, cat, note) in [
    (3, 12000, 'Café', 'Café con "leche", grande'),
    (12, 45000, 'Restaurantes', 'Tacos'),
    (18, 124530, 'Despensa', null),
  ]) {
    await s.saveTxn(
      txn(s, date: d(2026, 10, day), cents: cents, category: cat, note: note),
    );
  }
  final pets = s.categories.firstWhere((c) => c.name == 'Mascotas');
  await s.saveTxn(
    txn(s, date: d(2026, 9, 9), cents: 9900, category: 'Mascotas'),
  );
  await s.deleteOrArchiveCategory(pets);
  final card = await s.saveDebt(
    Debt(
      name: 'BBVA',
      type: DebtType.card,
      openingCents: 300000,
      openingDate: d(2026, 10, 1),
      limitCents: 2000000,
    ),
  );
  await s.addDebtPayment(
    s.debtById(card)!,
    cents: 100000,
    date: d(2026, 10, 10),
    countsAsExpense: false,
  );
  await s.setSavingsGoal(25);
}

/// Todas las tablas, sin la marca de exportación ni el último respaldo.
Future<Map<String, Object?>> tables(Repository repo) async {
  final snap = await repo.exportSnapshot()
    ..remove('exported_at');
  snap['settings'] = [
    for (final r in snap['settings']! as List<Object?>)
      if ((r! as Map)['key'] != SettingKeys.lastBackup) r,
  ];
  return snap;
}

void main() {
  late AppState s;

  setUp(() async {
    s = await openTestState();
    await seedEverything(s);
  });
  tearDown(() => s.repo.close());

  test('respaldo → borrar datos → restaurar deja todo igual', () async {
    final before = await tables(s.repo);
    final bytes = await Backup.toJsonBytes(s.repo);

    // "Borrar datos": se pierde todo lo capturado.
    for (final t in ['txns', 'recurring', 'debts', 'debt_moves', 'settings']) {
      await s.repo.db.delete(t);
    }
    await s.repo.db.delete('categories', where: 'id > 3');
    await s.reload();
    expect(s.txns, isEmpty);

    await s.restoreBackup(bytes);
    expect(await tables(s.repo), before);
    expect(s.savingsGoalPercent, 25);
    expect(s.debts.single.name, 'BBVA');
    expect(
      s.categories.firstWhere((c) => c.name == 'Mascotas').archived,
      isTrue,
    );
  });

  test('restaurar en un teléfono nuevo (BD vacía) da lo mismo', () async {
    final before = await tables(s.repo);
    final bytes = await Backup.toJsonBytes(s.repo);
    final other = await openTestState();
    addTearDown(other.repo.close);
    await other.restoreBackup(bytes);
    expect(await tables(other.repo), before);
  });

  test('restaurar cuenta como respaldado el día del respaldo', () async {
    final bytes = await Backup.toJsonBytes(s.repo);
    final other = await openTestState(clock: () => DateTime(2026, 12, 1, 9));
    addTearDown(other.repo.close);
    await other.restoreBackup(bytes);
    expect(other.lastBackup, d(2026, 10, 19));
  });

  test('un archivo que no es respaldo no borra nada', () async {
    final n = s.txns.length;
    await expectLater(
      s.restoreBackup(utf8.encode('{"hola": 1}')),
      throwsA(isA<BackupException>()),
    );
    await expectLater(
      s.restoreBackup(utf8.encode('no es json')),
      throwsA(isA<BackupException>()),
    );
    await s.reload();
    expect(s.txns, hasLength(n));
  });

  group('aviso de respaldo', () {
    test('con 15 movimientos y sin respaldo en 30 días', () {
      final today = d(2026, 10, 19);
      expect(isBackupReminderDue(14, null, today), isFalse);
      expect(isBackupReminderDue(15, null, today), isTrue);
      expect(isBackupReminderDue(15, d(2026, 9, 20), today), isFalse);
      expect(isBackupReminderDue(15, d(2026, 9, 19), today), isTrue);
    });

    test('texto del último respaldo', () {
      final today = d(2026, 10, 19);
      expect(lastBackupText(null, today), 'Nunca has guardado un respaldo');
      expect(lastBackupText(today, today), 'Último respaldo: hoy');
      expect(lastBackupText(d(2026, 10, 18), today), 'Último respaldo: ayer');
      expect(
        lastBackupText(d(2026, 9, 1), today),
        'Último respaldo: hace 48 días',
      );
    });

    test('guardar un respaldo lo anota', () async {
      expect(s.lastBackup, isNull);
      await s.markBackedUp();
      expect(s.lastBackup, s.today);
    });
  });

  group('categorías', () {
    test('una nueva va al final de su tipo', () {
      final cafe = s.categories.firstWhere((c) => c.name == 'Café');
      final maxSort = s.categories
          .where((c) => c.kind == TxnKind.expense && c.id != cafe.id)
          .map((c) => c.sort)
          .reduce((a, b) => a > b ? a : b);
      expect(cafe.sort, maxSort + 1);
      expect(cafe.budgetCents, 40000);
    });

    test('sin movimientos se borra; con movimientos se archiva', () async {
      final regalos = s.categories.firstWhere((c) => c.name == 'Regalos');
      expect(await s.deleteOrArchiveCategory(regalos), isFalse);
      expect(s.categories.any((c) => c.id == regalos.id), isFalse);
      final cafe = s.categories.firstWhere((c) => c.name == 'Café');
      expect(await s.deleteOrArchiveCategory(cafe), isTrue);
      expect(s.categories.firstWhere((c) => c.id == cafe.id).archived, isTrue);
    });
  });

  group('CSV para Excel', () {
    test('BOM, encabezado, decimales con punto y comillas', () {
      final bytes = CsvExport.bytes(
        txns: s.txns,
        debtMoves: s.debtMoves,
        categories: s.categories,
        recurring: s.recurring,
        debts: s.debts,
        year: 2026,
      );
      expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
      final lines = utf8.decode(bytes.skip(3).toList()).split('\r\n');
      expect(
        lines.first,
        'Fecha,Tipo,Naturaleza,Categoría,Subcategoría,Concepto,Monto,'
        'Monto con signo,Fijo,Deuda,Cuenta',
      );
      expect(
        lines,
        contains(
          '2026-08-01,Gasto,Fijo,Hogar,Renta,Renta,8500.00,-8500.00,'
          'Renta,,',
        ),
      );
      expect(
        lines,
        contains(
          '2026-10-03,Gasto,Variable,Café,,"Café con ""leche"", '
          'grande",120.00,-120.00,,,',
        ),
      );
      // Pago de tarjeta: no es gasto, sin monto con signo.
      expect(lines, contains('2026-10-10,Deuda,Pago,,,,1000.00,,,BBVA,'));
      // En orden de fecha.
      final dates = [
        for (final l in lines.skip(1))
          if (l.isNotEmpty) l.substring(0, 10),
      ];
      expect(dates, [...dates]..sort());
    });

    test('filtra por año', () {
      String csv(int? year) => CsvExport.build(
        txns: s.txns,
        debtMoves: s.debtMoves,
        categories: s.categories,
        recurring: s.recurring,
        debts: s.debts,
        year: year,
      );
      expect(csv(2025).trim().split('\r\n'), hasLength(1)); // solo encabezado
      expect(csv(null), csv(2026));
    });

    test('nombres de archivo', () {
      final now = DateTime(2026, 10, 19);
      expect(
        CsvExport.suggestedFileName(now, year: 2026),
        'CuentasClaras-movimientos-2026.csv',
      );
      expect(
        CsvExport.suggestedFileName(now),
        'CuentasClaras-movimientos-todo-2026-10-19.csv',
      );
    });
  });

  test('la meta de ahorro se guarda', () async {
    expect(s.savingsGoalPercent, 25);
    await s.setSavingsGoal(30);
    expect(s.savingsGoalPercent, 30);
  });
}

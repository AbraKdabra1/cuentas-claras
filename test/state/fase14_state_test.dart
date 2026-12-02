import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/data/update_gateway.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_platform.dart';
import '../support/test_state.dart';

/// Septiembre y octubre con de todo: un fijo mensual (5-sep y 5-oct), gastos,
/// dos cobros (30-sep y 15-oct) y una deuda con un pago en cada mes.
Future<AppState> seedTwoMonths(AppState s) async {
  await s.saveRecurring(
    Recurring(
      name: 'Netflix',
      kind: TxnKind.expense,
      categoryId: categoryId(s, 'Suscripciones'),
      amountCents: 21900,
      frequency: Frequency.monthly,
      day: 5,
      startDate: d(2026, 9, 5),
    ),
  );
  await s.saveTxn(
    txn(s, date: d(2026, 9, 20), cents: 10000, category: 'Comida fuera'),
  );
  await s.saveTxn(
    txn(s, date: d(2026, 10, 3), cents: 5000, category: 'Comida fuera'),
  );
  await s.registerPayday(cents: 1500000, date: d(2026, 9, 30));
  await s.registerPayday(cents: 1500000, date: d(2026, 10, 15));
  final debtId = await s.saveDebt(
    Debt(
      name: 'Tío Juan',
      type: DebtType.person,
      openingCents: 300000,
      openingDate: d(2026, 9, 1),
    ),
  );
  final debt = s.debtById(debtId)!;
  for (final day in [d(2026, 9, 10), d(2026, 10, 10)]) {
    await s.addDebtPayment(
      debt,
      cents: 50000,
      date: day,
      countsAsExpense: false,
    );
  }
  return s;
}

void main() {
  group('actualizaciones (§5i)', () {
    test('encuentra una versión más nueva y anota la revisión', () async {
      final updates = FakeUpdates()..release = fakeRelease('1.5.0');
      final state = await openTestState(updates: updates);
      addTearDown(state.repo.close);
      expect(state.canUpdate, isTrue);
      expect(state.lastUpdateCheck, isNull);

      final found = await state.checkForUpdate();
      expect(found?.version, '1.5.0');
      expect(state.availableUpdate, found);
      expect(state.updateNotice, found);
      expect(state.lastUpdateCheck, d(2026, 10, 19));
      expect(state.checkingUpdate, isFalse);
    });

    test('la misma versión, una más vieja o ninguna no es actualización', () async {
      final updates = FakeUpdates()..release = fakeRelease('1.4.0');
      final state = await openTestState(updates: updates);
      addTearDown(state.repo.close);
      expect(await state.checkForUpdate(), isNull);
      updates.release = fakeRelease('1.3.0');
      expect(await state.checkForUpdate(), isNull);
      updates.release = null;
      expect(await state.checkForUpdate(), isNull);
      expect(state.availableUpdate, isNull);
      expect(state.updateNotice, isNull);
    });

    test('si no puede revisar, lanza y no anota la revisión', () async {
      final updates = FakeUpdates()
        ..error = UpdateException('Sin conexión a internet.');
      final state = await openTestState(updates: updates);
      addTearDown(state.repo.close);
      await expectLater(
        state.checkForUpdate(),
        throwsA(isA<UpdateException>()),
      );
      expect(state.lastUpdateCheck, isNull);
      expect(state.checkingUpdate, isFalse);
      // La revisión automática no avisa del error.
      await state.checkForUpdateIfDue(onStart: true);
      expect(updates.checks, 2);
    });

    test(
      'automática: siempre al abrir, al volver una vez al día; se apaga',
      () async {
        var now = testNow();
        final updates = FakeUpdates()..release = fakeRelease('1.4.0');
        final state = await openTestState(updates: updates, clock: () => now);
        addTearDown(state.repo.close);
        expect(state.autoUpdateCheck, isTrue);

        await state.checkForUpdateIfDue(onStart: true);
        expect(updates.checks, 1);
        await state.checkForUpdateIfDue(); // Al volver el mismo día: no.
        expect(updates.checks, 1);
        await state.checkForUpdateIfDue(onStart: true); // Al abrir: sí.
        expect(updates.checks, 2);
        now = now.add(const Duration(days: 1));
        await state.checkForUpdateIfDue(); // Al volver otro día: sí.
        expect(updates.checks, 3);

        await state.setAutoUpdateCheck(false);
        expect(state.autoUpdateCheck, isFalse);
        now = now.add(const Duration(days: 1));
        await state.checkForUpdateIfDue(onStart: true);
        await state.checkForUpdateIfDue();
        expect(updates.checks, 3);
      },
    );

    test('cerrar el aviso lo quita de Inicio solo para esa versión', () async {
      final updates = FakeUpdates()..release = fakeRelease('1.5.0');
      final state = await openTestState(updates: updates);
      addTearDown(state.repo.close);
      await state.checkForUpdate();
      await state.dismissUpdateNotice();
      expect(state.updateNotice, isNull);
      expect(state.availableUpdate?.version, '1.5.0');

      updates.release = fakeRelease('1.6.0');
      await state.checkForUpdate();
      expect(state.updateNotice?.version, '1.6.0');
    });

    test('descargar e instalar: avance, instalador y estado limpio', () async {
      final updates = FakeUpdates()..release = fakeRelease('1.5.0');
      final state = await openTestState(updates: updates);
      addTearDown(state.repo.close);

      // Sin versión nueva encontrada no hace nada.
      await state.downloadAndInstallUpdate();
      expect(updates.downloads, isEmpty);

      await state.checkForUpdate();
      final seen = <double?>[];
      state.updateProgress.addListener(
        () => seen.add(state.updateProgress.value),
      );
      await state.downloadAndInstallUpdate();
      expect(updates.downloads.single.version, '1.5.0');
      expect(updates.installed, ['/cache/updates/CuentasClaras-1.5.0.apk']);
      expect(seen, [0.0, 0.5, 1.0, null]);
      expect(state.downloadingUpdate, isFalse);

      // Si la descarga falla: lanza, no instala y el estado queda limpio.
      updates.downloadError = UpdateException('La descarga quedó incompleta.');
      await expectLater(
        state.downloadAndInstallUpdate(),
        throwsA(isA<UpdateException>()),
      );
      expect(updates.installed, hasLength(1));
      expect(state.downloadingUpdate, isFalse);
      expect(state.updateProgress.value, isNull);
    });

    test('permiso de Android para instalar', () async {
      final updates = FakeUpdates()..allowed = false;
      final state = await openTestState(updates: updates);
      addTearDown(state.repo.close);
      expect(await state.canInstallUpdates(), isFalse);
      await state.openInstallSettings();
      expect(updates.settingsOpened, 1);
      updates.allowed = true;
      expect(await state.canInstallUpdates(), isTrue);
    });

    test('sin doble no hay actualizaciones ni errores', () async {
      final state = await openTestState();
      addTearDown(state.repo.close);
      expect(state.canUpdate, isFalse);
      expect(await state.checkForUpdate(), isNull);
      await state.checkForUpdateIfDue(onStart: true);
      expect(await state.canInstallUpdates(), isFalse);
      await state.downloadAndInstallUpdate();
    });

    test('texto de la última revisión', () {
      final today = d(2026, 10, 19);
      expect(lastUpdateCheckText(null, today), 'Aún no se ha revisado');
      expect(lastUpdateCheckText(today, today), 'Revisada hoy');
      expect(lastUpdateCheckText(d(2026, 10, 18), today), 'Revisada ayer');
      expect(
        lastUpdateCheckText(d(2026, 10, 12), today),
        'Revisada hace 7 días',
      );
    });
  });

  group('rendimiento (§5l)', () {
    test('la revisión automática no reconstruye si no hay nada nuevo', () async {
      final updates = FakeUpdates()..release = fakeRelease('1.4.0');
      final state = await openTestState(updates: updates);
      addTearDown(state.repo.close);
      var notified = 0;
      state.addListener(() => notified++);

      await state.checkForUpdateIfDue(onStart: true);
      expect(notified, 0);
      expect(state.lastUpdateCheck, d(2026, 10, 19));

      updates.release = fakeRelease('1.5.0');
      await state.checkForUpdateIfDue(onStart: true);
      expect(notified, 1);
      expect(state.updateNotice?.version, '1.5.0');

      // Si falla, tampoco.
      updates.error = UpdateException('Sin conexión a internet.');
      await state.checkForUpdateIfDue(onStart: true);
      expect(notified, 1);
    });

    test('el periodo de Inicio se calcula una vez hasta que algo cambia', () async {
      var now = testNow();
      final state = await openTestState(clock: () => now);
      addTearDown(state.repo.close);
      await state.registerPayday(cents: 1000000, date: d(2026, 10, 15));
      final a = state.periodNow!;
      expect(identical(a, state.periodNow), isTrue);

      await state.saveTxn(
        txn(state, date: d(2026, 10, 18), cents: 5000, category: 'Comida fuera'),
      );
      final b = state.periodNow!;
      expect(identical(a, b), isFalse);
      expect(b.expense, a.expense + 5000);

      // Otro día: se vuelve a calcular.
      now = now.add(const Duration(days: 1));
      expect(identical(b, state.periodNow), isFalse);
    });
  });

  group('borrar datos (§5j)', () {
    test('borrar un mes: solo sus movimientos y pagos de deudas', () async {
      final state = await seedTwoMonths(await openTestState());
      addTearDown(state.repo.close);
      expect(state.txns, hasLength(6));
      expect(state.periods, hasLength(2));
      final debt = state.debts.single;
      final balance = state.statusOf(debt).balanceCents;

      final c = state.countInMonth(d(2026, 10, 1));
      expect((c.txns, c.paydays, c.debtMoves), (3, 1, 1));

      expect(await state.deleteMonth(d(2026, 10, 1)), 4);
      expect(state.txns.every((t) => t.date.month == 9), isTrue);
      expect(state.txns, hasLength(3));
      expect(state.debtMoves.single.date, d(2026, 9, 10));
      // El cobro del 15-oct se fue con su periodo: el del 30-sep vuelve a
      // quedar abierto.
      expect(state.periods, hasLength(1));
      expect(state.openPeriod?.startDate, d(2026, 9, 30));
      expect(state.openPeriod?.endDate, isNull);
      // Fijos, deudas y categorías siguen; la deuda sube lo que se pagó.
      expect(state.recurring.single.name, 'Netflix');
      expect(state.statusOf(state.debts.single).balanceCents, balance + 50000);

      // El pago fijo borrado no se vuelve a registrar solo.
      await state.init();
      expect(state.txns, hasLength(3));
    });

    test('un mes sin nada no borra nada', () async {
      final state = await seedTwoMonths(await openTestState());
      addTearDown(state.repo.close);
      final c = state.countInMonth(d(2026, 7, 1));
      expect((c.txns, c.paydays, c.debtMoves), (0, 0, 0));
      expect(await state.deleteMonth(d(2026, 7, 1)), 0);
      expect(state.txns, hasLength(6));
    });

    test('borrar todo deja la app como nueva y conserva los ajustes', () async {
      final fresh = await openTestState();
      addTearDown(fresh.repo.close);
      final state = await seedTwoMonths(await openTestState());
      addTearDown(state.repo.close);
      await state.setSavingsGoal(30);
      await state.setRemindPayments(false);

      await state.resetAll();
      expect(state.txns, isEmpty);
      expect(state.recurring, isEmpty);
      expect(state.debts, isEmpty);
      expect(state.debtMoves, isEmpty);
      expect(state.periods, isEmpty);
      expect(state.setAsides, isEmpty);
      expect(state.periodNow, isNull);
      expect(
        [for (final c in state.categories) (c.name, c.kind)],
        [for (final c in fresh.categories) (c.name, c.kind)],
      );
      expect(state.savingsGoalPercent, 30);
      expect(state.remindPayments, isFalse);
    });

    test('respaldo de seguridad antes de borrar: se puede restaurar', () async {
      final backup = FakeAutoBackup();
      final state = await seedTwoMonths(
        await openTestState(autoBackup: backup),
      );
      addTearDown(state.repo.close);

      final where = await state.saveSafetyBackup();
      final saved = backup.saved.single;
      expect(saved.fileName, 'cuentas-claras-antes-de-borrar-2026-10-19-1000.json');
      expect(where, 'Descargas/Cuentas Claras/${saved.fileName}');
      // Fuera de la rotación de los automáticos (prefijo distinto).
      expect(saved.fileName.startsWith('cuentas-claras-auto-'), isFalse);

      await state.resetAll();
      expect(state.txns, isEmpty);
      await state.restoreBackup(saved.bytes);
      expect(state.txns, hasLength(6));
      expect(state.debts, hasLength(1));
      expect(state.periods, hasLength(2));
    });

    test('sin dónde guardar el respaldo (pruebas), no falla', () async {
      final state = await openTestState();
      addTearDown(state.repo.close);
      expect(await state.saveSafetyBackup(), isNull);
    });

    test('si el respaldo de seguridad falla, lanza', () async {
      final backup = FakeAutoBackup()..error = Exception('sin espacio');
      final state = await openTestState(autoBackup: backup);
      addTearDown(state.repo.close);
      await expectLater(state.saveSafetyBackup(), throwsException);
    });
  });
}

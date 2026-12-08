import 'dart:convert';

import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/data/repository.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_platform.dart';
import '../support/test_state.dart';

Recurring canva(AppState s) => Recurring(
  name: 'Canva',
  kind: TxnKind.expense,
  categoryId: categoryId(s, 'Streaming'),
  amountCents: 15000,
  frequency: Frequency.monthly,
  day: 3,
  startDate: d(2026, 10, 3),
);

void main() {
  group('avisos', () {
    late FakeReminders fake;
    late AppState s;

    setUp(() async {
      fake = FakeReminders();
      s = await openTestState(reminders: fake);
      // Sin el recordatorio diario (§5r), que tiene sus propias pruebas.
      await s.setRemindDaily(false);
      fake.calls.removeRange(0, fake.calls.length - 1);
    });
    tearDown(() => s.repo.close());

    test(
      'se programan al abrir y solo se reprograman si cambia algo',
      () async {
        expect(fake.calls, hasLength(1));
        expect(fake.scheduled, isEmpty, reason: 'sin fijos no hay avisos');

        await s.saveRecurring(canva(s));
        expect(fake.calls, hasLength(2));
        expect(
          fake.scheduled.map((r) => r.title),
          contains(r'Mañana se cobra Canva: $150'),
        );

        await s.reload();
        expect(fake.calls, hasLength(2), reason: 'nada cambió');
      },
    );

    test('los interruptores quitan sus avisos', () async {
      await s.saveRecurring(canva(s));
      // Cobro el 15 oct: sin fijo de cobro manual, se espera en 15 días.
      await s.registerPayday(cents: 1500000, date: d(2026, 10, 15));
      expect(s.nextExpectedPayday, d(2026, 10, 30));
      expect(fake.scheduled.map((r) => r.title), contains('¿Ya te pagaron?'));

      await s.setRemindPayday(false);
      expect(s.remindPayday, isFalse);
      expect(
        fake.scheduled.map((r) => r.title),
        isNot(contains('¿Ya te pagaron?')),
      );

      await s.setRemindPayments(false);
      expect(fake.scheduled, isEmpty);
    });

    test('el permiso se pide una sola vez', () async {
      await s.askNotificationPermissionOnce();
      await s.askNotificationPermissionOnce();
      expect(fake.permissionRequests, 1);
      expect(s.settings[SettingKeys.notifPermissionAsked], '1');
    });

    test('tocar un aviso pide volver a Inicio', () {
      s.requestShowHome();
      expect(s.homeJump.value, isTrue);
    });
  });

  group('respaldo automático', () {
    late DateTime now;
    late FakeAutoBackup fake;
    late AppState s;

    setUp(() async {
      now = DateTime(2026, 10, 19, 10);
      fake = FakeAutoBackup();
      s = await openTestState(clock: () => now, autoBackup: fake);
    });
    tearDown(() => s.repo.close());

    Future<void> addTxn() =>
        s.saveTxn(txn(s, date: s.today, cents: 4500, category: 'Restaurantes'));

    test('sin movimientos no hay nada que respaldar', () async {
      expect(await s.runAutoBackupIfDue(), isNull);
      expect(fake.saved, isEmpty);
    });

    test('cada 7 días, con el mismo formato que el manual', () async {
      await addTxn();
      expect(
        await s.runAutoBackupIfDue(),
        'Descargas/Cuentas Claras/cuentas-claras-auto-2026-10-19.json',
      );
      final saved = fake.saved.single;
      expect(saved.keep, 8);
      final json = jsonDecode(utf8.decode(saved.bytes)) as Map;
      expect(json['format'], 'cuentas_claras_backup');
      expect(json['txns'], hasLength(1));
      expect(s.lastAutoBackup, d(2026, 10, 19));
      expect(lastAutoBackupText(s.lastAutoBackup, s.today), 'Último: hoy');

      // Mismo día y 6 días después: no toca.
      await s.runAutoBackupIfDue();
      now = DateTime(2026, 10, 25, 10);
      await s.onResumed();
      expect(fake.saved, hasLength(1));

      // A los 7 días, al volver a la app.
      now = DateTime(2026, 10, 26, 10);
      await s.onResumed();
      expect(fake.saved.last.fileName, 'cuentas-claras-auto-2026-10-26.json');
    });

    test('apagado no respalda; al encenderlo respalda si toca', () async {
      await addTxn();
      await s.setAutoBackup(false);
      expect(await s.runAutoBackupIfDue(), isNull);
      expect(fake.saved, isEmpty);
      await s.setAutoBackup(true);
      expect(fake.saved, hasLength(1));
    });

    test('si falla, lo dice y lo vuelve a intentar después', () async {
      await addTxn();
      fake.error = Exception('sin espacio');
      expect(await s.runAutoBackupIfDue(), isNull);
      expect(s.autoBackupError, contains('sin espacio'));
      expect(s.lastAutoBackup, isNull);

      fake.error = null;
      await s.runAutoBackupIfDue();
      expect(fake.saved, hasLength(1));
      expect(s.autoBackupError, isNull);
    });
  });
}

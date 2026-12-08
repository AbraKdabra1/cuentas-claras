import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/data/repository.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/state/reminders.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_platform.dart';
import '../support/test_state.dart';

void main() {
  group('recordatorio diario', () {
    late DateTime now;
    late FakeReminders fake;
    late AppState s;

    setUp(() async {
      now = DateTime(2026, 10, 19, 10);
      fake = FakeReminders();
      s = await openTestState(clock: () => now, reminders: fake);
    });
    tearDown(() => s.repo.close());

    List<Reminder> daily() => [
      for (final r in fake.scheduled)
        if (r.payload == kCapturePayload) r,
    ];

    test('encendido por defecto a las 21:00', () {
      expect(s.remindDaily, isTrue);
      expect(s.dailyReminderMinutes, 21 * 60);
      expect(daily().first.when, DateTime(2026, 10, 19, 21));
    });

    test('registrar algo hoy quita el de hoy', () async {
      expect(s.loggedToday, isFalse);
      await s.saveTxn(
        txn(s, date: d(2026, 10, 18), cents: 4500, category: 'Restaurantes'),
      );
      expect(s.loggedToday, isTrue, reason: 'cuenta el día en que se anotó');
      expect(daily().first.when, DateTime(2026, 10, 20, 21));
    });

    test('lo que registra solo un fijo no cuenta', () async {
      await s.saveRecurring(
        Recurring(
          name: 'Canva',
          kind: TxnKind.expense,
          categoryId: categoryId(s, 'Streaming'),
          amountCents: 15000,
          frequency: Frequency.monthly,
          day: 3,
          startDate: d(2026, 10, 3),
        ),
      );
      expect(s.txns, hasLength(1));
      expect(s.loggedToday, isFalse);
      expect(daily().first.when, DateTime(2026, 10, 19, 21));
    });

    test('otra hora y apagado', () async {
      await s.setDailyReminderMinutes(8 * 60 + 30);
      expect(s.settings[SettingKeys.dailyReminderTime], '8:30');
      expect(daily().first.when, DateTime(2026, 10, 20, 8, 30));

      await s.setRemindDaily(false);
      expect(daily(), isEmpty);
    });

    test('tocarlo pide abrir la captura', () {
      s.openFromReminder(kCapturePayload);
      expect(s.captureJump.value, isTrue);
      expect(s.homeJump.value, isFalse);
    });
  });

  group('bloqueo', () {
    late DateTime now;
    late FakeLock lock;
    late AppState s;

    setUp(() async {
      now = DateTime(2026, 10, 19, 10);
      lock = FakeLock();
      s = await openTestState(clock: () => now, lock: lock);
    });
    tearDown(() => s.repo.close());

    Future<void> away(Duration d) async {
      s.onHidden();
      now = now.add(d);
      await s.onResumed();
    }

    test('apagado por defecto: nunca bloquea', () async {
      expect(s.canLock, isTrue);
      expect(s.lockEnabled, isFalse);
      await away(const Duration(hours: 1));
      expect(s.locked.value, isFalse);
    });

    test('encenderlo pide confirmar con la huella', () async {
      lock.next = LockResult.canceled;
      expect(await s.setLockEnabled(true), LockResult.canceled);
      expect(s.lockEnabled, isFalse);

      lock.next = LockResult.success;
      expect(await s.setLockEnabled(true), LockResult.success);
      expect(s.lockEnabled, isTrue);
      expect(s.settings[SettingKeys.appLock], '1');
      expect(lock.reasons, [
        'Confirma para activar el bloqueo',
        'Confirma para activar el bloqueo',
      ]);
      expect(s.locked.value, isFalse, reason: 'ya confirmó');

      expect(await s.setLockEnabled(false), LockResult.success);
      expect(s.lockEnabled, isFalse);
    });

    test('sin huella ni bloqueo de pantalla no se enciende', () async {
      lock.supported = false;
      expect(await s.setLockEnabled(true), LockResult.notAvailable);
      expect(s.lockEnabled, isFalse);
      expect(lock.reasons, isEmpty);
    });

    test('vuelve a pedirse después de 1 minuto fuera', () async {
      await s.setLockEnabled(true);
      expect(s.lockAfter, const Duration(minutes: 1));

      await away(const Duration(seconds: 59));
      expect(s.locked.value, isFalse);

      await away(const Duration(minutes: 1));
      expect(s.locked.value, isTrue);

      lock.next = LockResult.canceled;
      expect(await s.unlock(), LockResult.canceled);
      expect(s.locked.value, isTrue);

      lock.next = LockResult.success;
      expect(await s.unlock(), LockResult.success);
      expect(s.locked.value, isFalse);
      expect(lock.reasons.last, 'Desbloquea Cuentas Claras');
    });

    test('"al salir" y 5 minutos', () async {
      await s.setLockEnabled(true);
      await s.setLockAfterSeconds(0);
      await away(Duration.zero);
      expect(s.locked.value, isTrue);
      await s.unlock();

      await s.setLockAfterSeconds(300);
      await away(const Duration(minutes: 4));
      expect(s.locked.value, isFalse);
      await away(const Duration(minutes: 5));
      expect(s.locked.value, isTrue);
    });

    test('el selector de archivos y otros permisos no cuentan', () async {
      await s.setLockEnabled(true);
      await s.whileExternal(() async {
        s.onHidden();
        now = now.add(const Duration(minutes: 10));
      });
      await s.onResumed();
      expect(s.locked.value, isFalse);
    });

    test('al abrir la app con el bloqueo encendido, empieza bloqueada', () async {
      await s.setLockEnabled(true);
      await s.init();
      expect(s.locked.value, isTrue);
    });

    test('si el teléfono ya no tiene bloqueo, se entra y se apaga', () async {
      await s.setLockEnabled(true);
      await s.init();
      await s.disableLockWithoutPhoneLock();
      expect(s.locked.value, isFalse);
      expect(s.lockEnabled, isFalse);
    });

    test('sin doble no hay bloqueo', () async {
      final plain = await openTestState(clock: () => now);
      addTearDown(plain.repo.close);
      await plain.repo.setSetting(SettingKeys.appLock, '1');
      await plain.init();
      expect(plain.canLock, isFalse);
      expect(plain.lockEnabled, isFalse);
      expect(plain.locked.value, isFalse);
    });
  });
}

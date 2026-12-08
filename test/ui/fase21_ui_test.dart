import 'package:cuentas_claras/data/lock_gateway.dart';
import 'package:cuentas_claras/data/repository.dart';
import 'package:cuentas_claras/state/reminders.dart';
import 'package:cuentas_claras/ui/screens/settings_screen.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:cuentas_claras/ui/widgets/lock_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_platform.dart';
import '../support/harness.dart';

void main() {
  testWidgets('recordatorio diario en Ajustes: hora y apagado', (tester) async {
    final state = await pumpApp(tester);
    await openTab(tester, 'Ajustes');
    final daily = find.byKey(const ValueKey('daily-switch'));
    await scrollDown(tester, daily, 200);
    expect(
      find.text(
        'A las 21:00 todos los días, solo si ese día no registraste nada.',
      ),
      findsOneWidget,
    );
    final time = find.byKey(const ValueKey('daily-time'));
    expect(find.descendant(of: time, matching: find.text('21:00')), findsOne);

    await tapAndSettle(tester, time);
    expect(find.byType(TimePickerDialog), findsOneWidget);
    await tapAndSettle(tester, find.text('Cancelar'));

    await tester.runAsync(() => state.setDailyReminderMinutes(20 * 60 + 15));
    await tester.pumpAndSettle();
    expect(find.descendant(of: time, matching: find.text('20:15')), findsOne);

    await tapAndSettle(tester, daily);
    expect(state.remindDaily, isFalse);
    expect(time, findsNothing);
  });

  testWidgets('tocar el recordatorio abre la captura de un gasto', (
    tester,
  ) async {
    final state = await pumpApp(tester);
    await openTab(tester, 'Ajustes');
    state.openFromReminder(kCapturePayload);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsNothing);
    expect(find.byType(TxnEditorSheet), findsOneWidget);
    expect(find.text('Nuevo gasto'), findsOneWidget);
  });

  testWidgets('sin con qué bloquear no aparece Seguridad', (tester) async {
    await pumpApp(tester);
    await openTab(tester, 'Ajustes');
    expect(find.text('Seguridad'), findsNothing);
    expect(find.byKey(const ValueKey('lock-switch')), findsNothing);
  });

  testWidgets('encender el bloqueo y que se pida al volver después de 1 '
      'minuto', (tester) async {
    var now = DateTime(2026, 10, 19, 10);
    final lock = FakeLock();
    final state = await pumpApp(tester, clock: () => now, lock: lock);
    await openTab(tester, 'Ajustes');
    final sw = find.byKey(const ValueKey('lock-switch'));
    await scrollDown(tester, sw, 200);
    expect(find.text('Seguridad'), findsOneWidget);

    await tapAndSettle(tester, sw);
    expect(state.lockEnabled, isTrue);
    expect(lock.reasons, ['Confirma para activar el bloqueo']);
    for (final label in ['Al salir', '1 minuto', '5 minutos']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('lock-after-60')))
          .selected,
      isTrue,
    );

    // Fuera de la app 2 minutos: al volver está bloqueada y pide la huella.
    lock.next = LockResult.canceled;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    now = now.add(const Duration(minutes: 2));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(state.locked.value, isTrue);
    expect(find.byType(LockScreen), findsOneWidget);
    expect(find.text('Cuentas Claras está bloqueada'), findsOneWidget);
    expect(lock.reasons.last, 'Desbloquea Cuentas Claras');
    expect(lock.reasons, hasLength(2), reason: 'la pidió sola al aparecer');

    // Ajustes sigue abajo, tapado.
    expect(find.byType(SettingsScreen), findsOneWidget);

    lock.next = LockResult.success;
    await tapAndSettle(tester, find.byKey(const ValueKey('lock-unlock')));
    expect(state.locked.value, isFalse);
    expect(find.byType(LockScreen), findsNothing);
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('al abrir la app bloqueada; sin bloqueo en el teléfono se '
      'puede entrar y quitarlo', (tester) async {
    final lock = FakeLock()..next = LockResult.notAvailable;
    final state = await pumpApp(
      tester,
      lock: lock,
      seed: (s) async {
        await s.repo.setSetting(SettingKeys.appLock, '1');
        await s.init();
      },
    );
    expect(find.byType(LockScreen), findsOneWidget);
    expect(
      find.text('Tu teléfono ya no tiene huella ni bloqueo de pantalla.'),
      findsOneWidget,
    );
    await tapAndSettle(tester, find.byKey(const ValueKey('lock-disable')));
    expect(state.locked.value, isFalse);
    expect(state.lockEnabled, isFalse);
    expect(find.byType(LockScreen), findsNothing);
  });
}

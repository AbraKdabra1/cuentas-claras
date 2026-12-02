import 'package:cuentas_claras/core/app_info.dart';
import 'package:cuentas_claras/ui/screens/settings_screen.dart';
import 'package:cuentas_claras/ui/screens/summary_screen.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:cuentas_claras/ui/widgets/glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../state/fase14_state_test.dart' show seedTwoMonths;
import '../support/fake_platform.dart';
import '../support/harness.dart';

Finder inSettings(String text) => textIn(SettingsScreen, text);
Finder inDialog(String text) => textIn(AlertDialog, text);

Future<void> scrollSettingsTo(WidgetTester tester, String text) async {
  await openTab(tester, 'Ajustes');
  await scrollDown(tester, inSettings(text), 300);
}

void main() {
  group('actualizaciones (§5i)', () {
    testWidgets('buscar desde Ajustes, instalar y el aviso de Inicio', (
      tester,
    ) async {
      final updates = FakeUpdates()..release = fakeRelease('1.5.0');
      final state = await pumpApp(tester, updates: updates);
      await scrollSettingsTo(tester, 'Buscar actualización');
      expect(inSettings('Aún no se ha revisado'), findsOneWidget);

      await tapAndSettle(tester, inSettings('Buscar actualización'));
      expect(inDialog('Versión 1.5.0 disponible'), findsOneWidget);
      expect(find.textContaining('Tienes la 1.4.0'), findsOneWidget);
      expect(find.textContaining('(25.0 MB)'), findsOneWidget);
      await tapAndSettle(tester, inDialog('Actualizar'));

      expect(updates.installed, ['/cache/updates/CuentasClaras-1.5.0.apk']);
      expect(find.byType(AlertDialog), findsNothing);
      expect(inSettings('Actualizar a la 1.5.0'), findsOneWidget);
      expect(inSettings('Revisada hoy'), findsOneWidget);

      // En Inicio sale el aviso; "Ahora no" lo cierra para esa versión.
      await openTab(tester, 'Inicio');
      final notice = find.descendant(
        of: find.byType(SummaryScreen),
        matching: find.textContaining('Versión 1.5.0 disponible.'),
      );
      expect(notice, findsOneWidget);
      await tapAndSettle(tester, textIn(SummaryScreen, 'Ahora no'));
      expect(notice, findsNothing);
      expect(state.availableUpdate?.version, '1.5.0');
    });

    testWidgets('ya al día: lo dice y no descarga nada', (tester) async {
      final updates = FakeUpdates()..release = fakeRelease('1.4.0');
      await pumpApp(tester, updates: updates);
      await scrollSettingsTo(tester, 'Buscar actualización');
      await tapAndSettle(tester, inSettings('Buscar actualización'));
      expect(
        find.text('Ya tienes la versión más reciente (1.4.0).'),
        findsOneWidget,
      );
      expect(updates.downloads, isEmpty);
    });

    testWidgets('sin internet: avisa el error', (tester) async {
      final updates = FakeUpdates()..error = Exception('sin red');
      await pumpApp(tester, updates: updates);
      await scrollSettingsTo(tester, 'Buscar actualización');
      await tapAndSettle(tester, inSettings('Buscar actualización'));
      expect(
        find.textContaining('No se pudo buscar la actualización.'),
        findsOneWidget,
      );
    });

    testWidgets('sin permiso de instalar: lleva a los ajustes de Android', (
      tester,
    ) async {
      final updates = FakeUpdates()
        ..release = fakeRelease('1.5.0')
        ..allowed = false;
      await pumpApp(tester, updates: updates);
      await scrollSettingsTo(tester, 'Buscar actualización');
      await tapAndSettle(tester, inSettings('Buscar actualización'));
      await tapAndSettle(tester, inDialog('Actualizar'));
      expect(inDialog('Permite instalar actualizaciones'), findsOneWidget);
      await tapAndSettle(tester, inDialog('Abrir ajustes'));
      expect(updates.settingsOpened, 1);
      expect(updates.downloads, isEmpty);
    });

    testWidgets('sin actualizaciones (pruebas viejas) no sale la opción', (
      tester,
    ) async {
      await pumpApp(tester);
      await scrollSettingsTo(tester, 'Borrar todos los datos');
      expect(inSettings('Buscar actualización'), findsNothing);
      expect(inSettings('$kAppName $kAppVersion'), findsOneWidget);
    });
  });

  group('borrar datos (§5j)', () {
    testWidgets('borrar un mes: elige el mes, muestra qué y confirma', (
      tester,
    ) async {
      final backup = FakeAutoBackup();
      final state = await pumpApp(
        tester,
        autoBackup: backup,
        seed: seedTwoMonths,
      );
      await scrollSettingsTo(tester, 'Borrar movimientos de un mes');
      await tapAndSettle(tester, inSettings('Borrar movimientos de un mes'));
      await tapAndSettle(tester, inDialog('Oct'));

      expect(inDialog('¿Borrar lo de octubre 2026?'), findsOneWidget);
      expect(
        inDialog('• 3 movimientos (gastos, ingresos y apartados).'),
        findsOneWidget,
      );
      expect(
        inDialog('• Incluye 1 cobro: su periodo también se quita.'),
        findsOneWidget,
      );
      expect(inDialog('• 1 pago o cambio de deudas y tarjeta.'), findsOneWidget);

      // Cancelar no borra nada.
      await tapAndSettle(tester, inDialog('Cancelar'));
      expect(state.txns, hasLength(6));
      expect(backup.saved, isEmpty);

      await tapAndSettle(tester, inSettings('Borrar movimientos de un mes'));
      await tapAndSettle(tester, inDialog('Oct'));
      await tapAndSettle(tester, inDialog('Borrar 4'));
      expect(state.txns, hasLength(3));
      expect(state.txns.every((t) => t.date.month == 9), isTrue);
      expect(backup.saved.single.fileName, startsWith('cuentas-claras-antes-'));
      expect(
        find.textContaining('Se borraron 4 registros de octubre 2026.'),
        findsOneWidget,
      );
    });

    testWidgets('un mes vacío solo avisa', (tester) async {
      await pumpApp(tester);
      await scrollSettingsTo(tester, 'Borrar movimientos de un mes');
      await tapAndSettle(tester, inSettings('Borrar movimientos de un mes'));
      await tapAndSettle(tester, inDialog('Oct'));
      expect(find.text('No hay movimientos en octubre 2026.'), findsOneWidget);
    });

    testWidgets('borrar todo pide escribir BORRAR', (tester) async {
      final backup = FakeAutoBackup();
      final state = await pumpApp(
        tester,
        autoBackup: backup,
        seed: seedTwoMonths,
      );
      await scrollSettingsTo(tester, 'Borrar todos los datos');
      await tapAndSettle(tester, inSettings('Borrar todos los datos'));
      expect(inDialog('¿Borrar todos los datos?'), findsOneWidget);
      expect(find.textContaining('Se borran 6 movimientos, 1 fijo y 1 deuda'),
          findsOneWidget);

      final button = find.widgetWithText(FilledButton, 'Borrar todo');
      FilledButton widget() => tester.widget<FilledButton>(button);
      expect(widget().onPressed, isNull);
      await tester.enterText(find.byKey(const ValueKey('reset-word')), 'borra');
      await tester.pump();
      expect(widget().onPressed, isNull);
      await tester.enterText(find.byKey(const ValueKey('reset-word')), 'borrar');
      await tester.pump();
      expect(widget().onPressed, isNotNull);

      await tapAndSettle(tester, button);
      expect(state.txns, isEmpty);
      expect(state.recurring, isEmpty);
      expect(state.debts, isEmpty);
      expect(state.periods, isEmpty);
      expect(backup.saved.single.fileName, startsWith('cuentas-claras-antes-'));
      expect(
        find.textContaining('Se borraron todos los datos.'),
        findsOneWidget,
      );
      expect(inSettings('0 movimientos · 0 fijos · 0 deudas'), findsOneWidget);
    });

    testWidgets('si el respaldo de seguridad falla, no borra', (tester) async {
      final backup = FakeAutoBackup()..error = Exception('sin espacio');
      final state = await pumpApp(
        tester,
        autoBackup: backup,
        seed: seedTwoMonths,
      );
      await scrollSettingsTo(tester, 'Borrar todos los datos');
      await tapAndSettle(tester, inSettings('Borrar todos los datos'));
      await tester.enterText(find.byKey(const ValueKey('reset-word')), 'BORRAR');
      await tester.pump();
      await tapAndSettle(
        tester,
        find.widgetWithText(FilledButton, 'Borrar todo'),
      );
      expect(state.txns, hasLength(6));
      expect(find.textContaining('No se borró nada'), findsOneWidget);
    });
  });

  testWidgets('cristal en toda la app: un fondo y hojas con desenfoque', (
    tester,
  ) async {
    await pumpApp(tester, seed: seedTwoMonths);
    expect(find.byType(GlassBackground), findsOneWidget);
    for (final tab in ['Movimientos', 'Fijos', 'Análisis', 'Ajustes']) {
      await openTab(tester, tab);
      expect(find.byType(GlassBackground), findsOneWidget, reason: tab);
    }
    await openTab(tester, 'Inicio');
    await openCapture(tester);
    expect(
      find.ancestor(
        of: find.byType(TxnEditorSheet),
        matching: find.byType(BackdropFilter),
      ),
      findsOneWidget,
    );
  });
}

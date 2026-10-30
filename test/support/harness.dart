import 'package:cuentas_claras/app.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/ui/screens/more_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_state.dart';

/// Monta la app con BD en memoria en una pantalla de teléfono
/// (1080×2340 px a 2.75 = ~393×851 dp).
Future<AppState> pumpApp(
  WidgetTester tester, {
  Future<void> Function(AppState state)? seed,
  DateTime Function() clock = testNow,
}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final state = (await tester.runAsync(() async {
    final s = await openTestState(clock: clock);
    if (seed != null) await seed(s);
    return s;
  }))!;
  addTearDown(() => tester.runAsync(state.repo.close));
  await tester.pumpWidget(CuentasClarasApp(state: state));
  await tester.pumpAndSettle();
  return state;
}

Finder navItem(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

Finder kindSegment(String label) => find.descendant(
  of: find.byType(SegmentedButton<TxnKind?>),
  matching: find.text(label),
);

/// Texto dentro de un tipo de widget (p. ej. una pantalla o un diálogo), para
/// no confundirlo con el mismo texto en otra pestaña.
Finder textIn(Type type, String text) =>
    find.descendant(of: find.byType(type), matching: find.text(text));

Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  // Primero se asienta: tras escribir, el campo enfocado se vuelve a
  // desplazar a la vista en el siguiente frame y desharía ensureVisible.
  await tester.pumpAndSettle();
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> openCapture(WidgetTester tester) =>
    tapAndSettle(tester, find.byType(FloatingActionButton));

/// Despliega "Más opciones" en la hoja de captura.
Future<void> openMoreOptions(WidgetTester tester) =>
    tapAndSettle(tester, find.byKey(const ValueKey('txn-more')));

/// Botón de regresar de la barra (`pageBack` busca "Back", en inglés).
Future<void> goBack(WidgetTester tester) =>
    tapAndSettle(tester, find.byTooltip('Atrás'));

/// Abre una pantalla de la pestaña Más: Fijos, Deudas, Ahorros o Ajustes.
Future<void> openMore(WidgetTester tester, String item) async {
  await tapAndSettle(tester, navItem('Más'));
  await tapAndSettle(tester, textIn(MoreScreen, item));
}

/// Simula mandar la app a segundo plano y volver (las transiciones deben ir
/// paso a paso, como en el teléfono).
void sendToBackgroundAndBack(WidgetTester tester) {
  for (final s in const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
}

const amountField = ValueKey('txn-amount');
const noteField = ValueKey('txn-note');

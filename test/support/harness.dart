import 'package:cuentas_claras/app.dart';
import 'package:cuentas_claras/data/auto_backup_gateway.dart';
import 'package:cuentas_claras/data/home_widget_gateway.dart';
import 'package:cuentas_claras/data/lock_gateway.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/data/update_gateway.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_state.dart';

/// Monta la app con BD en memoria en una pantalla de teléfono
/// (1080×2340 px a 2.75 = ~393×851 dp).
Future<AppState> pumpApp(
  WidgetTester tester, {
  Future<void> Function(AppState state)? seed,
  DateTime Function() clock = testNow,
  UpdateGateway? updates,
  AutoBackupGateway? autoBackup,
  LockGateway? lock,
  HomeWidgetGateway? homeWidget,
}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final state = (await tester.runAsync(() async {
    final s = await openTestState(
      clock: clock,
      updates: updates,
      autoBackup: autoBackup,
      lock: lock,
      homeWidget: homeWidget,
    );
    if (seed != null) await seed(s);
    return s;
  }))!;
  addTearDown(() => tester.runAsync(state.repo.close));
  await tester.pumpWidget(CuentasClarasApp(state: state));
  await tester.pumpAndSettle();
  return state;
}

/// Una pestaña de la barra. Inicio solo tiene el símbolo $ (§5o): se busca
/// por su ícono.
Finder navItem(String label) => find.descendant(
  of: find.byType(NavigationBar),
  matching: label == r'$'
      ? find.byIcon(Icons.attach_money_rounded)
      : find.text(label),
);

/// Los recuadros Entró, Salió y Ahorro de Movimientos, que también filtran
/// (§5w): tocar el elegido otra vez quita el filtro.
Finder kindFilter(TxnKind kind) => find.byKey(ValueKey('kind-${kind.code}'));

/// Texto dentro de un tipo de widget (p. ej. una pantalla o un diálogo), para
/// no confundirlo con el mismo texto en otra pestaña.
Finder textIn(Type type, String text) =>
    find.descendant(of: find.byType(type), matching: find.text(text));

/// La lista vertical de la pantalla que se ve. Las pestañas son un PageView
/// horizontal, que también se desplaza: sin esto, `scrollUntilVisible` no
/// sabe cuál mover.
Finder get verticalList => find
    .byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical)
    .first;

/// `scrollUntilVisible` sobre [verticalList] (o la lista que se indique).
Future<void> scrollDown(
  WidgetTester tester,
  Finder finder,
  double delta, {
  Finder? scrollable,
}) => tester.scrollUntilVisible(
  finder,
  delta,
  scrollable: scrollable ?? verticalList,
);

Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  // Primero se asienta: tras escribir, el campo enfocado se vuelve a
  // desplazar a la vista en el siguiente frame y desharía ensureVisible.
  await tester.pumpAndSettle();
  // Solo se desplaza lo necesario: `tester.ensureVisible` alinea el widget
  // al borde y movería el PageView de las pestañas.
  final element = tester.element(finder);
  await Scrollable.ensureVisible(
    element,
    alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
  );
  await Scrollable.ensureVisible(
    element,
    alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
  );
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> openCapture(WidgetTester tester) =>
    tapAndSettle(tester, find.byType(FloatingActionButton));

/// El tipo elegido en la captura (§5w): Gasto, Ingreso, o Apartar / Retirar.
TxnKind captureKind(WidgetTester tester) => tester
    .widgetList<SegmentedButton<TxnKind>>(
      find.descendant(
        of: find.byType(TxnEditorSheet),
        matching: find.byType(SegmentedButton<TxnKind>),
      ),
    )
    .last
    .selected
    .single;

/// "Más opciones" en la hoja de captura.
Finder get moreOptions => find.byKey(const ValueKey('txn-more'));

/// Despliega "Más opciones" en la hoja de captura.
Future<void> openMoreOptions(WidgetTester tester) =>
    tapAndSettle(tester, moreOptions);

/// Toca "Concepto" en la cinta de la captura y abre su campo (§5aj).
Future<void> openNote(WidgetTester tester) =>
    tapAndSettle(tester, find.byKey(const ValueKey('txn-note-open')));

/// Botón de regresar de la barra (`pageBack` busca "Back", en inglés).
Future<void> goBack(WidgetTester tester) =>
    tapAndSettle(tester, find.byTooltip('Atrás'));

/// Cierra las pantallas abiertas encima de las pestañas (Ajustes, Tarjeta…).
Future<void> closeScreens(WidgetTester tester) async {
  tester
      .state<NavigatorState>(find.byType(Navigator).first)
      .popUntil((route) => route.isFirst);
  await tester.pumpAndSettle();
}

/// El selector Movimientos | Fijos de la pestaña Movimientos (§5o).
Finder viewSegment(String label) => find.descendant(
  of: find.byType(SegmentedButton<int>),
  matching: find.text(label),
);

/// Abre una pestaña de la barra inferior, cerrando antes lo que esté encima.
/// "Ajustes" no es pestaña (§5m): se abre con el engrane de $ (Inicio).
/// "Inicio" es la pestaña $ y "Fijos" está dentro de Movimientos (§5o).
Future<void> openTab(WidgetTester tester, String label) async {
  await closeScreens(tester);
  switch (label) {
    case 'Ajustes':
      await tapAndSettle(tester, navItem(r'$'));
      await tapAndSettle(tester, find.byTooltip('Ajustes'));
    case 'Inicio' || r'$':
      await tapAndSettle(tester, navItem(r'$'));
    case 'Movimientos' || 'Fijos':
      await tapAndSettle(tester, navItem('Movimientos'));
      await tapAndSettle(tester, viewSegment(label));
    default:
      await tapAndSettle(tester, navItem(label));
  }
}

/// Abre una página de Ajustes ("Avisos", "Respaldo"…, §5w) desde su menú.
Future<void> openSettingsPage(WidgetTester tester, String title) async {
  await openTab(tester, 'Ajustes');
  final item = find.widgetWithText(ListTile, title);
  if (item.evaluate().isEmpty) await scrollDown(tester, item, 200);
  await tapAndSettle(tester, item);
}

/// Despliega una banda plegada (su encabezado tiene el título).
Future<void> expandSection(WidgetTester tester, String title) =>
    tapAndSettle(tester, find.text(title));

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

/// Elige una opción de "Pagado con", "Entra a", "De" o "A" en la captura
/// (listas desplegables, §5p).
Future<void> pickPayment(
  WidgetTester tester,
  String label,
  String option,
) async {
  await tapAndSettle(tester, find.byKey(ValueKey('txn-pay-$label')));
  await tapAndSettle(tester, find.text(option).last);
}

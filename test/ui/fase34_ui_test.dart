import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/ui/sheets/recurring_editor.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:cuentas_claras/ui/widgets/category_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

/// Fase 34 (CLAUDE.md §5ad): el selector de categorías en cuadrícula.
Finder inSheet(String text) => textIn(TxnEditorSheet, text);

Finder tile(String name) => find.widgetWithText(CategoryTile, name);
Finder pill(String name) => find.widgetWithText(CategoryPill, name);

void main() {
  testWidgets('sin nada abierto solo está la cuadrícula, toda a la vista', (
    tester,
  ) async {
    await pumpApp(tester);
    await openCapture(tester);
    // Ni recuadro vacío ni avisos a un lado.
    expect(inSheet('Toca una categoría'), findsNothing);
    expect(inSheet('Sin subcategorías'), findsNothing);
    expect(find.byType(CategoryPill), findsNothing);
    expect(find.byType(CategoryTile), findsNWidgets(13));

    // Cuatro por renglón, del mismo ancho.
    final first = tester.getRect(tile('Hogar'));
    expect(tester.getRect(tile('Vehículo')).top, first.top);
    expect(tester.getRect(tile('Salud')).left, first.left);
    expect(tester.getRect(tile('Comida')).width, first.width);
    // No hay listas que se desplacen dentro del selector.
    expect(
      find.descendant(
        of: find.byType(CategoryPicker),
        matching: find.byType(Scrollable),
      ),
      findsNothing,
    );
  });

  testWidgets('las subcategorías se despliegan debajo de su renglón', (
    tester,
  ) async {
    await pumpApp(tester);
    await openCapture(tester);
    await tapAndSettle(tester, tile('Hogar'));
    final renta = tester.getRect(pill('Renta'));
    expect(renta.top, greaterThan(tester.getRect(tile('Hogar')).bottom));
    expect(renta.bottom, lessThan(tester.getRect(tile('Salud')).top));
    expect(tester.widget<CategoryTile>(tile('Hogar')).selected, isTrue);

    // Otra del mismo renglón y de otro: solo una abierta a la vez.
    await tapAndSettle(tester, tile('Comida'));
    expect(pill('Renta'), findsNothing);
    expect(pill('Restaurantes'), findsOneWidget);
    await tapAndSettle(tester, tile('Ocio'));
    expect(pill('Restaurantes'), findsNothing);
    expect(
      tester.getRect(pill('Viajes')).top,
      greaterThan(tester.getRect(tile('Ocio')).bottom),
    );

    // Tocarla de nuevo la cierra.
    await tapAndSettle(tester, tile('Ocio'));
    expect(find.byType(CategoryPill), findsNothing);
  });

  testWidgets('con el teclado abierto, lo que se despliega queda a la vista', (
    tester,
  ) async {
    await pumpApp(tester);
    await openCapture(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 2.75);
    await tester.pumpAndSettle();
    await tapAndSettle(tester, tile('Ocio'));
    final guardar = tester.getRect(inSheet('Guardar'));
    for (final name in ['Salidas', 'Viajes', 'Hobbies']) {
      expect(tester.getRect(pill(name)).bottom, lessThan(guardar.top));
    }
    // Al elegir, lo elegido también.
    await tapAndSettle(tester, pill('Viajes'));
    final chosen = tester.getRect(
      find.byKey(const ValueKey('category-chosen')),
    );
    expect(chosen.bottom, lessThan(tester.getRect(inSheet('Guardar')).top));
    expect(chosen.top, greaterThan(0));
  });

  testWidgets('elegida, se pliega; "Cambiar" regresa sin perderla', (
    tester,
  ) async {
    final state = await pumpApp(tester);
    await openCapture(tester);
    await tester.enterText(find.byKey(amountField), '300');
    await tapAndSettle(tester, tile('Salud'));
    await tapAndSettle(tester, pill('Consultas'));
    expect(find.byType(CategoryTile), findsNothing);
    expect(inSheet('Consultas'), findsOneWidget);
    expect(inSheet('Salud'), findsOneWidget);

    await tapAndSettle(tester, inSheet('Cambiar'));
    expect(tester.widget<CategoryPill>(pill('Consultas')).selected, isTrue);
    // Tocar la misma la deja igual y vuelve a plegar.
    await tapAndSettle(tester, pill('Consultas'));
    expect(find.byType(CategoryTile), findsNothing);

    // Abrir otra la deja pendiente: no se guarda sin elegir.
    await tapAndSettle(tester, inSheet('Cambiar'));
    await tapAndSettle(tester, tile('Comida'));
    await tapAndSettle(tester, inSheet('Guardar'));
    expect(inSheet('Elige una subcategoría'), findsOneWidget);
    expect(state.txns, isEmpty);
    await tapAndSettle(tester, tile('Mascotas'));
    expect(inSheet('Elige una subcategoría'), findsNothing);
    await tapAndSettle(tester, inSheet('Guardar'));
    expect(state.txns.single.categoryId, categoryId(state, 'Mascotas'));
  });

  testWidgets('al cambiar de tipo salen sus categorías; la única de ahorro ya '
      'viene elegida', (tester) async {
    final state = await pumpApp(tester);
    await openCapture(tester);
    await tester.enterText(find.byKey(amountField), '900');
    await tapAndSettle(tester, tile('Hogar'));
    await tapAndSettle(tester, inSheet('Ingreso'));
    expect(tile('Hogar'), findsNothing);
    expect(tile('Sueldo'), findsOneWidget);
    await tapAndSettle(tester, tile('Ventas'));
    expect(inSheet('Cambiar'), findsOneWidget);

    await tapAndSettle(tester, inSheet('Ahorro').first);
    expect(find.byType(CategoryTile), findsNothing);
    expect(inSheet('Cambiar'), findsOneWidget);
    await tapAndSettle(tester, inSheet('Guardar'));
    expect(state.txns.single.kind, TxnKind.saving);
  });

  testWidgets('también en los fijos', (tester) async {
    final state = await pumpApp(tester);
    await openTab(tester, 'Fijos');
    await tapAndSettle(tester, find.byType(FloatingActionButton));
    await tester.enterText(
      find.byKey(const ValueKey('recurring-name')),
      'Netflix',
    );
    await tester.enterText(
      find.byKey(const ValueKey('recurring-amount')),
      '219',
    );
    await tapAndSettle(tester, tile('Suscripciones'));
    await tapAndSettle(tester, pill('Streaming'));
    expect(textIn(RecurringEditorSheet, 'Cambiar'), findsWidgets);
    await tapAndSettle(tester, find.text('Guardar fijo'));
    expect(state.recurring.single.categoryId, categoryId(state, 'Streaming'));
  });

  testWidgets('letra grande y pantalla angosta sin desbordes', (tester) async {
    tester.view.physicalSize = const Size(360 * 2.75, 780 * 2.75);
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester);
    await openCapture(tester);
    for (final name in [
      'Hogar',
      'Comida',
      'Transporte',
      'Vehículo',
      'Salud',
      'Educación',
      'Suscripciones',
      'Personal',
      'Ocio',
    ]) {
      await tapAndSettle(tester, tile(name));
    }
    await tapAndSettle(tester, tile('Vehículo'));
    await tapAndSettle(tester, pill('Mantenimiento y refacciones'));
    expect(inSheet('Cambiar'), findsOneWidget);
  });

  testWidgets('con "reducir animaciones" todo cambia de golpe', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpApp(tester);
    await openCapture(tester);
    await tapAndSettle(tester, tile('Hogar'));
    await tapAndSettle(tester, pill('Despensa'));
    expect(inSheet('Cambiar'), findsOneWidget);
  });
}

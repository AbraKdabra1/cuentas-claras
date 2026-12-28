import 'package:cuentas_claras/ui/screens/categories_screen.dart';
import 'package:cuentas_claras/ui/screens/movements_screen.dart';
import 'package:cuentas_claras/ui/sheets/category_editor.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:cuentas_claras/ui/widgets/category_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

/// Fase 17 (CLAUDE.md §5n): subcategorías en la captura, Movimientos y
/// Categorías.
Finder inSheet(String text) => textIn(TxnEditorSheet, text);

void main() {
  testWidgets('la captura elige categoría y luego subcategoría', (
    tester,
  ) async {
    final state = await pumpApp(tester);
    await openCapture(tester);
    await tester.enterText(find.byKey(amountField), '250');
    expect(inSheet('Recientes'), findsNothing);

    // Primer toque: la principal abre sus subcategorías.
    await tapAndSettle(tester, inSheet('Hogar'));
    expect(inSheet('Despensa'), findsOneWidget);
    expect(inSheet('Restaurantes'), findsNothing);
    // Una principal no se puede guardar: pide la subcategoría.
    await tapAndSettle(tester, inSheet('Guardar'));
    expect(inSheet('Elige una subcategoría'), findsOneWidget);
    expect(state.txns, isEmpty);

    // Abrir otra principal cambia las subcategorías a la vista.
    await tapAndSettle(tester, inSheet('Comida'));
    expect(inSheet('Despensa'), findsNothing);
    expect(inSheet('Restaurantes'), findsOneWidget);
    await tapAndSettle(tester, inSheet('Hogar'));

    // Segundo toque: la subcategoría. Todo se pliega en un renglón (§5ad).
    await tapAndSettle(tester, inSheet('Despensa'));
    expect(inSheet('Cambiar'), findsOneWidget);
    expect(inSheet('Comida'), findsNothing);
    await tapAndSettle(tester, inSheet('Guardar'));
    expect(state.txns.single.categoryId, categoryId(state, 'Despensa'));

    // Las que no tienen subcategorías se eligen en un toque.
    await openCapture(tester);
    await tester.enterText(find.byKey(amountField), '99');
    await tapAndSettle(tester, inSheet('Mascotas'));
    await tapAndSettle(tester, inSheet('Guardar'));
    expect(state.txns.first.categoryId, categoryId(state, 'Mascotas'));

    // Las recientes, a un toque.
    await openCapture(tester);
    expect(inSheet('Recientes'), findsOneWidget);
    await tester.enterText(find.byKey(amountField), '80');
    await tapAndSettle(tester, inSheet('Despensa'));
    // Elegir una reciente dice de qué grupo es.
    expect(inSheet('Hogar'), findsOneWidget);
    expect(inSheet('Recientes'), findsNothing);
    await tapAndSettle(tester, inSheet('Guardar'));
    expect(
      state.txns.where((t) => t.categoryId == categoryId(state, 'Despensa')),
      hasLength(2),
    );

    // Al editar sale la elegida; "Cambiar" abre su grupo con ella marcada.
    await openTab(tester, 'Movimientos');
    await tapAndSettle(tester, textIn(MovementsScreen, r'-$80'));
    expect(inSheet('Renta'), findsNothing);
    await tapAndSettle(tester, inSheet('Cambiar'));
    expect(inSheet('Renta'), findsOneWidget);
    final despensa = tester.widgetList<CategoryPill>(
      find.widgetWithText(CategoryPill, 'Despensa'),
    );
    // En Recientes y en su grupo.
    expect(despensa.map((p) => p.selected), [true, true]);
  });

  testWidgets('Movimientos filtra por principal con sus subcategorías y busca '
      'por el nombre del grupo', (tester) async {
    final state = await pumpApp(
      tester,
      seed: (s) async {
        for (final (cents, cat, note) in [
          (124530, 'Despensa', 'Súper'),
          (60000, 'Luz', 'Recibo de luz'),
          (45000, 'Restaurantes', 'Tacos'),
        ]) {
          await s.saveTxn(
            txn(
              s,
              date: d(2026, 10, 18),
              cents: cents,
              category: cat,
              note: note,
            ),
          );
        }
      },
    );
    await openTab(tester, 'Movimientos');
    await tapAndSettle(tester, find.byTooltip('Filtrar por categoría'));
    // Cada principal con sus subcategorías debajo (y "Despensa" también en
    // el renglón de su movimiento).
    expect(find.widgetWithText(ListTile, 'Hogar'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Despensa'), findsNWidgets(2));
    await tapAndSettle(tester, find.text('Hogar'));
    expect(state.filter.categoryId, categoryId(state, 'Hogar'));
    expect(textIn(MovementsScreen, 'Súper'), findsOneWidget);
    expect(textIn(MovementsScreen, 'Recibo de luz'), findsOneWidget);
    expect(textIn(MovementsScreen, 'Tacos'), findsNothing);

    // Una subcategoría sola.
    await tapAndSettle(tester, find.byTooltip('Filtrar por categoría'));
    await tapAndSettle(tester, find.text('Luz').last);
    expect(textIn(MovementsScreen, 'Súper'), findsNothing);
    expect(textIn(MovementsScreen, 'Recibo de luz'), findsOneWidget);
    expect(textIn(MovementsScreen, 'Hogar › Luz'), findsOneWidget);

    // Buscar "comida" encuentra lo de Comida › Restaurantes.
    await tapAndSettle(tester, find.byTooltip('Filtrar por categoría'));
    await tapAndSettle(tester, find.text('Todas las categorías'));
    await tapAndSettle(tester, find.byTooltip('Buscar'));
    await tester.enterText(
      find.byKey(const ValueKey('movements-search')),
      'comida',
    );
    await tester.pumpAndSettle();
    expect(textIn(MovementsScreen, 'Tacos'), findsOneWidget);
    expect(textIn(MovementsScreen, 'Súper'), findsNothing);
  });

  testWidgets('Categorías: árbol, agregar una subcategoría y pasar '
      'movimientos', (tester) async {
    final state = await pumpApp(
      tester,
      seed: (s) => s.saveTxn(
        txn(s, date: d(2026, 10, 18), cents: 9900, category: 'Despensa'),
      ),
    );
    await openSettingsPage(tester, 'Categorías y presupuestos');
    expect(find.byType(CategoriesScreen), findsOneWidget);
    expect(find.text('7 subcategorías'), findsOneWidget); // Hogar

    // Agregar una subcategoría directo a Hogar.
    await tapAndSettle(tester, find.byTooltip('Agregar subcategoría a Hogar'));
    expect(textIn(CategoryEditorSheet, 'Nueva subcategoría'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('category-name')),
      'Predial',
    );
    await tapAndSettle(tester, find.text('Guardar categoría'));
    expect(find.text('Subcategoría creada'), findsOneWidget);
    expect(
      state.categoryLabel(categoryId(state, 'Predial')),
      'Hogar › Predial',
    );
    expect(find.text('8 subcategorías'), findsOneWidget);

    // Despensa: pasar su movimiento a Restaurantes.
    await tapAndSettle(tester, find.text('Despensa'));
    expect(textIn(CategoryEditorSheet, 'Editar subcategoría'), findsOneWidget);
    await tapAndSettle(tester, find.text('Pasar su movimiento a…'));
    await tapAndSettle(tester, textIn(SimpleDialog, 'Comida › Restaurantes'));
    expect(
      find.text('Se pasó 1 movimiento a «Comida › Restaurantes»'),
      findsOneWidget,
    );
    expect(state.txns.single.categoryId, categoryId(state, 'Restaurantes'));

    // Una principal no tiene presupuesto propio.
    await tapAndSettle(tester, find.text('Hogar'));
    expect(
      find.text('Su presupuesto es la suma de los de sus subcategorías.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('category-budget')), findsNothing);
    expect(find.byKey(const ValueKey('category-parent')), findsNothing);
  });
}

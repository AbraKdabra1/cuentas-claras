import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/ui/screens/movements_screen.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:cuentas_claras/ui/widgets/txn_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Finder inMovements(String text) => textIn(MovementsScreen, text);
Finder inSheet(String text) => textIn(TxnEditorSheet, text);

Future<void> search(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const ValueKey('movements-search')), text);
  await tester.pumpAndSettle();
}

Future<void> seedHistory(AppState s) async {
  for (final (date, cents, category, note) in [
    (d(2025, 11, 8), 310000, 'Mantenimiento y refacciones', 'Llantas'),
    (d(2026, 6, 20), 15000, 'Mantenimiento y refacciones', 'Parche de llantas'),
    (d(2026, 10, 17), 50000, 'Gasolina', null),
    (d(2026, 10, 18), 4500, 'Antojos y café', 'Café'),
  ]) {
    await s.saveTxn(
      txn(s, date: date, cents: cents, category: category, note: note),
    );
  }
}

/// Dos cafés iguales: ya es frecuente.
Future<void> seedCoffee(AppState s) async {
  for (final day in [16, 18]) {
    await s.saveTxn(
      txn(
        s,
        date: d(2026, 10, day),
        cents: 4500,
        category: 'Antojos y café',
        note: 'Café',
      ),
    );
  }
}

Finder get coffee => find.descendant(
  of: find.byType(TxnEditorSheet),
  matching: find.textContaining('Café'),
);

/// Fase 27 (CLAUDE.md §5x): buscar en todo el historial y gastos frecuentes.
void main() {
  testWidgets('la búsqueda encuentra lo de cualquier mes, con su total, y al '
      'cerrarla vuelve al mes', (tester) async {
    final state = await pumpApp(tester, seed: seedHistory);
    await openTab(tester, 'Movimientos');
    await tapAndSettle(tester, find.byTooltip('Buscar'));
    // Sin escribir nada sigue el mes.
    expect(inMovements('octubre 2026'), findsOneWidget);

    await search(tester, 'llantas');
    expect(inMovements('octubre 2026'), findsNothing);
    expect(inMovements('2 movimientos en todo tu historial'), findsOneWidget);
    expect(inMovements('Llantas'), findsOneWidget);
    expect(inMovements('Parche de llantas'), findsOneWidget);
    // El de otro año lo dice.
    expect(inMovements('Sáb 8 nov 2025'), findsOneWidget);
    expect(
      find.descendant(
        of: kindFilter(TxnKind.expense),
        matching: find.text(r'$3,250'),
      ),
      findsOneWidget,
    );

    await search(tester, 'llantas 2025');
    expect(inMovements('1 movimiento en todo tu historial'), findsOneWidget);
    expect(inMovements('Parche de llantas'), findsNothing);

    // Se edita desde ahí mismo.
    await tapAndSettle(tester, find.byType(TxnTile));
    expect(inSheet('Editar movimiento'), findsOneWidget);
    await tester.enterText(find.byKey(amountField), '3000');
    await tapAndSettle(tester, inSheet('Guardar cambios'));
    expect(state.txns.last.amountCents, 300000);

    await search(tester, 'xyz');
    expect(inMovements('Nada coincide'), findsOneWidget);
    expect(inMovements('En todo tu historial'), findsOneWidget);

    await tapAndSettle(tester, find.byTooltip('Cerrar búsqueda'));
    expect(inMovements('octubre 2026'), findsOneWidget);
    expect(inMovements('Café'), findsOneWidget);
    expect(inMovements('Llantas'), findsNothing);
  });

  testWidgets('buscar en un mes sin movimientos también busca en todo', (
    tester,
  ) async {
    final state = await pumpApp(tester, seed: seedHistory);
    state.setMonth(d(2026, 1, 1));
    await openTab(tester, 'Movimientos');
    expect(inMovements('Sin movimientos en enero 2026'), findsOneWidget);
    await tapAndSettle(tester, find.byTooltip('Buscar'));
    await search(tester, 'gasolina octubre');
    expect(inMovements('1 movimiento en todo tu historial'), findsOneWidget);
  });

  testWidgets('un toque en un frecuente lo registra, con Deshacer', (
    tester,
  ) async {
    final state = await pumpApp(tester, seed: seedCoffee);
    await openCapture(tester);
    expect(inSheet('Frecuentes: un toque los registra'), findsOneWidget);
    expect(coffee, findsWidgets);
    await tapAndSettle(tester, inSheet(r'$45'));
    expect(find.byType(TxnEditorSheet), findsNothing);
    expect(state.txns, hasLength(3));
    expect(state.txns.first.date, state.today);
    expect(state.txns.first.note, 'Café');
    expect(find.text(r'Café: $45 registrado'), findsOneWidget);
    await tapAndSettle(tester, find.text('Deshacer'));
    expect(state.txns, hasLength(2));
  });

  testWidgets('mantenerlo presionado llena la hoja; al escribir un monto se '
      'quitan', (tester) async {
    final state = await pumpApp(tester, seed: seedCoffee);
    await openCapture(tester);
    await tester.longPress(inSheet(r'$45'));
    await tester.pumpAndSettle();
    expect(find.byType(TxnEditorSheet), findsOneWidget);
    expect(inSheet('Frecuentes: un toque los registra'), findsNothing);
    await tester.enterText(find.byKey(amountField), '60');
    await tapAndSettle(tester, inSheet('Guardar'));
    expect(state.txns.first.amountCents, 6000);
    expect(state.txns.first.note, 'Café');
    expect(state.txns.first.categoryId, categoryId(state, 'Antojos y café'));

    // Escribir un monto a mano también los quita; borrarlo los regresa.
    await openCapture(tester);
    await tester.enterText(find.byKey(amountField), '9');
    await tester.pumpAndSettle();
    expect(inSheet('Frecuentes: un toque los registra'), findsNothing);
    await tester.enterText(find.byKey(amountField), '');
    await tester.pumpAndSettle();
    expect(inSheet('Frecuentes: un toque los registra'), findsOneWidget);

    // Solo en gastos.
    await tapAndSettle(tester, inSheet('Ingreso'));
    expect(inSheet('Frecuentes: un toque los registra'), findsNothing);
  });

  testWidgets('sin gastos repetidos no sale nada, y al editar tampoco', (
    tester,
  ) async {
    await pumpApp(tester, seed: seedHistory);
    await openCapture(tester);
    expect(inSheet('Frecuentes: un toque los registra'), findsNothing);
  });
}

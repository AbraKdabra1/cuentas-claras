import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/ui/screens/movements_screen.dart';
import 'package:cuentas_claras/ui/sheets/split_part_sheet.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Finder inEditor(String text) => textIn(TxnEditorSheet, text);
Finder inPart(String text) => textIn(SplitPartSheet, text);
Finder key(String k) => find.byKey(ValueKey(k));

Future<void> _pick(
  WidgetTester tester,
  Type sheet,
  String group,
  String sub,
) async {
  await tapAndSettle(tester, textIn(sheet, group));
  await tapAndSettle(tester, textIn(sheet, sub));
}

Future<void> _addPart(
  WidgetTester tester,
  String cents,
  String group,
  String sub,
) async {
  await tester.enterText(key('split-amount'), cents);
  await tester.pumpAndSettle();
  await _pick(tester, SplitPartSheet, group, sub);
  await tapAndSettle(tester, inPart('Agregar'));
}

Future<void> _seedTicket(AppState s) => s.saveSplit([
  for (final (name, cents) in [
    ('Despensa', 100000),
    ('Medicinas', 20000),
    ('Ropa', 15000),
  ])
    Txn(
      date: s.today,
      kind: TxnKind.expense,
      nature: Nature.variable,
      categoryId: categoryId(s, name),
      amountCents: cents,
      note: 'Walmart',
      createdAt: s.clock(),
    ),
]);

/// Fase 37 (CLAUDE.md §5ag): una compra en varias categorías.
void main() {
  testWidgets('dividir un gasto nuevo: pide el total, dice lo que queda y '
      'guarda cada parte en su categoría', (tester) async {
    final state = await pumpApp(tester);
    await openCapture(tester);
    expect(key('txn-split'), findsNothing, reason: 'falta la categoría');
    await _pick(tester, TxnEditorSheet, 'Hogar', 'Despensa');
    await tapAndSettle(tester, key('txn-split'));
    expect(inEditor('Primero escribe el total del ticket'), findsOneWidget);
    await tester.enterText(key('txn-amount'), '1350');
    await tapAndSettle(tester, key('txn-split'));
    expect(inPart(r'Quedan $1,350 para Despensa'), findsOneWidget);
    await tester.enterText(key('split-amount'), '1350');
    await tapAndSettle(tester, inPart('Agregar'));
    expect(
      inPart(r'Debe ser menos de $1,350, lo que queda del ticket'),
      findsOneWidget,
    );
    await _addPart(tester, '200', 'Salud', 'Medicinas');
    expect(find.byKey(const ValueKey('txn-msi')), findsNothing);
    expect(
      find.descendant(of: key('split-rest'), matching: find.text(r'$1,150')),
      findsOneWidget,
    );
    await tapAndSettle(tester, inEditor('Agregar otra categoría'));
    await _addPart(tester, '150', 'Personal', 'Ropa');
    expect(inEditor(r'$1,000'), findsOneWidget);

    // El total no puede ser menos que las partes.
    await tester.enterText(key('txn-amount'), '300');
    await tapAndSettle(tester, inEditor('Guardar'));
    expect(find.textContaining(r'Las otras partes suman $350'), findsOneWidget);
    await tester.enterText(key('txn-amount'), '1350');
    await tapAndSettle(tester, inEditor('Guardar'));
    expect(find.text('Ticket registrado en 3 partes'), findsOneWidget);
    expect(state.ticketOf(state.txns.first).map((t) => t.amountCents), [
      100000,
      20000,
      15000,
    ]);
  });

  testWidgets('tocar cualquier parte abre el ticket completo; cambiar y quitar '
      'partes', (tester) async {
    final state = await pumpApp(tester, seed: _seedTicket);
    await openTab(tester, 'Movimientos');
    final meds = textIn(MovementsScreen, r'Medicinas · de un ticket de $1,350');
    await tapAndSettle(tester, meds);
    expect(inEditor('Editar ticket'), findsOneWidget);
    expect(
      tester
          .widget<EditableText>(
            find.descendant(
              of: key('txn-amount'),
              matching: find.byType(EditableText),
            ),
          )
          .controller
          .text,
      '1350',
    );
    await tapAndSettle(tester, key('split-0'));
    await tester.enterText(key('split-amount'), '300');
    await tapAndSettle(tester, inPart('Guardar cambios'));
    await tapAndSettle(
      tester,
      find.descendant(of: key('split-1'), matching: find.byTooltip('Quitar')),
    );
    await tapAndSettle(tester, inEditor('Guardar cambios'));
    expect(state.ticketOf(state.txns.first).map((t) => t.amountCents), [
      105000,
      30000,
    ]);

    // Sin partes vuelve a ser un gasto normal.
    await tapAndSettle(
      tester,
      textIn(MovementsScreen, r'Despensa · de un ticket de $1,350'),
    );
    await tapAndSettle(tester, find.byTooltip('Quitar'));
    expect(inEditor('Editar movimiento'), findsOneWidget);
    await tapAndSettle(tester, inEditor('Guardar cambios'));
    expect(state.txns.single.amountCents, 135000);
    expect(state.txns.single.splitId, isNull);
  });

  testWidgets('borrar una parte borra todo el ticket, con "Deshacer"', (
    tester,
  ) async {
    final state = await pumpApp(tester, seed: _seedTicket);
    await openTab(tester, 'Movimientos');
    await tester.longPress(
      textIn(MovementsScreen, r'Ropa · de un ticket de $1,350'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ticket eliminado (3 partes)'), findsOneWidget);
    expect(state.txns, isEmpty);
    await tapAndSettle(tester, find.text('Deshacer'));
    expect(state.txns, hasLength(3));
    expect(state.ticketTotalOf(state.txns.first), 135000);
  });

  testWidgets('no se ofrece a meses, en ingresos ni en lo que se repite', (
    tester,
  ) async {
    await pumpApp(tester);
    await openCapture(tester);
    await tapAndSettle(tester, inEditor('Mascotas'));
    expect(key('txn-split'), findsOneWidget);
    await tapAndSettle(tester, inEditor('A meses'));
    expect(key('txn-split'), findsNothing);
    await tapAndSettle(tester, inEditor('De contado'));
    await tapAndSettle(tester, inEditor('Ingreso'));
    expect(key('txn-split'), findsNothing);
    await tapAndSettle(tester, inEditor('Gasto'));
    await tapAndSettle(tester, inEditor('Mascotas'));
    await openMoreOptions(tester);
    await tapAndSettle(tester, inEditor('Fijo'));
    expect(key('txn-split'), findsNothing);
    await tapAndSettle(tester, inEditor('Repetir automáticamente'));
    expect(key('txn-split'), findsOneWidget);
  });

  testWidgets('con letra grande y teléfono angosto nada se desborda', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester, seed: _seedTicket);
    tester.view.physicalSize = const Size(990, 2145);
    await tester.pumpAndSettle();
    await openTab(tester, 'Movimientos');
    await tapAndSettle(tester, find.byKey(const ValueKey('txn-1')));
    await tapAndSettle(tester, key('split-0'));
    expect(find.byType(SplitPartSheet), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:cuentas_claras/ui/widgets/txn_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';

Finder inSheet(String text) => textIn(TxnEditorSheet, text);

Future<void> pickCurrency(WidgetTester tester, String option) async {
  final field = find.byKey(const ValueKey('txn-currency'));
  await scrollDown(
    tester,
    field,
    150,
    scrollable: find
        .descendant(
          of: find.byType(TxnEditorSheet),
          matching: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axis == Axis.vertical,
          ),
        )
        .first,
  );
  await tapAndSettle(tester, field);
  await tapAndSettle(tester, find.text(option).last);
}

void main() {
  testWidgets('un gasto en dólares: tipo de cambio, cuánto es en pesos y se '
      'recuerda el tipo de cambio', (tester) async {
    final state = await pumpApp(tester);
    await openCapture(tester);
    await tester.enterText(find.byKey(amountField), '20');
    await tapAndSettle(tester, inSheet('Mascotas'));
    await openMoreOptions(tester);
    await pickCurrency(tester, 'USD · Dólar estadounidense');

    // El monto lleva el código de la moneda.
    expect(
      find.descendant(
        of: find.byKey(amountField),
        matching: find.text('USD'),
      ),
      findsOneWidget,
    );
    // Sin tipo de cambio no se guarda.
    await tapAndSettle(tester, inSheet('Guardar'));
    expect(state.txns, isEmpty);
    expect(
      inSheet('Escribe el tipo de cambio (pesos por 1 USD)'),
      findsOneWidget,
    );

    await tester.enterText(find.byKey(const ValueKey('txn-rate')), '17.85');
    await tester.pumpAndSettle();
    expect(
      find.textContaining(r'Son $357.00 en pesos'),
      findsOneWidget,
    );
    await tapAndSettle(tester, inSheet('Guardar'));
    final t = state.txns.single;
    expect(t.amountCents, 35700);
    expect((t.currency, t.foreignCents, t.rateE4), ('USD', 2000, 178500));
    expect(state.lastRate('USD'), 178500);

    // En Movimientos se ve lo original.
    await openTab(tester, 'Movimientos');
    expect(
      find.descendant(
        of: find.byType(TxnTile),
        matching: find.textContaining('20.00 USD'),
      ),
      findsOneWidget,
    );

    // La siguiente vez el tipo de cambio ya viene puesto; volver a pesos lo
    // quita.
    await openTab(tester, 'Inicio');
    await openCapture(tester);
    await tester.enterText(find.byKey(amountField), '10');
    await tapAndSettle(tester, inSheet('Mascotas'));
    await openMoreOptions(tester);
    await pickCurrency(tester, 'USD · Dólar estadounidense');
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('txn-rate')))
          .controller!
          .text,
      '17.85',
    );
    await pickCurrency(tester, 'Pesos mexicanos');
    expect(find.byKey(const ValueKey('txn-rate')), findsNothing);
    await tapAndSettle(tester, inSheet('Guardar'));
    expect(state.txns.first.amountCents, 1000);
    expect(state.txns.first.currency, isNull);
  });

  testWidgets('editar un gasto en dólares muestra el monto en dólares', (
    tester,
  ) async {
    final state = await pumpApp(tester);
    await openCapture(tester);
    await tester.enterText(find.byKey(amountField), '12.5');
    await tapAndSettle(tester, inSheet('Mascotas'));
    await openMoreOptions(tester);
    await pickCurrency(tester, 'EUR · Euro');
    await tester.enterText(find.byKey(const ValueKey('txn-rate')), '20');
    await tapAndSettle(tester, inSheet('Guardar'));
    expect(state.txns.single.amountCents, 25000);

    await openTab(tester, 'Movimientos');
    await tapAndSettle(tester, find.byType(TxnTile));
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(amountField),
              matching: find.byType(TextField),
            ),
          )
          .controller!
          .text,
      '12.50',
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('txn-rate')))
          .controller!
          .text,
      '20.00',
    );
  });
}

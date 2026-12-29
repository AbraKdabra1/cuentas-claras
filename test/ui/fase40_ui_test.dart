import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:cuentas_claras/ui/widgets/option_pill.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Finder key(String k) => find.byKey(ValueKey(k));
Finder inSheet(String text) => textIn(TxnEditorSheet, text);

bool selected(WidgetTester tester, String label) =>
    tester.widget<OptionPill>(find.widgetWithText(OptionPill, label)).selected;

Future<void> _seed(AppState s) => s.saveAccount(
  Account(
    name: 'BBVA débito',
    type: AccountType.debit,
    openingCents: 1000000,
    openingDate: d(2026, 9, 1),
  ),
);

/// Fase 40 (CLAUDE.md §5aj): fecha y concepto en una cinta a la vista.
void main() {
  testWidgets('la cinta queda debajo de "Pagado con", a la vista', (
    tester,
  ) async {
    await pumpApp(tester, seed: _seed);
    await openCapture(tester);
    await tapAndSettle(tester, inSheet('Mascotas'));
    final paid = tester.getRect(key('txn-pay-Pagado con'));
    final more = tester.getRect(moreOptions);
    for (final label in ['Hoy', 'Ayer', 'Otra fecha', 'Concepto']) {
      final pill = tester.getRect(find.widgetWithText(OptionPill, label));
      expect(pill.top, greaterThan(paid.bottom), reason: label);
      expect(pill.bottom, lessThan(more.top), reason: label);
    }
    expect(selected(tester, 'Hoy'), isTrue);
    expect(selected(tester, 'Ayer'), isFalse);
  });

  testWidgets('ayer y con concepto, sin abrir Más opciones', (tester) async {
    final state = await pumpApp(tester, seed: _seed);
    await openCapture(tester);
    await tester.enterText(find.byKey(amountField), '180');
    await tapAndSettle(tester, inSheet('Mascotas'));
    await tapAndSettle(tester, inSheet('Ayer'));
    expect(selected(tester, 'Ayer'), isTrue);

    // Tocar Concepto lo vuelve un campo, listo para escribir.
    expect(find.byKey(noteField), findsNothing);
    await openNote(tester);
    expect(key('txn-note-open'), findsNothing);
    final field = tester.widget<TextField>(find.byKey(noteField));
    expect(field.focusNode!.hasFocus, isTrue);
    await tester.enterText(find.byKey(noteField), 'Croquetas');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    final t = state.txns.single;
    expect((t.note, t.date), ('Croquetas', d(2026, 10, 18)));

    // Al editarlo, el concepto ya se ve; sin él, se ofrece.
    await openTab(tester, 'Movimientos');
    await tapAndSettle(tester, find.text('Croquetas'));
    expect(find.byKey(noteField), findsOneWidget);
    expect(selected(tester, 'Ayer'), isTrue);
  });

  testWidgets('otra fecha dice cuál es', (tester) async {
    final state = await pumpApp(
      tester,
      seed: (s) => s.saveTxn(
        txn(s, date: d(2026, 10, 5), cents: 5000, category: 'Mascotas'),
      ),
    );
    await openTab(tester, 'Movimientos');
    await scrollDown(tester, find.text('Mascotas'), 200);
    await tapAndSettle(tester, find.text('Mascotas'));
    expect(selected(tester, '5 oct'), isTrue);
    expect(inSheet('Otra fecha'), findsNothing);
    expect(inSheet('Concepto'), findsOneWidget);
    await tapAndSettle(tester, inSheet('Hoy'));
    expect(inSheet('Otra fecha'), findsOneWidget);
    await tapAndSettle(tester, inSheet('Guardar cambios'));
    expect(state.txns.single.date, d(2026, 10, 19));
  });

  testWidgets('en ingresos y ahorro también, y a meses con su nombre', (
    tester,
  ) async {
    await pumpApp(
      tester,
      seed: (s) async {
        await _seed(s);
        await s.saveDebt(
          Debt(
            name: 'BBVA Azul',
            type: DebtType.card,
            openingCents: 0,
            openingDate: s.today,
            cutDay: 12,
          ),
          lastStatement: (due: d(2026, 11, 3), realCents: 0),
        );
      },
    );
    await openCapture(tester);
    for (final kind in ['Ingreso', 'Ahorro', 'Gasto']) {
      await tapAndSettle(tester, inSheet(kind));
      expect(inSheet('Concepto'), findsOneWidget, reason: kind);
      expect(inSheet('Ayer'), findsOneWidget, reason: kind);
    }
    await tapAndSettle(tester, inSheet('A meses'));
    expect(inSheet('¿Cuándo la compraste?'), findsOneWidget);
    expect(inSheet('¿Qué compraste? (opcional)'), findsOneWidget);
    expect(key('txn-note-open'), findsNothing);
    expect(
      tester.getRect(find.byKey(noteField)).top,
      lessThan(tester.getRect(inSheet('¿A cuántos meses?')).top),
      reason: 'debajo de Pagado con, antes de los meses',
    );

    // Lo escrito a meses no queda escondido al volver a "De contado".
    await tester.enterText(find.byKey(noteField), 'Celular');
    await tapAndSettle(tester, inSheet('De contado'));
    expect(inSheet('Celular'), findsOneWidget);
    expect(inSheet('Concepto (opcional)'), findsOneWidget);
    await tester.enterText(find.byKey(noteField), '');
    await tapAndSettle(tester, inSheet('Ayer'));
    expect(find.byKey(noteField), findsOneWidget);
  });

  testWidgets('con letra grande y el teclado abierto nada se desborda', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester, seed: _seed);
    tester.view.physicalSize = const Size(990, 2145);
    await tester.pumpAndSettle();
    await openCapture(tester);
    await tapAndSettle(tester, inSheet('Mascotas'));
    await openNote(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 2.75);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

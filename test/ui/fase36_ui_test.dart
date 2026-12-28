import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/ui/screens/account_screen.dart';
import 'package:cuentas_claras/ui/screens/lending_screen.dart';
import 'package:cuentas_claras/ui/screens/money_screen.dart';
import 'package:cuentas_claras/ui/screens/summary_screen.dart';
import 'package:cuentas_claras/ui/sheets/lending_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Finder inEditor(String text) => textIn(LendingEditorSheet, text);
Finder inMove(String text) => textIn(LendingMoveSheet, text);
Finder inScreen(String text) => textIn(LendingScreen, text);
Finder key(String k) => find.byKey(ValueKey(k));

Future<void> _seed(AppState s) async {
  await s.registerPayday(cents: 1000000, date: d(2026, 10, 15));
  await s.saveAccount(
    Account(
      name: 'BBVA',
      type: AccountType.debit,
      openingCents: 800000,
      openingDate: d(2026, 10, 16),
    ),
  );
}

Future<void> _seedLent(AppState s) async {
  await _seed(s);
  await s.addLending(
    Lending(
      name: 'Juan',
      openingDate: s.today,
      dueDate: d(2026, 10, 10),
      note: 'Para la llanta',
    ),
    first: LendingMove(
      lendingId: 0,
      date: s.today,
      kind: LendingMoveKind.lend,
      amountCents: 50000,
      accountId: s.mainAccount!.id,
      createdAt: s.clock(),
    ),
  );
}

Future<void> _openJuan(WidgetTester tester) async {
  await openTab(tester, 'Dinero');
  await scrollDown(tester, textIn(MoneyScreen, 'Juan'), 200);
  await tapAndSettle(tester, textIn(MoneyScreen, 'Juan'));
}

/// Fase 36 (CLAUDE.md §5af): "Me deben".
void main() {
  testWidgets('anotar un préstamo desde Dinero y verlo en Inicio', (
    tester,
  ) async {
    final state = await pumpApp(tester, seed: _seed);
    expect(key('home-lent'), findsNothing);
    await openTab(tester, 'Dinero');
    await scrollDown(tester, find.text('Anotar un préstamo'), 200);
    await tapAndSettle(tester, find.text('Anotar un préstamo'));
    await tapAndSettle(tester, inEditor('Guardar'));
    expect(inEditor('Escribe quién te debe'), findsOneWidget);

    await tester.enterText(key('lending-name'), 'Juan');
    await tester.enterText(key('lending-amount'), '500');
    await tester.pumpAndSettle();
    expect(
      inEditor('No cuenta como gasto, pero baja lo libre para gastar.'),
      findsOneWidget,
    );
    await tapAndSettle(tester, inEditor('Guardar'));
    expect(find.text(r'Anotado: Juan te debe $500'), findsOneWidget);
    expect(state.lendingMoves.single.accountId, state.mainAccount!.id);
    expect(state.periodNow!.free, 950000);

    await openTab(tester, 'Inicio');
    await scrollDown(tester, key('home-lent'), 200);
    expect(textIn(SummaryScreen, 'Te deben'), findsOneWidget);
    await tapAndSettle(tester, key('home-lent'));
    expect(find.byType(LendingScreen), findsOneWidget);
    expect(inScreen('Te debe'), findsOneWidget);
  });

  testWidgets('"Ya me debía" no pide cuenta ni mueve nada; no se repite el '
      'nombre', (tester) async {
    final state = await pumpApp(tester, seed: _seedLent);
    await openTab(tester, 'Dinero');
    await scrollDown(tester, find.text('Anotar un préstamo'), 200);
    await tapAndSettle(tester, find.text('Anotar un préstamo'));
    await tapAndSettle(tester, inEditor('Ya me debía'));
    expect(key('lending-account'), findsNothing);
    await tester.enterText(key('lending-name'), 'juan');
    await tester.enterText(key('lending-amount'), '300');
    await tapAndSettle(tester, inEditor('Guardar'));
    expect(find.textContaining('Ya lo tienes en'), findsOneWidget);
    await tester.enterText(key('lending-name'), 'Eva');
    await tapAndSettle(tester, inEditor('Guardar'));
    expect(state.lendings.map((l) => l.name), ['Eva', 'Juan']);
    expect(state.lendingMoves, hasLength(1));
    expect(state.periodNow!.free, 950000);
  });

  testWidgets('"Me pagó": trae lo que falta, no acepta de más y al pagar todo '
      'queda en cero', (tester) async {
    final state = await pumpApp(tester, seed: _seedLent);
    await _openJuan(tester);
    expect(inScreen('Debió pagarte el 10 de octubre'), findsOneWidget);
    expect(inScreen('Para la llanta'), findsOneWidget);

    await tapAndSettle(tester, inScreen('Me pagó'));
    expect(
      tester
          .widget<EditableText>(
            find.descendant(
              of: key('lending-move-amount'),
              matching: find.byType(EditableText),
            ),
          )
          .controller
          .text,
      '500',
    );
    await tester.enterText(key('lending-move-amount'), '600');
    await tapAndSettle(tester, inMove('Guardar'));
    expect(inMove(r'Te debe $500: no puede ser más'), findsOneWidget);
    await tester.enterText(key('lending-move-amount'), '200');
    await tapAndSettle(tester, inMove('Guardar'));
    expect(find.text(r'Juan te debe $300'), findsOneWidget);
    expect(inScreen(r'Te ha pagado $200 de $500'), findsOneWidget);

    await tapAndSettle(tester, inScreen('Me pagó'));
    await tapAndSettle(tester, inMove('Guardar'));
    expect(find.text('Juan ya te pagó todo'), findsOneWidget);
    expect(inScreen('Ya no te debe'), findsOneWidget);
    expect(inScreen('Me pagó'), findsNothing);
    expect(state.periodNow!.free, 1000000);
    await goBack(tester);
    await scrollDown(tester, find.text('Ya te pagaron (1)'), 200);
    expect(find.text('Nadie te debe.'), findsOneWidget);
  });

  testWidgets('corregir un préstamo: no menos de lo que ya pagó, y no se borra '
      'si ya pagó', (tester) async {
    final state = await pumpApp(
      tester,
      seed: (s) async {
        await _seedLent(s);
        await s.saveLendingMove(
          LendingMove(
            lendingId: s.lendings.single.id!,
            date: s.today,
            kind: LendingMoveKind.collect,
            amountCents: -20000,
            createdAt: s.clock(),
          ),
        );
      },
    );
    await _openJuan(tester);
    await tapAndSettle(tester, inScreen('Le prestaste'));
    await tester.enterText(key('lending-move-amount'), '100');
    await tapAndSettle(tester, inMove('Guardar cambios'));
    expect(inMove('Ya te pagó más que eso'), findsOneWidget);
    await tapAndSettle(tester, inMove('Eliminar'));
    expect(find.textContaining('borra primero esos pagos'), findsOneWidget);
    await tester.enterText(key('lending-move-amount'), '700');
    await tapAndSettle(tester, inMove('Guardar cambios'));
    expect(state.lendingStatuses.single.owedCents, 50000);
  });

  testWidgets('darlo por perdido y eliminar', (tester) async {
    final state = await pumpApp(tester, seed: _seedLent);
    await _openJuan(tester);
    await tapAndSettle(tester, inScreen('Ya no me va a pagar'));
    await tapAndSettle(tester, find.text('Darlo por perdido'));
    expect(inScreen('Lo diste por perdido'), findsOneWidget);
    expect(state.totalLentCents, 0);
    expect(state.periodNow!.free, 950000);

    await tapAndSettle(tester, find.byTooltip('Editar'));
    await tapAndSettle(tester, inEditor('Eliminar'));
    await tapAndSettle(
      tester,
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Eliminar'),
      ),
    );
    expect(find.byType(LendingScreen), findsNothing);
    expect(state.lendings, isEmpty);
    expect(state.periodNow!.free, 1000000);
  });

  testWidgets('en el historial de la cuenta; tocarlo abre a la persona', (
    tester,
  ) async {
    await pumpApp(tester, seed: _seedLent);
    await openTab(tester, 'Dinero');
    await tapAndSettle(tester, textIn(MoneyScreen, 'BBVA'));
    await tapAndSettle(tester, textIn(AccountScreen, 'Préstamo a Juan'));
    expect(find.byType(LendingScreen), findsOneWidget);
  });

  testWidgets('tocar el aviso abre su pantalla', (tester) async {
    final state = await pumpApp(tester, seed: _seedLent);
    state.openFromReminder('prestamo:${state.lendings.single.id}');
    await tester.pumpAndSettle();
    expect(find.byType(LendingScreen), findsOneWidget);
  });

  testWidgets('con letra grande y teléfono angosto nada se desborda', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester, seed: _seedLent);
    tester.view.physicalSize = const Size(990, 2145);
    await tester.pumpAndSettle();
    await _openJuan(tester);
    await tapAndSettle(tester, inScreen('Me pagó'));
    Navigator.of(tester.element(find.byType(LendingMoveSheet))).pop();
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.byTooltip('Editar'));
    expect(tester.takeException(), isNull);
  });
}

import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/ui/screens/pay_sources_screen.dart';
import 'package:cuentas_claras/ui/screens/placement_screen.dart';
import 'package:cuentas_claras/ui/screens/recurring_screen.dart';
import 'package:cuentas_claras/ui/sheets/account_editor.dart';
import 'package:cuentas_claras/ui/sheets/recurring_editor.dart';
import 'package:cuentas_claras/ui/sheets/transfer_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Finder key(String k) => find.byKey(ValueKey(k));
Finder inPlacement(String text) => textIn(PlacementScreen, text);
Finder inSources(String text) => textIn(PaySourcesScreen, text);

Future<int> _account(AppState s, String name, AccountType type, int cents) =>
    s.saveAccount(
      Account(
        name: name,
        type: type,
        openingCents: cents,
        openingDate: d(2026, 9, 1),
      ),
    );

Future<void> _fixed(
  AppState s,
  String name,
  int cents,
  DateTime start, {
  int? accountId,
  int? debtId,
}) => s.saveRecurring(
  Recurring(
    name: name,
    kind: TxnKind.expense,
    categoryId: categoryId(s, 'Renta'),
    amountCents: cents,
    frequency: Frequency.monthly,
    day: start.day,
    startDate: start,
    accountId: accountId,
    debtId: debtId,
  ),
);

/// BBVA (donde le pagan), Efectivo y la tarjeta BBVA Azul; la renta sale en
/// efectivo, Internet de BBVA y Netflix se carga a la tarjeta.
Future<void> _seed(AppState s) async {
  await _account(s, 'BBVA débito', AccountType.debit, 1000000);
  final cash = await _account(s, 'Efectivo', AccountType.cash, 0);
  final card = await s.saveDebt(
    Debt(
      name: 'BBVA Azul',
      type: DebtType.card,
      openingCents: 0,
      openingDate: s.today,
      cutDay: 12,
    ),
    lastStatement: (due: d(2026, 11, 3), realCents: 185000),
  );
  await _fixed(s, 'Depa', 500000, d(2026, 11, 1), accountId: cash);
  await _fixed(s, 'Internet', 50000, d(2026, 10, 25));
  await _fixed(s, 'Netflix', 22000, d(2026, 10, 28), debtId: card);
}

/// Elige una opción de una lista desplegable de "De dónde sale cada pago".
Future<void> _pick(WidgetTester tester, String row, String option) async {
  final dropdown = find.descendant(
    of: key(row),
    matching: find.byType(DropdownButton<String>),
  );
  if (dropdown.evaluate().isEmpty) {
    await scrollDown(
      tester,
      dropdown,
      200,
      scrollable: find.descendant(
        of: find.byType(PaySourcesScreen),
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axis == Axis.vertical,
        ),
      ),
    );
  }
  await tapAndSettle(tester, dropdown);
  await tapAndSettle(tester, find.text(option).last);
}

/// Fase 39 (CLAUDE.md §5ai). Hoy: lun 19 oct 2026.
void main() {
  testWidgets('desde Fijos: cuánto va en cada lugar y palomearlo', (
    tester,
  ) async {
    final state = await pumpApp(tester, seed: _seed);
    await openTab(tester, 'Fijos');
    expect(
      textIn(RecurringScreen, r'BBVA débito $360 · Efectivo $2,500'),
      findsOneWidget,
    );
    // Lo que no sale de donde le pagan lo dice.
    expect(
      find.descendant(
        of: find.byType(RecurringScreen),
        matching: find.textContaining('· Efectivo'),
      ),
      findsWidgets,
    );
    await tapAndSettle(tester, key('open-placement'));

    expect(inPlacement('Te falta separar'), findsOneWidget);
    expect(inPlacement(r'$2,860'), findsOneWidget);
    expect(inPlacement('Déjalo aquí'), findsOneWidget);
    expect(inPlacement('Retíralo de BBVA débito'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(PlacementScreen),
        matching: find.textContaining('con BBVA Azul'),
      ),
      findsOneWidget,
    );

    await tapAndSettle(tester, inPlacement('Netflix'));
    expect(inPlacement(r'$2,750'), findsOneWidget);
    expect(inPlacement(r'Llevas $110 de $2,860'), findsOneWidget);

    await tapAndSettle(tester, inPlacement('Ya lo separé'));
    expect(inPlacement('Listo'), findsOneWidget);
    expect(state.planFor(state.quincena).pendingCount, 1);
    expect(state.txns.where((t) => t.kind == TxnKind.expense), isEmpty);
  });

  testWidgets('"Ya lo retiré" abre Transferir con todo puesto y, al guardar, '
      'palomea', (tester) async {
    final state = await pumpApp(tester, seed: _seed);
    await openTab(tester, 'Fijos');
    await tapAndSettle(tester, key('open-placement'));

    // Si cierra la hoja sin guardar, sigue pendiente.
    await tapAndSettle(tester, inPlacement('Ya lo retiré'));
    expect(find.byType(TransferSheet), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    expect(state.placementOf(state.quincena).pending, 286000);

    await tapAndSettle(tester, inPlacement('Ya lo retiré'));
    await tapAndSettle(
      tester,
      find.descendant(
        of: find.byType(TransferSheet),
        matching: find.byType(FilledButton),
      ),
    );
    expect(find.byType(TransferSheet), findsNothing);
    final cash = state.accounts.firstWhere((a) => a.name == 'Efectivo');
    expect(state.accountStatusOf(cash).balanceCents, 250000);
    expect(state.placementOf(state.quincena).pending, 36000);
  });

  testWidgets('el estado de cuenta entra en la quincena en que se paga', (
    tester,
  ) async {
    await pumpApp(tester, seed: _seed);
    await openTab(tester, 'Fijos');
    await tapAndSettle(tester, key('open-placement'));
    expect(inPlacement('BBVA Azul'), findsNothing);
    await tapAndSettle(
      tester,
      find.descendant(
        of: find.byType(PlacementScreen),
        matching: find.byTooltip('Quincena siguiente'),
      ),
    );
    expect(inPlacement('BBVA Azul'), findsOneWidget);
    expect(inPlacement('Paga antes del 3 nov'), findsOneWidget);
    await tapAndSettle(tester, inPlacement('BBVA Azul'));
    await tapAndSettle(tester, inPlacement('BBVA Azul'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('marcar de dónde sale cada pago cambia el reparto', (
    tester,
  ) async {
    final state = await pumpApp(tester, seed: _seed);
    int idOf(String name) =>
        state.recurring.firstWhere((r) => r.name == name).id!;
    await openTab(tester, 'Fijos');
    await tapAndSettle(tester, key('open-placement'));
    await scrollDown(
      tester,
      key('open-sources'),
      200,
      scrollable: find.descendant(
        of: find.byType(PlacementScreen),
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axis == Axis.vertical,
        ),
      ),
    );
    await tapAndSettle(tester, key('open-sources'));
    expect(inSources('Internet'), findsOneWidget);
    expect(inSources(r'$500 · mensual'), findsOneWidget);

    await _pick(tester, 'source-fixed-${idOf('Internet')}', 'Efectivo');
    final internet = state.recurring.firstWhere((r) => r.name == 'Internet');
    expect(state.accountById(internet.accountId)!.name, 'Efectivo');

    await _pick(tester, 'source-fixed-${idOf('Depa')}', 'BBVA Azul');
    final depa = state.recurring.firstWhere((r) => r.name == 'Depa');
    expect(depa.debtId, state.debts.single.id);
    expect(depa.accountId, isNull);

    await _pick(tester, 'source-card-${state.debts.single.id}', 'Efectivo');
    expect(state.accountById(state.debts.single.accountId)!.name, 'Efectivo');
    // Todo salió a Efectivo: hasta lo que se carga a la tarjeta.
    final groups = state.placementOf(state.quincena).groups;
    expect(groups.map((g) => g.account!.name), ['Efectivo']);
    expect(groups.single.total, 286000);
  });

  testWidgets('el editor de fijos pregunta de dónde sale', (tester) async {
    final state = await pumpApp(tester, seed: _seed);
    await openTab(tester, 'Fijos');
    final tile = find.descendant(
      of: find.byType(RecurringScreen),
      matching: find.widgetWithText(ListTile, 'Internet'),
    );
    if (tile.evaluate().isEmpty) await scrollDown(tester, tile, 200);
    await tapAndSettle(tester, tile);
    expect(find.byType(RecurringEditorSheet), findsOneWidget);
    await tapAndSettle(tester, key('recurring-source'));
    await tapAndSettle(tester, find.text('BBVA Azul').last);
    await tapAndSettle(tester, textIn(RecurringEditorSheet, 'Guardar cambios'));
    var r = state.recurring.firstWhere((r) => r.name == 'Internet');
    expect((r.debtId, r.accountId), (state.debts.single.id, null));

    // De la tarjeta de vuelta al efectivo (cuando se quita el aviso).
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tapAndSettle(tester, tile);
    await tapAndSettle(tester, key('recurring-source'));
    await tapAndSettle(tester, find.text('Efectivo').last);
    await tapAndSettle(tester, textIn(RecurringEditorSheet, 'Guardar cambios'));
    r = state.recurring.firstWhere((r) => r.name == 'Internet');
    expect(r.debtId, isNull);
    expect(state.accountById(r.accountId)!.name, 'Efectivo');
  });

  testWidgets('al registrar "Me pagaron" se abre lo que hay que separar', (
    tester,
  ) async {
    await pumpApp(tester, seed: _seed, clock: () => DateTime(2026, 10, 30, 10));
    await openTab(tester, 'Inicio');
    await tapAndSettle(tester, key('payday-button'));
    await tester.enterText(key('payday-amount'), '12000');
    await tapAndSettle(tester, find.byType(FilledButton).last);
    expect(find.byType(PlacementScreen), findsOneWidget);
    // Un día antes: ya es el dinero de la quincena del 31.
    expect(
      find.descendant(
        of: find.byType(PlacementScreen),
        matching: find.textContaining('31 oct'),
      ),
      findsWidgets,
    );
    expect(inPlacement('BBVA Azul'), findsOneWidget);
  });

  testWidgets('sin cuentas explica qué hacer y deja agregar una', (
    tester,
  ) async {
    final state = await pumpApp(
      tester,
      seed: (s) => _fixed(s, 'Internet', 50000, d(2026, 10, 25)),
    );
    await openTab(tester, 'Fijos');
    expect(
      textIn(RecurringScreen, 'En tu tarjeta, en otra cuenta o en efectivo'),
      findsOneWidget,
    );
    await tapAndSettle(tester, key('open-placement'));
    expect(inPlacement('¿Dónde guardas tu dinero?'), findsOneWidget);
    await tapAndSettle(tester, inPlacement('Agregar cuenta'));
    expect(find.byType(AccountEditorSheet), findsOneWidget);
    await tester.enterText(key('account-name'), 'BBVA débito');
    await tester.enterText(key('account-balance'), '1000');
    await tapAndSettle(
      tester,
      find.descendant(
        of: find.byType(AccountEditorSheet),
        matching: find.byType(FilledButton),
      ),
    );
    expect(state.accounts.single.name, 'BBVA débito');
    expect(inPlacement('Déjalo aquí'), findsOneWidget);
    // Todo de un solo lugar: sugiere marcarlo.
    expect(
      find.descendant(
        of: find.byType(PlacementScreen),
        matching: find.textContaining('¿Algo lo pagas en efectivo'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('con letra grande en un teléfono angosto no se desborda', (
    tester,
  ) async {
    await pumpApp(tester, seed: _seed);
    tester.view.physicalSize = const Size(720, 1560);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    await openTab(tester, 'Fijos');
    await scrollDown(tester, key('open-placement'), 200);
    await tapAndSettle(tester, key('open-placement'));
    Finder list(Type screen) => find.descendant(
      of: find.byType(screen),
      matching: find.byWidgetPredicate(
        (w) => w is Scrollable && w.axis == Axis.vertical,
      ),
    );
    await scrollDown(
      tester,
      key('open-sources'),
      150,
      scrollable: list(PlacementScreen),
    );
    await tapAndSettle(tester, key('open-sources'));
    await scrollDown(
      tester,
      inSources('Agregar otra cuenta'),
      150,
      scrollable: list(PaySourcesScreen),
    );
    expect(tester.takeException(), isNull);
  });
}

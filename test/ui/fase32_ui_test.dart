import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/state/payoff.dart';
import 'package:cuentas_claras/ui/screens/debt_plan_screen.dart';
import 'package:cuentas_claras/ui/sheets/debt_editor.dart';
import 'package:cuentas_claras/ui/sheets/debt_move_sheet.dart';
import 'package:cuentas_claras/ui/sheets/debt_pay_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

/// Fase 32 (CLAUDE.md §5ab): plan para salir de deudas, y la pestaña $.

Finder inPlan(String text) => textIn(DebtPlanScreen, text);
Finder inPlanContaining(String text) => find.descendant(
  of: find.byType(DebtPlanScreen),
  matching: find.textContaining(text),
);

/// Moto (préstamo con su fijo), Tío Juan (sin decir cuánto le paga) y la
/// BBVA Azul al corriente.
Future<void> seedDebts(AppState s) async {
  await s.saveDebt(
    Debt(
      name: 'Moto',
      type: DebtType.loan,
      openingCents: 1200000,
      openingDate: s.today,
      rateBp: 3000,
    ),
    plan: (
      amountCents: 100000,
      frequency: Frequency.monthly,
      firstPayment: d(2026, 11, 5),
      payments: 12,
    ),
  );
  await s.saveDebt(
    Debt(
      name: 'Tío Juan',
      type: DebtType.person,
      openingCents: 300000,
      openingDate: s.today,
    ),
  );
  await s.saveDebt(
    Debt(
      name: 'BBVA Azul',
      type: DebtType.card,
      openingCents: 0,
      openingDate: s.today,
      cutDay: 12,
      rateBp: 5200,
    ),
    lastStatement: (due: d(2026, 11, 3), realCents: 185000),
  );
}

Future<void> openPlan(WidgetTester tester) async {
  await openTab(tester, 'Dinero');
  final row = find.byKey(const ValueKey('debts-plan'));
  if (row.evaluate().isEmpty) await scrollDown(tester, row, 200);
  await tapAndSettle(tester, row);
  expect(find.byType(DebtPlanScreen), findsOneWidget);
}

void main() {
  testWidgets('la pestaña de Inicio solo tiene el símbolo \$', (tester) async {
    await pumpApp(tester);
    final item = find.byType(NavigationDestination).first;
    expect(
      find.descendant(
        of: item,
        matching: find.byIcon(Icons.attach_money_rounded),
      ),
      findsOneWidget,
    );
    expect(tester.widget<NavigationDestination>(item).label, isEmpty);
    expect(find.byIcon(Icons.home_rounded), findsNothing);
    expect(find.byIcon(Icons.home_outlined), findsNothing);

    // Centrado en la barra y se puede tocar.
    final bar = tester.getRect(find.byType(NavigationBar));
    final icon = tester.getCenter(navItem(r'$'));
    expect((icon.dy - bar.center.dy).abs(), lessThan(1));
    await openTab(tester, 'Dinero');
    await tapAndSettle(tester, navItem(r'$'));
    expect(find.byTooltip('Ajustes'), findsOneWidget);
  });

  testWidgets('del dato que falta al plan completo', (tester) async {
    final state = await pumpApp(tester, seed: seedDebts);
    await openPlan(tester);
    // Sin saber cuánto le da, solo le tocaría lo que se libera de la moto.
    expect(
      inPlan('Supone que a Tío Juan no le das nada hasta terminar las demás.'),
      findsOneWidget,
    );
    await tapAndSettle(tester, inPlan('¿Cuánto le pagas al mes a Tío Juan?'));
    expect(find.byType(DebtPaySheet), findsOneWidget);
    // Sin monto no se guarda.
    await tapAndSettle(tester, textIn(DebtPaySheet, 'Guardar'));
    expect(find.text('Escribe el monto'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('debt-pay-amount')),
      '1000',
    );
    await tapAndSettle(tester, textIn(DebtPaySheet, 'Guardar'));
    expect(find.byType(DebtPaySheet), findsNothing);
    expect(
      state.debts.firstWhere((x) => x.name == 'Tío Juan').payCents,
      100000,
    );

    // Moto acabaría en octubre 2027; con lo de Tío Juan, antes.
    expect(state.payoff().current.end, d(2027, 10, 5));
    expect(inPlan('Terminas de pagar en'), findsOneWidget);
    expect(inPlanContaining('antes que como vas'), findsOneWidget);

    // Dar de más lo adelanta y dice a cuál.
    final before = state.payoff().plan.end!;
    await tapAndSettle(tester, find.byKey(const ValueKey('debt-extra-50000')));
    expect(state.debtExtraCents, 50000);
    expect(state.payoff().plan.end!.isBefore(before), isTrue);
    await scrollDown(
      tester,
      inPlan('Da \$500 a Moto.'),
      150,
      scrollable: _planList,
    );

    // La tarjeta al corriente queda aparte.
    await scrollDown(
      tester,
      inPlan('La pagas completa cada mes'),
      150,
      scrollable: _planList,
    );
    expect(inPlan('BBVA Azul'), findsOneWidget);
  });

  testWidgets('elegir el orden y registrar lo de esta quincena', (
    tester,
  ) async {
    final state = await pumpApp(
      tester,
      seed: (s) async {
        await seedDebts(s);
        final juan = s.debts.firstWhere((x) => x.name == 'Tío Juan');
        await s.setDebtPay(juan, 100000);
        await s.setDebtExtra(50000);
      },
    );
    await openPlan(tester);
    await scrollDown(tester, inPlan('Más chica'), 150, scrollable: _planList);
    expect(
      inPlanContaining('menos que empezando por la más chica'),
      findsOneWidget,
    );
    await tapAndSettle(tester, inPlan('Más chica'));
    expect(state.debtOrder, PayoffOrder.smallest);
    expect(inPlanContaining('Terminas Tío Juan en'), findsOneWidget);

    await scrollDown(
      tester,
      inPlan('Da \$500 a Tío Juan.'),
      -150,
      scrollable: _planList,
    );
    await tapAndSettle(tester, inPlan('Registrar pago'));
    expect(find.byType(DebtMoveSheet), findsOneWidget);
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const ValueKey('debt-move-amount')),
              matching: find.byType(TextField),
            ),
          )
          .controller!
          .text,
      '500',
    );
  });

  testWidgets('otro monto y la tarjeta que se paga en parte', (tester) async {
    final state = await pumpApp(tester, seed: seedDebts);
    await openPlan(tester);
    await tapAndSettle(tester, find.byKey(const ValueKey('debt-extra-other')));
    await tester.enterText(find.byKey(const ValueKey('debt-extra')), '750');
    await tapAndSettle(tester, find.text('Calcular'));
    expect(state.debtExtraCents, 75000);
    expect(inPlan('\$750'), findsOneWidget);

    await scrollDown(tester, inPlan('BBVA Azul'), 150, scrollable: _planList);
    await tapAndSettle(tester, inPlan('BBVA Azul'));
    await tapAndSettle(tester, textIn(DebtPaySheet, 'Solo una parte'));
    await tester.enterText(
      find.byKey(const ValueKey('debt-pay-amount')),
      '600',
    );
    await tapAndSettle(tester, textIn(DebtPaySheet, 'Guardar'));
    // Es la que más cobra: pasa a ser la primera.
    expect(state.payoff().debts.first.debt.name, 'BBVA Azul');
    expect(state.payoff().fullCards, isEmpty);
  });

  testWidgets('sin deudas y solo con una tarjeta al corriente', (tester) async {
    final state = await pumpApp(tester);
    await openTab(tester, 'Dinero');
    expect(find.byKey(const ValueKey('debts-plan')), findsNothing);
    await openTab(tester, 'Inicio');
    await tapAndSettle(tester, find.byKey(const ValueKey('home-all')));
    await tester.enterText(
      find.byKey(const ValueKey('features-search')),
      'bola de nieve',
    );
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('Plan para salir de deudas'));
    expect(inPlan('No debes nada'), findsOneWidget);

    await tester.runAsync(
      () => state.saveDebt(
        Debt(
          name: 'BBVA Azul',
          type: DebtType.card,
          openingCents: 0,
          openingDate: state.today,
          cutDay: 12,
        ),
        lastStatement: (due: d(2026, 11, 3), realCents: 185000),
      ),
    );
    await tester.pumpAndSettle();
    expect(inPlan('Vas bien'), findsOneWidget);
    expect(inPlan('La pagas completa cada mes'), findsOneWidget);
  });

  testWidgets('la tasa de un préstamo se captura en su editor', (tester) async {
    final state = await pumpApp(
      tester,
      seed: (s) async {
        await s.saveDebt(
          Debt(
            name: 'Moto',
            type: DebtType.loan,
            openingCents: 1200000,
            openingDate: s.today,
            payCents: 100000,
          ),
        );
      },
    );
    await openPlan(tester);
    await scrollDown(
      tester,
      inPlan('Agregar la tasa de Moto'),
      150,
      scrollable: _planList,
    );
    await tapAndSettle(tester, inPlan('Agregar la tasa de Moto'));
    expect(find.byType(DebtEditorSheet), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('loan-rate')), '30');
    await tapAndSettle(tester, find.text('Guardar cambios'));
    final moto = state.debts.single;
    expect(moto.rateBp, 3000);
    expect(moto.payCents, 100000, reason: 'editar no pierde lo que le paga');
    expect(inPlan('Agregar la tasa de Moto'), findsNothing);
  });

  testWidgets('al liquidar una, lo que le pagabas se suma al plan', (
    tester,
  ) async {
    final state = await pumpApp(
      tester,
      seed: (s) async {
        await seedDebts(s);
        final juan = s.debts.firstWhere((x) => x.name == 'Tío Juan');
        await s.setDebtPay(juan, 100000);
        await s.setDebtExtra(20000);
      },
    );
    await openTab(tester, 'Dinero');
    await scrollDown(tester, find.text('Tío Juan'), 200);
    await tapAndSettle(tester, find.text('Tío Juan'));
    await tapAndSettle(tester, find.byTooltip('Más opciones'));
    await tapAndSettle(tester, find.text('Marcar como liquidada'));
    expect(find.text('Terminaste «Tío Juan»'), findsOneWidget);
    await tapAndSettle(tester, find.text('Sumar \$500'));
    expect(state.debtExtraCents, 70000);
    expect(state.payoff().debts.single.debt.name, 'Moto');
  });

  testWidgets('letra grande y pantalla angosta sin desbordes', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(
      tester,
      seed: (s) async {
        await seedDebts(s);
        await s.setDebtExtra(50000);
      },
    );
    tester.view.physicalSize = const Size(360 * 2.75, 2340);
    await tester.pumpAndSettle();
    await openPlan(tester);
    await scrollDown(
      tester,
      inPlanContaining('Es una estimación'),
      200,
      scrollable: _planList,
    );
    await scrollDown(tester, inPlan('Tío Juan'), -200, scrollable: _planList);
    await tapAndSettle(tester, inPlan('Tío Juan'));
    expect(find.byType(DebtPaySheet), findsOneWidget);
  });
}

/// La lista de la pantalla del plan (abajo sigue la de Dinero).
Finder get _planList => find
    .descendant(
      of: find.byType(DebtPlanScreen),
      matching: find.byWidgetPredicate(
        (w) => w is Scrollable && w.axis == Axis.vertical,
      ),
    )
    .first;

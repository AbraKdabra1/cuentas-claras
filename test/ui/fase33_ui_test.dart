import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/ui/screens/card_screen.dart';
import 'package:cuentas_claras/ui/screens/debt_detail_screen.dart';
import 'package:cuentas_claras/ui/screens/money_screen.dart';
import 'package:cuentas_claras/ui/sheets/debt_editor.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

/// Fase 33 (CLAUDE.md §5ac): "De contado | A meses" en todo gasto y el
/// crédito de Mercado Libre.

Finder inSheet(String text) => textIn(TxnEditorSheet, text);
Finder key(String name) => find.byKey(ValueKey(name));

Future<int> seedCard(AppState s, {int? cutDay = 12}) => s.saveDebt(
  Debt(
    name: 'BBVA Azul',
    type: DebtType.card,
    openingCents: 0,
    openingDate: s.today,
    cutDay: cutDay,
  ),
  lastStatement: cutDay == null ? null : (due: d(2026, 11, 3), realCents: 0),
);

Future<int> seedMercado(AppState s, {int? limit = 1000000}) => s.saveDebt(
  Debt(
    name: 'Mercado Libre',
    type: DebtType.store,
    openingCents: 0,
    openingDate: s.today,
    limitCents: limit,
  ),
);

Future<void> seedAccount(AppState s) => s.saveAccount(
  Account(
    name: 'BBVA débito',
    type: AccountType.debit,
    openingCents: 1000000,
    openingDate: s.today,
  ),
);

/// Abre "+ Gasto", escribe el monto y elige una categoría.
Future<void> capture(WidgetTester tester, String amount) async {
  await openCapture(tester);
  await tester.enterText(find.byKey(amountField), amount);
  await tapAndSettle(tester, inSheet('Mascotas'));
}

/// Cambia la fecha de la compra en el calendario (retrocede `months` meses).
Future<void> pickPurchaseDate(
  WidgetTester tester, {
  required int months,
  required String day,
}) async {
  await tapAndSettle(tester, inSheet('Otra fecha'));
  for (var i = 0; i < months; i++) {
    await tapAndSettle(tester, find.byTooltip('Mes anterior'));
  }
  await tapAndSettle(
    tester,
    find
        .descendant(
          of: find.byType(CalendarDatePicker),
          matching: find.text(day),
        )
        .first,
  );
  await tapAndSettle(
    tester,
    find
        .descendant(
          of: find.byType(DatePickerDialog),
          matching: find.byType(TextButton),
        )
        .last,
  );
}

void main() {
  testWidgets('sin tarjetas: agrega el crédito de Mercado Libre y compra', (
    tester,
  ) async {
    final state = await pumpApp(tester);
    await capture(tester, '3,000');
    expect(inSheet('De contado'), findsOneWidget);
    await tapAndSettle(tester, inSheet('A meses'));
    expect(key('txn-more'), findsNothing);
    await tapAndSettle(tester, inSheet('Guardar'));
    expect(inSheet('Elige con qué la compraste'), findsOneWidget);

    await tapAndSettle(tester, inSheet('Crédito de Mercado Libre o tienda'));
    await tester.enterText(key('debt-name'), 'Mercado Libre');
    await tester.enterText(key('debt-limit'), '10,000');
    await tapAndSettle(tester, find.text('Guardar crédito'));

    expect(find.byType(DebtEditorSheet), findsNothing);
    expect(inSheet('Mercado Libre'), findsOneWidget);
    expect(inSheet(r'Te quedan $10,000 disponibles'), findsOneWidget);
    await tester.enterText(key('txn-note'), 'Audífonos');
    await tester.pumpAndSettle();
    expect(
      inSheet(r'6 mensualidades de $500 · la primera el 19 nov'),
      findsOneWidget,
    );
    await tapAndSettle(tester, inSheet('Guardar'));
    final plan = state.plans.single;
    expect(
      (plan.name, plan.totalCents, plan.installments, plan.frequency),
      ('Audífonos', 300000, 6, Frequency.monthly),
    );
    expect(state.txns, isEmpty);
    expect(
      find.text(
        r'Compra a meses registrada: 6 mensualidades de $500 · la primera el '
        '19 nov',
      ),
      findsOneWidget,
    );
  });

  testWidgets('volver a "De contado" regresa a la cuenta de antes', (
    tester,
  ) async {
    final state = await pumpApp(
      tester,
      seed: (s) async {
        await seedAccount(s);
        await seedCard(s);
      },
    );
    await capture(tester, '100');
    expect(inSheet('BBVA débito'), findsOneWidget);
    await tapAndSettle(tester, inSheet('A meses'));
    expect(inSheet('BBVA Azul'), findsOneWidget);
    await tapAndSettle(tester, inSheet('De contado'));
    expect(inSheet('BBVA débito'), findsOneWidget);
    await tapAndSettle(tester, inSheet('Guardar'));
    final t = state.txns.single;
    expect(
      (t.debtId, state.accountById(t.accountId)?.name),
      (null, 'BBVA débito'),
    );
    expect(state.plans, isEmpty);
  });

  testWidgets('otro número de meses y el monto de cada mes', (tester) async {
    final state = await pumpApp(tester, seed: seedCard);
    await capture(tester, '499.50');
    await tapAndSettle(tester, inSheet('A meses'));
    await tapAndSettle(tester, key('txn-months-other'));
    await tapAndSettle(tester, inSheet('Guardar'));
    expect(inSheet('Escribe cuántos meses'), findsOneWidget);
    await tester.enterText(key('txn-count'), '10');
    await tapAndSettle(tester, key('txn-each-true'));
    expect(
      inSheet(
        r'10 mensualidades de $499.50 · la primera en el corte del 12 nov',
      ),
      findsOneWidget,
    );
    expect(inSheet(r'En total pagas $4,995'), findsOneWidget);
    await tapAndSettle(tester, inSheet('Guardar'));
    final plan = state.plans.single;
    expect((plan.totalCents, plan.installments), (499500, 10));
    expect(plan.installmentCents(0), 49950);
    expect(plan.installmentCents(9), 49950);
  });

  testWidgets('una compra vieja: solo lo que falta, o también lo pasado', (
    tester,
  ) async {
    final state = await pumpApp(tester, seed: seedMercado);
    Future<void> old() async {
      await capture(tester, '6,000');
      await tapAndSettle(tester, inSheet('A meses'));
      await tapAndSettle(tester, key('txn-months-12'));
      await pickPurchaseDate(tester, months: 3, day: '10');
    }

    await old();
    expect(inSheet('Ya pasaron 3: anotarlas como gasto'), findsOneWidget);
    expect(
      inSheet('Se dan por pagadas: solo cuenta lo que falta.'),
      findsOneWidget,
    );
    expect(
      inSheet(r'Faltan 9 de 12 mensualidades de $500 · la siguiente el 10 nov'),
      findsOneWidget,
    );
    await tapAndSettle(tester, inSheet('Guardar'));
    expect((state.plans.single.prior, state.txns.length), (3, 0));

    await old();
    await tapAndSettle(tester, key('txn-past'));
    expect(
      inSheet(r'12 mensualidades de $500 · la siguiente el 10 nov'),
      findsNothing,
    );
    await tapAndSettle(tester, inSheet('Guardar'));
    expect((state.plans.last.prior, state.txns.length), (0, 3));
  });

  testWidgets('tarjeta sin día de corte: lo pide ahí mismo', (tester) async {
    final state = await pumpApp(tester, seed: (s) => seedCard(s, cutDay: null));
    await capture(tester, '1,200');
    await tapAndSettle(tester, inSheet('A meses'));
    await tapAndSettle(tester, inSheet('Guardar'));
    expect(inSheet('Falta el día de corte de BBVA Azul'), findsOneWidget);
    expect(state.plans, isEmpty);
    await tapAndSettle(tester, inSheet('Poner día de corte'));
    await tester.enterText(key('card-cut-day'), '12');
    await tapAndSettle(tester, find.text('Guardar cambios'));
    expect(
      inSheet(r'6 mensualidades de $200 · la primera en el corte del 12 nov'),
      findsOneWidget,
    );
    await tapAndSettle(tester, inSheet('Guardar'));
    expect(state.plans, hasLength(1));
  });

  testWidgets('un gasto de contado se cambia a meses al editarlo', (
    tester,
  ) async {
    final state = await pumpApp(
      tester,
      seed: (s) async {
        await seedCard(s);
        await s.saveTxn(
          txn(
            s,
            date: s.today,
            cents: 600000,
            category: 'Mascotas',
            note: 'Pecera',
          ),
        );
      },
    );
    await openTab(tester, 'Movimientos');
    await tapAndSettle(tester, find.text('Pecera'));
    await tapAndSettle(tester, inSheet('A meses'));
    expect(
      find.descendant(
        of: find.byType(TxnEditorSheet),
        matching: find.textContaining('Reemplaza al gasto que ya tenías.'),
      ),
      findsOneWidget,
    );
    await tapAndSettle(tester, inSheet('Guardar cambios'));
    expect(state.txns, isEmpty);
    expect(
      (state.plans.single.name, state.plans.single.totalCents),
      ('Pecera', 600000),
    );
  });

  testWidgets('una mensualidad ya registrada no se puede volver a dividir', (
    tester,
  ) async {
    await pumpApp(
      tester,
      seed: (s) async {
        final id = await seedMercado(s);
        await s.addPlan(
          Plan(
            debtId: id,
            name: 'Celular',
            categoryId: categoryId(s, 'Otros'),
            purchaseDate: d(2026, 9, 15),
            totalCents: 600000,
            installments: 6,
            frequency: Frequency.monthly,
            firstDate: d(2026, 10, 15),
            createdAt: s.clock(),
          ),
        );
      },
    );
    await openTab(tester, 'Movimientos');
    await tapAndSettle(tester, find.text('Celular (1 de 6)'));
    expect(key('txn-msi'), findsNothing);
  });

  testWidgets('el crédito en Dinero: sin usar no debes nada', (tester) async {
    final state = await pumpApp(tester, seed: seedMercado);
    await openTab(tester, 'Dinero');
    expect(
      textIn(MoneyScreen, r'No debes nada · disponible $10,000'),
      findsOneWidget,
    );
    await tapAndSettle(tester, textIn(MoneyScreen, 'Mercado Libre'));
    expect(textIn(DebtDetailScreen, 'Tus compras'), findsOneWidget);
    await tapAndSettle(tester, textIn(DebtDetailScreen, 'Agregar compra'));
    // Ya viene en "A meses" y con ese crédito.
    expect(inSheet('¿A cuántos meses?'), findsOneWidget);
    expect(inSheet('Mercado Libre'), findsOneWidget);
    await tester.enterText(find.byKey(amountField), '12,000');
    await tapAndSettle(tester, inSheet('Mascotas'));
    await tester.pumpAndSettle();
    expect(
      inSheet(r'Es más de lo que te queda disponible ($10,000)'),
      findsOneWidget,
    );
    await tapAndSettle(tester, inSheet('Guardar'));
    expect(state.plans.single.totalCents, 1200000);
  });

  testWidgets('desde la pantalla Tarjeta se agrega una compra a meses', (
    tester,
  ) async {
    await pumpApp(tester, seed: seedCard);
    await openTab(tester, 'Dinero');
    await tapAndSettle(tester, textIn(MoneyScreen, 'BBVA Azul'));
    final add = textIn(CardScreen, 'Agregar compra a meses');
    await scrollDown(
      tester,
      add,
      200,
      scrollable: find
          .descendant(
            of: find.byType(CardScreen),
            matching: find.byWidgetPredicate(
              (w) => w is Scrollable && w.axis == Axis.vertical,
            ),
          )
          .first,
    );
    await tapAndSettle(tester, add);
    expect(inSheet('¿A cuántos meses?'), findsOneWidget);
    expect(inSheet('BBVA Azul'), findsOneWidget);
  });

  testWidgets('letra grande y pantalla angosta sin desbordes', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester, seed: seedMercado);
    tester.view.physicalSize = const Size(360 * 2.75, 2340);
    await tester.pumpAndSettle();
    await capture(tester, '12,000');
    await tapAndSettle(tester, inSheet('A meses'));
    await tapAndSettle(tester, key('txn-months-other'));
    await tester.enterText(key('txn-count'), '24');
    await pickPurchaseDate(tester, months: 3, day: '10');
    await tapAndSettle(tester, key('txn-past'));
    await tapAndSettle(tester, key('txn-store-biweekly'));
    await tapAndSettle(tester, key('txn-first-pay'));
  });
}

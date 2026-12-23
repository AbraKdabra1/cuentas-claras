import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/accounts.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/ui/screens/account_screen.dart';
import 'package:cuentas_claras/ui/screens/money_screen.dart';
import 'package:cuentas_claras/ui/screens/recurring_screen.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

/// Fase 18 (CLAUDE.md §5o): cuentas, pestaña Dinero, $ y Fijos dentro de
/// Movimientos.
Finder inMoney(String text) => textIn(MoneyScreen, text);
Finder inSheet(String text) => textIn(TxnEditorSheet, text);

Future<void> addAccount(
  AppState s,
  String name,
  AccountType type, {
  int cents = 0,
  int? gatBp,
}) => s.saveAccount(
  Account(
    name: name,
    type: type,
    openingCents: cents,
    openingDate: s.today,
    gatBp: gatBp,
  ),
);

void main() {
  testWidgets('Dinero: agregar una cuenta, el neto y Tienes en la pestaña \$', (
    tester,
  ) async {
    final state = await pumpApp(tester);
    await openTab(tester, 'Dinero');
    expect(
      inMoney('Agrega tus cuentas para ver cuánto tienes.'),
      findsOneWidget,
    );
    expect(inMoney('Tarjetas y deudas'), findsOneWidget);

    await tapAndSettle(tester, inMoney('Agregar cuenta'));
    expect(find.text('Nueva cuenta'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('account-name')),
      'BBVA débito',
    );
    await tester.enterText(
      find.byKey(const ValueKey('account-balance')),
      '8,200',
    );
    await tapAndSettle(tester, find.text('Guardar cuenta'));
    expect(find.text('Cuenta agregada'), findsOneWidget);
    expect(state.mainAccount?.name, 'BBVA débito');
    expect(inMoney('BBVA débito'), findsOneWidget);
    expect(inMoney('Principal'), findsOneWidget);
    expect(inMoney(r'$8,200'), findsWidgets);

    // En $: Tienes y Debes, en Tu dinero (§5w).
    await openTab(tester, 'Inicio');
    await scrollDown(tester, find.byKey(const ValueKey('home-owes')), 200);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-has')),
        matching: find.text(r'$8,200'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('home-owes')),
        matching: find.text(r'$0'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('la captura trae la principal y se puede elegir otra cuenta', (
    tester,
  ) async {
    final state = await pumpApp(
      tester,
      seed: (s) async {
        await addAccount(s, 'BBVA', AccountType.debit, cents: 100000);
        await addAccount(s, 'Efectivo', AccountType.cash);
      },
    );
    await openCapture(tester);
    // "Pagado con" a la vista, con la principal (§5p).
    expect(inSheet('Hoy · Variable'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('txn-pay-Pagado con')),
        matching: find.text('BBVA'),
      ),
      findsOneWidget,
    );
    await tester.enterText(find.byKey(amountField), '250');
    await tapAndSettle(tester, inSheet('Mascotas'));
    await tapAndSettle(tester, inSheet('Guardar'));
    final bbva = state.mainAccount!;
    expect(state.txns.single.accountId, bbva.id);
    expect(state.accountStatusOf(bbva).balanceCents, 75000);

    await openCapture(tester);
    await tester.enterText(find.byKey(amountField), '80');
    await tapAndSettle(tester, inSheet('Mascotas'));
    await pickPayment(tester, 'Pagado con', 'Efectivo');
    await tapAndSettle(tester, inSheet('Guardar'));
    expect(
      state.txns.first.accountId,
      state.accounts.firstWhere((a) => a.name == 'Efectivo').id,
    );
  });

  testWidgets('transferir a una caja de ahorro es apartar; actualizar su '
      'saldo anota el rendimiento', (tester) async {
    final state = await pumpApp(
      tester,
      seed: (s) async {
        await addAccount(s, 'BBVA', AccountType.debit, cents: 1000000);
        await addAccount(s, 'Mercado Pago', AccountType.savings, gatBp: 1050);
      },
    );
    await openTab(tester, 'Dinero');
    await tapAndSettle(tester, find.byKey(const ValueKey('money-transfer')));
    await tester.enterText(
      find.byKey(const ValueKey('transfer-amount')),
      '2000',
    );
    await tester.pumpAndSettle();
    expect(find.text(transferKindText(TransferKind.saving)), findsOneWidget);
    await tapAndSettle(tester, find.widgetWithText(FilledButton, 'Transferir'));
    expect(find.text(r'Apartaste $2,000.00'), findsOneWidget);
    final saving = state.txns.single;
    expect(saving.kind, TxnKind.saving);

    // Su pantalla: actualizar saldo.
    await tapAndSettle(tester, inMoney('Mercado Pago'));
    expect(find.byType(AccountScreen), findsOneWidget);
    expect(textIn(AccountScreen, r'$2,000'), findsWidgets);
    await tapAndSettle(tester, find.text('Actualizar saldo'));
    await tester.enterText(
      find.byKey(const ValueKey('account-real-balance')),
      '2,017.50',
    );
    await tapAndSettle(tester, find.widgetWithText(FilledButton, 'Guardar'));
    expect(find.text(r'Rendimiento de $17.50 anotado'), findsOneWidget);
    expect(textIn(AccountScreen, 'Rendimiento'), findsWidgets);
    expect(state.savingsTotal, 201750);
  });

  testWidgets('la primera cuenta de ahorro ofrece pasarle lo apartado', (
    tester,
  ) async {
    final state = await pumpApp(
      tester,
      seed: (s) async {
        await s.saveTxn(
          txn(
            s,
            date: d(2026, 10, 15),
            cents: 300000,
            category: 'Ahorro',
            kind: TxnKind.saving,
          ),
        );
        await addAccount(s, 'BBVA', AccountType.debit, cents: 500000);
      },
    );
    await openTab(tester, 'Dinero');
    expect(inMoney('Apartado sin cuenta'), findsOneWidget);
    await tapAndSettle(tester, inMoney('Agregar cuenta de ahorro'));
    await tester.enterText(
      find.byKey(const ValueKey('account-name')),
      'Mercado Pago',
    );
    await tester.enterText(
      find.byKey(const ValueKey('account-balance')),
      '3,000',
    );
    await tapAndSettle(tester, find.text('Guardar cuenta'));
    expect(find.text(r'Tienes $3,000.00 apartados sin cuenta'), findsOneWidget);
    await tapAndSettle(tester, find.text('Ya están en esta cuenta'));
    expect(state.unassignedSavedCents, 0);
    expect(state.savingsTotal, 300000);
    expect(inMoney('Apartado sin cuenta'), findsNothing);
  });

  testWidgets('Fijos está dentro de Movimientos, sin la banda de Deudas', (
    tester,
  ) async {
    await pumpApp(tester);
    await openTab(tester, 'Movimientos');
    expect(find.byTooltip('Registrar gasto'), findsOneWidget);
    await tapAndSettle(tester, viewSegment('Fijos'));
    expect(find.byTooltip('Nuevo fijo'), findsOneWidget);
    expect(textIn(RecurringScreen, 'Aún no tienes fijos'), findsOneWidget);
    expect(textIn(RecurringScreen, 'Deudas'), findsNothing);
    await tapAndSettle(tester, viewSegment('Movimientos'));
    expect(find.byTooltip('Registrar gasto'), findsOneWidget);
  });
}

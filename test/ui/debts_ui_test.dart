import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Future<void> openDebtsTab(WidgetTester tester) => openTab(tester, 'Dinero');

Future<int> seedDebt(
  AppState s,
  String name,
  DebtType type,
  int cents, {
  int? limit,
}) => s.saveDebt(
  Debt(
    name: name,
    type: type,
    openingCents: cents,
    openingDate: s.today,
    limitCents: limit,
  ),
);

const moveAmount = ValueKey('debt-move-amount');

void main() {
  testWidgets('el editor de deudas cabe en el teléfono, también con teclado', (
    tester,
  ) async {
    await pumpApp(tester);
    await openDebtsTab(tester);
    expect(find.textContaining('Sin deudas registradas'), findsOneWidget);
    await tapAndSettle(tester, find.text('Agregar tarjeta o deuda'));
    expect(find.text('Nueva deuda'), findsOneWidget);
    // Préstamo con plan: la variante con más campos.
    expect(find.text('Monto de cada pago'), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 2.75);
    await tester.pumpAndSettle();
    for (final t in DebtType.values) {
      await tapAndSettle(tester, find.text(t.label));
    }
    expect(find.text('Guardar crédito'), findsOneWidget);
  });

  testWidgets('crear un MSI con su pago fijo y verlo en la lista', (
    tester,
  ) async {
    final state = await pumpApp(tester);
    await openDebtsTab(tester);
    await tapAndSettle(tester, find.text('Agregar tarjeta o deuda'));

    await tapAndSettle(tester, find.text('Meses sin intereses'));
    await tester.enterText(find.byKey(const ValueKey('debt-name')), 'Pantalla');
    await tester.enterText(find.byKey(const ValueKey('debt-amount')), '12,000');
    await tester.enterText(find.byKey(const ValueKey('debt-months')), '12');
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        r'Son 12 pagos de $1,000.00; el último sería el 19 de octubre de 2027',
      ),
      findsOneWidget,
    );
    await tapAndSettle(tester, find.text('Guardar deuda'));

    expect(find.text('Deuda registrada con su pago fijo'), findsOneWidget);
    final debt = state.debts.single;
    expect(debt.type, DebtType.msi);
    expect(debt.installments, 12);
    final plan = state.recurring.single;
    expect(plan.name, 'Pago de Pantalla');
    expect(plan.debtId, debt.id);
    expect(plan.startDate, d(2026, 11, 19));

    expect(find.text('Pantalla'), findsOneWidget);
    // Arriba, lo que debe en total (sin cuentas no hay neto, §5w); en su
    // renglón, lo que falta.
    expect(find.text('Debes en total'), findsOneWidget);
    expect(find.text(r'$12,000'), findsNWidgets(2));
    expect(
      find.text('Faltan 12 pagos · termina en octubre 2027'),
      findsOneWidget,
    );
  });

  testWidgets(
    'detalle: pagos con y sin gasto, me prestó más, ajuste y borrar',
    (tester) async {
      final state = await pumpApp(
        tester,
        seed: (s) => seedDebt(s, 'Tío Juan', DebtType.person, 500000),
      );
      await openDebtsTab(tester);
      await tapAndSettle(tester, find.text('Tío Juan'));
      expect(find.text('Te falta pagar'), findsOneWidget);
      // El saldo y el renglón "Saldo inicial" del historial.
      expect(find.text(r'$5,000'), findsNWidgets(2));

      // Pago que no cuenta como gasto.
      await tapAndSettle(tester, find.text('Registrar pago'));
      await tester.enterText(find.byKey(moveAmount), '1,000');
      await tapAndSettle(tester, find.text('Contarlo como gasto'));
      await tapAndSettle(tester, find.text('Guardar'));
      expect(find.text('Pago registrado'), findsOneWidget);
      expect(find.text(r'$4,000'), findsOneWidget);
      expect(state.txns, isEmpty);

      // Pago que sí cuenta como gasto.
      await tapAndSettle(tester, find.text('Registrar pago'));
      await tester.enterText(find.byKey(moveAmount), '500');
      await tapAndSettle(tester, find.text('Guardar'));
      expect(find.text('Pago registrado (cuenta como gasto)'), findsOneWidget);
      expect(state.txns.single.debtId, state.debts.single.id);

      // Me prestó más y actualizar saldo.
      await tapAndSettle(tester, find.text('Me prestó más'));
      await tester.enterText(find.byKey(moveAmount), '300');
      await tapAndSettle(tester, find.text('Guardar'));
      expect(find.text(r'$3,800'), findsOneWidget);
      await tapAndSettle(tester, find.text('Actualizar saldo'));
      expect(
        find.textContaining(r'Hoy la app calcula $3,800.00'),
        findsOneWidget,
      );
      await tester.enterText(find.byKey(moveAmount), '3,500');
      await tapAndSettle(tester, find.text('Guardar'));
      expect(find.text('Saldo actualizado'), findsOneWidget);
      expect(find.text(r'$3,500'), findsOneWidget);
      expect(find.text('Ajuste de saldo'), findsOneWidget);
      expect(find.text('Préstamo adicional'), findsOneWidget);
      expect(find.text('Saldo inicial'), findsOneWidget);

      // Borrar: vuelve a la lista y el gasto se conserva desligado.
      await tapAndSettle(tester, find.byTooltip('Editar deuda'));
      await tapAndSettle(tester, find.text('Eliminar'));
      await tapAndSettle(tester, textIn(AlertDialog, 'Eliminar'));
      expect(state.debts, isEmpty);
      expect(state.txns.single.debtId, isNull);
      expect(find.textContaining('Sin deudas registradas'), findsOneWidget);
    },
  );

  testWidgets('tarjeta: compra desde el detalle, pago y liquidar', (
    tester,
  ) async {
    final state = await pumpApp(
      tester,
      seed: (s) => seedDebt(s, 'BBVA', DebtType.card, 0, limit: 2000000),
    );
    await openDebtsTab(tester);
    await tapAndSettle(tester, find.text('BBVA'));
    expect(find.text('Saldo de la tarjeta'), findsOneWidget);

    await tapAndSettle(tester, find.text('Registrar compra'));
    await tester.enterText(find.byKey(amountField), '1,200');
    await tapAndSettle(tester, find.text('Hogar'));
    await tapAndSettle(tester, find.text('Despensa'));
    expect(
      find.text('Compra con la tarjeta: sube su saldo y cuenta como gasto.'),
      findsOneWidget,
    );
    await tapAndSettle(tester, find.text('Guardar'));
    expect(state.txns.single.debtId, state.debts.single.id);
    expect(find.text(r'$1,200'), findsWidgets);
    expect(find.text('Usado 6 % de tu límite'), findsOneWidget);

    await tapAndSettle(tester, find.text('Pagar la tarjeta'));
    expect(
      find.textContaining('El pago de la tarjeta no cuenta como gasto'),
      findsOneWidget,
    );
    expect(find.text('Contarlo como gasto'), findsNothing);
    await tester.enterText(find.byKey(moveAmount), '1,200');
    await tapAndSettle(tester, find.text('Guardar'));
    expect(state.txns, hasLength(1), reason: 'el pago no es gasto');
    expect(find.text('¡Ya la cubriste!'), findsOneWidget);

    await tapAndSettle(tester, find.text('Marcar como liquidada'));
    expect(state.debts.single.closed, isTrue);
    expect(find.text('Deuda liquidada'), findsOneWidget);
    expect(find.text('Liquidada. Su historial se conserva.'), findsOneWidget);
  });

  testWidgets('la captura liga un gasto a una deuda como abono', (
    tester,
  ) async {
    final state = await pumpApp(
      tester,
      seed: (s) => seedDebt(s, 'Moto', DebtType.loan, 2400000),
    );
    await openCapture(tester);
    await tester.enterText(find.byKey(amountField), '2,000');
    await tapAndSettle(tester, find.text('Deudas y tarjetas'));
    await openMoreOptions(tester);
    await tapAndSettle(tester, find.text('Ninguna'));
    await tapAndSettle(tester, find.text('Moto').last);
    expect(
      find.text('Abono: baja lo que debes y cuenta como gasto.'),
      findsOneWidget,
    );
    await tapAndSettle(tester, find.text('Guardar'));

    final debt = state.debts.single;
    expect(state.txns.single.debtId, debt.id);
    expect(state.statusOf(debt).balanceCents, 2400000 - 200000);

    // En Movimientos se ve a qué deuda abonó.
    await tapAndSettle(tester, navItem('Movimientos'));
    expect(find.textContaining('Moto'), findsOneWidget);
  });
}

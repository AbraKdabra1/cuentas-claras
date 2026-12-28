import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/state/card_stats.dart';
import 'package:cuentas_claras/ui/screens/card_screen.dart';
import 'package:cuentas_claras/ui/screens/movements_screen.dart';
import 'package:cuentas_claras/ui/screens/summary_screen.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Finder inCard(String text) => textIn(CardScreen, text);
Finder inSheet(String text) => textIn(TxnEditorSheet, text);

/// BBVA Azul con corte día 12, configurada el 31 oct; `real` es el pago para
/// no generar intereses del corte del 12 oct.
Future<int> seedCard(AppState s, {int? real = 0}) => s.saveDebt(
  Debt(
    name: 'BBVA Azul',
    type: DebtType.card,
    openingCents: 0,
    openingDate: s.today,
    cutDay: 12,
  ),
  lastStatement: (due: d(2026, 11, 3), realCents: real),
);

/// Tarjeta de crédito en la app (CLAUDE.md §5h).
void main() {
  testWidgets('configurar la tarjeta con su último estado de cuenta y ver la '
      'pantalla Tarjeta', (tester) async {
    final state = await pumpApp(
      tester,
      clock: () => DateTime(2026, 10, 31, 10),
    );
    await openTab(tester, 'Dinero');
    await tapAndSettle(tester, find.text('Agregar tarjeta o deuda'));
    await tapAndSettle(tester, find.text('Tarjeta de crédito'));
    expect(find.text('Compras del ciclo sin registrar'), findsOneWidget);
    expect(
      find.textContaining('No es el saldo de tu estado de cuenta'),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('debt-name')),
      'BBVA Azul',
    );
    await tester.enterText(find.byKey(const ValueKey('card-cut-day')), '12');
    await tester.pumpAndSettle();
    expect(
      find.text('Último estado de cuenta (corte del 12 de octubre)'),
      findsOneWidget,
    );
    // Sugiere el lunes 2 (el 1 nov es domingo).
    expect(find.text('2 de noviembre'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('card-last-real')), '0');
    await tapAndSettle(tester, find.text('Guardar tarjeta'));

    final card = state.debts.single;
    expect((card.cutDay, card.dueDays, card.openingCents), (12, 20, 0));
    final st = state.cardStatusOf(card);
    expect(st.statement!.state, CycleState.paid);
    expect(st.open!.cutDate, d(2026, 11, 12));

    // Tocar la tarjeta en Deudas abre la pantalla Tarjeta (se sube para que
    // el mensaje de abajo no la tape).
    await tester.drag(verticalList, const Offset(0, -300));
    await tapAndSettle(tester, find.text('BBVA Azul'));
    expect(inCard('Pagado'), findsOneWidget);
    expect(inCard(r'Llevas $0'), findsOneWidget);
    expect(inCard('corta el 12 nov'), findsOneWidget);
    expect(inCard('Si compras hoy, tienes 32 días para pagar'), findsOneWidget);
    expect(inCard('Registrar pago'), findsOneWidget);
  });

  testWidgets('"Pagado con" la tarjeta en un gasto nuevo y en uno ya '
      'registrado', (tester) async {
    late int cardId;
    final state = await pumpApp(
      tester,
      clock: () => DateTime(2026, 10, 31, 10),
      seed: (s) async {
        cardId = await seedCard(s);
        await s.saveTxn(
          txn(
            s,
            date: d(2026, 10, 20),
            cents: 45000,
            category: 'Restaurantes',
            note: 'Tacos',
          ),
        );
      },
    );

    await openCapture(tester);
    await tester.enterText(find.byKey(amountField), '1,200');
    await tapAndSettle(tester, inSheet('Hogar'));
    await tapAndSettle(tester, inSheet('Despensa'));
    // Sin cuentas viene "Sin cuenta".
    expect(inSheet('Sin cuenta'), findsOneWidget);
    await pickPayment(tester, 'Pagado con', 'BBVA Azul');
    expect(
      inSheet('Entra al corte del 12 nov · se paga antes del 2 dic'),
      findsOneWidget,
    );
    await tapAndSettle(tester, inSheet('Guardar'));
    expect(state.txns.first.debtId, cardId);
    expect(state.txns.first.accountId, isNull);

    // Un gasto viejo: se edita y entra a su ciclo según su fecha.
    await openTab(tester, 'Movimientos');
    await tapAndSettle(tester, textIn(MovementsScreen, 'Tacos'));
    await pickPayment(tester, 'Pagado con', 'BBVA Azul');
    await tapAndSettle(tester, inSheet('Guardar cambios'));
    expect(state.txns.every((t) => t.debtId == cardId), isTrue);
    expect(
      state.cardStatusOf(state.debtById(cardId)!).open!.estimate,
      120000 + 45000,
    );
  });

  testWidgets('Inicio avisa cuánto apartar para la tarjeta y desde Tarjeta '
      'se registra el pago', (tester) async {
    final state = await pumpApp(
      tester,
      clock: () => DateTime(2026, 11, 30, 10),
      seed: (s) async {
        // Configurada hoy: su último corte es el del 12 nov ($1,000,
        // límite 2 dic).
        await s.saveDebt(
          Debt(
            name: 'BBVA Azul',
            type: DebtType.card,
            openingCents: 0,
            openingDate: s.today,
            cutDay: 12,
          ),
          lastStatement: (due: d(2026, 12, 2), realCents: 100000),
        );
        await s.registerPayday(cents: 1500000, date: d(2026, 11, 30));
      },
    );
    final notice = find.descendant(
      of: find.byType(SummaryScreen),
      matching: find.text('Aparta \$1,000 para la tarjeta — límite: 2 dic'),
    );
    expect(notice, findsOneWidget);
    expect(
      textIn(SummaryScreen, r'Llevas $0 en el ciclo actual — corta el 12 dic'),
      findsOneWidget,
    );

    await tapAndSettle(tester, notice);
    expect(inCard(r'Paga $1,000'), findsOneWidget);
    expect(inCard('antes del 2 dic'), findsOneWidget);
    await tapAndSettle(tester, inCard('Registrar pago'));
    // Sugiere lo que falta del estado de cuenta.
    final amount = find.descendant(
      of: find.byKey(const ValueKey('debt-move-amount')),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(amount).controller!.text, '1000');
    await tapAndSettle(tester, find.text('Guardar'));

    expect(inCard('Pagado'), findsOneWidget);
    expect(state.cardNotice, isNull);
    expect(
      state.txns.where((t) => t.isExpense),
      isEmpty,
      reason: 'no es gasto',
    );
    await goBack(tester);
    expect(notice, findsNothing);
  });
}

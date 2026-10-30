import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/ui/screens/movements_screen.dart';
import 'package:cuentas_claras/ui/screens/summary_screen.dart';
import 'package:cuentas_claras/ui/sheets/payday_sheet.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Finder inSummary(String text) => textIn(SummaryScreen, text);
Finder inSheet(String text) => textIn(PaydaySheet, text);
Finder summaryContaining(String text) => find.descendant(
  of: find.byType(SummaryScreen),
  matching: find.textContaining(text),
);

const paydayAmount = ValueKey('payday-amount');

/// Inicio con periodos de cobro a cobro (CLAUDE.md §5f).
void main() {
  testWidgets('sin periodos: registrar el primer cobro', (tester) async {
    final state = await pumpApp(tester);
    expect(inSummary('Registra tu último cobro para empezar'), findsOneWidget);

    await tapAndSettle(tester, find.byKey(paydayButtonKey));
    expect(inSheet('Me pagaron'), findsOneWidget);
    // Sin cobros ni fijo de cobro manual no hay monto que sugerir.
    await tapAndSettle(tester, inSheet('Guardar cobro'));
    expect(inSheet('Escribe el monto'), findsOneWidget);
    await tester.enterText(find.byKey(paydayAmount), '15,000');
    await tapAndSettle(tester, inSheet('Guardar cobro'));

    expect(find.text('Cobro registrado: empieza tu periodo.'), findsOneWidget);
    expect(state.openPeriod!.startDate, d(2026, 10, 19));
    expect(inSummary('Libre para gastar'), findsOneWidget);
    expect(inSummary(r'$15,000.00'), findsOneWidget);
    expect(
      inSummary('Desde el 19 oct · próximo cobro ≈ 3 nov'),
      findsOneWidget,
    );
  });

  testWidgets('Libre para gastar con su desglose y "Ya lo pagué"', (
    tester,
  ) async {
    final state = await pumpApp(
      tester,
      seed: (s) async {
        await s.saveRecurring(
          Recurring(
            name: 'Netflix',
            kind: TxnKind.expense,
            categoryId: categoryId(s, 'Suscripciones'),
            amountCents: 21900,
            frequency: Frequency.monthly,
            day: 25,
            startDate: d(2026, 10, 25),
          ),
        );
        await s.registerPayday(cents: 1500000, date: d(2026, 10, 15));
        await s.saveTxn(
          txn(
            s,
            date: d(2026, 10, 16),
            cents: 45000,
            category: 'Comida fuera',
            note: 'Tacos',
          ),
        );
      },
    );
    // $15,000 − $450 − $219 de Netflix antes del cobro del 30.
    expect(inSummary(r'$14,331.00'), findsOneWidget);
    expect(
      inSummary('Desde el 15 oct · próximo cobro ≈ 30 oct'),
      findsOneWidget,
    );
    expect(inSummary('Llevas gastado el 3 % de lo que tienes'), findsOneWidget);
    for (final label in ['Entró', 'Gastado', 'Por pagar']) {
      expect(inSummary(label), findsOneWidget);
    }
    expect(inSummary('Pasó del periodo anterior'), findsNothing);

    await tester.scrollUntilVisible(inSummary('Ya lo pagué'), 300);
    expect(inSummary('Netflix'), findsOneWidget);
    await tapAndSettle(tester, inSummary('Ya lo pagué'));
    expect(find.text('¿Ya pagaste «Netflix»?'), findsOneWidget);
    await tapAndSettle(tester, find.text('Sí, ya lo pagué'));

    final paid = state.txns.firstWhere((t) => t.recurringId != null);
    expect((paid.date, paid.amountCents), (d(2026, 10, 19), 21900));
    expect(find.text('Registrado: Netflix'), findsOneWidget);
    expect(inSummary('Nada por pagar antes del 30 oct.'), findsOneWidget);
    await tester.scrollUntilVisible(inSummary(r'$14,331.00'), -300);
    expect(inSummary('Por pagar'), findsNothing);
  });

  testWidgets('"¿Ya te pagaron?" y el sobrante a ahorro', (tester) async {
    final state = await pumpApp(
      tester,
      clock: () => DateTime(2026, 10, 31, 10),
      seed: (s) async {
        await s.registerPayday(cents: 1000000, date: d(2026, 10, 15));
        await s.saveTxn(
          txn(s, date: d(2026, 10, 20), cents: 300000, category: 'Otros'),
        );
      },
    );
    // Sin fijo de cobro manual se espera a los 15 días: el 30.
    expect(summaryContaining('¿Ya te pagaron?'), findsOneWidget);
    expect(summaryContaining('Sueles cobrar el 30 oct.'), findsOneWidget);

    await tapAndSettle(tester, inSummary('Registrar cobro'));
    // Sugiere el monto del último cobro.
    final amount = find.descendant(
      of: find.byKey(paydayAmount),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(amount).controller!.text, '10000');
    await tapAndSettle(tester, inSheet('Guardar cobro'));

    expect(find.text(r'Te sobraron $7,000.00'), findsOneWidget);
    await tapAndSettle(tester, find.text('Mandarlos a ahorro'));
    expect(find.text(r'Mandaste $7,000.00 a tu ahorro.'), findsOneWidget);
    expect(state.periods, hasLength(2));
    expect(state.openPeriod!.startDate, d(2026, 10, 31));
    expect(state.openPeriod!.carryCents, 0);
    expect(state.savedBalance, 700000);
    expect(summaryContaining('¿Ya te pagaron?'), findsNothing);
    expect(inSummary(r'$10,000.00'), findsOneWidget);
  });

  testWidgets('el sobrante que pasa y el faltante se ven en la tarjeta', (
    tester,
  ) async {
    var now = DateTime(2026, 10, 31, 10);
    final state = await pumpApp(
      tester,
      clock: () => now,
      seed: (s) => s.registerPayday(cents: 1000000, date: d(2026, 10, 15)),
    );
    await tapAndSettle(tester, find.byKey(paydayButtonKey));
    await tapAndSettle(tester, inSheet('Guardar cobro'));
    await tapAndSettle(tester, find.text('Pasarlos al nuevo periodo'));
    expect(
      find.text(r'$10,000.00 pasaron a tu nuevo periodo.'),
      findsOneWidget,
    );
    expect(state.periods.first.leftover, Leftover.carry);
    expect(inSummary(r'$20,000.00'), findsOneWidget);
    expect(inSummary('Pasó del periodo anterior'), findsOneWidget);
    expect(
      inSummary(r'Incluye $10,000.00 que pasaron del periodo anterior.'),
      findsOneWidget,
    );

    // Gasta de más y al día siguiente cobra: el faltante se descuenta.
    await tester.runAsync(
      () => state.saveTxn(
        txn(state, date: d(2026, 10, 31), cents: 2500000, category: 'Otros'),
      ),
    );
    now = DateTime(2026, 11, 1, 10);
    await tester.runAsync(
      () => state.registerPayday(cents: 1000000, date: d(2026, 11, 1)),
    );
    await tester.pumpAndSettle();
    expect(state.openPeriod!.carryCents, -500000);
    expect(inSummary('Faltó del periodo anterior'), findsOneWidget);
    expect(
      inSummary(r'Faltaron $5,000.00 del periodo anterior: ya se descontaron.'),
      findsOneWidget,
    );
  });

  testWidgets('no deja dos cobros el mismo día; editar un cobro lo dice', (
    tester,
  ) async {
    final state = await pumpApp(
      tester,
      seed: (s) => s.registerPayday(cents: 1000000, date: d(2026, 10, 19)),
    );
    await tapAndSettle(tester, find.byKey(paydayButtonKey));
    await tapAndSettle(tester, inSheet('Guardar cobro'));
    expect(
      inSheet('Ya hay un cobro ese día; si cambió, edítalo en Movimientos'),
      findsOneWidget,
    );
    expect(state.periods, hasLength(1));
    Navigator.of(tester.element(find.byType(PaydaySheet))).pop();
    await tester.pumpAndSettle();

    // En Movimientos, el cobro se edita con su aviso y sin cambiar de tipo.
    await tapAndSettle(tester, navItem('Movimientos'));
    await tapAndSettle(tester, textIn(MovementsScreen, 'Sueldo'));
    expect(textIn(TxnEditorSheet, 'Editar cobro'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(TxnEditorSheet),
        matching: find.textContaining('Este cobro abrió el periodo'),
      ),
      findsOneWidget,
    );
    expect(textIn(TxnEditorSheet, 'Ingreso'), findsNothing);
  });
}

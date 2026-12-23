import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/ui/screens/movements_screen.dart';
import 'package:cuentas_claras/ui/screens/summary_screen.dart';
import 'package:cuentas_claras/ui/sheets/payday_sheet.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:cuentas_claras/ui/widgets/glass.dart';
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
    expect(inSummary('Te queda el 100 % de tus ingresos'), findsOneWidget);
    expect(
      inSummary('Libre: \$15,000 · próximo cobro ≈\u00A03 nov'),
      findsOneWidget,
    );
  });

  testWidgets('Inicio: pocas cifras, de cristal, y "Ya lo pagué" desde los '
      'próximos pagos', (tester) async {
    final state = await pumpApp(
      tester,
      seed: (s) async {
        await s.saveRecurring(
          Recurring(
            name: 'Netflix',
            kind: TxnKind.expense,
            categoryId: categoryId(s, 'Streaming'),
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
            category: 'Restaurantes',
            note: 'Tacos',
          ),
        );
      },
    );
    // $15,000 − $450 − $219 de Netflix antes del cobro del 30: $14,331,
    // el 96 % de lo que entró.
    expect(inSummary('Te queda el 96 % de tus ingresos'), findsOneWidget);
    expect(
      inSummary('Libre: \$14,331 · próximo cobro ≈\u00A030 oct'),
      findsOneWidget,
    );
    // Sin desglose ni últimos movimientos.
    for (final gone in ['Entró', 'Gastado', 'Últimos movimientos', 'Tacos']) {
      expect(inSummary(gone), findsNothing);
    }
    // De cristal, pero sin desenfoque real: trababa al desplazar (§5l).
    expect(
      find.descendant(
        of: find.byType(SummaryScreen),
        matching: find.byType(GlassCard),
      ),
      findsWidgets,
    );
    expect(
      find.descendant(
        of: find.byType(SummaryScreen),
        matching: find.byType(BackdropFilter),
      ),
      findsNothing,
    );

    // Próximos pagos, en pequeño; tocar uno pregunta si ya se pagó.
    await scrollDown(tester, inSummary('Netflix'), 300);
    expect(inSummary('Dom 25 oct'), findsOneWidget);
    expect(inSummary(r'$219'), findsOneWidget);
    await tapAndSettle(tester, inSummary('Netflix'));
    expect(find.text('¿Ya pagaste «Netflix»?'), findsOneWidget);
    await tapAndSettle(tester, find.text('Sí, ya lo pagué'));

    final paid = state.txns.firstWhere((t) => t.recurringId != null);
    expect((paid.date, paid.amountCents), (d(2026, 10, 19), 21900));
    expect(find.text('Registrado: Netflix'), findsOneWidget);
    expect(
      inSummary('Nada por pagar en los próximos 30 días.'),
      findsOneWidget,
    );
    expect(
      inSummary('Libre: \$14,331 · próximo cobro ≈\u00A030 oct'),
      findsOneWidget,
      reason: 'pasa de pendiente a gasto',
    );
  });

  testWidgets('si gastas de más, lo dice', (tester) async {
    await pumpApp(
      tester,
      seed: (s) async {
        await s.registerPayday(cents: 100000, date: d(2026, 10, 15));
        await s.saveTxn(
          txn(s, date: d(2026, 10, 16), cents: 150000, category: 'Otros'),
        );
      },
    );
    expect(inSummary(r'Te pasaste por $500'), findsOneWidget);
    expect(inSummary('Próximo cobro ≈\u00A030 oct'), findsOneWidget);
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
    expect(inSummary('Te queda el 100 % de tus ingresos'), findsOneWidget);
    expect(summaryContaining(r'Libre: $10,000 ·'), findsOneWidget);
  });

  testWidgets('el sobrante que pasa y el faltante cambian lo libre', (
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
    expect(summaryContaining(r'Libre: $20,000 ·'), findsOneWidget);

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
    expect(summaryContaining(r'Libre: $5,000 ·'), findsOneWidget);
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

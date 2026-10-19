import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/ui/screens/movements_screen.dart';
import 'package:cuentas_claras/ui/screens/recurring_screen.dart';
import 'package:cuentas_claras/ui/screens/summary_screen.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Finder inSheet(String text) => textIn(TxnEditorSheet, text);
Finder inSummary(String text) => textIn(SummaryScreen, text);

void main() {
  testWidgets('apartado fijo quincenal, retiro y dónde se ven', (tester) async {
    final state = await pumpApp(
      tester,
      seed: (s) => s.saveTxn(
        txn(
          s,
          date: d(2026, 10, 15),
          cents: 1500000,
          category: 'Sueldo',
          kind: TxnKind.income,
        ),
      ),
    );

    // Captura: Ahorro → Apartar (por defecto) → Fijo quincenal desde hoy.
    await openCapture(tester);
    await tapAndSettle(tester, inSheet('Ahorro'));
    expect(inSheet('Apartar'), findsOneWidget);
    await tester.enterText(find.byKey(amountField), '2,000');
    await tapAndSettle(tester, find.widgetWithText(ChoiceChip, 'Ahorro'));
    await tapAndSettle(tester, inSheet('Fijo'));
    expect(inSheet('Apartas lo mismo cada quincena o cada mes.'), findsOne);
    await tapAndSettle(tester, inSheet('Mensual'));
    await tapAndSettle(tester, find.text('Quincenal').last);
    await tapAndSettle(tester, inSheet('Guardar'));

    final r = state.recurring.single;
    expect(
      (r.kind, r.frequency, r.name),
      (TxnKind.saving, Frequency.biweekly, 'Ahorro'),
    );
    final apartado = state.txns.firstWhere((t) => t.kind == TxnKind.saving);
    expect(apartado.amountCents, 200000);
    expect(apartado.recurringId, r.id);

    // Inicio: lo apartado baja lo disponible sin contar como gasto.
    expect(inSummary('Disponible para gastar'), findsOneWidget);
    expect(inSummary(r'$13,000.00'), findsOneWidget);
    expect(inSummary(r'Apartaste $2,000.00 para tu ahorro'), findsOneWidget);
    expect(inSummary('Ahorro: 100 % con lo apartado · meta 20 %'), findsOne);
    await tester.scrollUntilVisible(
      inSummary(r'Ahorro apartado: llevas $2,000.00'),
      300,
    );

    // Retiro: sin tipo ni repetición; vuelve a lo disponible.
    await openCapture(tester);
    await tapAndSettle(tester, inSheet('Ahorro'));
    await tapAndSettle(tester, inSheet('Retirar'));
    expect(inSheet('Tipo'), findsNothing);
    expect(inSheet('Repetir automáticamente'), findsNothing);
    await tester.enterText(find.byKey(amountField), '500');
    await tapAndSettle(tester, find.widgetWithText(ChoiceChip, 'Ahorro'));
    await tapAndSettle(tester, inSheet('Guardar'));
    final retiro = state.txns.firstWhere((t) => t.kind == TxnKind.withdrawal);
    expect((retiro.amountCents, retiro.nature), (50000, Nature.oneTime));
    expect(state.savedBalance, 150000);
    expect(inSummary(r'Ahorro apartado: llevas $1,500.00'), findsOneWidget);
    await tester.scrollUntilVisible(inSummary(r'$13,500.00'), -300);
    expect(inSummary(r'Apartaste $1,500.00 para tu ahorro'), findsOneWidget);

    // Tocar la tarjeta lleva a Movimientos con el filtro Ahorro.
    await tapAndSettle(tester, inSummary(r'Ahorro apartado: llevas $1,500.00'));
    expect(state.filter.kind, TxnKind.saving);
    expect(
      find.descendant(
        of: find.byType(MovementsScreen),
        matching: find.text('Retiro de ahorro'),
      ),
      findsOneWidget,
    );
    expect(textIn(MovementsScreen, 'Sueldo'), findsNothing);
    expect(textIn(MovementsScreen, 'Apartado'), findsOneWidget);
    expect(textIn(MovementsScreen, r'$1,500.00'), findsOneWidget);

    // Fijos: grupo y total de apartados.
    await tapAndSettle(tester, navItem('Fijos'));
    expect(textIn(RecurringScreen, 'Apartados fijos'), findsNWidgets(2));
    expect(textIn(RecurringScreen, r'$4,000.00'), findsWidgets);
  });
}

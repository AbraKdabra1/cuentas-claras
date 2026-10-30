import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/ui/screens/month_view.dart';
import 'package:cuentas_claras/ui/screens/recurring_screen.dart';
import 'package:cuentas_claras/ui/screens/savings_screen.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Finder inSheet(String text) => textIn(TxnEditorSheet, text);
Finder inMonth(String text) => textIn(MonthView, text);
Finder inSavings(String text) => textIn(SavingsScreen, text);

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

    // Captura: Más opciones → Ahorro → Apartar (por defecto) → Fijo
    // quincenal desde hoy.
    await openCapture(tester);
    await openMoreOptions(tester);
    await tapAndSettle(tester, inSheet('Ahorro'));
    expect(inSheet('Apartar'), findsOneWidget);
    expect(inSheet('Apartar para tu ahorro'), findsOneWidget);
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

    // Análisis > Mes: lo apartado baja lo disponible sin contar como gasto.
    await tapAndSettle(tester, navItem('Análisis'));
    expect(inMonth('Disponible para gastar'), findsOneWidget);
    expect(inMonth(r'$13,000.00'), findsOneWidget);
    expect(inMonth(r'Apartaste $2,000.00 para tu ahorro'), findsOneWidget);
    expect(inMonth('Ahorro: 100 % con lo apartado · meta 20 %'), findsOne);

    // Más > Ahorros: el saldo; Retirar abre la captura como retiro, sin
    // tipo ni repetición.
    await openMore(tester, 'Ahorros');
    expect(inSavings(r'$2,000.00'), findsWidgets);
    await tapAndSettle(tester, inSavings('Retirar'));
    expect(inSheet('Retirar de tu ahorro'), findsOneWidget);
    await openMoreOptions(tester);
    expect(inSheet('Tipo'), findsNothing);
    expect(inSheet('Repetir automáticamente'), findsNothing);
    await tester.enterText(find.byKey(amountField), '500');
    await tapAndSettle(tester, find.widgetWithText(ChoiceChip, 'Ahorro'));
    await tapAndSettle(tester, inSheet('Guardar'));
    final retiro = state.txns.firstWhere((t) => t.kind == TxnKind.withdrawal);
    expect((retiro.amountCents, retiro.nature), (50000, Nature.oneTime));
    expect(state.savedBalance, 150000);
    expect(inSavings(r'$1,500.00'), findsOneWidget);
    expect(inSavings('Hoy · Retiro de ahorro'), findsOneWidget);

    // Más > Fijos: grupo y total de apartados.
    await goBack(tester);
    await openMore(tester, 'Fijos');
    expect(textIn(RecurringScreen, 'Apartados fijos'), findsNWidgets(2));
    expect(textIn(RecurringScreen, r'$4,000.00'), findsWidgets);
  });
}

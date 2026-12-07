import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/ui/screens/month_view.dart';
import 'package:cuentas_claras/ui/screens/recurring_screen.dart';
import 'package:cuentas_claras/ui/screens/savings_screen.dart';
import 'package:cuentas_claras/ui/screens/summary_screen.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:cuentas_claras/ui/widgets/form_fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Finder inSheet(String text) => textIn(TxnEditorSheet, text);
Finder inMonth(String text) => textIn(MonthView, text);
Finder inSavings(String text) => textIn(SavingsScreen, text);
Finder inSummary(String text) => textIn(SummaryScreen, text);

void main() {
  testWidgets('apartado fijo quincenal, retiro y dónde se ven', (tester) async {
    final state = await pumpApp(
      tester,
      seed: (s) => s.registerPayday(cents: 1500000, date: d(2026, 10, 15)),
    );

    // Captura: Más opciones → Ahorro → Apartar (por defecto) → Fijo
    // quincenal desde hoy.
    await openCapture(tester);
    await openMoreOptions(tester);
    await tapAndSettle(tester, inSheet('Ahorro'));
    expect(inSheet('Apartar'), findsOneWidget);
    expect(inSheet('Apartar para tu ahorro'), findsOneWidget);
    await tester.enterText(find.byKey(amountField), '2,000');
    await tapAndSettle(tester, find.widgetWithText(CategoryTile, 'Ahorro'));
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

    // Inicio: la barra de ahorro contra la meta (20 % de $15,000 = $3,000).
    await openTab(tester, 'Inicio');
    expect(inSummary('Ahorro: llevas el 67 % de tu meta'), findsOneWidget);
    expect(
      inSummary(r'Apartaste $2,000 de $3,000 (20 % de lo que entró)'),
      findsOneWidget,
    );

    // Tocarla abre Ahorros: el saldo; Retirar abre la captura como retiro,
    // sin tipo ni repetición.
    await tapAndSettle(tester, inSummary('Ahorro: llevas el 67 % de tu meta'));
    expect(inSavings(r'$2,000.00'), findsWidgets);
    await tapAndSettle(tester, inSavings('Retirar'));
    expect(inSheet('Retirar de tu ahorro'), findsOneWidget);
    await openMoreOptions(tester);
    expect(inSheet('Tipo'), findsNothing);
    expect(inSheet('Repetir automáticamente'), findsNothing);
    await tester.enterText(find.byKey(amountField), '500');
    await tapAndSettle(tester, find.widgetWithText(CategoryTile, 'Ahorro'));
    await tapAndSettle(tester, inSheet('Guardar'));
    final retiro = state.txns.firstWhere((t) => t.kind == TxnKind.withdrawal);
    expect((retiro.amountCents, retiro.nature), (50000, Nature.oneTime));
    expect(state.savedBalance, 150000);
    expect(inSavings(r'$1,500.00'), findsOneWidget);
    expect(inSavings('Hoy · Retiro de ahorro'), findsOneWidget);

    // Fijos: su banda, y su parte de la quincena por palomear.
    await goBack(tester);
    await openTab(tester, 'Fijos');
    expect(textIn(RecurringScreen, 'Apartados fijos'), findsOneWidget);
    expect(textIn(RecurringScreen, r'Apartaste $0 de $2,000'), findsOneWidget);
    expect(textIn(RecurringScreen, r'$2,000.00'), findsOneWidget);
  });
}

import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/ui/screens/analysis_screen.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Finder inAnalysis(String text) => textIn(AnalysisScreen, text);

/// Septiembre y octubre de 2026, con gastos en 10 categorías (para que haya
/// "Otras" en la dona).
Future<void> seedYear(AppState s) async {
  Future<void> add(
    int m,
    int cents,
    String cat, {
    TxnKind kind = TxnKind.expense,
    Nature nature = Nature.variable,
  }) => s.saveTxn(
    txn(
      s,
      date: d(2026, m, 15),
      cents: cents,
      category: cat,
      kind: kind,
      nature: nature,
    ),
  );
  for (final m in [9, 10]) {
    await add(m, 1500000, 'Sueldo', kind: TxnKind.income, nature: Nature.fixed);
    await add(m, 850000, 'Renta', nature: Nature.fixed);
  }
  await add(9, 300000, 'Despensa');
  for (final (cents, cat) in [
    (124530, 'Despensa'),
    (57000, 'Restaurantes'),
    (40000, 'Transporte público'),
    (30000, 'Consultas'),
    (20000, 'Colegiatura'),
    (15000, 'Mascotas'),
    (10000, 'Salidas'),
    (5000, 'Ropa'),
  ]) {
    await add(10, cents, cat);
  }
  await add(10, 80000, 'Regalos', nature: Nature.oneTime);
}

void main() {
  testWidgets('análisis del año: tarjetas, gráficas, dona y tabla', (
    tester,
  ) async {
    await pumpApp(tester, seed: seedYear);
    await tapAndSettle(tester, navItem('Análisis'));
    await tapAndSettle(tester, inAnalysis('Año'));
    expect(inAnalysis('2026'), findsOneWidget);

    // Tarjetas.
    expect(inAnalysis(r'$30,000.00'), findsOneWidget); // ingresos
    expect(inAnalysis(r'$23,815.30'), findsOneWidget); // gastos
    expect(inAnalysis(r'$6,184.70'), findsOneWidget); // ahorro
    expect(inAnalysis('21 %'), findsOneWidget);
    expect(inAnalysis(r'$11,907.65'), findsOneWidget); // promedio en 2 meses
    expect(inAnalysis('en 2 meses con datos'), findsOneWidget);
    expect(inAnalysis('Octubre'), findsOneWidget); // mes más caro
    expect(inAnalysis(r'$12,315.30'), findsOneWidget);

    // Gráficas (recorrerlas comprueba que nada se desborda).
    expect(find.byType(BarChart), findsWidgets);
    await scrollDown(tester, inAnalysis('Gasto por tipo'), 300);
    expect(find.byType(BarChart), findsNWidgets(2));
    await scrollDown(tester, find.byType(PieChart), 300);
    expect(find.byType(PieChart), findsOneWidget);
    await scrollDown(tester, inAnalysis('Otras'), 300);
    final othersRow = find
        .ancestor(of: inAnalysis('Otras'), matching: find.byType(Row))
        .first;
    // La dona suma por categoría principal (§5n): Renta y Despensa van en
    // Hogar. Otras = Ocio 100 + Personal 50.
    expect(
      find.descendant(of: othersRow, matching: find.text(r'$150.00')),
      findsOneWidget,
    );
    expect(inAnalysis('Hogar'), findsOneWidget);
    expect(inAnalysis('Renta'), findsNothing);
    await scrollDown(tester, find.byType(LineChart), 300);
    expect(inAnalysis('Ahorro acumulado · hasta octubre'), findsOneWidget);

    // Tabla mes por mes: del primer mes con datos (septiembre) al actual,
    // más el total; los meses antes de empezar a usar la app no aparecen.
    // "Total" y su monto también están en el centro de la dona: se buscan en
    // la tabla.
    Finder inTable(String text) =>
        find.descendant(of: find.byType(Table), matching: find.text(text));
    await scrollDown(tester, inTable('Total'), 300);
    expect(inTable('Ene'), findsNothing);
    expect(inTable('Ago'), findsNothing);
    expect(inTable('Sep'), findsOneWidget);
    expect(inTable('Oct'), findsOneWidget);
    expect(inTable('Nov'), findsNothing);
    expect(inTable(r'$23,815'), findsOneWidget);
    expect(inTable(r'$6,185'), findsOneWidget);
  });

  testWidgets('cambiar de año sin datos muestra el aviso', (tester) async {
    await pumpApp(tester, seed: seedYear);
    await tapAndSettle(tester, navItem('Análisis'));
    await tapAndSettle(tester, inAnalysis('Año'));
    await tapAndSettle(tester, find.byTooltip('Año anterior'));
    expect(inAnalysis('Sin movimientos en 2025'), findsOneWidget);
    await tapAndSettle(tester, find.byTooltip('Año siguiente'));
    await tapAndSettle(tester, find.byTooltip('Año siguiente'));
    expect(inAnalysis('Sin movimientos en 2027'), findsOneWidget);
  });
}

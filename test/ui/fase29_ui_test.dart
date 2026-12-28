import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/ui/screens/analysis_screen.dart';
import 'package:cuentas_claras/ui/screens/movements_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Finder inAnalysis(String text) => textIn(AnalysisScreen, text);

Future<void> seedTwoMonths(AppState s) async {
  for (final (date, cents, category) in [
    (d(2026, 9, 1), 130000, 'Restaurantes'),
    (d(2026, 9, 25), 400000, 'Viajes'),
    (d(2026, 10, 5), 190000, 'Restaurantes'),
    (d(2026, 10, 6), 25050, 'Gasolina'),
  ]) {
    await s.saveTxn(txn(s, date: date, cents: cents, category: category));
  }
}

/// Fase 29 (CLAUDE.md §5z): comparar con los meses anteriores.
void main() {
  testWidgets('Análisis dice cuánto más que el mes pasado y en qué', (
    tester,
  ) async {
    final state = await pumpApp(tester, seed: seedTwoMonths);
    await openTab(tester, 'Análisis');
    expect(inAnalysis('Comparado con septiembre'), findsOneWidget);
    expect(
      inAnalysis(r'Llevas $850.50 más que en septiembre a estas alturas.'),
      findsOneWidget,
    );
    await scrollDown(tester, inAnalysis(r'$600 más'), 200);
    expect(inAnalysis(r'$1,900, antes $1,300'), findsOneWidget);
    expect(inAnalysis(r'$250.50 más'), findsOneWidget);

    // Tocar una abre sus movimientos.
    await tapAndSettle(tester, inAnalysis(r'$1,900, antes $1,300'));
    expect(find.byType(MovementsScreen), findsOneWidget);
    expect(state.filter.categoryId, categoryId(state, 'Comida'));

    // El primer mes no tiene con qué compararse.
    state.setMonth(d(2026, 9, 1));
    await openTab(tester, 'Análisis');
    expect(find.textContaining('Comparado con'), findsNothing);
  });

  testWidgets('con letra grande y teléfono angosto no se desborda', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(
      tester,
      seed: (s) async {
        await seedTwoMonths(s);
        await s.saveTxn(
          txn(
            s,
            date: d(2026, 10, 7),
            cents: 123456789,
            category: 'Colegiatura',
          ),
        );
      },
    );
    tester.view.physicalSize = const Size(990, 2145);
    await openTab(tester, 'Análisis');
    await scrollDown(tester, inAnalysis('Donde más cambió'), 200);
    expect(tester.takeException(), isNull);
  });
}

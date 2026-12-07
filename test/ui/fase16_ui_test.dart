import 'package:cuentas_claras/ui/screens/settings_screen.dart';
import 'package:cuentas_claras/ui/screens/summary_screen.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';

void main() {
  testWidgets('Ajustes se abre con el engrane de Inicio y regresa con Atrás', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(navItem('Ajustes'), findsNothing);
    // La barra de la fase 18 (§5o): $ · Movimientos · Dinero · Análisis.
    for (final label in [r'$', 'Movimientos', 'Dinero', 'Análisis']) {
      expect(navItem(label), findsOneWidget);
    }

    await tapAndSettle(tester, find.byTooltip('Ajustes'));
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(textIn(SettingsScreen, 'Ajustes'), findsOneWidget);

    await goBack(tester);
    expect(find.byType(SettingsScreen), findsNothing);
    expect(find.byType(SummaryScreen), findsOneWidget);

    // El engrane solo está en Inicio.
    await openTab(tester, 'Movimientos');
    expect(find.byTooltip('Ajustes'), findsNothing);
  });

  testWidgets('cambios de pantalla como en iPhone', (tester) async {
    await pumpApp(tester);
    final theme = Theme.of(tester.element(find.byType(SummaryScreen)));
    expect(
      theme.pageTransitionsTheme.builders[TargetPlatform.android],
      isA<CupertinoPageTransitionsBuilder>(),
    );
  });

  testWidgets('la hoja se difumina hasta que termina de subir', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    BackdropFilter filter() => tester.widget<BackdropFilter>(
      find.ancestor(
        of: find.byType(TxnEditorSheet),
        matching: find.byType(BackdropFilter),
      ),
    );
    expect(filter().enabled, isFalse);

    await tester.pumpAndSettle();
    expect(filter().enabled, isTrue);
  });
}

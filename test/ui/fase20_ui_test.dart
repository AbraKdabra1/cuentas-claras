import 'package:cuentas_claras/core/afore.dart';
import 'package:cuentas_claras/ui/screens/money_screen.dart';
import 'package:cuentas_claras/ui/screens/afore_screen.dart';
import 'package:cuentas_claras/ui/sheets/afore_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Finder inAfore(String text) => textIn(AforeScreen, text);
Finder inEditor(String text) => textIn(AforeEditorSheet, text);
Finder containsIn(Type type, String text) =>
    find.descendant(of: find.byType(type), matching: find.textContaining(text));

AforeInput aforeData() => AforeInput(
  balanceCents: 15000000,
  balanceDate: d(2026, 11, 30),
  monthlySalaryCents: 2000000,
  birth: d(2001, 5, 20),
);

/// La lista vertical de una pantalla abierta encima de las pestañas.
Finder listIn(Type screen) => find
    .descendant(
      of: find.byType(screen),
      matching: find.byWidgetPredicate(
        (w) => w is Scrollable && w.axis == Axis.vertical,
      ),
    )
    .first;

/// Fase 20 (CLAUDE.md §5q) en la app.
void main() {
  testWidgets('sin datos, Dinero invita a calcular y el editor pide la fecha '
      'de nacimiento', (tester) async {
    final state = await pumpApp(tester, clock: () => DateTime(2026, 12, 7, 10));
    await openTab(tester, 'Dinero');
    await scrollDown(
      tester,
      find.text('Calcular'),
      200,
      scrollable: listIn(MoneyScreen),
    );
    expect(find.text('AFORE'), findsOneWidget);
    await tapAndSettle(tester, find.text('Calcular'));
    expect(inEditor('Tu AFORE'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('afore-salary')),
      '20,000',
    );
    await tapAndSettle(tester, inEditor('Guardar'));
    expect(inEditor('Elige tu fecha de nacimiento'), findsOneWidget);
    expect(state.afore, isNull);
  });

  testWidgets('con datos: la banda de Dinero, la pantalla AFORE y "¿y si '
      'aportas más?"', (tester) async {
    await pumpApp(
      tester,
      clock: () => DateTime(2026, 12, 7, 10),
      seed: (s) => s.saveAfore(aforeData()),
    );
    await openTab(tester, 'Dinero');
    await scrollDown(
      tester,
      find.text(r'Saldo $150,000'),
      200,
      scrollable: listIn(MoneyScreen),
    );
    expect(find.textContaining('a los 65: ≈ \$25,152 al mes'), findsOneWidget);

    await tapAndSettle(tester, find.text(r'Saldo $150,000'));
    expect(inAfore('A los 65 tendrías'), findsOneWidget);
    expect(inAfore(r'≈ $4,176,518'), findsOneWidget);
    expect(inAfore(r'≈ $25,152 al mes hasta los 85'), findsOneWidget);
    expect(inAfore('2 % retiro + 7.513 % cesantía y vejez'), findsOneWidget);
    expect(
      containsIn(AforeScreen, 'En 2030 tu patrón aportará el 11.875 %'),
      findsOneWidget,
    );

    // Por defecto, $1,000 más al mes.
    await scrollDown(
      tester,
      containsIn(AforeScreen, r'Con $1,000 más al mes tendrías ≈ $5,304,410'),
      200,
      scrollable: listIn(AforeScreen),
    );
    await tapAndSettle(
      tester,
      find.byKey(const ValueKey('afore-extra-200000')),
    );
    expect(
      containsIn(AforeScreen, r'Con $2,000 más al mes tendrías ≈ $6,432,303'),
      findsOneWidget,
    );
    expect(
      containsIn(AforeScreen, r'Tu pensión sería de ≈ $38,737 al mes'),
      findsOneWidget,
    );

    // Otro monto.
    await tapAndSettle(tester, textIn(AforeScreen, 'Otro'));
    await tester.enterText(find.byKey(const ValueKey('afore-extra')), '1500');
    await tapAndSettle(tester, find.text('Calcular'));
    expect(
      containsIn(AforeScreen, r'Con $1,500 más al mes tendrías'),
      findsOneWidget,
    );
  });

  testWidgets('editar el sueldo cambia la proyección', (tester) async {
    final state = await pumpApp(
      tester,
      clock: () => DateTime(2026, 12, 7, 10),
      seed: (s) => s.saveAfore(aforeData()),
    );
    await openTab(tester, 'Dinero');
    await scrollDown(
      tester,
      find.text(r'Saldo $150,000'),
      200,
      scrollable: listIn(MoneyScreen),
    );
    await tapAndSettle(tester, find.text(r'Saldo $150,000'));
    await tapAndSettle(tester, find.byTooltip('Editar datos'));
    await tester.enterText(
      find.byKey(const ValueKey('afore-salary')),
      '30,000',
    );
    await tapAndSettle(tester, find.text('60 años'));
    await tapAndSettle(tester, inEditor('Guardar'));
    final a = state.afore!;
    expect((a.monthlySalaryCents, a.retireAge), (3000000, 60));
    expect(inAfore('A los 60 tendrías'), findsOneWidget);
  });
}

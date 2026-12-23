import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/data/repository.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/ui/screens/month_view.dart';
import 'package:cuentas_claras/ui/screens/movements_screen.dart';
import 'package:cuentas_claras/ui/screens/summary_screen.dart';
import 'package:cuentas_claras/ui/widgets/charts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Finder inSummary(String text) => textIn(SummaryScreen, text);
Finder inMonth(String text) => textIn(MonthView, text);

/// Octubre 2026 con hoy = 19: sueldo quincenal (falta el del 31), renta
/// (ya registrada), Netflix (mañana), gastos variables y uno único, dos
/// presupuestos y una deuda.
Future<void> seedMonth(AppState s) async {
  Future<void> fixed(
    String name,
    String cat,
    int cents,
    Frequency f,
    DateTime start, {
    TxnKind kind = TxnKind.expense,
  }) => s
      .saveRecurring(
        Recurring(
          name: name,
          kind: kind,
          categoryId: categoryId(s, cat),
          amountCents: cents,
          frequency: f,
          day: start.day,
          startDate: start,
        ),
      )
      .then((_) {});
  await fixed(
    'Sueldo',
    'Sueldo',
    1500000,
    Frequency.biweekly,
    d(2026, 10, 15),
    kind: TxnKind.income,
  );
  await fixed('Renta', 'Renta', 850000, Frequency.monthly, d(2026, 10, 1));
  await fixed(
    'Netflix',
    'Streaming',
    21900,
    Frequency.monthly,
    d(2026, 10, 20),
  );
  for (final (day, cents, cat, nature, note) in [
    (17, 45000, 'Restaurantes', Nature.variable, 'Tacos'),
    (18, 12000, 'Restaurantes', Nature.variable, 'Café'),
    (18, 124530, 'Despensa', Nature.variable, null),
    (19, 80000, 'Regalos', Nature.oneTime, 'Cumpleaños de mamá'),
  ]) {
    await s.saveTxn(
      txn(
        s,
        date: d(2026, 10, day),
        cents: cents,
        category: cat,
        nature: nature,
        note: note,
      ),
    );
  }
  for (final (cat, budget) in [
    ('Restaurantes', 50000),
    ('Despensa', 200000),
    ('Transporte público', 100000),
  ]) {
    final c = s.categories.firstWhere((c) => c.name == cat);
    await s.repo.updateCategory(c.copyWith(budgetCents: () => budget));
  }
  await s.saveDebt(
    Debt(
      name: 'Moto',
      type: DebtType.loan,
      openingCents: 2400000,
      openingDate: s.today,
    ),
  );
}

void main() {
  test('texto de la proyección', () {
    expect(
      projectionText(
        (income: 0, expense: 0, saving: 0),
        100,
        futureMonth: false,
      ),
      isNull,
    );
    expect(
      projectionText(
        (income: 0, expense: 21900, saving: 0),
        388470,
        futureMonth: false,
      ),
      'Con tus fijos pendientes el mes cerraría en ≈\u00A0\$3,666.',
    );
    expect(
      projectionText(
        (income: 1500000, expense: 21900, saving: 0),
        388470,
        futureMonth: false,
      ),
      'Con tus fijos pendientes el mes cerraría en ≈\u00A0\$18,666.',
    );
    expect(
      projectionText(
        (income: 1500000, expense: 0, saving: 0),
        0,
        futureMonth: true,
      ),
      'Solo con tus fijos el mes cerraría en ≈\u00A0\$15,000.',
    );
  });

  testWidgets('primeros pasos cuando no hay nada', (tester) async {
    await pumpApp(tester);
    expect(inSummary('Para empezar'), findsOneWidget);
    expect(inSummary('Registra tu último cobro para empezar'), findsOneWidget);
    expect(
      inSummary('Nada por pagar en los próximos 30 días.'),
      findsOneWidget,
    );
    // Sin "Hoy puedes gastar" ni selector de mes en Inicio.
    expect(
      find.descendant(
        of: find.byType(SummaryScreen),
        matching: find.byTooltip('Mes siguiente'),
      ),
      findsNothing,
    );

    await tapAndSettle(tester, navItem('Análisis'));
    expect(inMonth('Aún no registras ingresos este mes.'), findsOneWidget);
  });

  testWidgets('Análisis > Mes: la tarjeta del mes, gasto por tipo y '
      'presupuestos', (tester) async {
    await pumpApp(tester, seed: seedMonth);
    expect(inSummary('Para empezar'), findsNothing);
    await tapAndSettle(tester, navItem('Análisis'));

    // Tarjeta del mes: 15,000 − (8,500 + 450 + 120 + 1,245.30 + 800).
    expect(inMonth(r'$3,884.70'), findsOneWidget);
    expect(inMonth('Has gastado el 74 % de lo que entró'), findsOneWidget);
    expect(inMonth('Ahorro: 26 % · meta 20 %'), findsOneWidget);
    // Faltan Netflix (mañana) y el sueldo del 31, que aún no se cobra.
    expect(
      inMonth('Con tus fijos pendientes el mes cerraría en ≈\u00A0\$18,666.'),
      findsOneWidget,
    );

    // Por categoría: solo las principales, y la que se pasó lo dice (§5w).
    await scrollDown(tester, inMonth(r'Te pasaste $70 en Restaurantes'), 300);
    expect(inMonth('Comida'), findsOneWidget);
    expect(inMonth('Restaurantes'), findsNothing);
    // Transporte: con presupuesto y sin gasto. Desplegado, su subcategoría.
    await tapAndSettle(tester, inMonth('Transporte'));
    expect(inMonth(r'$0 de $1,000'), findsOneWidget);
    // Comida desplegada: Restaurantes $570 de $500, dicho una sola vez.
    await tapAndSettle(tester, inMonth('Comida'));
    expect(inMonth(r'$570 de $500'), findsOneWidget);
    expect(inMonth(r'Te pasaste $70'), findsOneWidget);
    expect(inMonth(r'Te pasaste $70 en Restaurantes'), findsNothing);

    // Gasto por tipo: la barra apilada se dibuja (cada parte con alto).
    await scrollDown(tester, inMonth('76 %'), 300); // fijo
    final parts = find.descendant(
      of: find.byType(StackedBar),
      matching: find.byType(ColoredBox),
    );
    expect(parts, findsNWidgets(3));
    for (final e in parts.evaluate()) {
      expect(tester.getSize(find.byWidget(e.widget)).height, 14);
    }
  });

  testWidgets('una categoría de Análisis > Mes abre Movimientos filtrado', (
    tester,
  ) async {
    final state = await pumpApp(tester, seed: seedMonth);
    await tapAndSettle(tester, navItem('Análisis'));
    // Tocar una principal la despliega; tocar su subcategoría, la abre.
    await scrollDown(tester, inMonth('Comida'), 300);
    await tapAndSettle(tester, inMonth('Comida'));
    await tapAndSettle(tester, inMonth('Restaurantes'));
    expect(state.filter.categoryId, categoryId(state, 'Restaurantes'));
    expect(textIn(MovementsScreen, 'Tacos'), findsOneWidget);
    expect(textIn(MovementsScreen, 'Cumpleaños de mamá'), findsNothing);
  });

  testWidgets('las bandas se pliegan y lo recuerdan', (tester) async {
    final state = await pumpApp(tester, seed: seedMonth);
    await tapAndSettle(tester, navItem('Análisis'));
    // Está debajo de Por categoría.
    await scrollDown(tester, inMonth('Fijo'), 300);

    await tapAndSettle(tester, inMonth('Gasto por tipo'));
    expect(inMonth('Fijo'), findsNothing);
    expect(state.isCollapsed(Sections.monthByNature), isTrue);
    expect(state.settings[SettingKeys.collapsed], contains('mes_tipo'));

    await tapAndSettle(tester, inMonth('Gasto por tipo'));
    expect(inMonth('Fijo'), findsOneWidget);
    expect(state.isCollapsed(Sections.monthByNature), isFalse);
  });

  testWidgets('un mes futuro proyecta los fijos completos', (tester) async {
    final state = await pumpApp(tester, seed: seedMonth);
    await tapAndSettle(tester, navItem('Análisis'));
    await tapAndSettle(
      tester,
      find.descendant(
        of: find.byType(MonthView),
        matching: find.byTooltip('Mes siguiente'),
      ),
    );
    expect(state.month, d(2026, 11, 1));
    expect(
      inMonth('Solo con tus fijos el mes cerraría en ≈\u00A0\$21,281.'),
      findsOneWidget,
    );
  });
}

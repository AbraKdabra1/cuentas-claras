import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/ui/screens/movements_screen.dart';
import 'package:cuentas_claras/ui/screens/summary_screen.dart';
import 'package:cuentas_claras/ui/widgets/charts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Finder inSummary(String text) => textIn(SummaryScreen, text);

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
  await fixed('Renta', 'Vivienda', 850000, Frequency.monthly, d(2026, 10, 1));
  await fixed(
    'Netflix',
    'Suscripciones',
    21900,
    Frequency.monthly,
    d(2026, 10, 20),
  );
  for (final (day, cents, cat, nature, note) in [
    (17, 45000, 'Comida fuera', Nature.variable, 'Tacos'),
    (18, 12000, 'Comida fuera', Nature.variable, 'Café'),
    (18, 124530, 'Súper y despensa', Nature.variable, null),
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
    ('Comida fuera', 50000),
    ('Súper y despensa', 200000),
    ('Transporte', 100000),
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
      r'Faltan fijos por $219.00. Al cerrar el mes quedarían $3,665.70.',
    );
    expect(
      projectionText(
        (income: 1500000, expense: 21900, saving: 0),
        388470,
        futureMonth: false,
      ),
      r'Faltan fijos: entran $15,000.00 y salen $219.00. Al cerrar el mes '
      r'quedarían $18,665.70.',
    );
    expect(
      projectionText(
        (income: 1500000, expense: 0, saving: 0),
        0,
        futureMonth: true,
      ),
      r'Fijos del mes: entran $15,000.00. Al cerrar el mes quedarían '
      r'$15,000.00.',
    );
  });

  testWidgets('primeros pasos cuando no hay nada', (tester) async {
    await pumpApp(tester);
    expect(inSummary('Para empezar'), findsOneWidget);
    expect(inSummary('Aún no registras ingresos este mes.'), findsOneWidget);
    expect(
      inSummary('No hay pagos fijos en los próximos 30 días.'),
      findsOneWidget,
    );
  });

  testWidgets('resumen del mes con fijos, presupuestos y deudas', (
    tester,
  ) async {
    await pumpApp(tester, seed: seedMonth);
    expect(inSummary('Para empezar'), findsNothing);

    // Tarjeta principal: 15,000 − (8,500 + 450 + 120 + 1,245.30 + 800).
    expect(inSummary(r'$3,884.70'), findsOneWidget);
    expect(inSummary('Has gastado el 74 % de lo que entró'), findsOneWidget);
    expect(inSummary('Ahorro: 26 % · meta 20 %'), findsOneWidget);
    expect(
      inSummary(
        r'Faltan fijos: entran $15,000.00 y salen $219.00. Al cerrar el mes '
        r'quedarían $18,665.70.',
      ),
      findsOneWidget,
    );

    // Quincena del 15 oct: la mitad de la renta y de Netflix.
    expect(
      inSummary(r'Quincena: apartaste $0.00 de $4,359.50'),
      findsOneWidget,
    );
    expect(inSummary('Quincena del 15 oct · faltan 2 fijos'), findsOneWidget);

    // Gasto por tipo: la barra apilada se dibuja (cada parte con alto).
    await tester.scrollUntilVisible(inSummary('76 %'), 300); // fijo
    final parts = find.descendant(
      of: find.byType(StackedBar),
      matching: find.byType(ColoredBox),
    );
    expect(parts, findsNWidgets(3));
    for (final e in parts.evaluate()) {
      expect(tester.getSize(find.byWidget(e.widget)).height, 14);
    }
    await tester.scrollUntilVisible(inSummary('Te pasaste por \$70.00'), 300);
    // Transporte: con presupuesto y sin gasto.
    expect(inSummary(r'$0.00 de $1,000'), findsOneWidget);

    // Próximos pagos (30 días): Netflix mañana, sueldo 31, renta 1 nov,
    // sueldo 15 nov.
    await tester.scrollUntilVisible(inSummary('Mañana'), 300);
    expect(inSummary('Sáb 31 oct'), findsOneWidget);
    expect(inSummary('Dom 15 nov'), findsOneWidget);
  });

  testWidgets('los atajos de Inicio llevan a la pestaña correcta', (
    tester,
  ) async {
    final state = await pumpApp(tester, seed: seedMonth);

    // Deudas → pestaña Fijos, sección Deudas.
    await tester.scrollUntilVisible(
      find.descendant(
        of: find.byType(SummaryScreen),
        matching: find.textContaining('Deudas: te faltan'),
      ),
      300,
    );
    await tapAndSettle(
      tester,
      find.descendant(
        of: find.byType(SummaryScreen),
        matching: find.textContaining('Deudas: te faltan'),
      ),
    );
    expect(find.text('Debes en total'), findsOneWidget);
    expect(find.byTooltip('Nueva deuda'), findsOneWidget);

    // Categoría → Movimientos filtrado por ella.
    await tapAndSettle(tester, navItem('Inicio'));
    await tapAndSettle(tester, inSummary('Comida fuera'));
    expect(state.filter.categoryId, categoryId(state, 'Comida fuera'));
    expect(textIn(MovementsScreen, 'Tacos'), findsOneWidget);
    expect(textIn(MovementsScreen, 'Cumpleaños de mamá'), findsNothing);

    // "Ver todos" quita el filtro.
    await tapAndSettle(tester, navItem('Inicio'));
    await tapAndSettle(tester, inSummary('Ver todos'));
    expect(state.filter.isEmpty, isTrue);
    expect(textIn(MovementsScreen, 'Cumpleaños de mamá'), findsOneWidget);

    // "Ver fijos" → sección Fijos.
    await tapAndSettle(tester, navItem('Inicio'));
    await tapAndSettle(tester, inSummary('Ver fijos'));
    expect(find.text('Cada mes (equivalente)'), findsOneWidget);
    expect(find.byTooltip('Nuevo fijo'), findsOneWidget);
  });

  testWidgets('un mes futuro proyecta los fijos completos', (tester) async {
    final state = await pumpApp(tester, seed: seedMonth);
    await tapAndSettle(
      tester,
      find.descendant(
        of: find.byType(SummaryScreen),
        matching: find.byTooltip('Mes siguiente'),
      ),
    );
    expect(state.month, d(2026, 11, 1));
    expect(
      inSummary(
        r'Fijos del mes: entran $30,000.00 y salen $8,719.00. Al cerrar el '
        r'mes quedarían $21,281.00.',
      ),
      findsOneWidget,
    );
  });
}

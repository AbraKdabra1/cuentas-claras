import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/ui/screens/card_screen.dart';
import 'package:cuentas_claras/ui/screens/debt_detail_screen.dart';
import 'package:cuentas_claras/ui/sheets/card_cycle_sheet.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:cuentas_claras/ui/widgets/form_fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Finder inSheet(String text) => textIn(TxnEditorSheet, text);
Finder inCard(String text) => textIn(CardScreen, text);
Finder inDetail(String text) => textIn(DebtDetailScreen, text);
Finder inCycle(String text) => textIn(CardCycleSheet, text);

/// BBVA Azul con corte día 12, configurada hoy.
Future<int> seedCard(AppState s, {DateTime? due, int? real = 0, int? rateBp}) =>
    s.saveDebt(
      Debt(
        name: 'BBVA Azul',
        type: DebtType.card,
        openingCents: 0,
        openingDate: s.today,
        cutDay: 12,
        rateBp: rateBp,
      ),
      lastStatement: (due: due ?? d(2026, 11, 3), realCents: real),
    );

Future<int> seedStore(AppState s) => s.saveDebt(
  Debt(
    name: 'Coppel',
    type: DebtType.store,
    openingCents: 0,
    openingDate: s.today,
  ),
);

/// Abre una deuda desde la pestaña Dinero.
Future<void> openDebt(WidgetTester tester, String name) async {
  await openTab(tester, 'Dinero');
  await tapAndSettle(tester, find.text(name));
}

/// La lista vertical de una pantalla abierta encima de las pestañas.
Finder listIn(Type screen) => find
    .descendant(
      of: find.byType(screen),
      matching: find.byWidgetPredicate(
        (w) => w is Scrollable && w.axis == Axis.vertical,
      ),
    )
    .first;

/// Fase 19 (CLAUDE.md §5p) en la app.
void main() {
  testWidgets('compra a meses desde la captura y en la pantalla Tarjeta', (
    tester,
  ) async {
    late int cardId;
    final state = await pumpApp(
      tester,
      clock: () => DateTime(2026, 10, 31, 10),
      seed: (s) async => cardId = await seedCard(s),
    );
    await openCapture(tester);
    await tester.enterText(find.byKey(amountField), '12,000');
    await tapAndSettle(tester, inSheet('Mascotas'));
    await pickPayment(tester, 'Pagado con', 'BBVA Azul');
    await tapAndSettle(tester, inSheet('A meses'));
    await tapAndSettle(tester, find.byKey(const ValueKey('txn-months-12')));
    expect(
      inSheet(
        r'12 mensualidades de $1,000 · la primera en el corte del 12 nov',
      ),
      findsOneWidget,
    );
    await tapAndSettle(tester, inSheet('Guardar'));
    expect(state.txns, isEmpty, reason: 'la compra no es gasto');
    final plan = state.plans.single;
    expect(
      (plan.debtId, plan.installments, plan.totalCents, plan.name),
      (cardId, 12, 1200000, 'Mascotas'),
    );

    await openDebt(tester, 'BBVA Azul');
    expect(inCard(r'Llevas $1,000'), findsOneWidget);
    // La mensualidad que toca va en las compras del ciclo actual.
    await scrollDown(
      tester,
      inCard('Mascotas · 1 de 12'),
      200,
      scrollable: listIn(CardScreen),
    );
    expect(inCard('Ciclo actual · corta el 12 nov'), findsOneWidget);
    await scrollDown(
      tester,
      inCard(r'0 de 12 · $1,000 al mes'),
      200,
      scrollable: listIn(CardScreen),
    );
    expect(inCard('A meses'), findsOneWidget);
    expect(inCard(r'Te faltan $12,000 · termina en oct 2027'), findsOneWidget);
  });

  testWidgets('compra a abonos en la tienda desde la captura', (tester) async {
    late int storeId;
    final state = await pumpApp(
      tester,
      seed: (s) async => storeId = await seedStore(s),
    );
    await openCapture(tester);
    await tester.enterText(find.byKey(amountField), '520');
    await tapAndSettle(tester, inSheet('Mascotas'));
    await pickPayment(tester, 'Pagado con', 'Coppel');
    expect(
      inSheet('El monto es lo que pagarás en total en abonos.'),
      findsOneWidget,
    );
    await tester.enterText(find.byKey(const ValueKey('txn-abonos')), '4');
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(TxnEditorSheet),
        matching: find.textContaining(r'4 abonos semanales de $130'),
      ),
      findsOneWidget,
    );
    await tapAndSettle(tester, inSheet('Guardar'));
    final plan = state.plans.single;
    expect(
      (plan.debtId, plan.frequency, plan.firstDate),
      (storeId, Frequency.weekly, d(2026, 10, 26)),
    );
    expect(state.statusOf(state.debtById(storeId)!).balanceCents, 52000);

    await openDebt(tester, 'Coppel');
    expect(inDetail('Compras a abonos'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(DebtDetailScreen),
        matching: find.textContaining(r'0 de 4 · $130 cada semana'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('editar un abono no lo separa de su compra', (tester) async {
    final state = await pumpApp(
      tester,
      seed: (s) async {
        final store = await seedStore(s);
        await s.addPlan(
          Plan(
            debtId: store,
            name: 'Refri',
            categoryId: categoryId(s, 'Otros'),
            purchaseDate: d(2026, 10, 5),
            totalCents: 120000,
            installments: 12,
            frequency: Frequency.weekly,
            firstDate: d(2026, 10, 12),
            createdAt: s.clock(),
          ),
        );
      },
    );
    final plan = state.plans.single.id;
    expect([for (final t in state.txns) t.planId], [plan, plan]);
    await openTab(tester, 'Movimientos');
    await tapAndSettle(tester, find.text('Refri (1 de 12)'));
    await tester.enterText(find.byKey(amountField), '150');
    await tapAndSettle(tester, inSheet('Guardar cambios'));
    expect(state.txns.map((t) => t.amountCents), contains(15000));
    expect([for (final t in state.txns) t.planId], [plan, plan]);
  });

  testWidgets('"Entra a" en ingresos y "De" y "A" en apartados', (
    tester,
  ) async {
    final state = await pumpApp(
      tester,
      seed: (s) async {
        for (final (name, type) in [
          ('BBVA', AccountType.debit),
          ('Mercado Pago', AccountType.savings),
        ]) {
          await s.saveAccount(
            Account(
              name: name,
              type: type,
              openingCents: 0,
              openingDate: s.today,
            ),
          );
        }
      },
    );
    await openCapture(tester);
    await openMoreOptions(tester);
    await tapAndSettle(tester, inSheet('Ingreso'));
    expect(find.byKey(const ValueKey('txn-pay-Entra a')), findsOneWidget);
    await tapAndSettle(tester, inSheet('Ahorro'));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('txn-pay-De')),
        matching: find.text('BBVA'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('txn-pay-A')),
        matching: find.text('Mercado Pago'),
      ),
      findsOneWidget,
    );
    await tester.enterText(find.byKey(amountField), '500');
    await tapAndSettle(tester, find.widgetWithText(CategoryTile, 'Ahorro'));
    await tapAndSettle(tester, inSheet('Guardar'));
    final t = state.txns.single;
    expect(t.kind, TxnKind.saving);
    expect(state.accountById(t.accountId)!.name, 'BBVA');
    expect(state.accountById(t.toAccountId)!.name, 'Mercado Pago');
  });

  testWidgets('el corte con pago mínimo e intereses, y su estimado', (
    tester,
  ) async {
    final state = await pumpApp(
      tester,
      clock: () => DateTime(2026, 11, 30, 10),
      seed: (s) => seedCard(s, due: d(2026, 12, 2), real: 100000, rateBp: 5200),
    );
    await openDebt(tester, 'BBVA Azul');
    expect(
      inCard(
        r'Si no pagas nada: ≈ $50 de intereses, más la comisión por pago '
        'tardío',
      ),
      findsOneWidget,
    );
    await tapAndSettle(tester, inCard(r'Paga $1,000'));
    await tester.enterText(find.byKey(const ValueKey('card-min')), '200');
    await tester.enterText(find.byKey(const ValueKey('card-interest')), '150');
    await tapAndSettle(tester, inCycle('Guardar'));
    expect(inCard(r'Mínimo: $200'), findsOneWidget);
    expect(
      inCard(r'Si pagas solo el mínimo ($200): ≈ $40 de intereses'),
      findsOneWidget,
    );
    final interest = state.txns.single;
    expect(interest.amountCents, 15000);
    expect(interest.note, 'Intereses y comisiones · corte 12 nov');
    await scrollDown(
      tester,
      inCard('Tasa anual 52 %'),
      200,
      scrollable: listIn(CardScreen),
    );
  });

  testWidgets('el editor guarda tasa y CAT y crea un crédito de tienda', (
    tester,
  ) async {
    final state = await pumpApp(
      tester,
      clock: () => DateTime(2026, 10, 31, 10),
    );
    await openTab(tester, 'Dinero');
    await tapAndSettle(tester, find.text('Agregar tarjeta o deuda'));
    await tapAndSettle(tester, find.text('Tarjeta de crédito'));
    await tester.enterText(
      find.byKey(const ValueKey('debt-name')),
      'Liverpool',
    );
    await tester.enterText(find.byKey(const ValueKey('card-cut-day')), '20');
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('card-rate')), '52');
    await tester.enterText(find.byKey(const ValueKey('card-cat')), '74.5');
    await tapAndSettle(tester, find.text('Guardar deuda'));
    final card = state.debts.single;
    expect((card.rateBp, card.catBp, card.cutDay), (5200, 7450, 20));

    await tapAndSettle(tester, find.text('Agregar tarjeta o deuda'));
    await tapAndSettle(tester, find.text('Crédito de tienda'));
    expect(find.text('Lo que ya debías (opcional)'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('debt-name')), 'Coppel');
    await tapAndSettle(tester, find.text('Guardar deuda'));
    final store = state.debts.firstWhere((x) => x.name == 'Coppel');
    expect((store.type, store.openingCents), (DebtType.store, 0));
  });
}

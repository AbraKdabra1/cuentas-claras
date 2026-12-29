import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/ui/features.dart';
import 'package:cuentas_claras/ui/screens/analysis_screen.dart';
import 'package:cuentas_claras/ui/screens/calendar_screen.dart';
import 'package:cuentas_claras/ui/screens/categories_screen.dart';
import 'package:cuentas_claras/ui/screens/debt_plan_screen.dart';
import 'package:cuentas_claras/ui/screens/features_screen.dart';
import 'package:cuentas_claras/ui/screens/money_screen.dart';
import 'package:cuentas_claras/ui/screens/movements_screen.dart';
import 'package:cuentas_claras/ui/screens/pay_sources_screen.dart';
import 'package:cuentas_claras/ui/screens/placement_screen.dart';
import 'package:cuentas_claras/ui/screens/recurring_screen.dart';
import 'package:cuentas_claras/ui/screens/savings_screen.dart';
import 'package:cuentas_claras/ui/screens/settings_screen.dart';
import 'package:cuentas_claras/ui/screens/subscriptions_screen.dart';
import 'package:cuentas_claras/ui/screens/summary_screen.dart';
import 'package:cuentas_claras/ui/sheets/account_editor.dart';
import 'package:cuentas_claras/ui/sheets/afore_editor.dart';
import 'package:cuentas_claras/ui/sheets/debt_editor.dart';
import 'package:cuentas_claras/ui/sheets/goal_editor.dart';
import 'package:cuentas_claras/ui/sheets/lending_editor.dart';
import 'package:cuentas_claras/ui/sheets/payday_sheet.dart';
import 'package:cuentas_claras/ui/sheets/recurring_editor.dart';
import 'package:cuentas_claras/ui/sheets/transfer_sheet.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_files.dart';
import '../support/harness.dart';
import '../support/test_state.dart';

Finder inFeatures(String text) => textIn(FeaturesScreen, text);
Finder inMovements(String text) => textIn(MovementsScreen, text);

Future<void> openFeatures(WidgetTester tester) async {
  await openTab(tester, 'Inicio');
  await tapAndSettle(tester, find.byKey(const ValueKey('home-all')));
}

Future<void> searchFeature(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const ValueKey('features-search')), text);
  await tester.pumpAndSettle();
}

/// Dos cuentas, una tarjeta por pagar y un fijo.
Future<void> seedAll(AppState s) async {
  for (final (name, type, cents) in [
    ('BBVA débito', AccountType.debit, 1000000),
    ('Mercado Pago', AccountType.savings, 500000),
  ]) {
    await s.saveAccount(
      Account(
        name: name,
        type: type,
        openingCents: cents,
        openingDate: s.today,
      ),
    );
  }
  await s.saveDebt(
    Debt(
      name: 'BBVA Azul',
      type: DebtType.card,
      openingCents: 0,
      openingDate: s.today,
      cutDay: 12,
    ),
    lastStatement: (due: d(2026, 11, 3), realCents: 185000),
  );
  await s.saveRecurring(
    Recurring(
      name: 'Netflix',
      kind: TxnKind.expense,
      categoryId: categoryId(s, 'Streaming'),
      amountCents: 21900,
      frequency: Frequency.monthly,
      day: 21,
      startDate: d(2026, 10, 21),
    ),
  );
}

/// Fase 26 (CLAUDE.md §5w): interfaz más sencilla.
void main() {
  group('¿Qué quieres hacer?', () {
    testWidgets('explica todas las funciones y se busca sin acentos ni '
        'nombres exactos', (tester) async {
      final state = await pumpApp(tester);
      await openFeatures(tester);
      expect(inFeatures('¿Qué quieres hacer?'), findsOneWidget);
      final all = featuresFor(state);
      expect(
        {for (final f in all) f.name},
        hasLength(all.length),
        reason: 'sin nombres repetidos',
      );
      for (final g in FeatureGroup.values) {
        expect(all.any((f) => f.group == g), isTrue, reason: g.title);
      }

      for (final (words, name) in [
        ('excel', 'Exportar a Excel'),
        ('tdc', 'Mis tarjetas y deudas'),
        ('PENSION', 'Mi AFORE'),
        ('nomina', 'Me pagaron'),
        ('huella', 'Bloqueo y widget'),
        ('computadora', 'Ver en la PC'),
        ('presupuesto', 'Categorías y presupuestos'),
      ]) {
        await searchFeature(tester, words);
        expect(inFeatures(name), findsOneWidget, reason: words);
        expect(inFeatures('Borrar datos'), findsNothing, reason: words);
      }
      await searchFeature(tester, 'xyz');
      expect(inFeatures('No encontré esa función'), findsOneWidget);
      await tapAndSettle(tester, find.byTooltip('Borrar búsqueda'));
      expect(inFeatures('Registrar un gasto'), findsOneWidget);
    });

    testWidgets('cada función abre lo suyo', (tester) async {
      final share = useFakeShare();
      final state = await pumpApp(tester, seed: seedAll);
      final opens = <String, Finder>{
        'Registrar un gasto': find.byType(TxnEditorSheet),
        'Gastos frecuentes': find.byType(TxnEditorSheet),
        'Me pagaron': find.byType(PaydaySheet),
        'Registrar otro ingreso': find.byType(TxnEditorSheet),
        'Apartar para mi ahorro': find.byType(TxnEditorSheet),
        'Retirar de mi ahorro': find.byType(TxnEditorSheet),
        'Compra a meses sin intereses': find.byType(TxnEditorSheet),
        'Compra con tarjeta de crédito': find.byType(TxnEditorSheet),
        'Transferir entre cuentas': find.byType(TransferSheet),
        'Calendario de pagos': find.byType(CalendarScreen),
        'Dividir un ticket': find.byType(TxnEditorSheet),
        'Suscripciones': find.byType(SubscriptionsScreen),
        'Presté dinero': find.byType(LendingEditorSheet),
        'Quién me debe': find.byType(MoneyScreen),
        'Pagos fijos': find.byType(RecurringScreen),
        'Agregar un pago fijo': find.byType(RecurringEditorSheet),
        'Apartar para mis pagos de la quincena': find.byType(RecurringScreen),
        'Separar mi dinero': find.byType(PlacementScreen),
        'De dónde sale cada pago': find.byType(PaySourcesScreen),
        'Mis tarjetas y deudas': find.byType(MoneyScreen),
        'Plan para salir de deudas': find.byType(DebtPlanScreen),
        'Crédito de Mercado Libre o de tienda': find.byType(DebtEditorSheet),
        'Agregar una tarjeta o deuda': find.byType(DebtEditorSheet),
        'Mis cuentas': find.byType(MoneyScreen),
        'Agregar una cuenta': find.byType(AccountEditorSheet),
        'Mis ahorros': find.byType(SavingsScreen),
        'Ahorrar para algo': find.byType(GoalEditorSheet),
        'Mi AFORE': find.byType(AforeEditorSheet),
        'Análisis del mes y del año': find.byType(AnalysisScreen),
        'Comparar con el mes pasado': find.byType(AnalysisScreen),
        'Buscar un movimiento': find.byKey(const ValueKey('movements-search')),
        'Categorías y presupuestos': find.byType(CategoriesScreen),
        'Meta de ahorro': find.byType(Slider),
        'Enviar un respaldo': find.text('¿Ya quedó fuera del teléfono?'),
        'Respaldos y restaurar': find.text('Restaurar respaldo'),
        'Exportar a Excel': find.byKey(const ValueKey('xlsx-year')),
        // Abre el servidor de verdad: se prueba en la fase 25.
        'Ver en la PC': find.byType(FeaturesScreen),
        'Avisos': find.byKey(const ValueKey('daily-switch')),
        'Bloqueo y widget': find.byKey(const ValueKey('widget-amounts')),
        'Versión y actualizaciones': find.textContaining('Cuentas Claras 1.'),
        'Borrar datos': find.text('Borrar todos los datos'),
      };
      // Si se agrega una función, también aquí.
      expect({for (final f in featuresFor(state)) f.name}, opens.keys.toSet());

      for (final MapEntry(key: name, value: target) in opens.entries) {
        await openFeatures(tester);
        await searchFeature(tester, name);
        if (name == 'Ver en la PC') {
          expect(find.widgetWithText(ListTile, name), findsOneWidget);
          continue;
        }
        await tapAndSettle(tester, find.widgetWithText(ListTile, name));
        expect(target, findsOneWidget, reason: name);
        switch (name) {
          case 'Registrar otro ingreso':
            expect(captureKind(tester), TxnKind.income);
          case 'Apartar para mi ahorro':
            expect(captureKind(tester), TxnKind.saving);
          case 'Retirar de mi ahorro':
            expect(captureKind(tester), TxnKind.withdrawal);
          case 'Compra a meses sin intereses':
            expect(textIn(TxnEditorSheet, 'BBVA Azul'), findsOneWidget);
            expect(textIn(TxnEditorSheet, '¿A cuántos meses?'), findsOneWidget);
          case 'Compra con tarjeta de crédito':
            expect(textIn(TxnEditorSheet, 'BBVA Azul'), findsOneWidget);
            expect(textIn(TxnEditorSheet, '¿A cuántos meses?'), findsNothing);
          case 'Crédito de Mercado Libre o de tienda':
            expect(
              textIn(DebtEditorSheet, 'Tu línea de crédito (opcional)'),
              findsOneWidget,
            );
        }
      }
      expect(share.sent, hasLength(1));
    });

    testWidgets('lo que le falta a una función lo dice y lo abre', (
      tester,
    ) async {
      await pumpApp(tester);
      await openFeatures(tester);
      await searchFeature(tester, 'transferir');
      expect(
        inFeatures('Necesitas dos cuentas: agrega la que te falta.'),
        findsOneWidget,
      );
      await tapAndSettle(tester, inFeatures('Transferir entre cuentas'));
      expect(find.byType(AccountEditorSheet), findsOneWidget);

      await openFeatures(tester);
      await searchFeature(tester, 'compra con tarjeta');
      await tapAndSettle(tester, inFeatures('Compra con tarjeta de crédito'));
      expect(find.byType(DebtEditorSheet), findsOneWidget);
    });
  });

  testWidgets(r'$: los accesos abren lo suyo y Tu dinero lleva a Dinero', (
    tester,
  ) async {
    await pumpApp(tester, seed: seedAll);
    await tapAndSettle(tester, textIn(SummaryScreen, 'Me pagaron'));
    expect(find.byType(PaydaySheet), findsOneWidget);
    await closeScreens(tester);
    await tapAndSettle(tester, textIn(SummaryScreen, 'Ahorrar'));
    expect(captureKind(tester), TxnKind.saving);
    await closeScreens(tester);
    await tapAndSettle(tester, textIn(SummaryScreen, 'Pagos fijos'));
    expect(find.byType(RecurringScreen), findsOneWidget);

    await openTab(tester, 'Inicio');
    await tapAndSettle(tester, find.byKey(const ValueKey('home-owes')));
    expect(textIn(MoneyScreen, r'Paga $1,850 antes del 3 nov'), findsOneWidget);
    await openTab(tester, 'Inicio');
    await tapAndSettle(tester, find.byKey(const ValueKey('home-saved')));
    expect(find.byType(SavingsScreen), findsOneWidget);
  });

  testWidgets(r'el círculo de un próximo pago lo registra', (tester) async {
    final state = await pumpApp(tester, seed: seedAll);
    await tapAndSettle(
      tester,
      find.bySemanticsLabel(RegExp('Marcar como pagado')).first,
    );
    await tapAndSettle(tester, find.text('Sí, ya lo pagué'));
    expect(state.txns.single.note, 'Netflix');
  });

  testWidgets('el botón flotante dice lo que hace en cada pestaña', (
    tester,
  ) async {
    await pumpApp(tester);
    Finder fab(String label) => find.descendant(
      of: find.byType(FloatingActionButton),
      matching: find.text(label),
    );
    for (final tab in ['Inicio', 'Movimientos', 'Dinero']) {
      await openTab(tester, tab);
      expect(fab('Gasto'), findsOneWidget, reason: tab);
    }
    await openTab(tester, 'Fijos');
    expect(fab('Fijo'), findsOneWidget);
    await openTab(tester, 'Análisis');
    expect(find.byType(FloatingActionButton), findsNothing);
  });

  testWidgets('Movimientos: Entró, Salió y Ahorro son los filtros; el '
      'renglón no repite lo obvio', (tester) async {
    await pumpApp(
      tester,
      seed: (s) async {
        for (final (cents, cat, kind, nature, note) in [
          (1500000, 'Sueldo', TxnKind.income, Nature.fixed, 'Quincena'),
          (45000, 'Restaurantes', TxnKind.expense, Nature.variable, 'Tacos'),
          (80000, 'Regalos', TxnKind.expense, Nature.oneTime, 'Pastel'),
          (200000, 'Ahorro', TxnKind.saving, Nature.variable, 'Caja'),
        ]) {
          await s.saveTxn(
            txn(
              s,
              date: s.today,
              cents: cents,
              category: cat,
              kind: kind,
              nature: nature,
              note: note,
            ),
          );
        }
      },
    );
    await openTab(tester, 'Movimientos');
    Finder total(TxnKind kind, String text) =>
        find.descendant(of: kindFilter(kind), matching: find.text(text));
    expect(total(TxnKind.income, r'$15,000'), findsOneWidget);
    expect(total(TxnKind.expense, r'$1,250'), findsOneWidget);
    expect(total(TxnKind.saving, r'$2,000'), findsOneWidget);
    expect(inMovements('Restaurantes'), findsOneWidget);
    expect(inMovements('Regalos · Único'), findsOneWidget);

    for (final (kind, shown, hidden) in [
      (TxnKind.expense, 'Tacos', 'Quincena'),
      (TxnKind.saving, 'Caja', 'Tacos'),
      (TxnKind.income, 'Quincena', 'Caja'),
    ]) {
      await tapAndSettle(tester, kindFilter(kind));
      expect(inMovements(shown), findsOneWidget);
      expect(inMovements(hidden), findsNothing);
    }
    // Tocar el elegido otra vez quita el filtro.
    await tapAndSettle(tester, kindFilter(TxnKind.income));
    expect(inMovements('Tacos'), findsOneWidget);
    expect(inMovements('Quincena'), findsOneWidget);
  });

  testWidgets('Ajustes: el menú dice cómo está cada cosa', (tester) async {
    final state = await pumpApp(tester);
    await openTab(tester, 'Ajustes');
    Finder status(String title, String text) => find.descendant(
      of: find.widgetWithText(ListTile, title),
      matching: find.text(text),
    );
    expect(status('Avisos', 'Todos encendidos'), findsOneWidget);
    expect(status('Meta de ahorro', '20 % de lo que entra'), findsOneWidget);
    expect(status('Seguridad y widget', 'Sin bloqueo'), findsOneWidget);
    for (final page in SettingsPage.values) {
      await openSettingsPage(tester, page.title);
      expect(textIn(AppBar, page.title), findsOneWidget);
    }

    await openTab(tester, 'Ajustes');
    await tester.runAsync(() => state.setRemindCard(false));
    await tester.runAsync(() => state.setSavingsGoal(0));
    await tester.pumpAndSettle();
    expect(status('Avisos', '3 de 4 encendidos'), findsOneWidget);
    expect(status('Meta de ahorro', 'Sin meta'), findsOneWidget);
  });

  testWidgets('con letra grande y teléfono angosto nada se desborda', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester, seed: seedAll);
    // 360 dp de ancho.
    tester.view.physicalSize = const Size(990, 2145);
    await tester.pumpAndSettle();
    for (final tab in ['Movimientos', 'Fijos', 'Dinero', 'Análisis']) {
      await openTab(tester, tab);
    }
    for (final page in SettingsPage.values) {
      await openSettingsPage(tester, page.title);
    }
    await openFeatures(tester);
    await closeScreens(tester);
    await openCapture(tester);
    await openMoreOptions(tester);
    expect(tester.takeException(), isNull);
  });
}

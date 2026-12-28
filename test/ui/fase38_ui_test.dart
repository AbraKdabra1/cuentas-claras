import 'dart:async';

import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/ui/screens/movements_screen.dart';
import 'package:cuentas_claras/ui/screens/recurring_screen.dart';
import 'package:cuentas_claras/ui/screens/subscriptions_screen.dart';
import 'package:cuentas_claras/ui/sheets/recurring_editor.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Finder inEditor(String text) => textIn(RecurringEditorSheet, text);
Finder inScreen(String text) => textIn(SubscriptionsScreen, text);
Finder inTxn(String text) => textIn(TxnEditorSheet, text);
Finder key(String k) => find.byKey(ValueKey(k));

Future<void> _fixed(
  AppState s,
  String name,
  int cents, {
  String category = 'Streaming',
  Frequency frequency = Frequency.monthly,
  DateTime? start,
  bool subscription = true,
}) {
  final from = start ?? d(2026, 8, 21);
  return s.saveRecurring(
    Recurring(
      name: name,
      kind: TxnKind.expense,
      categoryId: categoryId(s, category),
      amountCents: cents,
      frequency: frequency,
      day: from.day,
      startDate: from,
      subscription: subscription,
    ),
  );
}

/// Netflix (cobros del 21 de agosto y septiembre), Dominio anual y Renta.
Future<void> _seed(AppState s) async {
  await _fixed(s, 'Netflix', 21900);
  await _fixed(
    s,
    'Dominio',
    90000,
    frequency: Frequency.annual,
    start: d(2026, 11, 3),
  );
  await _fixed(s, 'Depa', 800000, category: 'Renta', subscription: false);
}

Future<void> _open(WidgetTester tester) async {
  await openTab(tester, 'Fijos');
  await scrollDown(tester, key('open-subscriptions'), 200);
  await tapAndSettle(tester, key('open-subscriptions'));
}

/// Fase 38 (CLAUDE.md §5ah): suscripciones.
void main() {
  testWidgets('desde Fijos: cuánto suman y, al subir una, cuánto es al año', (
    tester,
  ) async {
    await pumpApp(tester, seed: _seed);
    await openTab(tester, 'Fijos');
    await scrollDown(tester, key('open-subscriptions'), 200);
    expect(
      textIn(RecurringScreen, r'Suscripciones: $294 al mes'),
      findsOneWidget,
    );
    await tapAndSettle(tester, key('open-subscriptions'));
    expect(inScreen(r'$294 al mes'), findsOneWidget);
    expect(inScreen(r'≈ $3,528 al año'), findsOneWidget);
    expect(inScreen(r'≈ $75 al mes'), findsOneWidget);
    expect(inScreen('Depa'), findsNothing);

    await tapAndSettle(tester, inScreen('Netflix'));
    await tester.enterText(key('recurring-amount'), '249');
    await tapAndSettle(tester, inEditor('Guardar cambios'));
    expect(find.text(r'Netflix subió $30: $360 más al año'), findsOneWidget);
    expect(
      inScreen(r'Sube $30 en el próximo cobro (antes $219)'),
      findsOneWidget,
    );
    expect(inScreen(r'En el último año subieron $30 al mes'), findsOneWidget);
  });

  testWidgets('sin ninguna: agregar la primera con su categoría abierta', (
    tester,
  ) async {
    final state = await pumpApp(tester);
    await openTab(tester, 'Fijos');
    expect(key('open-subscriptions'), findsNothing);
    unawaited(openSubscriptions(tester.element(find.byType(RecurringScreen))));
    await tester.pumpAndSettle();
    await tapAndSettle(tester, inScreen('Agregar suscripción'));
    expect(inEditor('Nueva suscripción'), findsOneWidget);
    expect(inEditor('Ingreso'), findsNothing);
    await tester.enterText(key('recurring-name'), 'Spotify');
    await tester.enterText(key('recurring-amount'), '139');
    await tapAndSettle(tester, inEditor('Streaming'));
    await tapAndSettle(tester, inEditor('Guardar'));
    expect(state.recurring.single.subscription, isTrue);
    expect(inScreen(r'$139 al mes'), findsOneWidget);
  });

  testWidgets('en un fijo nuevo se enciende según la categoría, hasta que se '
      'toca', (tester) async {
    await pumpApp(tester);
    await openTab(tester, 'Fijos');
    await tapAndSettle(tester, find.text('Agregar fijo'));
    bool on() =>
        tester.widget<SwitchListTile>(key('recurring-subscription')).value;
    expect(on(), isFalse);
    await tapAndSettle(tester, inEditor('Suscripciones'));
    await tapAndSettle(tester, inEditor('Streaming'));
    expect(on(), isTrue);
    await tapAndSettle(tester, inEditor('Cambiar'));
    await tapAndSettle(tester, inEditor('Mascotas'));
    expect(on(), isFalse);
    await tapAndSettle(tester, key('recurring-subscription'));
    await tapAndSettle(tester, inEditor('Cambiar'));
    await tapAndSettle(tester, inEditor('Regalos'));
    expect(on(), isTrue, reason: 'ya lo eligió a mano');
    await tapAndSettle(tester, inEditor('Ingreso'));
    expect(key('recurring-subscription'), findsNothing);
  });

  testWidgets('corregir su último cobro pregunta si es el precio nuevo', (
    tester,
  ) async {
    final state = await pumpApp(tester, seed: _seed);
    final charges = [
      for (final t in state.txns)
        if (t.note == 'Netflix') t,
    ]..sort((a, b) => b.date.compareTo(a.date));
    Future<void> correct(Txn t, String amount) async {
      unawaited(
        showTxnEditor(tester.element(find.byType(MovementsScreen)), txn: t),
      );
      await tester.pumpAndSettle();
      await tester.enterText(key('txn-amount'), amount);
      await tapAndSettle(tester, inTxn('Guardar cambios'));
    }

    await openTab(tester, 'Movimientos');
    await correct(charges.last, '100');
    expect(find.byType(AlertDialog), findsNothing, reason: 'es uno viejo');

    await correct(charges.first, '249');
    expect(find.text(r'¿Netflix ahora cuesta $249?'), findsOneWidget);
    await tapAndSettle(tester, find.text('Solo esta vez'));
    int price() =>
        state.recurring.firstWhere((r) => r.name == 'Netflix').amountCents;
    expect(price(), 21900);

    await correct(charges.first, '259');
    await tapAndSettle(tester, find.text('Sí, cambió'));
    expect(price(), 25900);
    expect(find.text(r'Netflix subió $40: $480 más al año'), findsOneWidget);
  });

  testWidgets('con letra grande y teléfono angosto nada se desborda', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(
      tester,
      seed: (s) async {
        await _seed(s);
        final r = s.recurring.firstWhere((r) => r.name == 'Netflix');
        await s.saveRecurring(r.copyWith(amountCents: 24900));
      },
    );
    tester.view.physicalSize = const Size(990, 2145);
    await tester.pumpAndSettle();
    await _open(tester);
    await tapAndSettle(tester, inScreen('Dominio'));
    expect(find.byType(RecurringEditorSheet), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

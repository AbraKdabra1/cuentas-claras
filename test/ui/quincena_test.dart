import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/ui/screens/quincena_view.dart';
import 'package:cuentas_claras/ui/screens/summary_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Finder inQuincena(String text) => textIn(QuincenaView, text);

/// La lista vertical de la vista (las pestañas también se desplazan).
Finder get quincenaList => find
    .descendant(
      of: find.byType(QuincenaView),
      matching: find.byWidgetPredicate(
        (w) => w is Scrollable && w.axis == Axis.vertical,
      ),
    )
    .first;

/// Sin `ensureVisible`: el encabezado está dentro de las pestañas
/// deslizables y `ensureVisible` las movería de lado.
Future<void> tapDirect(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Sueldo quincenal (15 y último), renta el 1 y Canva el 3.
Future<void> seed(AppState s) async {
  for (final (name, kind, cat, cents, f, start) in [
    (
      'Sueldo',
      TxnKind.income,
      'Sueldo',
      1500000,
      Frequency.biweekly,
      d(2026, 10, 15),
    ),
    (
      'Renta',
      TxnKind.expense,
      'Vivienda',
      850000,
      Frequency.monthly,
      d(2026, 10, 1),
    ),
    (
      'Canva',
      TxnKind.expense,
      'Suscripciones',
      15000,
      Frequency.monthly,
      d(2026, 10, 3),
    ),
  ]) {
    await s.saveRecurring(
      Recurring(
        name: name,
        kind: kind,
        categoryId: categoryId(s, cat),
        amountCents: cents,
        frequency: f,
        day: start.day,
        startDate: start,
      ),
    );
  }
}

void main() {
  testWidgets('de Inicio a la quincena: palomear y ver lo que llevas', (
    tester,
  ) async {
    final state = await pumpApp(tester, seed: seed);

    // Inicio: la tarjeta de la quincena lleva a Fijos > Quincena.
    final card = textIn(
      SummaryScreen,
      r'Quincena: apartaste $0.00 de $4,325.00',
    );
    expect(card, findsOneWidget);
    await tapAndSettle(tester, card);
    expect(inQuincena('Quincena del 15 oct'), findsOneWidget);
    expect(inQuincena('15 al 30 de octubre'), findsOneWidget);
    expect(inQuincena(r'$4,325.00'), findsOneWidget);
    expect(inQuincena(r'$4,250.00'), findsOneWidget); // la mitad de la renta
    expect(inQuincena(r'Llevas $0 de $150 para el 3 nov'), findsOneWidget);
    await tester.scrollUntilVisible(
      inQuincena(
        r'Tus quincenas empiezan los días 15 y último, como tu fijo '
        '«Sueldo». Palomear solo lleva la cuenta de lo que separaste: no '
        'registra movimientos ni cambia tu disponible. Mantén presionado un '
        'fijo para anotar otro monto.',
      ),
      300,
      scrollable: quincenaList,
    );
    await tester.scrollUntilVisible(
      inQuincena('Para tus fijos esta quincena'),
      -300,
      scrollable: quincenaList,
    );
    expect(find.byTooltip('Nuevo fijo'), findsOneWidget);

    // Palomear Canva.
    await tapAndSettle(tester, inQuincena('Canva'));
    expect(state.setAsides.single.amountCents, 7500);
    expect(inQuincena(r'Llevas $75 de $150 para el 3 nov'), findsOneWidget);
    expect(
      inQuincena(r'Apartado $75.00 · falta 1 por palomear'),
      findsOneWidget,
    );

    // En la siguiente quincena ya lleva la mitad; al palomear, completo.
    await tapDirect(tester, find.byTooltip('Quincena siguiente'));
    expect(inQuincena('Quincena del 31 oct'), findsOneWidget);
    await tapAndSettle(tester, inQuincena('Canva'));
    expect(inQuincena(r'Ya juntaste $150 para el 3 nov'), findsOneWidget);

    // Tocar el título regresa a la actual; despalomear.
    await tapDirect(tester, inQuincena('Quincena del 31 oct'));
    expect(inQuincena('Quincena del 15 oct'), findsOneWidget);
    await tapAndSettle(tester, inQuincena('Canva'));
    expect(state.setAsides.single.quincena, '2026-10-2');

    // La renta del 1 nov, sin la primera mitad: avisa cuánto falta.
    await tapDirect(tester, find.byTooltip('Quincena siguiente'));
    expect(inQuincena(r'Para llegar: $8,500 en esta quincena'), findsOneWidget);

    // Mantener presionado anota otro monto: sugiere lo que falta.
    await tester.longPress(inQuincena('Renta'));
    await tester.pumpAndSettle();
    expect(find.text('¿Cuánto apartaste para «Renta»?'), findsOneWidget);
    final field = find.descendant(
      of: find.byKey(const ValueKey('set-aside-amount')),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(field).controller!.text, '8500');
    await tapAndSettle(tester, find.text('Guardar'));
    final rentaId = state.recurring.firstWhere((r) => r.name == 'Renta').id;
    final rentaMark = state.setAsides.singleWhere(
      (m) => m.recurringId == rentaId,
    );
    expect((rentaMark.quincena, rentaMark.amountCents), ('2026-10-2', 850000));
    expect(inQuincena(r'Ya juntaste $8,500 para el 1 nov'), findsOneWidget);
    expect(inQuincena(r'$8,500.00'), findsOneWidget);

    // Y desde ahí se puede quitar.
    await tester.longPress(inQuincena('Renta'));
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('Quitar'));
    expect(state.setAsides.where((m) => m.recurringId == rentaId), isEmpty);
    expect(inQuincena(r'Para llegar: $8,500 en esta quincena'), findsOneWidget);
  });

  testWidgets('sin gastos fijos invita a agregarlos', (tester) async {
    await pumpApp(tester);
    await tapAndSettle(tester, navItem('Fijos'));
    await tapAndSettle(tester, find.widgetWithText(Tab, 'Quincena'));
    expect(inQuincena('Nada que apartar en esta quincena'), findsOneWidget);
    expect(textIn(SummaryScreen, 'Quincena: apartaste'), findsNothing);
  });
}

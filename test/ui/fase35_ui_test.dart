import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/ui/screens/calendar_screen.dart';
import 'package:cuentas_claras/ui/screens/card_screen.dart';
import 'package:cuentas_claras/ui/screens/summary_screen.dart';
import 'package:cuentas_claras/ui/sheets/payday_sheet.dart';
import 'package:cuentas_claras/ui/sheets/recurring_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Finder inCalendar(String text) => textIn(CalendarScreen, text);
Finder day(int y, int m, int d) =>
    find.byKey(ValueKey('day-$y-$m-${d.toString().padLeft(2, '0')}'));

Future<void> _seed(AppState s) async {
  await s.registerPayday(cents: 1000000, date: d(2026, 10, 15));
  for (final (name, cents, date) in [
    ('Netflix', 21900, d(2026, 10, 21)),
    ('Renta', 500000, d(2026, 10, 28)),
  ]) {
    await s.saveRecurring(
      Recurring(
        name: name,
        kind: TxnKind.expense,
        categoryId: categoryId(s, 'Streaming'),
        amountCents: cents,
        frequency: Frequency.monthly,
        day: date.day,
        startDate: date,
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
}

Future<void> _open(WidgetTester tester) async {
  await openTab(tester, 'Inicio');
  await tapAndSettle(tester, find.byKey(const ValueKey('home-calendar')));
}

/// Fase 35 (CLAUDE.md §5ae): calendario de pagos.
void main() {
  testWidgets('dice con cuánto llega y explica cada día', (tester) async {
    await pumpApp(tester, seed: _seed);
    await _open(tester);
    expect(inCalendar('Llegas a tu próximo cobro con'), findsOneWidget);
    expect(inCalendar(r'$4,781'), findsOneWidget);
    expect(inCalendar(r'Por pagar: $5,219'), findsOneWidget);
    // Empieza en hoy.
    expect(inCalendar('Hoy'), findsOneWidget);
    expect(inCalendar(r'Te quedan $10,000'), findsOneWidget);
    expect(inCalendar('Lo de hoy ya se registró.'), findsOneWidget);

    await tapAndSettle(tester, day(2026, 10, 21));
    expect(inCalendar('Mié 21 oct'), findsOneWidget);
    expect(inCalendar(r'Te quedarían $9,781'), findsOneWidget);
    expect(inCalendar('Netflix'), findsOneWidget);

    await tapAndSettle(tester, day(2026, 10, 30));
    expect(inCalendar('Próximo cobro'), findsOneWidget);
    expect(find.byKey(const ValueKey('calendar-left')), findsNothing);

    // Un día que ya pasó no se abre; las semanas anteriores ni salen.
    await tester.tap(day(2026, 10, 18), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(inCalendar('Vie 30 oct'), findsOneWidget);
    expect(day(2026, 10, 17), findsNothing);
  });

  testWidgets('la semana empieza en domingo, como el selector de fecha', (
    tester,
  ) async {
    await pumpApp(tester, seed: _seed);
    await _open(tester);
    // 18 oct 2026 = domingo; 24 = sábado.
    final sunday = tester.getCenter(day(2026, 10, 18));
    final saturday = tester.getCenter(day(2026, 10, 24));
    expect(sunday.dy, saturday.dy);
    expect(sunday.dx, lessThan(saturday.dx));
    expect(
      tester.getCenter(day(2026, 10, 25)).dx,
      moreOrLessEquals(sunday.dx, epsilon: 0.5),
    );
  });

  testWidgets('el círculo registra el pago y lo quita del calendario', (
    tester,
  ) async {
    final state = await pumpApp(tester, seed: _seed);
    await _open(tester);
    await tapAndSettle(tester, day(2026, 10, 21));
    await tapAndSettle(tester, inCalendar('Netflix'));
    await tapAndSettle(tester, find.text('Sí, ya lo pagué'));
    expect(state.txns.where((t) => t.note == 'Netflix'), hasLength(1));
    expect(inCalendar('Nada por pagar este día.'), findsOneWidget);
    // Llega igual: solo se adelantó.
    expect(inCalendar(r'$4,781'), findsOneWidget);
  });

  testWidgets('otros meses: el siguiente pago abre su fijo y la tarjeta, su '
      'pantalla', (tester) async {
    await pumpApp(tester, seed: _seed);
    await _open(tester);
    expect(
      tester
          .widget<IconButton>(
            find
                .ancestor(
                  of: find.byIcon(Icons.chevron_left_rounded),
                  matching: find.byType(IconButton),
                )
                .last,
          )
          .onPressed,
      isNull,
      reason: 'no hay nada que ver antes de este mes',
    );
    await tapAndSettle(tester, find.byTooltip('Mes siguiente').last);
    expect(inCalendar('noviembre 2026'), findsOneWidget);
    await tapAndSettle(tester, day(2026, 11, 21));
    await tapAndSettle(tester, inCalendar('Netflix'));
    expect(find.byType(RecurringEditorSheet), findsOneWidget);
    Navigator.of(tester.element(find.byType(RecurringEditorSheet))).pop();
    await tester.pumpAndSettle();

    await tapAndSettle(tester, day(2026, 11, 3));
    await tapAndSettle(tester, inCalendar('Límite para pagar BBVA Azul'));
    expect(find.byType(CardScreen), findsOneWidget);
  });

  testWidgets('si no alcanza lo dice en rojo con lo que falta', (tester) async {
    await pumpApp(
      tester,
      seed: (s) async {
        await _seed(s);
        await s.saveTxn(
          txn(s, date: s.today, cents: 600000, category: 'Despensa'),
        );
      },
    );
    await _open(tester);
    expect(
      inCalendar('Antes de tu próximo cobro te faltarían'),
      findsOneWidget,
    );
    expect(inCalendar(r'$1,219'), findsOneWidget);
    await tapAndSettle(tester, day(2026, 10, 28));
    expect(inCalendar(r'Te faltarían $1,219'), findsOneWidget);
  });

  testWidgets('sin cobros pide registrar el último; Inicio lo ofrece aunque no '
      'haya pagos', (tester) async {
    await pumpApp(tester);
    expect(
      textIn(SummaryScreen, 'Nada por pagar en los próximos 30 días.'),
      findsOneWidget,
    );
    await _open(tester);
    expect(inCalendar('Nada por pagar este mes'), findsOneWidget);
    await tapAndSettle(tester, inCalendar('Me pagaron'));
    expect(find.byType(PaydaySheet), findsOneWidget);
  });

  testWidgets('con letra grande y teléfono angosto nada se desborda', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester, seed: _seed);
    tester.view.physicalSize = const Size(990, 2145);
    await tester.pumpAndSettle();
    // Que no lo tape el botón "+ Gasto".
    await tester.drag(verticalList, const Offset(0, -500));
    await tapAndSettle(tester, find.byKey(const ValueKey('home-calendar')));
    await tapAndSettle(tester, day(2026, 10, 28));
    await tapAndSettle(tester, find.byTooltip('Mes siguiente').last);
    await tapAndSettle(tester, day(2026, 11, 12));
    expect(tester.takeException(), isNull);
  });
}

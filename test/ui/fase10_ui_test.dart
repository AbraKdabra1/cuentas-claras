import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/ui/screens/settings_screen.dart';
import 'package:cuentas_claras/ui/screens/summary_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Finder inSummary(String text) => textIn(SummaryScreen, text);
Finder inSettings(String text) => textIn(SettingsScreen, text);

/// Sueldo quincenal de $15,000, renta de $8,500 y Canva de $150.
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
  testWidgets('Inicio: hoy puedes gastar, y cuánto queda tras un gasto', (
    tester,
  ) async {
    final state = await pumpApp(tester, seed: seed);
    // ($15,000 − $4,325) ÷ 12 días = $889.
    expect(inSummary('Hoy puedes gastar'), findsOneWidget);
    expect(inSummary(r'$889'), findsOneWidget);
    expect(inSummary('Quedan 12 días de quincena.'), findsOneWidget);

    await tester.runAsync(
      () => state.saveTxn(
        txn(state, date: state.today, cents: 12000, category: 'Comida fuera'),
      ),
    );
    await tester.pumpAndSettle();
    expect(inSummary('Hoy te quedan'), findsOneWidget);
    expect(inSummary(r'$769'), findsOneWidget);
    expect(
      inSummary(r'Gastaste $120 de $889 · quedan 12 días de quincena.'),
      findsOneWidget,
    );

    await tester.runAsync(
      () => state.saveTxn(
        txn(state, date: state.today, cents: 100000, category: 'Regalos'),
      ),
    );
    await tester.pumpAndSettle();
    // $120 + $1,000 = $1,120 contra $889.
    expect(inSummary('Hoy te pasaste por'), findsOneWidget);
    expect(inSummary(r'$231'), findsOneWidget);
  });

  testWidgets('Ajustes: avisos y respaldo automático', (tester) async {
    final state = await pumpApp(tester);
    await tapAndSettle(tester, navItem('Ajustes'));
    expect(inSettings('Día de quincena'), findsOneWidget);
    expect(inSettings('Un día antes de cada pago'), findsOneWidget);

    await tapAndSettle(tester, inSettings('Día de quincena'));
    expect(state.remindQuincena, isFalse);
    // Al encenderlo pide el permiso; sin permiso, explica qué hacer.
    await tapAndSettle(tester, inSettings('Día de quincena'));
    expect(state.remindQuincena, isTrue);
    expect(
      find.text(
        'Activa las notificaciones de Cuentas Claras en los ajustes del '
        'teléfono.',
      ),
      findsOneWidget,
    );

    await tester.scrollUntilVisible(
      inSettings('Respaldo automático semanal'),
      300,
    );
    expect(
      inSettings(
        'En Descargas/Cuentas Claras (se queda en el teléfono). Aún no se '
        'guarda ninguno.',
      ),
      findsOneWidget,
    );
    await tapAndSettle(tester, inSettings('Respaldo automático semanal'));
    expect(state.autoBackupEnabled, isFalse);
    expect(inSettings('Apagado.'), findsOneWidget);
  });
}

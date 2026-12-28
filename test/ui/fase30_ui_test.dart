import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/ui/screens/goal_screen.dart';
import 'package:cuentas_claras/ui/screens/savings_screen.dart';
import 'package:cuentas_claras/ui/sheets/goal_editor.dart';
import 'package:cuentas_claras/ui/sheets/recurring_editor.dart';
import 'package:cuentas_claras/ui/sheets/transfer_sheet.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

Finder inSavings(String text) => textIn(SavingsScreen, text);
Finder inGoal(String text) => textIn(GoalScreen, text);
Finder inEditor(String text) => textIn(GoalEditorSheet, text);
Finder inSheet(String text) => textIn(TxnEditorSheet, text);

Future<void> seedGoal(AppState s) => s.saveGoal(
  Goal(
    name: 'Viaje',
    targetCents: 2000000,
    targetDate: d(2026, 12, 31),
    openingCents: 800000,
    createdAt: s.clock(),
  ),
);

/// Ahorros, desde la pestaña Dinero.
Future<void> openSavings(WidgetTester tester) async {
  await openTab(tester, 'Dinero');
  final row = find.text('Metas, apartados y retiros');
  if (row.evaluate().isEmpty) await scrollDown(tester, row, 200);
  await tapAndSettle(tester, row);
}

/// Fase 30 (CLAUDE.md §5aa): metas de ahorro con nombre y fecha.
void main() {
  testWidgets('crear una meta y ver cuánto apartar', (tester) async {
    final state = await pumpApp(tester);
    await openSavings(tester);
    expect(inSavings('Tus metas'), findsOneWidget);
    await tapAndSettle(tester, inSavings('Nueva meta'));

    // Sin nombre ni monto no guarda.
    await tapAndSettle(tester, inEditor('Guardar meta'));
    expect(inEditor('Escribe para qué es'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('goal-name')), 'Viaje');
    await tester.enterText(find.byKey(const ValueKey('goal-target')), '20,000');
    await tester.enterText(find.byKey(const ValueKey('goal-opening')), '8000');
    // La fecha: propone dentro de seis meses.
    await tapAndSettle(tester, find.byKey(const ValueKey('goal-date')));
    await tapAndSettle(tester, find.text('ACEPTAR'));
    expect(inEditor('19 de abril de 2027'), findsOneWidget);
    // 15 oct a 15 abr: 13 quincenas.
    expect(
      inEditor(r'Aparta $924 por quincena para tenerlo el 19 abr 2027.'),
      findsOneWidget,
    );
    await tapAndSettle(tester, inEditor('Guardar meta'));

    final g = state.goals.single;
    expect(
      (g.name, g.targetCents, g.openingCents, g.targetDate),
      ('Viaje', 2000000, 800000, d(2027, 4, 19)),
    );
    expect(inSavings('40 %'), findsOneWidget);
    expect(inSavings(r'$8,000 de $20,000'), findsOneWidget);
  });

  testWidgets('apartar, retirar, dejarlo fijo y terminarla', (tester) async {
    final state = await pumpApp(tester, seed: seedGoal);
    await openSavings(tester);
    await tapAndSettle(tester, inSavings('Viaje'));
    expect(inGoal(r'de $20,000 para el 31 de diciembre'), findsOneWidget);
    expect(
      inGoal(r'Aparta $2,000 por quincena para tenerlo el 31 dic.'),
      findsOneWidget,
    );

    // Apartar trae el monto sugerido, la categoría y la meta: solo Guardar.
    await tapAndSettle(tester, inGoal('Apartar'));
    expect(captureKind(tester), TxnKind.saving);
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(amountField),
              matching: find.byType(TextField),
            ),
          )
          .controller!
          .text,
      '2000',
    );
    await tapAndSettle(tester, inSheet('Guardar'));
    expect(find.text(r'«Viaje»: llevas $10,000 de $20,000'), findsOneWidget);
    expect(state.txns.single.goalId, state.goals.single.id);

    // Retirar.
    await tapAndSettle(tester, inGoal('Retirar'));
    expect(inSheet('De la meta (opcional)'), findsOneWidget);
    await tester.enterText(find.byKey(amountField), '500');
    await tapAndSettle(tester, inSheet('Guardar'));
    expect(state.goalStatusOf(state.goals.single).savedCents, 950000);

    // Que se aparte solo.
    expect(inGoal(r'+$2,000'), findsOneWidget);
    expect(inGoal(r'-$500'), findsOneWidget);
    await tapAndSettle(tester, inGoal('Apartar en automático'));
    final editor = find.byType(RecurringEditorSheet);
    expect(editor, findsOneWidget);
    await tapAndSettle(
      tester,
      find.descendant(of: editor, matching: find.text('Guardar fijo')),
    );
    final r = state.recurring.single;
    expect(
      (r.frequency, r.startDate, r.goalId, r.amountCents),
      (Frequency.biweekly, d(2026, 10, 31), state.goals.single.id, 210000),
    );
    expect(
      inGoal('Vas bien: con tu apartado fijo lo tendrás el 31 dic.'),
      findsOneWidget,
    );
    expect(inGoal(r'Apartado fijo de $2,100'), findsOneWidget);

    // Terminarla pausa el fijo y pasa a las terminadas. (Primero se va el
    // aviso "Fijo creado", que queda encima del botón.)
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    await tapAndSettle(tester, inGoal('Terminar meta'));
    await tapAndSettle(tester, find.text('Terminar'));
    expect(state.recurring.single.active, isFalse);
    expect(inGoal('Reabrir meta'), findsOneWidget);
    await goBack(tester);
    expect(inSavings('Metas terminadas (1)'), findsOneWidget);
  });

  testWidgets('la captura solo pregunta la meta en ahorro', (tester) async {
    final state = await pumpApp(tester, seed: seedGoal);
    await openCapture(tester);
    expect(find.byKey(const ValueKey('txn-goal')), findsNothing);
    await tapAndSettle(tester, inSheet('Ahorro').first);
    await tester.enterText(find.byKey(amountField), '300');
    await tapAndSettle(tester, find.byKey(const ValueKey('txn-goal')));
    await tapAndSettle(tester, find.text('Viaje').last);
    await tapAndSettle(tester, inSheet('Guardar'));
    final t = state.txns.single;
    expect((t.kind, t.goalId), (TxnKind.saving, state.goals.single.id));

    // Al editarlo se puede quitar de la meta.
    await openTab(tester, 'Movimientos');
    await tapAndSettle(tester, find.text('Apartado · Viaje'));
    await tapAndSettle(tester, find.byKey(const ValueKey('txn-goal')));
    await tapAndSettle(tester, find.text('Ninguna').last);
    await tapAndSettle(tester, inSheet('Guardar cambios'));
    expect(state.txns.single.goalId, isNull);
  });

  testWidgets('editar y eliminar la meta conserva lo apartado', (tester) async {
    final state = await pumpApp(
      tester,
      seed: (s) async {
        await seedGoal(s);
        await s.saveTxn(
          txn(
            s,
            date: s.today,
            cents: 100000,
            category: 'Ahorro',
            kind: TxnKind.saving,
          ).copyWith(goalId: () => s.goals.single.id),
        );
      },
    );
    await openSavings(tester);
    await tapAndSettle(tester, inSavings('Viaje'));
    await tapAndSettle(tester, find.byTooltip('Editar meta'));
    await tapAndSettle(tester, find.byTooltip('Quitar la fecha'));
    await tapAndSettle(tester, inEditor('Guardar cambios'));
    expect(state.goals.single.targetDate, isNull);
    expect(inGoal(r'Te faltan $11,000.'), findsOneWidget);

    await tapAndSettle(tester, find.byTooltip('Editar meta'));
    await tapAndSettle(tester, inEditor('Eliminar'));
    await tapAndSettle(
      tester,
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Eliminar'),
      ),
    );
    expect(state.goals, isEmpty);
    expect(state.savedBalance, 100000);
    // Regresa a Ahorros.
    expect(find.byType(GoalScreen), findsNothing);
    expect(find.byType(SavingsScreen), findsOneWidget);
  });

  testWidgets('transferir a ahorro puede ser para una meta', (tester) async {
    final state = await pumpApp(
      tester,
      seed: (s) async {
        await seedGoal(s);
        for (final (name, type) in [
          ('BBVA', AccountType.debit),
          ('Efectivo', AccountType.cash),
          ('Caja', AccountType.savings),
        ]) {
          await s.saveAccount(
            Account(
              name: name,
              type: type,
              openingCents: 500000,
              openingDate: s.today,
            ),
          );
        }
      },
    );
    await openTab(tester, 'Dinero');
    await tapAndSettle(tester, find.text('Transferir'));
    final goalField = find.byKey(const ValueKey('transfer-goal'));
    expect(goalField, findsOneWidget); // de BBVA a Caja: es apartar
    await tester.enterText(
      find.byKey(const ValueKey('transfer-amount')),
      '400',
    );
    await tapAndSettle(tester, goalField);
    await tapAndSettle(tester, find.text('Viaje').last);
    await tapAndSettle(
      tester,
      find.descendant(
        of: find.byType(TransferSheet),
        matching: find.widgetWithText(FilledButton, 'Transferir'),
      ),
    );
    expect(state.goalStatusOf(state.goals.single).savedCents, 840000);
  });

  testWidgets('con letra grande y teléfono angosto no se desborda', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(
      tester,
      seed: (s) => s.saveGoal(
        Goal(
          name: 'Enganche de la casa de mis papás en',
          targetCents: 1234567890,
          targetDate: d(2030, 12, 31),
          openingCents: 123456789,
          createdAt: s.clock(),
        ),
      ),
    );
    tester.view.physicalSize = const Size(990, 2145);
    await openSavings(tester);
    await tapAndSettle(tester, find.textContaining('Enganche'));
    await tapAndSettle(tester, find.byTooltip('Editar meta'));
    expect(tester.takeException(), isNull);
  });
}

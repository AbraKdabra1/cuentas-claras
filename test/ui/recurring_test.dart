import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/ui/screens/recurring_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

const nameField = ValueKey('recurring-name');
const recAmountField = ValueKey('recurring-amount');

Finder inFijos(String text) => textIn(RecurringScreen, text);

void main() {
  testWidgets('el editor de fijos cabe en el teléfono, también con teclado', (
    tester,
  ) async {
    await pumpApp(tester);
    await openMore(tester, 'Fijos');
    expect(inFijos('Aún no tienes fijos'), findsOneWidget);

    await tapAndSettle(tester, find.byType(FloatingActionButton));
    expect(find.text('Nuevo fijo'), findsOneWidget);
    await tapAndSettle(tester, find.text('Ingreso'));
    expect(find.text('Cobro manual'), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 2.75);
    await tester.pumpAndSettle();
    expect(find.text('Guardar fijo'), findsOneWidget);
  });

  testWidgets('crear, ver próximo pago, pausar y borrar un fijo', (
    tester,
  ) async {
    final state = await pumpApp(tester);
    await openMore(tester, 'Fijos');
    await tapAndSettle(tester, find.byType(FloatingActionButton));

    // Validación.
    await tapAndSettle(tester, find.text('Guardar fijo'));
    expect(find.text('Escribe un nombre'), findsOneWidget);
    expect(find.text('Escribe el monto'), findsOneWidget);
    expect(find.text('Elige una categoría'), findsOneWidget);

    // Ingreso quincenal desde hoy (19 oct): días 4 y 19. Quincenal se
    // vuelve cobro manual solo; aquí se apaga para que se registre solo.
    await tester.enterText(find.byKey(nameField), 'Sueldo');
    await tapAndSettle(tester, find.text('Ingreso'));
    await tester.enterText(find.byKey(recAmountField), '12,500');
    await tapAndSettle(tester, find.widgetWithText(ChoiceChip, 'Sueldo'));
    await tapAndSettle(tester, find.text('Mensual'));
    await tapAndSettle(tester, find.text('Quincenal').last);
    expect(
      find.text(
        'Quincenal · días 4 y 19. Es cuando sueles cobrar: ese día la app te '
        'pregunta si ya te pagaron.',
      ),
      findsOneWidget,
    );
    await tapAndSettle(tester, find.text('Cobro manual'));
    expect(
      find.text('Quincenal · días 4 y 19. Hoy se registra el primer pago.'),
      findsOneWidget,
    );
    await tapAndSettle(tester, find.text('Guardar fijo'));

    expect(
      find.text('Fijo creado y registrado su primer pago.'),
      findsOneWidget,
    );
    final r = state.recurring.single;
    expect(r.frequency, Frequency.biweekly);
    expect(r.kind, TxnKind.income);
    expect(state.txns.single.amountCents, 1250000);
    expect(state.txns.single.recurringId, r.id);

    // Lista: totales mensuales y próximo pago.
    expect(inFijos('Ingresos fijos'), findsNWidgets(2)); // total y grupo
    expect(inFijos(r'$25,000.00'), findsNWidgets(2)); // ingresos y restante
    expect(
      find.descendant(
        of: find.byType(RecurringScreen),
        matching: find.textContaining('Próximo: mié 4 nov'),
      ),
      findsOneWidget,
    );

    // Pausar desde el editor.
    await tapAndSettle(tester, inFijos('Sueldo'));
    expect(find.text('Editar fijo'), findsOneWidget);
    await tapAndSettle(tester, find.text('Activo'));
    await tapAndSettle(tester, find.text('Guardar cambios'));
    expect(find.text('Fijo en pausa'), findsOneWidget);
    expect(state.recurring.single.active, isFalse);
    expect(
      find.descendant(
        of: find.byType(RecurringScreen),
        matching: find.textContaining('En pausa'),
      ),
      findsOneWidget,
    );
    expect(inFijos(r'$0.00'), findsNWidgets(3), reason: 'pausado no suma');

    // Borrar conservando su movimiento.
    await tapAndSettle(tester, inFijos('Sueldo'));
    await tapAndSettle(tester, find.text('Eliminar'));
    expect(find.text('¿Eliminar «Sueldo»?'), findsOneWidget);
    expect(
      find.text('Borrar también su movimiento registrado'),
      findsOneWidget,
    );
    await tapAndSettle(tester, textIn(AlertDialog, 'Eliminar'));
    expect(state.recurring, isEmpty);
    expect(state.txns, hasLength(1));
    expect(state.txns.single.recurringId, isNull);
    expect(
      find.text('Fijo eliminado; su movimiento se conserva'),
      findsOneWidget,
    );
    expect(inFijos('Aún no tienes fijos'), findsOneWidget);
  });

  testWidgets('borrar un fijo y sus movimientos', (tester) async {
    final state = await pumpApp(
      tester,
      seed: (s) => s.saveRecurring(
        Recurring(
          name: 'Renta',
          kind: TxnKind.expense,
          categoryId: categoryId(s, 'Vivienda'),
          amountCents: 850000,
          frequency: Frequency.monthly,
          day: 15,
          startDate: d(2026, 8, 15),
        ),
      ),
    );
    expect(state.txns, hasLength(3));
    await openMore(tester, 'Fijos');
    expect(inFijos(r'$8,500.00'), findsWidgets);

    await tapAndSettle(tester, inFijos('Renta'));
    await tapAndSettle(tester, find.text('Eliminar'));
    await tapAndSettle(
      tester,
      find.text('Borrar también sus 3 movimientos registrados'),
    );
    await tapAndSettle(tester, textIn(AlertDialog, 'Eliminar'));
    expect(state.recurring, isEmpty);
    expect(state.txns, isEmpty);
    expect(find.text('Fijo y sus 3 movimientos eliminados'), findsOneWidget);
  });

  testWidgets('al volver a primer plano se registran los fijos vencidos', (
    tester,
  ) async {
    var now = DateTime(2026, 10, 19, 22);
    final state = await pumpApp(
      tester,
      clock: () => now,
      seed: (s) => s.saveRecurring(
        Recurring(
          name: 'Netflix',
          kind: TxnKind.expense,
          categoryId: categoryId(s, 'Suscripciones'),
          amountCents: 21900,
          frequency: Frequency.monthly,
          day: 20,
          startDate: d(2026, 10, 20),
        ),
      ),
    );
    expect(state.txns, isEmpty);

    // La app se queda en segundo plano y se vuelve a abrir al día siguiente.
    now = DateTime(2026, 10, 20, 8);
    sendToBackgroundAndBack(tester);
    await tester.pumpAndSettle();
    expect(state.txns.single.date, d(2026, 10, 20));
    expect(state.txns.single.note, 'Netflix');
  });
}

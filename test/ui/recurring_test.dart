import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/ui/screens/recurring_screen.dart';
import 'package:cuentas_claras/ui/widgets/form_fields.dart';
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
    await openTab(tester, 'Fijos');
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
    await openTab(tester, 'Fijos');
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
    await tapAndSettle(tester, find.widgetWithText(CategoryTile, 'Sueldo'));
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

    // Lista en su banda y, en la banda plegada del mes, los totales.
    expect(inFijos('Ingresos fijos'), findsOneWidget); // la banda
    expect(inFijos('Para variables'), findsNothing, reason: 'plegada');
    await scrollDown(tester, inFijos('Cada mes (equivalente)'), 300);
    await expandSection(tester, 'Cada mes (equivalente)');
    expect(state.isCollapsed(Sections.fixedMonthly), isFalse);
    expect(inFijos('Ingresos fijos'), findsNWidgets(2)); // total y banda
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

  testWidgets('la quincena muestra la parte de cada fijo y se palomea', (
    tester,
  ) async {
    final state = await pumpApp(
      tester,
      seed: (s) async {
        for (final (name, cat, cents, day) in [
          ('Renta', 'Renta', 850000, 1),
          ('Canva', 'Streaming', 15000, 3),
        ]) {
          await s.saveRecurring(
            Recurring(
              name: name,
              kind: TxnKind.expense,
              categoryId: categoryId(s, cat),
              amountCents: cents,
              frequency: Frequency.monthly,
              day: day,
              startDate: d(2026, 10, day),
            ),
          );
        }
      },
    );
    await openTab(tester, 'Fijos');
    // La mitad de la renta y de Canva.
    expect(inFijos('Quincena del 15 oct'), findsOneWidget);
    expect(inFijos(r'Apartaste $0 de $4,325'), findsOneWidget);

    // Por próximo pago: la renta (1 nov) y luego Canva (3 nov).
    await tapAndSettle(tester, find.byType(Checkbox).last);
    expect(inFijos(r'Apartaste $75 de $4,325'), findsOneWidget);
    expect(state.setAsides.single.amountCents, 7500);

    // La banda se pliega y se vuelve a desplegar.
    await tapAndSettle(tester, inFijos('Quincena del 15 oct'));
    expect(find.byType(Checkbox), findsNothing);
    await tapAndSettle(tester, inFijos('Quincena del 15 oct'));
    expect(find.byType(Checkbox), findsNWidgets(2));
  });

  testWidgets('borrar un fijo y sus movimientos', (tester) async {
    final state = await pumpApp(
      tester,
      seed: (s) => s.saveRecurring(
        Recurring(
          name: 'Renta',
          kind: TxnKind.expense,
          categoryId: categoryId(s, 'Renta'),
          amountCents: 850000,
          frequency: Frequency.monthly,
          day: 15,
          startDate: d(2026, 8, 15),
        ),
      ),
    );
    expect(state.txns, hasLength(3));
    await openTab(tester, 'Fijos');
    expect(inFijos(r'$8,500.00'), findsWidgets);

    // La renta sale en la quincena (palomita) y en Gastos fijos (editor).
    expect(inFijos('Renta'), findsNWidgets(2));
    await tapAndSettle(tester, inFijos('Renta').last);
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
          categoryId: categoryId(s, 'Streaming'),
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

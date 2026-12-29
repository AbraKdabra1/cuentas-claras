import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';
import '../support/test_state.dart';

void main() {
  testWidgets('arranca en teléfono, recorre las pestañas y Ajustes y abre la '
      'captura sin desbordes', (tester) async {
    await pumpApp(tester);
    // Ajustes se abre con el engrane de Inicio (§5m).
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    for (final tab in [
      'Movimientos',
      'Fijos',
      'Dinero',
      'Análisis',
      'Ajustes',
      'Inicio',
    ]) {
      await openTab(tester, tab);
    }

    // A la vista: monto, categorías y Guardar; lo demás, plegado.
    await openCapture(tester);
    expect(find.byKey(amountField), findsOneWidget);
    expect(captureKind(tester), TxnKind.expense);
    expect(find.text('Variable'), findsOneWidget);
    expect(find.text('Fijo'), findsNothing);
    // Fecha y concepto, en una cinta a la vista (§5aj).
    for (final option in ['Hoy', 'Ayer', 'Otra fecha', 'Concepto']) {
      expect(find.text(option), findsOneWidget);
    }
    expect(find.byKey(noteField), findsNothing);

    // Opciones de Fijo, ingreso y con el teclado abierto.
    await openMoreOptions(tester);
    await tapAndSettle(tester, find.text('Fijo'));
    expect(find.text('Repetir automáticamente'), findsOneWidget);
    expect(find.text('Frecuencia'), findsOneWidget);
    await tapAndSettle(tester, find.text('Ingreso'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 2.75);
    await tester.pumpAndSettle();
    expect(find.text('Guardar'), findsOneWidget);
  });

  testWidgets('valida monto y categoría antes de guardar', (tester) async {
    final state = await pumpApp(tester);
    await openCapture(tester);

    await tapAndSettle(tester, find.text('Guardar'));
    expect(find.text('Escribe el monto'), findsOneWidget);
    expect(find.text('Elige una categoría'), findsOneWidget);

    await tester.enterText(find.byKey(amountField), '12,3,4');
    await tapAndSettle(tester, find.text('Guardar'));
    expect(find.text('Monto no válido'), findsOneWidget);
    expect(state.txns, isEmpty);
  });

  testWidgets('deslizar a los lados cambia de pestaña', (tester) async {
    await pumpApp(tester);
    final bar = find.byType(NavigationBar);
    int selected() => tester.widget<NavigationBar>(bar).selectedIndex;

    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1500);
    await tester.pumpAndSettle();
    expect(selected(), 1);
    expect(find.text('Sin movimientos en octubre 2026'), findsOneWidget);

    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1500);
    await tester.pumpAndSettle();
    expect(selected(), 2);
    expect(find.text('Agregar cuenta'), findsOneWidget);

    await tester.fling(find.byType(PageView), const Offset(300, 0), 1500);
    await tester.pumpAndSettle();
    expect(selected(), 1);
  });

  testWidgets('registrar, editar, borrar manteniendo presionado y deshacer', (
    tester,
  ) async {
    final state = await pumpApp(tester);
    await tapAndSettle(tester, navItem('Movimientos'));
    expect(find.text('Sin movimientos en octubre 2026'), findsOneWidget);

    await openCapture(tester);
    await tester.enterText(find.byKey(amountField), '1,234.5');
    await tapAndSettle(tester, find.text('Comida'));
    await tapAndSettle(tester, find.text('Restaurantes'));
    await openNote(tester);
    await tester.enterText(find.byKey(noteField), 'Tacos');
    await tapAndSettle(tester, find.text('Guardar'));

    expect(state.txns, hasLength(1));
    expect(state.txns.single.amountCents, 123450);
    expect(state.txns.single.nature, Nature.variable);
    expect(state.txns.single.date, d(2026, 10, 19));
    expect(find.text('Gasto registrado'), findsOneWidget);
    expect(find.text('Hoy'), findsOneWidget);
    expect(find.text('Tacos'), findsOneWidget);
    expect(find.text(r'-$1,234.50'), findsWidgets);

    // Editar: tocar abre la hoja con los datos.
    await tapAndSettle(tester, find.text('Tacos'));
    expect(find.text('1234.50'), findsOneWidget);
    await tester.enterText(find.byKey(amountField), '200');
    await tapAndSettle(tester, find.text('Ayer'));
    await tapAndSettle(tester, find.text('Guardar cambios'));
    expect(state.txns.single.amountCents, 20000);
    expect(state.txns.single.date, d(2026, 10, 18));
    expect(find.text(r'-$200'), findsWidgets);

    // Borrar manteniendo presionado y deshacer.
    final id = state.txns.single.id;
    await tester.longPress(find.text('Tacos'));
    await tester.pumpAndSettle();
    expect(find.text('Tacos'), findsNothing);
    expect(state.txns, isEmpty);
    await tapAndSettle(tester, find.text('Deshacer'));
    expect(find.text('Tacos'), findsOneWidget);
    expect(state.txns.single.id, id);

    // Borrar desde la hoja de edición.
    await tapAndSettle(tester, find.text('Tacos'));
    await tapAndSettle(tester, find.text('Eliminar'));
    expect(state.txns, isEmpty);
    expect(find.text('Movimiento eliminado'), findsOneWidget);
  });

  testWidgets('un fijo nuevo desde la captura se repite solo', (tester) async {
    final state = await pumpApp(tester);
    await openCapture(tester);
    await tester.enterText(find.byKey(amountField), '8500');
    await tapAndSettle(tester, find.text('Hogar'));
    await tapAndSettle(tester, find.text('Renta'));
    await openMoreOptions(tester);
    await tapAndSettle(tester, find.text('Fijo'));
    expect(
      find.textContaining('Hoy se registra el primer pago'),
      findsOneWidget,
    );
    await tapAndSettle(tester, find.text('Guardar'));

    expect(
      find.text('Fijo creado y registrado su primer pago.'),
      findsOneWidget,
    );
    expect(state.recurring.single.frequency, Frequency.monthly);
    expect(state.recurring.single.name, 'Renta');
    expect(state.txns.single.recurringId, state.recurring.single.id);
    expect(state.txns.single.nature, Nature.fixed);
  });

  testWidgets(
    'filtra por tipo y categoría, busca sin acentos y cambia de mes',
    (tester) async {
      final state = await pumpApp(
        tester,
        seed: (s) async {
          await s.saveTxn(
            txn(
              s,
              date: d(2026, 10, 15),
              cents: 2000000,
              category: 'Sueldo',
              kind: TxnKind.income,
              note: 'Quincena',
            ),
          );
          await s.saveTxn(
            txn(
              s,
              date: d(2026, 10, 18),
              cents: 4500,
              category: 'Restaurantes',
              note: 'Café de olla',
            ),
          );
          await s.saveTxn(
            txn(
              s,
              date: d(2026, 10, 19),
              cents: 85000,
              category: 'Transporte público',
              note: 'Gasolina',
            ),
          );
          await s.saveTxn(
            txn(
              s,
              date: d(2026, 9, 30),
              cents: 9900,
              category: 'Restaurantes',
              note: 'Septiembre',
            ),
          );
        },
      );
      await tapAndSettle(tester, navItem('Movimientos'));
      expect(find.text('Quincena'), findsOneWidget);
      expect(find.text('Café de olla'), findsOneWidget);
      expect(find.text('Gasolina'), findsOneWidget);
      expect(find.text('Septiembre'), findsNothing);
      expect(find.text('Hoy'), findsOneWidget);
      expect(find.text('Ayer'), findsOneWidget);
      expect(find.text('Jue 15 oct'), findsOneWidget);

      // Por tipo.
      await tapAndSettle(tester, kindFilter(TxnKind.income));
      expect(find.text('Quincena'), findsOneWidget);
      expect(find.text('Gasolina'), findsNothing);
      await tapAndSettle(tester, kindFilter(TxnKind.income));

      // Por categoría.
      await tapAndSettle(tester, find.byTooltip('Filtrar por categoría'));
      // La lista trae cada grupo con sus subcategorías: hay que bajar.
      final transport = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Transporte público'),
      );
      await scrollDown(
        tester,
        transport,
        200,
        scrollable: find
            .ancestor(
              of: find.text('Todas las categorías'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tapAndSettle(tester, transport);
      expect(state.filter.categoryId, categoryId(state, 'Transporte público'));
      expect(find.text('Gasolina'), findsOneWidget);
      expect(find.text('Café de olla'), findsNothing);
      // Una categoría de gastos deja solo Salió (sin "Entró $0", §5w); al
      // quitarla con su x vuelve todo.
      expect(kindFilter(TxnKind.expense), findsOneWidget);
      expect(kindFilter(TxnKind.income), findsNothing);
      await tapAndSettle(tester, find.byTooltip('Quitar filtro'));
      expect(state.filter.categoryId, isNull);
      expect(kindFilter(TxnKind.income), findsOneWidget);
      expect(find.text('Quincena'), findsOneWidget);

      // Búsqueda sin acentos.
      await tapAndSettle(tester, find.byTooltip('Buscar'));
      await tester.enterText(
        find.byKey(const ValueKey('movements-search')),
        'CAFE',
      );
      await tester.pumpAndSettle();
      expect(find.text('Café de olla'), findsOneWidget);
      expect(find.text('Gasolina'), findsNothing);
      expect(find.text('Quincena'), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey('movements-search')),
        'xyz',
      );
      await tester.pumpAndSettle();
      expect(find.text('Nada coincide'), findsOneWidget);
      await tapAndSettle(tester, find.text('Quitar filtros'));
      expect(find.text('Gasolina'), findsOneWidget);

      // Mes anterior y selector de mes.
      await tapAndSettle(tester, find.byTooltip('Mes anterior'));
      expect(find.text('Septiembre'), findsOneWidget);
      expect(find.text('Gasolina'), findsNothing);
      await tapAndSettle(tester, find.text('septiembre 2026'));
      await tapAndSettle(tester, find.text('Ene'));
      expect(state.month, d(2026, 1, 1));
      expect(find.text('Sin movimientos en enero 2026'), findsOneWidget);
    },
  );
}

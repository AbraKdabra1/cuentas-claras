import 'package:cuentas_claras/app.dart';
import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

/// Monta la app con BD en memoria en una pantalla de teléfono
/// (1080×2340 px a 2.75 = ~393×851 dp).
Future<AppState> pumpApp(
  WidgetTester tester, {
  Future<void> Function(AppState state)? seed,
}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final state = (await tester.runAsync(() async {
    final s = await openTestState();
    if (seed != null) await seed(s);
    return s;
  }))!;
  addTearDown(() => tester.runAsync(state.repo.close));
  await tester.pumpWidget(CuentasClarasApp(state: state));
  await tester.pumpAndSettle();
  return state;
}

Finder navItem(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

Finder kindSegment(String label) => find.descendant(
  of: find.byType(SegmentedButton<TxnKind?>),
  matching: find.text(label),
);

Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  // Primero se asienta: tras escribir, el campo enfocado se vuelve a
  // desplazar a la vista en el siguiente frame y desharía ensureVisible.
  await tester.pumpAndSettle();
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> openCapture(WidgetTester tester) =>
    tapAndSettle(tester, find.byType(FloatingActionButton));

const amountField = ValueKey('txn-amount');
const noteField = ValueKey('txn-note');

void main() {
  testWidgets('arranca en teléfono, recorre las 5 pestañas y abre la captura '
      'sin desbordes', (tester) async {
    await pumpApp(tester);
    for (final tab in [
      'Movimientos',
      'Fijos',
      'Análisis',
      'Ajustes',
      'Inicio',
    ]) {
      await tapAndSettle(tester, navItem(tab));
    }

    await openCapture(tester);
    expect(find.byKey(amountField), findsOneWidget);

    // Opciones de Fijo, ingreso y con el teclado abierto.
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

  testWidgets('registrar, editar, borrar deslizando y deshacer', (
    tester,
  ) async {
    final state = await pumpApp(tester);
    await tapAndSettle(tester, navItem('Movimientos'));
    expect(find.text('Sin movimientos en octubre 2026'), findsOneWidget);

    await openCapture(tester);
    await tester.enterText(find.byKey(amountField), '1,234.5');
    await tapAndSettle(tester, find.text('Comida fuera'));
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
    expect(find.text(r'-$200.00'), findsWidgets);

    // Borrar deslizando y deshacer.
    final id = state.txns.single.id;
    await tester.drag(find.text('Tacos'), const Offset(-600, 0));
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
    await tapAndSettle(tester, find.text('Vivienda'));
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
    expect(state.recurring.single.name, 'Vivienda');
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
              category: 'Comida fuera',
              note: 'Café de olla',
            ),
          );
          await s.saveTxn(
            txn(
              s,
              date: d(2026, 10, 19),
              cents: 85000,
              category: 'Transporte',
              note: 'Gasolina',
            ),
          );
          await s.saveTxn(
            txn(
              s,
              date: d(2026, 9, 30),
              cents: 9900,
              category: 'Comida fuera',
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
      await tapAndSettle(tester, kindSegment('Ingresos'));
      expect(find.text('Quincena'), findsOneWidget);
      expect(find.text('Gasolina'), findsNothing);
      await tapAndSettle(tester, kindSegment('Todo'));

      // Por categoría.
      await tapAndSettle(tester, find.byTooltip('Filtrar por categoría'));
      await tapAndSettle(tester, find.text('Transporte'));
      expect(state.filter.categoryId, categoryId(state, 'Transporte'));
      expect(find.text('Gasolina'), findsOneWidget);
      expect(find.text('Café de olla'), findsNothing);
      // Cambiar a Ingresos quita la categoría de gastos.
      await tapAndSettle(tester, kindSegment('Ingresos'));
      expect(state.filter.categoryId, isNull);
      expect(find.text('Quincena'), findsOneWidget);
      await tapAndSettle(tester, kindSegment('Todo'));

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

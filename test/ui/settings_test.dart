import 'dart:convert';

import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/ui/screens/categories_screen.dart';
import 'package:cuentas_claras/ui/screens/settings_screen.dart';
import 'package:cuentas_claras/ui/screens/summary_screen.dart';
import 'package:cuentas_claras/ui/sheets/category_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../state/backup_settings_test.dart' show seedEverything;
import '../support/fake_files.dart';
import '../support/harness.dart';
import '../support/test_state.dart';

Finder inSettings(String text) => textIn(SettingsScreen, text);

/// La lista vertical de la pestaña visible (las pestañas son un PageView
/// horizontal, que también se desplaza).
Finder get categoryList => find
    .descendant(
      of: find.byType(CategoriesScreen),
      matching: find.byWidgetPredicate(
        (w) => w is Scrollable && w.axis == Axis.vertical,
      ),
    )
    .first;

void main() {
  testWidgets('guardar respaldo, restaurarlo y exportar a Excel', (
    tester,
  ) async {
    final files = useFakeFiles();
    final state = await pumpApp(tester, seed: seedEverything);
    await openTab(tester, 'Ajustes');
    // El menú ya dice cómo va el respaldo (§5w).
    expect(inSettings('Nunca has guardado un respaldo'), findsOneWidget);
    await openSettingsPage(tester, 'Respaldo');
    expect(inSettings('Nunca has guardado un respaldo'), findsOneWidget);

    // Guardar.
    await tapAndSettle(tester, inSettings('Guardar respaldo'));
    final backup = files.saved.single;
    expect(backup.fileName, 'CuentasClaras-respaldo-2026-10-19.json');
    expect(backup.mimeType, 'application/json');
    expect(find.text('Respaldo guardado'), findsOneWidget);
    expect(inSettings('Último respaldo: hoy'), findsOneWidget);

    // Se pierde un movimiento y se restaura el respaldo.
    final n = state.txns.length;
    await tester.runAsync(() => state.deleteTxn(state.txns.first));
    await tester.pumpAndSettle();
    expect(state.txns, hasLength(n - 1));
    files.toOpen = backup.bytes;
    await tapAndSettle(tester, inSettings('Restaurar respaldo'));
    expect(find.text('¿Restaurar un respaldo?'), findsOneWidget);
    await tapAndSettle(tester, find.text('Elegir respaldo'));
    expect(state.txns, hasLength(n));
    expect(find.text('Respaldo restaurado: $n movimientos'), findsOneWidget);

    // Un archivo que no es respaldo no cambia nada.
    files.toOpen = utf8.encode('esto no es un respaldo');
    await tapAndSettle(tester, inSettings('Restaurar respaldo'));
    await tapAndSettle(tester, find.text('Elegir respaldo'));
    expect(
      find.text('El archivo no es un respaldo válido (JSON).'),
      findsOneWidget,
    );
    expect(state.txns, hasLength(n));

    // Exportar el año a CSV (debajo del libro de Excel, §5s).
    await openSettingsPage(tester, 'Excel y PC');
    await tapAndSettle(tester, inSettings('Movimientos de 2026 (.csv)'));
    final csv = files.saved.last;
    expect(csv.fileName, 'CuentasClaras-movimientos-2026.csv');
    expect(csv.mimeType, 'text/csv');
    expect(csv.bytes.take(3), [0xEF, 0xBB, 0xBF]);
    expect(utf8.decode(csv.bytes.skip(3).toList()), contains('Tacos'));
  });

  testWidgets('la meta de ahorro se ajusta con el deslizador', (tester) async {
    final state = await pumpApp(tester);
    await openSettingsPage(tester, 'Meta de ahorro');
    expect(state.savingsGoalPercent, 20);
    await tester.drag(find.byType(Slider), const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(state.savingsGoalPercent, lessThan(20));
    expect(
      inSettings(
        'Ahorrar el ${state.savingsGoalPercent} % de lo que entra cada mes. '
        'Inicio y Análisis te muestran cómo vas.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('categorías: crear con presupuesto, archivar y reactivar', (
    tester,
  ) async {
    final state = await pumpApp(
      tester,
      seed: (s) => s.saveTxn(
        txn(s, date: s.today, cents: 45000, category: 'Restaurantes'),
      ),
    );
    await openSettingsPage(tester, 'Categorías y presupuestos');
    expect(find.byType(CategoriesScreen), findsOneWidget);

    // Crear con ícono y presupuesto (con el teclado abierto, sin desbordes).
    await tapAndSettle(tester, find.byTooltip('Nueva categoría'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 2.75);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('category-name')),
      'Natación',
    );
    await tapAndSettle(tester, find.byIcon(Icons.fitness_center_rounded));
    await tester.enterText(
      find.byKey(const ValueKey('category-budget')),
      '500',
    );
    await tapAndSettle(tester, find.text('Guardar categoría'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    final gym = state.categories.firstWhere((c) => c.name == 'Natación');
    expect(gym.icon, 'fitness');
    expect(gym.budgetCents, 50000);
    expect(gym.kind, TxnKind.expense);
    await scrollDown(
      tester,
      find.text('Natación'),
      300,
      scrollable: categoryList,
    );
    expect(find.text(r'Presupuesto: $500 al mes'), findsOneWidget);

    // No se repiten nombres (sin importar acentos ni mayúsculas).
    await tapAndSettle(tester, find.byTooltip('Nueva categoría'));
    await tester.enterText(
      find.byKey(const ValueKey('category-name')),
      'NATACION',
    );
    await tapAndSettle(tester, find.text('Guardar categoría'));
    expect(find.text('Ya tienes una categoría con ese nombre'), findsOneWidget);
    Navigator.of(tester.element(find.text('Nueva categoría'))).pop();
    await tester.pumpAndSettle();

    // Con movimientos se archiva; luego se reactiva.
    await scrollDown(
      tester,
      find.text('Restaurantes'),
      -300,
      scrollable: categoryList,
    );
    await tapAndSettle(tester, find.text('Restaurantes'));
    await tapAndSettle(tester, find.text('Eliminar'));
    await tapAndSettle(tester, textIn(AlertDialog, 'Archivar'));
    expect(find.text('Categoría archivada'), findsOneWidget);
    final comida = state.categories.firstWhere((c) => c.name == 'Restaurantes');
    expect(comida.archived, isTrue);
    await scrollDown(
      tester,
      find.text('Archivadas'),
      300,
      scrollable: categoryList,
    );
    await tapAndSettle(tester, find.text('Comida › Restaurantes'));
    await tapAndSettle(tester, textIn(CategoryEditorSheet, 'Archivada'));
    await tapAndSettle(tester, find.text('Guardar cambios'));
    expect(find.text('Categoría reactivada'), findsOneWidget);
    expect(
      state.categories.firstWhere((c) => c.name == 'Restaurantes').archived,
      isFalse,
    );

    // Sin movimientos se borra.
    await scrollDown(
      tester,
      find.text('Regalos'),
      -300,
      scrollable: categoryList,
    );
    await tapAndSettle(tester, find.text('Regalos'));
    await tapAndSettle(tester, find.text('Eliminar'));
    await tapAndSettle(tester, textIn(AlertDialog, 'Eliminar'));
    expect(state.categories.any((c) => c.name == 'Regalos'), isFalse);

    // Pestaña de ingresos.
    await tapAndSettle(tester, textIn(TabBar, 'Ingresos'));
    expect(find.text('Sueldo'), findsOneWidget);
  });

  testWidgets('Inicio avisa del respaldo con 15 movimientos', (tester) async {
    final share = useFakeShare();
    final state = await pumpApp(
      tester,
      seed: (s) async {
        for (var i = 1; i <= 15; i++) {
          await s.saveTxn(
            txn(s, date: d(2026, 10, i), cents: 1000, category: 'Otros'),
          );
        }
      },
    );
    final banner = find.descendant(
      of: find.byType(SummaryScreen),
      matching: find.textContaining('Respalda tus datos'),
    );
    expect(banner, findsOneWidget);
    // Se manda fuera del teléfono (§5y); si no llegó, el aviso sigue.
    await tapAndSettle(tester, textIn(SummaryScreen, 'Enviar respaldo'));
    await tapAndSettle(tester, find.text('Todavía no'));
    expect(state.lastBackup, isNull);
    expect(banner, findsOneWidget);
    await tapAndSettle(tester, textIn(SummaryScreen, 'Enviar respaldo'));
    await tapAndSettle(tester, find.text('Sí, ya quedó'));
    expect(share.sent, hasLength(2));
    expect(state.lastBackup, state.today);
    expect(banner, findsNothing);
  });
}

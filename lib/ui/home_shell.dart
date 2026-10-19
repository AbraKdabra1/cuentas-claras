import 'dart:async';

import 'package:flutter/material.dart';

import '../app.dart';
import '../core/app_info.dart';
import 'screens/movements_screen.dart';
import 'screens/recurring_screen.dart';
import 'sheets/debt_editor.dart';
import 'sheets/recurring_editor.dart';
import 'sheets/txn_editor.dart';
import 'widgets/common.dart';

/// Barra inferior con las 5 pestañas. Un solo `Scaffold` para que los avisos
/// (SnackBar) suban el botón + en lugar de taparlo.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  /// Sección visible dentro de la pestaña Fijos: 0 = Fijos, 1 = Deudas.
  int _fijosSection = 0;

  /// Al volver a primer plano se registran los fijos que vencieron (la app
  /// pudo quedarse abierta en segundo plano de un día para otro).
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onResume: () => unawaited(AppScope.read(context).onResumed()),
  );

  @override
  void initState() {
    super.initState();
    _lifecycle; // Lo crea ya para empezar a escuchar.
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  static const _destinations = [
    NavigationDestination(
      icon: Icon(Icons.home_outlined),
      selectedIcon: Icon(Icons.home_rounded),
      label: 'Inicio',
    ),
    NavigationDestination(
      icon: Icon(Icons.receipt_long_outlined),
      selectedIcon: Icon(Icons.receipt_long_rounded),
      label: 'Movimientos',
    ),
    NavigationDestination(
      icon: Icon(Icons.event_repeat_outlined),
      selectedIcon: Icon(Icons.event_repeat_rounded),
      label: 'Fijos',
    ),
    NavigationDestination(
      icon: Icon(Icons.insights_outlined),
      selectedIcon: Icon(Icons.insights_rounded),
      label: 'Análisis',
    ),
    NavigationDestination(
      icon: Icon(Icons.settings_outlined),
      selectedIcon: Icon(Icons.settings_rounded),
      label: 'Ajustes',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          // Las pestañas sin construir todavía se llenan en las fases 4 a 6.
          const PlaceholderScreen(
            title: kAppName,
            icon: Icons.dashboard_rounded,
            message:
                'Aquí verás el resumen del mes: lo que entró, lo que salió y '
                'lo que queda. Por ahora registra con + y revisa la pestaña '
                'Movimientos.',
          ),
          const MovementsScreen(),
          RecurringScreen(
            onSectionChanged: (i) => setState(() => _fijosSection = i),
          ),
          const PlaceholderScreen(
            title: 'Análisis',
            icon: Icons.insights_rounded,
            message:
                'Gráficas del año: ingresos contra gastos, tipo de gasto, '
                'categorías y ahorro acumulado.',
          ),
          const PlaceholderScreen(
            title: 'Ajustes',
            icon: Icons.settings_rounded,
            message:
                'Categorías, meta de ahorro, respaldo y exportación a Excel.',
          ),
        ],
      ),
      floatingActionButton: switch (_index) {
        0 || 1 => FloatingActionButton(
          tooltip: 'Registrar movimiento',
          onPressed: () => showTxnEditor(context),
          child: const Icon(Icons.add_rounded),
        ),
        2 when _fijosSection == 1 => FloatingActionButton(
          tooltip: 'Nueva deuda',
          onPressed: () => showDebtEditor(context),
          child: const Icon(Icons.add_rounded),
        ),
        2 => FloatingActionButton(
          tooltip: 'Nuevo fijo',
          onPressed: () => showRecurringEditor(context),
          child: const Icon(Icons.add_rounded),
        ),
        _ => null,
      },
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: _destinations,
      ),
    );
  }
}

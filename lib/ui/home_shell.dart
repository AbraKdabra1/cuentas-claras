import 'package:flutter/material.dart';

import '../core/app_info.dart';
import 'screens/movements_screen.dart';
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
        children: const [
          // Las pestañas sin construir todavía se llenan en las fases 3 a 6.
          PlaceholderScreen(
            title: kAppName,
            icon: Icons.dashboard_rounded,
            message:
                'Aquí verás el resumen del mes: lo que entró, lo que salió y '
                'lo que queda. Por ahora registra con + y revisa la pestaña '
                'Movimientos.',
          ),
          MovementsScreen(),
          PlaceholderScreen(
            title: 'Fijos',
            icon: Icons.event_repeat_rounded,
            message:
                'Aquí administrarás sueldo, renta, suscripciones y demás '
                'pagos que se registran solos. Mientras, puedes crear uno '
                'con + eligiendo el tipo Fijo.',
          ),
          PlaceholderScreen(
            title: 'Análisis',
            icon: Icons.insights_rounded,
            message:
                'Gráficas del año: ingresos contra gastos, tipo de gasto, '
                'categorías y ahorro acumulado.',
          ),
          PlaceholderScreen(
            title: 'Ajustes',
            icon: Icons.settings_rounded,
            message:
                'Categorías, meta de ahorro, respaldo y exportación a Excel.',
          ),
        ],
      ),
      floatingActionButton: _index <= 1
          ? FloatingActionButton(
              tooltip: 'Registrar movimiento',
              onPressed: () => showTxnEditor(context),
              child: const Icon(Icons.add_rounded),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: _destinations,
      ),
    );
  }
}

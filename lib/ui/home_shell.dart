import 'dart:async';

import 'package:flutter/material.dart';

import '../app.dart';
import '../state/app_state.dart';
import 'screens/analysis_screen.dart';
import 'screens/more_screen.dart';
import 'screens/movements_screen.dart';
import 'screens/summary_screen.dart';
import 'sheets/txn_editor.dart';

/// Barra inferior con 4 pestañas (CLAUDE.md §5f): Inicio, Movimientos,
/// Análisis y Más. Un solo `Scaffold` para que los avisos (SnackBar) suban el
/// botón + en lugar de taparlo.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  /// Cambia de pestaña. Cierra antes las pantallas abiertas desde Más.
  void _goTo(int index) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() => _index = index);
  }

  /// Al volver a primer plano se registran los fijos que vencieron (la app
  /// pudo quedarse abierta en segundo plano de un día para otro).
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onResume: () => unawaited(AppScope.read(context).onResumed()),
  );

  AppState? _state;

  /// Al tocar un aviso (o si un aviso abrió la app): Inicio.
  void _onHomeJump() {
    final s = _state;
    if (s == null || !s.homeJump.value) return;
    s.homeJump.value = false;
    _goTo(0);
  }

  @override
  void initState() {
    super.initState();
    _lifecycle; // Lo crea ya para empezar a escuchar.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final s = _state = AppScope.read(context);
      s.homeJump.addListener(_onHomeJump);
      _onHomeJump();
      unawaited(s.askNotificationPermissionOnce());
    });
  }

  @override
  void dispose() {
    _state?.homeJump.removeListener(_onHomeJump);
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
      icon: Icon(Icons.insights_outlined),
      selectedIcon: Icon(Icons.insights_rounded),
      label: 'Análisis',
    ),
    NavigationDestination(
      icon: Icon(Icons.grid_view_outlined),
      selectedIcon: Icon(Icons.grid_view_rounded),
      label: 'Más',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          SummaryScreen(onShowMovements: () => _goTo(1)),
          const MovementsScreen(),
          AnalysisScreen(onShowMovements: () => _goTo(1)),
          const MoreScreen(),
        ],
      ),
      floatingActionButton: switch (_index) {
        0 => FloatingActionButton.extended(
          tooltip: 'Registrar gasto',
          onPressed: () => showTxnEditor(context),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Gasto'),
        ),
        1 => FloatingActionButton(
          tooltip: 'Registrar movimiento',
          onPressed: () => showTxnEditor(context),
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

import 'dart:async';

import 'package:flutter/material.dart';

import '../app.dart';
import '../state/app_state.dart';
import 'screens/analysis_screen.dart';
import 'screens/movements_screen.dart';
import 'screens/recurring_screen.dart';
import 'screens/summary_screen.dart';
import 'sheets/debt_editor.dart';
import 'sheets/recurring_editor.dart';
import 'sheets/txn_editor.dart';
import 'screens/settings_screen.dart';

/// Barra inferior con las 5 pestañas. Un solo `Scaffold` para que los avisos
/// (SnackBar) suban el botón + en lugar de taparlo.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  /// Sección visible dentro de la pestaña Fijos (ver [RecurringScreen]).
  int _fijosSection = RecurringScreen.fixedSection;
  final _recurringKey = GlobalKey<RecurringScreenState>();

  /// Cambia de pestaña (desde los atajos de Inicio).
  void _goTo(int index, {int? fijosSection}) {
    setState(() => _index = index);
    if (fijosSection != null) {
      _recurringKey.currentState?.showSection(fijosSection);
    }
  }

  /// Al volver a primer plano se registran los fijos que vencieron (la app
  /// pudo quedarse abierta en segundo plano de un día para otro).
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onResume: () => unawaited(AppScope.read(context).onResumed()),
  );

  AppState? _state;

  /// Al tocar un aviso (o si un aviso abrió la app): Fijos > Quincena.
  void _onQuincenaJump() {
    final s = _state;
    if (s == null || !s.quincenaJump.value) return;
    s.quincenaJump.value = false;
    _goTo(2, fijosSection: RecurringScreen.quincenaSection);
  }

  @override
  void initState() {
    super.initState();
    _lifecycle; // Lo crea ya para empezar a escuchar.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final s = _state = AppScope.read(context);
      s.quincenaJump.addListener(_onQuincenaJump);
      _onQuincenaJump();
      unawaited(s.askNotificationPermissionOnce());
    });
  }

  @override
  void dispose() {
    _state?.quincenaJump.removeListener(_onQuincenaJump);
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
          SummaryScreen(
            onShowMovements: () => _goTo(1),
            onShowFixed: () =>
                _goTo(2, fijosSection: RecurringScreen.fixedSection),
            onShowQuincena: () {
              final state = AppScope.read(context);
              state.setQuincena(state.currentQuincena);
              _goTo(2, fijosSection: RecurringScreen.quincenaSection);
            },
            onShowDebts: () =>
                _goTo(2, fijosSection: RecurringScreen.debtsSection),
          ),
          const MovementsScreen(),
          RecurringScreen(
            key: _recurringKey,
            onSectionChanged: (i) => setState(() => _fijosSection = i),
          ),
          const AnalysisScreen(),
          const SettingsScreen(),
        ],
      ),
      floatingActionButton: switch (_index) {
        0 || 1 => FloatingActionButton(
          tooltip: 'Registrar movimiento',
          onPressed: () => showTxnEditor(context),
          child: const Icon(Icons.add_rounded),
        ),
        2 when _fijosSection == RecurringScreen.debtsSection =>
          FloatingActionButton(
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

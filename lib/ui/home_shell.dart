import 'dart:async';

import 'package:flutter/material.dart';

import '../app.dart';
import '../state/app_state.dart';
import 'features.dart';
import 'screens/analysis_screen.dart';
import 'screens/card_screen.dart';
import 'screens/lending_screen.dart';
import 'screens/money_screen.dart';
import 'screens/movements_hub.dart';
import 'screens/summary_screen.dart';
import 'sheets/recurring_editor.dart';
import 'sheets/txn_editor.dart';
import 'theme.dart';
import 'widgets/glass.dart';

/// Barra inferior con las pestañas (CLAUDE.md §5g, §5m y §5o): $ (Inicio),
/// Movimientos (con Fijos dentro), Dinero y Análisis; Ajustes se abre con el
/// engrane de $. Se pasa de una a otra tocando la barra o deslizando a los
/// lados. Un solo `Scaffold` para que los avisos (SnackBar) suban el botón +
/// en lugar de taparlo.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  /// Vista de la pestaña Movimientos: 0 = movimientos, 1 = fijos.
  int _movementsView = 0;
  final _pages = PageController();

  /// Cambia cada vez que se pide buscar en Movimientos.
  int _searchTick = 0;

  /// Va a un lugar de la app (accesos de Inicio y "¿Qué quieres hacer?").
  void _goToPlace(HomePlace place) {
    switch (place) {
      case HomePlace.movements:
        _movementsView = 0;
      case HomePlace.search:
        _movementsView = 0;
        _searchTick++;
      case HomePlace.fixed:
        _movementsView = 1;
      case HomePlace.home || HomePlace.money || HomePlace.analysis:
        break;
    }
    _goTo(switch (place) {
      HomePlace.home => 0,
      HomePlace.movements || HomePlace.search || HomePlace.fixed => 1,
      HomePlace.money => 2,
      HomePlace.analysis => 3,
    });
  }

  /// Cambia de pestaña. Cierra antes las pantallas abiertas encima (Ahorros,
  /// el detalle de una deuda…).
  void _goTo(int index) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() => _index = index);
    unawaited(
      _pages.animateToPage(
        index,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  /// Al volver a primer plano se registran los fijos que vencieron (la app
  /// pudo quedarse abierta en segundo plano de un día para otro).
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onResume: () => unawaited(AppScope.read(context).onResumed()),
    // Para el bloqueo (§5r): cuánto tiempo pasa fuera de la app.
    onHide: () => AppScope.read(context).onHidden(),
  );

  AppState? _state;

  /// Al tocar un aviso (o si un aviso abrió la app): Inicio.
  void _onHomeJump() {
    final s = _state;
    if (s == null || !s.homeJump.value) return;
    s.homeJump.value = false;
    _goTo(0);
  }

  /// Al tocar un aviso de la tarjeta: Inicio y, encima, su pantalla (§5h).
  void _onCardJump() {
    final s = _state;
    final id = s?.cardJump.value;
    if (s == null || id == null) return;
    s.cardJump.value = null;
    _goTo(0);
    unawaited(
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => CardScreen(debtId: id))),
    );
  }

  /// Tocar el aviso de que alguien quedó de pagarle abre su pantalla (§5af).
  void _onLendingJump() {
    final s = _state;
    final id = s?.lendingJump.value;
    if (s == null || id == null) return;
    s.lendingJump.value = null;
    _goTo(0);
    unawaited(openLending(context, id));
  }

  /// Al tocar el recordatorio diario (o el botón del widget): Inicio y la
  /// captura de un gasto (§5r).
  void _onCaptureJump() {
    final s = _state;
    if (s == null || !s.captureJump.value) return;
    s.captureJump.value = false;
    _goTo(0);
    unawaited(showTxnEditor(context));
  }

  @override
  void initState() {
    super.initState();
    _lifecycle; // Lo crea ya para empezar a escuchar.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final s = _state = AppScope.read(context);
      s.homeJump.addListener(_onHomeJump);
      s.cardJump.addListener(_onCardJump);
      s.lendingJump.addListener(_onLendingJump);
      s.captureJump.addListener(_onCaptureJump);
      _onHomeJump();
      _onCardJump();
      _onLendingJump();
      _onCaptureJump();
      unawaited(s.askNotificationPermissionOnce());
    });
  }

  @override
  void dispose() {
    _state?.homeJump.removeListener(_onHomeJump);
    _state?.cardJump.removeListener(_onCardJump);
    _state?.lendingJump.removeListener(_onLendingJump);
    _state?.captureJump.removeListener(_onCaptureJump);
    _lifecycle.dispose();
    _pages.dispose();
    super.dispose();
  }

  static const _destinations = [
    _HomeDestination(),
    NavigationDestination(
      icon: Icon(Icons.receipt_long_outlined),
      selectedIcon: Icon(Icons.receipt_long_rounded),
      label: 'Movimientos',
    ),
    NavigationDestination(
      icon: Icon(Icons.account_balance_wallet_outlined),
      selectedIcon: Icon(Icons.account_balance_wallet_rounded),
      label: 'Dinero',
    ),
    NavigationDestination(
      icon: Icon(Icons.insights_outlined),
      selectedIcon: Icon(Icons.insights_rounded),
      label: 'Análisis',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    // Un solo fondo de cristal detrás de las pestañas: queda quieto al
    // deslizar entre ellas (CLAUDE.md §5k).
    return GlassScaffold(
      body: PageView(
        controller: _pages,
        onPageChanged: (i) => setState(() => _index = i),
        children: [
          _KeepAlive(child: SummaryScreen(goTo: _goToPlace)),
          _KeepAlive(
            child: MovementsHub(
              view: _movementsView,
              searchTick: _searchTick,
              onViewChanged: (v) => setState(() => _movementsView = v),
            ),
          ),
          const _KeepAlive(child: MoneyScreen()),
          _KeepAlive(
            child: AnalysisScreen(
              onShowMovements: () {
                setState(() => _movementsView = 0);
                _goTo(1);
              },
            ),
          ),
        ],
      ),
      floatingActionButton: switch ((_index, _movementsView)) {
        // Dice lo que hace y hace siempre lo mismo (§5w).
        (0, _) || (1, 0) || (2, _) => FloatingActionButton.extended(
          tooltip: 'Registrar gasto',
          onPressed: () => showTxnEditor(context),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Gasto'),
        ),
        (1, _) => FloatingActionButton.extended(
          tooltip: 'Nuevo fijo',
          onPressed: () => showRecurringEditor(context),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Fijo'),
        ),
        _ => null,
      },
      // Barra translúcida con una línea clara arriba, como en iOS.
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: glassBorder(Theme.of(context).brightness)),
          ),
        ),
        child: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: _goTo,
          destinations: _destinations,
        ),
      ),
    );
  }
}

/// La pestaña de Inicio: solo el símbolo $, sin nombre debajo (§5ab). La barra
/// reserva el renglón del nombre aunque esté vacío; se baja la mitad de ese
/// renglón para que el $ quede centrado.
class _HomeDestination extends StatelessWidget {
  const _HomeDestination();

  @override
  Widget build(BuildContext context) {
    const icon = Icon(
      Icons.attach_money_rounded,
      size: 30,
      semanticLabel: 'Inicio',
    );
    // Renglón de 16 (la barra lo agranda hasta 1.3) y 4 de separación.
    final label = MediaQuery.textScalerOf(context)
        .clamp(maxScaleFactor: 1.3)
        .scale(16);
    return Transform.translate(
      offset: Offset(0, (label + 4) / 2),
      child: const NavigationDestination(
        icon: icon,
        label: '',
        tooltip: 'Inicio',
      ),
    );
  }
}

/// Conserva el estado de cada pestaña (búsqueda, año elegido…) al deslizar.
class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});

  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

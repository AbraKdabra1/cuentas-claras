import 'package:flutter/material.dart';

import 'movements_screen.dart';
import 'recurring_screen.dart';

/// Pestaña Movimientos (CLAUDE.md §5o): arriba el selector Movimientos |
/// Fijos; cada vista conserva su estado al cambiar.
class MovementsHub extends StatelessWidget {
  const MovementsHub({
    super.key,
    required this.view,
    required this.onViewChanged,
    this.searchTick = 0,
  });

  /// 0 = movimientos, 1 = fijos.
  final int view;
  final ValueChanged<int> onViewChanged;

  /// Al cambiar, abre la búsqueda de Movimientos.
  final int searchTick;

  @override
  Widget build(BuildContext context) {
    final switcher = MovementsViewSwitcher(
      view: view,
      onChanged: onViewChanged,
    );
    return IndexedStack(
      index: view,
      children: [
        MovementsScreen(title: switcher, searchTick: searchTick),
        RecurringScreen(title: switcher),
      ],
    );
  }
}

/// Selector Movimientos | Fijos de la barra. Se encoge si no cabe.
class MovementsViewSwitcher extends StatelessWidget {
  const MovementsViewSwitcher({
    super.key,
    required this.view,
    required this.onChanged,
  });

  final int view;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: SegmentedButton<int>(
        segments: const [
          ButtonSegment(value: 0, label: Text('Movimientos')),
          ButtonSegment(value: 1, label: Text('Fijos')),
        ],
        selected: {view},
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        onSelectionChanged: (s) => onChanged(s.first),
      ),
    );
  }
}

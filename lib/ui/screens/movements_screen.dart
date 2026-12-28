import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/text.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/stats.dart';
import '../../state/txn_filter.dart';
import '../sheets/txn_editor.dart';
import '../theme.dart';
import '../widgets/category_avatar.dart';
import '../widgets/common.dart';
import '../widgets/glass.dart';
import '../widgets/period_switcher.dart';
import '../widgets/txn_tile.dart';

/// Movimientos del mes seleccionado, agrupados por día. Los totales de arriba
/// (Entró, Salió, Ahorro) también filtran (§5w); además hay filtro por
/// categoría y una búsqueda sin acentos en todo el historial, no solo en el
/// mes (§5x). Tocar edita; mantener presionado borra (con "Deshacer").
class MovementsScreen extends StatefulWidget {
  const MovementsScreen({super.key, this.title, this.searchTick = 0});

  /// Título de la barra (en la pestaña, el selector Movimientos | Fijos).
  final Widget? title;

  /// Al cambiar (desde "¿Qué quieres hacer?"), abre la búsqueda.
  final int searchTick;

  @override
  State<MovementsScreen> createState() => _MovementsScreenState();
}

class _MovementsScreenState extends State<MovementsScreen> {
  final _search = TextEditingController();
  late bool _searching = widget.searchTick > 0;

  @override
  void didUpdateWidget(MovementsScreen old) {
    super.didUpdateWidget(old);
    if (widget.searchTick != old.searchTick) _searching = true;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _closeSearch() => setState(() {
    _searching = false;
    _search.clear();
  });

  Future<void> _pickCategory(AppState state) async {
    final filter = state.filter;
    final cats = [
      for (final c in state.categories)
        if (filter.kind == null || c.kind == filter.kind!.categoryKind) c,
    ];
    final picked = await showGlassSheet<({int? id})>(
      context: context,
      builder: (_) =>
          _CategoryPicker(categories: cats, selectedId: filter.categoryId),
    );
    if (picked == null) return;
    // Una principal incluye a sus subcategorías (§5n).
    state.setFilter(state.categoryFilter(picked.id, kind: filter.kind));
  }

  void _setKind(AppState state, TxnKind? kind) {
    var f = state.filter.withKind(kind);
    final catId = f.categoryId;
    if (kind != null &&
        catId != null &&
        state.categoryById(catId)?.kind != kind.categoryKind) {
      f = f.withCategory(null);
    }
    state.setFilter(f);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final filter = state.filter;
    final month = state.month;
    final terms = searchTerms(_search.text);
    // Al buscar algo se busca en todo el historial (§5x).
    final everywhere = terms.isNotEmpty;
    final source = everywhere
        ? state.txns
        : txnsInMonth(state.txns, month.year, month.month).toList();
    final texts = everywhere ? state.searchTexts : const <int, String>{};
    // Los totales no dependen del tipo elegido: son los botones para
    // cambiarlo.
    final anyKind = filter.withKind(null);
    final found = [
      for (final t in source)
        if (anyKind.matches(t) &&
            (!everywhere || matchesSearch(t, terms, text: texts[t.id] ?? '')))
          t,
    ];
    final visible = [
      for (final t in found)
        if (filter.matches(t)) t,
    ];
    final filterCat = filter.categoryId == null
        ? null
        : state.categoryById(filter.categoryId!);

    return Column(
      children: [
        AppBar(
          title: _searching
              ? TextField(
                  key: const ValueKey('movements-search'),
                  controller: _search,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    hintText: 'Buscar en todo tu historial',
                    border: InputBorder.none,
                  ),
                  onChanged: (_) => setState(() {}),
                )
              : widget.title ?? const Text('Movimientos'),
          actions: [
            if (_searching)
              IconButton(
                tooltip: 'Cerrar búsqueda',
                onPressed: _closeSearch,
                icon: const Icon(Icons.close_rounded),
              )
            else
              IconButton(
                tooltip: 'Buscar',
                onPressed: () => setState(() => _searching = true),
                icon: const Icon(Icons.search_rounded),
              ),
            IconButton(
              tooltip: 'Filtrar por categoría',
              onPressed: () => _pickCategory(state),
              icon: Badge(
                isLabelVisible: filter.categoryId != null,
                child: const Icon(Icons.filter_list_rounded),
              ),
            ),
          ],
        ),
        if (everywhere)
          _SearchSummary(count: visible.length)
        else
          const PeriodSwitcher(),
        if (everywhere ? found.isNotEmpty : source.isNotEmpty)
          _KindTotals(
            totals: sumByKind(found),
            netSaved: netSaved(found),
            selected: filter.kind,
            // Una categoría también fija el tipo: sin "Entró $0".
            only: filterCat?.kind.categoryKind,
            onSelected: (k) => _setKind(state, k),
          ),
        if (filterCat != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: InputChip(
                avatar: Icon(
                  categoryIcon(filterCat.icon),
                  color: categoryColor(context, filterCat),
                ),
                label: Text(
                  state.categoryLabel(filterCat.id!),
                  overflow: TextOverflow.ellipsis,
                ),
                onPressed: () => _pickCategory(state),
                onDeleted: () => state.setFilter(filter.withCategory(null)),
                deleteButtonTooltipMessage: 'Quitar filtro',
              ),
            ),
          ),
        Expanded(
          child: visible.isEmpty
              ? _emptyState(state, !everywhere && source.isEmpty)
              : _TxnList(txns: visible),
        ),
      ],
    );
  }

  Widget _emptyState(AppState state, bool monthIsEmpty) {
    final m = state.month;
    if (monthIsEmpty) {
      return EmptyState(
        icon: Icons.receipt_long_rounded,
        title: 'Sin movimientos en ${formatMonthYear(m.year, m.month)}',
        message: 'Toca "Gasto" para registrar el primero.',
      );
    }
    return EmptyState(
      icon: Icons.search_off_rounded,
      title: 'Nada coincide',
      message: state.filter.isEmpty
          ? 'Busqué en todo tu historial por concepto, categoría, cuenta, '
                'monto, mes y año.'
          : 'Prueba con otra búsqueda o quita los filtros.',
      action: TextButton(
        onPressed: () {
          state.setFilter(const TxnFilter());
          _closeSearch();
        },
        child: const Text('Quitar filtros'),
      ),
    );
  }
}

/// Al buscar, en lugar del mes: cuántos hay y dónde se buscó (§5x).
class _SearchSummary extends StatelessWidget {
  const _SearchSummary({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(switch (count) {
          0 => 'En todo tu historial',
          1 => '1 movimiento en todo tu historial',
          _ => '$count movimientos en todo tu historial',
        }, style: Theme.of(context).textTheme.titleSmall),
      ),
    );
  }
}

class _TxnList extends StatelessWidget {
  const _TxnList({required this.txns});

  final List<Txn> txns;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final rows = <Object>[
      for (final g in groupByDay(txns)) ...[g, ...g.txns],
    ];
    // Deslizar a los lados cambia de pestaña (§5g): para borrar se mantiene
    // presionado, con "Deshacer".
    return ListView.builder(
      // Espacio para que el botón + no tape el último movimiento.
      padding: const EdgeInsets.only(bottom: 96),
      // Al buscar, desplazar los resultados guarda el teclado.
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: rows.length,
      itemBuilder: (context, i) => switch (rows[i]) {
        final DayGroup g => _DayHeader(group: g, today: state.today),
        final Txn t => TxnTile(
          key: ValueKey('txn-${t.id}'),
          txn: t,
          onTap: () => showTxnEditor(context, txn: t),
          onLongPress: () {
            unawaited(HapticFeedback.mediumImpact());
            deleteTxnWithUndo(ScaffoldMessenger.of(context), state, t);
          },
        ),
        _ => throw StateError('Fila desconocida'),
      },
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.group, required this.today});

  final DayGroup group;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 24, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              relativeDayLabel(group.date, today),
              style: theme.textTheme.titleSmall?.copyWith(color: muted),
            ),
          ),
          // En gris (§5w): los colores son de los movimientos.
          Text(
            formatMoneyShort(group.netCents, signed: true),
            style: theme.textTheme.labelMedium?.copyWith(
              color: muted,
              fontFeatures: kTabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}

/// Entró, Salió y Ahorro del mes (con la búsqueda y la categoría elegidas).
/// Cada uno es un botón: muestra solo eso y, al tocarlo de nuevo, todo (§5w).
class _KindTotals extends StatelessWidget {
  const _KindTotals({
    required this.totals,
    required this.netSaved,
    required this.selected,
    required this.only,
    required this.onSelected,
  });

  final KindTotals totals;

  /// Apartados menos retiros.
  final int netSaved;
  final TxnKind? selected;

  /// El único tipo posible (por la categoría elegida), o `null`.
  final TxnKind? only;
  final ValueChanged<TxnKind?> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final scheme = Theme.of(context).colorScheme;
    final options = [
      for (final (kind, label, cents, color) in [
        (TxnKind.income, 'Entró', totals.income, colors.income),
        (TxnKind.expense, 'Salió', totals.expense, scheme.onSurface),
        (TxnKind.saving, 'Ahorro', netSaved, colors.saving),
      ])
        if (only == null || only == kind)
          (kind: kind, label: label, cents: cents, color: color),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      // Los tres del mismo alto, también con letra grande.
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, o) in options.indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  button: true,
                  selected: selected == o.kind,
                  child: Material(
                    key: ValueKey('kind-${o.kind.code}'),
                    color: selected == o.kind
                        ? scheme.primary.withValues(alpha: 0.14)
                        : glassFill(Theme.of(context).brightness),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(
                        color: selected == o.kind
                            ? scheme.primary
                            : scheme.outlineVariant.withValues(alpha: 0.6),
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () =>
                          onSelected(selected == o.kind ? null : o.kind),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        child: AmountStat(
                          label: o.label,
                          cents: o.cents,
                          color: o.color,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Hoja para elegir la categoría del filtro. Devuelve `(id: null)` para
/// "Todas".
class _CategoryPicker extends StatelessWidget {
  const _CategoryPicker({required this.categories, required this.selectedId});

  final List<Category> categories;
  final int? selectedId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final nav = Navigator.of(context);
    final showKindHeaders = categories.map((c) => c.kind).toSet().length > 1;

    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );

    Widget tile(Category c, {bool sub = false}) => ListTile(
      contentPadding: EdgeInsetsDirectional.only(start: sub ? 40 : 16, end: 16),
      leading: CategoryAvatar(category: c, size: sub ? 28 : 36),
      title: Text(c.archived ? '${c.name} (archivada)' : c.name),
      selected: c.id == selectedId,
      onTap: () => nav.pop((id: c.id)),
    );

    // Las principales y, debajo de cada una, sus subcategorías (§5n). Elegir
    // una principal incluye a todas sus subcategorías.
    final ids = {for (final c in categories) c.id};
    bool isTop(Category c) => c.parentId == null || !ids.contains(c.parentId);
    List<Category> subsOf(Category top) => [
      for (final c in categories)
        if (c.parentId == top.id) c,
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            'Filtrar por categoría',
            style: theme.textTheme.titleMedium,
          ),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 16),
            children: [
              ListTile(
                leading: const Icon(Icons.apps_rounded),
                title: const Text('Todas las categorías'),
                selected: selectedId == null,
                onTap: () => nav.pop((id: null)),
              ),
              for (final kind in TxnKind.categoryKinds)
                if (categories.any((c) => c.kind == kind)) ...[
                  if (showKindHeaders) header(categoryKindTitle(kind)),
                  for (final c in categories)
                    if (c.kind == kind && isTop(c)) ...[
                      tile(c),
                      for (final s in subsOf(c)) tile(s, sub: true),
                    ],
                ],
            ],
          ),
        ),
      ],
    );
  }
}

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

/// Movimientos del mes seleccionado, agrupados por día, con filtros por tipo
/// y categoría y búsqueda sin acentos. Tocar edita; mantener presionado
/// borra (con "Deshacer").
class MovementsScreen extends StatefulWidget {
  const MovementsScreen({super.key, this.title});

  /// Título de la barra (en la pestaña, el selector Movimientos | Fijos).
  final Widget? title;

  @override
  State<MovementsScreen> createState() => _MovementsScreenState();
}

class _MovementsScreenState extends State<MovementsScreen> {
  final _search = TextEditingController();
  bool _searching = false;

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
    final monthTxns = txnsInMonth(state.txns, month.year, month.month).toList();
    final terms = searchTerms(_search.text);
    final visible = [
      for (final t in monthTxns)
        if (filter.matches(t) &&
            matchesSearch(
              t,
              terms,
              // "Hogar › Despensa": buscar "hogar" encuentra sus
              // subcategorías.
              categoryName: state.categoryLabel(t.categoryId),
            ))
          t,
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
                    hintText: 'Buscar concepto, categoría o monto',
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
        const PeriodSwitcher(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<TxnKind?>(
              segments: [
                for (final (value, label) in const [
                  (null, 'Todo'),
                  (TxnKind.expense, 'Gastos'),
                  (TxnKind.income, 'Ingresos'),
                  (TxnKind.saving, 'Ahorro'),
                ])
                  ButtonSegment(
                    value: value,
                    label: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              selected: {filter.kind},
              showSelectedIcon: false,
              onSelectionChanged: (s) => _setKind(state, s.first),
            ),
          ),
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
        if (visible.isNotEmpty)
          _TotalsBar(
            totals: sumByKind(visible),
            netSaved: netSaved(visible),
            // Una categoría también fija el tipo: sin "Ingresos $0.00".
            kind: filter.kind ?? filterCat?.kind,
          ),
        Expanded(
          child: visible.isEmpty
              ? _emptyState(state, monthTxns.isEmpty)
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
        message: 'Toca + para registrar un gasto o un ingreso.',
      );
    }
    return EmptyState(
      icon: Icons.search_off_rounded,
      title: 'Nada coincide',
      message: 'Prueba con otra búsqueda o quita los filtros.',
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
    final colors = context.appColors;
    final net = group.netCents;
    // Un día solo de apartados no es un día de gasto: va en su color.
    final onlySavings = group.txns.every((t) => t.kind.isSavings);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              relativeDayLabel(group.date, today),
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Text(
            formatMoney(net, signed: true),
            style: theme.textTheme.labelLarge?.copyWith(
              color: onlySavings
                  ? colors.saving
                  : net < 0
                  ? colors.expense
                  : colors.income,
              fontFeatures: kTabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}

/// Totales de lo que se ve en la lista (respeta filtros y búsqueda).
class _TotalsBar extends StatelessWidget {
  const _TotalsBar({
    required this.totals,
    required this.netSaved,
    required this.kind,
  });

  final KindTotals totals;

  /// Apartados menos retiros de lo que se ve.
  final int netSaved;
  final TxnKind? kind;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final k = kind?.categoryKind;
    final stats = [
      if (k == null || k == TxnKind.income)
        AmountStat(
          label: 'Ingresos',
          cents: totals.income,
          color: colors.income,
        ),
      if (k == null || k == TxnKind.expense)
        AmountStat(
          label: 'Gastos',
          cents: totals.expense,
          color: colors.expense,
        ),
      // Sin filtro, el apartado solo aparece si lo hubo.
      if (k == TxnKind.saving || (k == null && netSaved != 0))
        AmountStat(label: 'Apartado', cents: netSaved, color: colors.saving),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Row(
        children: [
          for (final (i, s) in stats.indexed) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(child: s),
          ],
        ],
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

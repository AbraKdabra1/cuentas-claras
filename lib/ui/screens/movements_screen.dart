import 'package:flutter/material.dart';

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
import '../widgets/period_switcher.dart';
import '../widgets/txn_tile.dart';

/// Movimientos del mes seleccionado, agrupados por día, con filtros por tipo
/// y categoría y búsqueda sin acentos. Tocar edita; deslizar borra.
class MovementsScreen extends StatefulWidget {
  const MovementsScreen({super.key});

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
        if (filter.kind == null || c.kind == filter.kind) c,
    ];
    final picked = await showModalBottomSheet<({int? id})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) =>
          _CategoryPicker(categories: cats, selectedId: filter.categoryId),
    );
    if (picked != null) state.setFilter(state.filter.withCategory(picked.id));
  }

  void _setKind(AppState state, TxnKind? kind) {
    var f = state.filter.withKind(kind);
    final catId = f.categoryId;
    if (kind != null &&
        catId != null &&
        state.categoryById(catId)?.kind != kind) {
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
              categoryName: state.categoryById(t.categoryId)?.name ?? '',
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
              : const Text('Movimientos'),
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
              segments: const [
                ButtonSegment(value: null, label: Text('Todo')),
                ButtonSegment(value: TxnKind.expense, label: Text('Gastos')),
                ButtonSegment(value: TxnKind.income, label: Text('Ingresos')),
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
                label: Text(filterCat.name, overflow: TextOverflow.ellipsis),
                onPressed: () => _pickCategory(state),
                onDeleted: () => state.setFilter(filter.withCategory(null)),
                deleteButtonTooltipMessage: 'Quitar filtro',
              ),
            ),
          ),
        if (visible.isNotEmpty)
          _TotalsBar(
            totals: sumByKind(visible),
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
    return ListView.builder(
      // Espacio para que el botón + no tape el último movimiento.
      padding: const EdgeInsets.only(bottom: 96),
      itemCount: rows.length,
      itemBuilder: (context, i) => switch (rows[i]) {
        final DayGroup g => _DayHeader(group: g, today: state.today),
        final Txn t => Dismissible(
          key: ValueKey('txn-${t.id}'),
          background: const _SwipeBackground(Alignment.centerLeft),
          secondaryBackground: const _SwipeBackground(Alignment.centerRight),
          onDismissed: (_) =>
              deleteTxnWithUndo(ScaffoldMessenger.of(context), state, t),
          child: TxnTile(
            txn: t,
            onTap: () => showTxnEditor(context, txn: t),
          ),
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
              color: net < 0 ? colors.expense : colors.income,
              fontFeatures: kTabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}

class _SwipeBackground extends StatelessWidget {
  const _SwipeBackground(this.alignment);

  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.errorContainer,
      alignment: alignment,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Icon(Icons.delete_outline_rounded, color: scheme.onErrorContainer),
    );
  }
}

/// Totales de lo que se ve en la lista (respeta filtros y búsqueda).
class _TotalsBar extends StatelessWidget {
  const _TotalsBar({required this.totals, required this.kind});

  final KindTotals totals;
  final TxnKind? kind;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Row(
        children: [
          if (kind != TxnKind.expense)
            Expanded(
              child: _Total(
                label: 'Ingresos',
                cents: totals.income,
                color: colors.income,
              ),
            ),
          if (kind == null) const SizedBox(width: 12),
          if (kind != TxnKind.income)
            Expanded(
              child: _Total(
                label: 'Gastos',
                cents: totals.expense,
                color: colors.expense,
              ),
            ),
        ],
      ),
    );
  }
}

class _Total extends StatelessWidget {
  const _Total({required this.label, required this.cents, required this.color});

  final String label;
  final int cents;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            formatMoney(cents),
            style: theme.textTheme.titleMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
              fontFeatures: kTabularFigures,
            ),
          ),
        ),
      ],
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
    final showKindHeaders =
        categories.any((c) => c.kind == TxnKind.expense) &&
        categories.any((c) => c.kind == TxnKind.income);

    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );

    Widget tile(Category c) => ListTile(
      leading: CategoryAvatar(category: c, size: 36),
      title: Text(c.archived ? '${c.name} (archivada)' : c.name),
      selected: c.id == selectedId,
      onTap: () => nav.pop((id: c.id)),
    );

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
              for (final kind in TxnKind.values) ...[
                if (showKindHeaders)
                  header(kind == TxnKind.expense ? 'Gastos' : 'Ingresos'),
                for (final c in categories)
                  if (c.kind == kind) tile(c),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

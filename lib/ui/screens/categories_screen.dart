import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../sheets/category_editor.dart';
import '../widgets/category_avatar.dart';
import '../widgets/glass.dart';

/// Categorías de gastos e ingresos: crear, editar, borrar (o archivar si
/// tienen movimientos). Cada principal con sus subcategorías debajo (§5n);
/// las archivadas van al final, atenuadas.
class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({super.key});

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: TxnKind.categoryKinds.length,
    vsync: this,
  );

  TxnKind get _kind => TxnKind.categoryKinds[_tabs.index];

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GlassScaffold(
      appBar: AppBar(
        title: const Text('Categorías'),
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            for (final k in TxnKind.categoryKinds)
              Tab(text: categoryKindTitle(k)),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          for (final k in TxnKind.categoryKinds) _CategoryList(kind: k),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Nueva categoría',
        onPressed: () => showCategoryEditor(context, kind: _kind),
        child: const Icon(Icons.add_rounded),
      ),
    );
  }
}

class _CategoryList extends StatelessWidget {
  const _CategoryList({required this.kind});

  final TxnKind kind;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final all = [
      for (final c in state.categories)
        if (c.kind == kind) c,
    ];
    final ids = {for (final c in all) c.id};
    bool isTop(Category c) => c.parentId == null || !ids.contains(c.parentId);
    final activeTops = [
      for (final c in all)
        if (!c.archived && isTop(c)) c,
    ];
    final archived = [
      for (final c in all)
        if (c.archived) c,
    ];

    Widget tile(Category c, {bool sub = false}) {
      final budget = c.budgetCents;
      final subs = state.subcategoriesOf(c.id!);
      final subsBudget = subs.fold(0, (sum, s) => sum + (s.budgetCents ?? 0));
      final String? subtitle;
      if (c.archived) {
        subtitle = 'Archivada';
      } else if (subs.isNotEmpty) {
        subtitle =
            '${subs.length} ${subs.length == 1 ? 'subcategoría' : 'subcategorías'}'
            '${subsBudget > 0 ? ' · presupuesto ${formatMoneyShort(subsBudget)} al mes' : ''}';
      } else if (budget != null) {
        subtitle = 'Presupuesto: ${formatMoneyShort(budget)} al mes';
      } else {
        subtitle = null;
      }
      final t = ListTile(
        contentPadding: EdgeInsetsDirectional.only(
          start: sub ? 48 : 16,
          end: 8,
        ),
        leading: CategoryAvatar(category: c, size: sub ? 32 : 40),
        title: Text(
          c.archived && c.parentId != null
              ? state.categoryLabel(c.id!)
              : c.name,
        ),
        subtitle: subtitle == null ? null : Text(subtitle),
        trailing: sub || c.archived
            ? const Icon(Icons.chevron_right_rounded)
            // Agregar una subcategoría directo a esta principal (§5n).
            : IconButton(
                tooltip: 'Agregar subcategoría a ${c.name}',
                icon: const Icon(Icons.add_circle_outline_rounded),
                onPressed: () =>
                    showCategoryEditor(context, kind: kind, parentId: c.id),
              ),
        onTap: () => showCategoryEditor(context, category: c, kind: kind),
      );
      return c.archived ? Opacity(opacity: 0.6, child: t) : t;
    }

    return ListView(
      // Espacio para que el botón + no tape la última.
      padding: const EdgeInsets.only(top: 8, bottom: 96),
      children: [
        // Cada principal y, debajo, sus subcategorías (§5n).
        for (final c in activeTops) ...[
          tile(c),
          for (final s in state.subcategoriesOf(c.id!)) tile(s, sub: true),
        ],
        if (archived.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              'Archivadas',
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          for (final c in archived) tile(c),
        ],
      ],
    );
  }
}

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../sheets/category_editor.dart';
import '../widgets/category_avatar.dart';
import '../widgets/glass.dart';

/// Categorías de gastos e ingresos: crear, editar, borrar (o archivar si
/// tienen movimientos). Las archivadas van al final, atenuadas.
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
    final active = [
      for (final c in all)
        if (!c.archived) c,
    ];
    final archived = [
      for (final c in all)
        if (c.archived) c,
    ];

    Widget tile(Category c) {
      final budget = c.budgetCents;
      final t = ListTile(
        leading: CategoryAvatar(category: c),
        title: Text(c.name),
        subtitle: c.archived
            ? const Text('Archivada')
            : budget == null
            ? null
            : Text('Presupuesto: ${formatMoney(budget)} al mes'),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => showCategoryEditor(context, category: c, kind: kind),
      );
      return c.archived ? Opacity(opacity: 0.6, child: t) : t;
    }

    return ListView(
      // Espacio para que el botón + no tape la última.
      padding: const EdgeInsets.only(top: 8, bottom: 96),
      children: [
        for (final c in active) tile(c),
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

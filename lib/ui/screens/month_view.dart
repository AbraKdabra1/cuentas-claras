import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/compare.dart';
import '../../state/stats.dart';
import '../theme.dart';
import '../widgets/category_avatar.dart';
import '../widgets/charts.dart';
import '../widgets/collapsible_section.dart';
import '../widgets/common.dart';
import '../widgets/glass.dart';
import '../widgets/period_switcher.dart';

/// "Con tus fijos pendientes el mes cerraría en ≈ $X." o, en un mes futuro,
/// "Solo con tus fijos…"; `null` si no hay fijos pendientes. El desglose está
/// en Fijos (§5w).
String? projectionText(
  FlowTotals pending,
  int available, {
  required bool futureMonth,
}) {
  if (pending.income == 0 && pending.expense == 0 && pending.saving == 0) {
    return null;
  }
  final left = available + pending.income - pending.expense - pending.saving;
  return '${futureMonth ? 'Solo con tus fijos' : 'Con tus fijos pendientes'} '
      // Espacio duro: el monto no se separa de su "≈".
      'el mes cerraría en ≈\u00A0${formatMoney(left, withCents: false)}.';
}

/// "Llevas $600 más que en noviembre a estas alturas." o, de un mes ya
/// cerrado, "Gastaste $600 menos que en noviembre." (§5z).
String comparisonText(MonthComparison c) {
  final month = kMonthNames[c.previousMonth.month - 1];
  final when = c.soFar ? ' a estas alturas' : '';
  final verb = c.soFar ? 'Llevas' : 'Gastaste';
  return switch (c.difference) {
    0 => '$verb lo mismo que en $month$when.',
    final d =>
      '$verb ${formatMoneyShort(d.abs())} ${d > 0 ? 'más' : 'menos'} que en '
          '$month$when.',
  };
}

/// Análisis > Mes (mes seleccionado): el balance con el % de ahorro contra la
/// meta y, en bandas plegables, cómo va contra el mes anterior (§5z) y en qué
/// se fue (por categoría y por tipo) (CLAUDE.md §5w).
class MonthView extends StatelessWidget {
  const MonthView({super.key, required this.onShowCategory});

  /// Abre Movimientos filtrado por una categoría.
  final ValueChanged<int> onShowCategory;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final today = state.today;
    final m = state.month;
    final summary = monthSummary(state.txns, m.year, m.month);
    final comparison = compareMonth(
      state.txns,
      state.categoryById,
      today: today,
      year: m.year,
      month: m.month,
    );
    final pending = pendingFixedInMonth(
      state.recurring,
      today,
      m.year,
      m.month,
    );

    return Column(
      children: [
        const PeriodSwitcher(),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              _MainCard(
                summary: summary,
                goalPercent: state.savingsGoalPercent,
                projection: projectionText(
                  pending,
                  summary.available,
                  futureMonth: m.isAfter(today),
                ),
              ),
              if (comparison != null)
                CollapsibleSection(
                  id: Sections.monthCompare,
                  title:
                      'Comparado con '
                      '${kMonthNames[comparison.previousMonth.month - 1]}',
                  child: _ComparisonBand(
                    comparison: comparison,
                    onShow: onShowCategory,
                  ),
                ),
              CollapsibleSection(
                id: Sections.monthByCategory,
                title: 'Por categoría',
                child: _CategoryList(
                  rows: categoryGroupSpending(summary, state.categories),
                  onShow: onShowCategory,
                ),
              ),
              CollapsibleSection(
                id: Sections.monthByNature,
                title: 'Gasto por tipo',
                child: _NatureBreakdown(summary: summary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Muted extends StatelessWidget {
  const _Muted(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// El balance del mes: una cifra grande, lo que entró, salió y se apartó, y
/// dos frases (cuánto de lo que entró se fue y cómo va el ahorro).
class _MainCard extends StatelessWidget {
  const _MainCard({
    required this.summary,
    required this.goalPercent,
    required this.projection,
  });

  final MonthSummary summary;
  final int goalPercent;
  final String? projection;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final available = summary.available;
    final spent = summary.spentRatio;
    final savings = summary.savingsRate;
    final metGoal = savings != null && savings * 100 >= goalPercent;
    final netSaved = summary.netSaved;

    return GlassCard(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Balance del mes',
            style: theme.textTheme.labelLarge?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              formatMoneyShort(available),
              style: theme.textTheme.displaySmall?.copyWith(
                color: available < 0 ? colors.expense : scheme.onSurface,
                fontWeight: FontWeight.w600,
                fontFeatures: kTabularFigures,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: AmountStat(
                  label: 'Entró',
                  cents: summary.income,
                  color: colors.income,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AmountStat(
                  label: 'Salió',
                  cents: summary.expense,
                  color: scheme.onSurface,
                ),
              ),
              if (netSaved != 0) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: AmountStat(
                    label: netSaved > 0 ? 'Apartaste' : 'Retiraste',
                    cents: netSaved.abs(),
                    color: colors.saving,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          if (spent == null)
            Text('Aún no registras ingresos este mes.', style: muted)
          else ...[
            RoundedProgress(
              value: spent,
              color: spent > 1
                  ? colors.expense
                  : spent >= 0.8
                  ? colors.variable
                  : colors.income,
            ),
            const SizedBox(height: 8),
            Text(
              spent > 1
                  ? 'Has gastado ${formatPercent(spent)} de lo que entró: '
                        'más de lo que entró'
                  : 'Has gastado el ${formatPercent(spent)} de lo que entró',
              style: muted,
            ),
          ],
          if (savings != null) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                if (metGoal) ...[
                  Icon(
                    Icons.check_circle_rounded,
                    size: 18,
                    color: colors.income,
                  ),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    'Ahorro: ${formatPercent(savings)} · meta $goalPercent %',
                    style: savings < 0
                        ? muted?.copyWith(color: colors.expense)
                        : muted,
                  ),
                ),
              ],
            ),
          ],
          if (projection case final p?) ...[
            const SizedBox(height: 4),
            Text(p, style: muted),
          ],
        ],
      ),
    );
  }
}

/// Cuánto más o menos que el mes anterior y las categorías donde más cambió.
/// Gastar más no es un error: sin rojo (§5w), solo una flecha.
class _ComparisonBand extends StatelessWidget {
  const _ComparisonBand({required this.comparison, required this.onShow});

  final MonthComparison comparison;
  final ValueChanged<int> onShow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final c = comparison;
    final small = theme.textTheme.bodySmall?.copyWith(color: muted);

    Widget row(CategoryChange x) {
      final diff = x.current - x.previous;
      return InkWell(
        onTap: () => onShow(x.category.id!),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              CategoryAvatar(category: x.category, size: 32),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      x.category.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge,
                    ),
                    Text(
                      '${formatMoneyShort(x.current)}, antes '
                      '${formatMoneyShort(x.previous)}',
                      style: small,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                flex: 2,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        diff > 0
                            ? Icons.arrow_upward_rounded
                            : Icons.arrow_downward_rounded,
                        size: 16,
                        color: muted,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${formatMoneyShort(diff.abs())} '
                        '${diff > 0 ? 'más' : 'menos'}',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(comparisonText(c), style: theme.textTheme.bodyLarge),
        if (c.average case final average?)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Tu promedio de $kAverageMonths meses'
              '${c.soFar ? ' a estas alturas' : ''}: '
              '${formatMoneyShort((average / 100).round() * 100)}',
              style: small,
            ),
          ),
        if (c.changes.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Donde más cambió', style: theme.textTheme.labelLarge),
          for (final x in c.changes) row(x),
        ],
      ],
    );
  }
}

class _NatureBreakdown extends StatelessWidget {
  const _NatureBreakdown({required this.summary});

  final MonthSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final total = summary.expense;
    if (total == 0) return const _Muted('Sin gastos este mes.');
    // Orden de lectura: lo fijo, lo del día a día y lo extraordinario.
    const order = [Nature.fixed, Nature.variable, Nature.oneTime];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StackedBar(
          parts: [
            for (final n in order)
              (value: summary.expenseByNature[n]!, color: colors.nature(n)),
          ],
        ),
        const SizedBox(height: 8),
        for (final n in order)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: colors.nature(n),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(n.label)),
                Text(
                  formatMoneyShort(summary.expenseByNature[n]!),
                  style: const TextStyle(fontFeatures: kTabularFigures),
                ),
                SizedBox(
                  width: 52,
                  child: Text(
                    formatPercent(summary.expenseByNature[n]! / total),
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Las categorías principales, de la que más gastó a la que menos. Tocar una
/// con subcategorías las despliega; una sin ellas abre sus movimientos (§5w).
class _CategoryList extends StatefulWidget {
  const _CategoryList({required this.rows, required this.onShow});

  final List<CategoryGroupSpend> rows;
  final ValueChanged<int> onShow;

  @override
  State<_CategoryList> createState() => _CategoryListState();
}

class _CategoryListState extends State<_CategoryList> {
  final _open = <int>{};

  @override
  Widget build(BuildContext context) {
    if (widget.rows.isEmpty) return const _Muted('Sin gastos este mes.');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final g in widget.rows) _group(context, g)],
    );
  }

  Widget _group(BuildContext context, CategoryGroupSpend g) {
    final id = g.category.id!;
    if (g.subs.isEmpty) {
      return _CategoryRow(
        category: g.category,
        spent: g.spent,
        budget: g.budget,
        onTap: () => widget.onShow(id),
      );
    }
    final open = _open.contains(id);
    final over = [
      for (final s in g.subs)
        if (s.category.budgetCents case final b? when s.spent > b)
          (name: s.category.name, cents: s.spent - b),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CategoryRow(
          category: g.category,
          spent: g.spent,
          budget: g.budget,
          budgetedSpent: g.budgetedSpent,
          open: open,
          // Desplegada, ya lo dice su subcategoría.
          warning: switch (over) {
            _ when open => null,
            [] => null,
            [final one] =>
              'Te pasaste ${formatMoneyShort(one.cents)} en ${one.name}',
            _ => 'Te pasaste en ${over.length} subcategorías',
          },
          onTap: () => setState(() => open ? _open.remove(id) : _open.add(id)),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          child: !open
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(left: 44, bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final s in g.subs)
                        _CategoryRow(
                          category: s.category,
                          spent: s.spent,
                          budget: s.category.budgetCents,
                          sub: true,
                          onTap: () => widget.onShow(s.category.id!),
                        ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () => widget.onShow(id),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: Text(
                            'Ver los movimientos de ${g.category.name}',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

/// Una categoría: ícono, nombre, gasto y, con presupuesto, "de $X" y su
/// barra. En una principal con subcategorías el presupuesto solo pinta la
/// barra (el detalle está al desplegarla).
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.category,
    required this.spent,
    required this.budget,
    required this.onTap,
    this.budgetedSpent,
    this.open,
    this.warning,
    this.sub = false,
  });

  final Category category;
  final int spent;
  final int? budget;

  /// Solo en grupos: lo que cuenta contra el presupuesto.
  final int? budgetedSpent;

  /// Solo en grupos: desplegado o no.
  final bool? open;

  /// "Te pasaste $35 en Restaurantes" (grupos).
  final String? warning;
  final bool sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final muted = theme.colorScheme.onSurfaceVariant;
    final group = open != null;
    final counted = budgetedSpent ?? spent;
    final b = budget;
    final level = b == null ? null : budgetLevel(counted, b);
    final avatar = sub ? 28.0 : 32.0;
    final alert =
        warning ??
        (!group && level == BudgetLevel.over
            ? 'Te pasaste ${formatMoneyShort(spent - b!)}'
            : null);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: sub ? 6 : 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // El monto se encoge si no cabe y el nombre conserva al menos
            // 56 dp.
            LayoutBuilder(
              builder: (context, box) {
                final moneyMax =
                    box.maxWidth - avatar - 12 - 8 - 56 - (group ? 24 : 0);
                return Row(
                  children: [
                    CategoryAvatar(category: category, size: avatar),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        category.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: sub
                            ? theme.textTheme.bodyMedium
                            : theme.textTheme.bodyLarge,
                      ),
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: moneyMax > 0 ? moneyMax : 0.0,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text.rich(
                          TextSpan(
                            text: formatMoneyShort(spent),
                            style:
                                (sub
                                        ? theme.textTheme.bodyMedium
                                        : theme.textTheme.titleMedium)
                                    ?.copyWith(fontFeatures: kTabularFigures),
                            children: [
                              if (b != null && !group)
                                TextSpan(
                                  text:
                                      ' de ${formatMoney(b, withCents: false)}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: muted,
                                  ),
                                ),
                            ],
                          ),
                          maxLines: 1,
                        ),
                      ),
                    ),
                    if (group)
                      AnimatedRotation(
                        turns: open! ? 0 : -0.25,
                        duration: const Duration(milliseconds: 200),
                        child: Icon(
                          Icons.expand_more_rounded,
                          color: muted,
                          semanticLabel: open!
                              ? 'Ocultar subcategorías'
                              : 'Ver subcategorías',
                        ),
                      ),
                  ],
                );
              },
            ),
            if (b != null)
              Padding(
                // La barra empieza donde empieza el nombre.
                padding: EdgeInsets.only(left: avatar + 12, top: 8),
                child: RoundedProgress(
                  value: b == 0 ? 1 : counted / b,
                  color: switch (level) {
                    BudgetLevel.over => colors.expense,
                    BudgetLevel.warning => colors.variable,
                    _ => colors.income,
                  },
                  height: sub ? 4 : 6,
                ),
              ),
            if (alert != null)
              Padding(
                padding: EdgeInsets.only(left: avatar + 12, top: 4),
                child: Text(
                  alert,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.expense,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

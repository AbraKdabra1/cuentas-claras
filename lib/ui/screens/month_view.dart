import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/stats.dart';
import '../theme.dart';
import '../widgets/category_avatar.dart';
import '../widgets/charts.dart';
import '../widgets/collapsible_section.dart';
import '../widgets/common.dart';
import '../widgets/period_switcher.dart';

/// "Faltan fijos por $X. Al cerrar el mes quedarían $Y." (mes actual) o
/// "Fijos del mes…" (meses futuros). Los apartados fijos pendientes también
/// restan de lo que quedaría para gastar. `null` si no hay fijos pendientes.
/// Sin "→": no todas las fuentes del teléfono la tienen.
String? projectionText(
  FlowTotals pending,
  int available, {
  required bool futureMonth,
}) {
  if (pending.income == 0 && pending.expense == 0 && pending.saving == 0) {
    return null;
  }
  final left = available + pending.income - pending.expense - pending.saving;
  final head = futureMonth ? 'Fijos del mes' : 'Faltan fijos';
  final parts = [
    if (pending.income > 0) 'entran ${formatMoney(pending.income)}',
    if (pending.expense > 0) 'salen ${formatMoney(pending.expense)}',
    if (pending.saving > 0) 'apartas ${formatMoney(pending.saving)}',
  ];
  final what = pending.income == 0 && pending.saving == 0
      ? '$head por ${formatMoney(pending.expense)}'
      : '$head: ${parts.length == 1 ? parts.single : '${parts.sublist(0, parts.length - 1).join(', ')} y ${parts.last}'}';
  return '$what. Al cerrar el mes quedarían ${formatMoney(left)}.';
}

/// Análisis > Mes (mes seleccionado): la tarjeta del mes con el % de ahorro
/// contra la meta y, en bandas plegables, el gasto por tipo y los
/// presupuestos por categoría (CLAUDE.md §5f y §5g).
class MonthView extends StatelessWidget {
  const MonthView({super.key, required this.onShowCategory});

  /// Tocar una categoría abre Movimientos filtrado por ella.
  final ValueChanged<int> onShowCategory;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final today = state.today;
    final m = state.month;
    final summary = monthSummary(state.txns, m.year, m.month);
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
              CollapsibleSection(
                id: Sections.monthByNature,
                title: 'Gasto por tipo',
                child: _NatureBreakdown(summary: summary),
              ),
              CollapsibleSection(
                id: Sections.monthByCategory,
                title: 'Por categoría',
                child: _CategoryList(
                  rows: categoryGroupSpending(summary, state.categories),
                  onTap: onShowCategory,
                ),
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

    return Card.filled(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              // Con apartados, lo disponible ya no incluye lo ahorrado.
              netSaved == 0 ? 'Disponible' : 'Disponible para gastar',
              style: theme.textTheme.labelLarge?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                formatMoney(available),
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
                    label: 'Ingresos',
                    cents: summary.income,
                    color: colors.income,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AmountStat(
                    label: 'Gastos',
                    cents: summary.expense,
                    color: colors.expense,
                  ),
                ),
              ],
            ),
            if (netSaved != 0) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(Icons.savings_rounded, size: 20, color: colors.saving),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      netSaved > 0
                          ? 'Apartaste ${formatMoney(netSaved)} para tu ahorro'
                          : 'Retiraste ${formatMoney(-netSaved)} de tu ahorro',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.saving,
                      ),
                    ),
                  ),
                ],
              ),
            ],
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
              const SizedBox(height: 6),
              Text(
                spent > 1
                    ? 'Has gastado ${formatPercent(spent)} de lo que entró: '
                          'más de lo que entró'
                    : 'Has gastado el ${formatPercent(spent)} de lo que entró',
                style: muted,
              ),
            ],
            if (savings != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    metGoal ? Icons.check_circle_rounded : Icons.flag_outlined,
                    size: 20,
                    color: metGoal ? colors.income : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      netSaved > 0
                          ? 'Ahorro: ${formatPercent(savings)} con lo apartado '
                                '· meta $goalPercent %'
                          : 'Ahorro: ${formatPercent(savings)} · meta '
                                '$goalPercent %',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: savings < 0 ? colors.expense : null,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (projection != null) ...[
              const Divider(height: 24),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.event_repeat_rounded,
                    size: 20,
                    color: colors.fixed,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(projection!, style: theme.textTheme.bodyMedium),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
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
                  formatMoney(summary.expenseByNature[n]!),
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

class _CategoryList extends StatelessWidget {
  const _CategoryList({required this.rows, required this.onTap});

  final List<CategoryGroupSpend> rows;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const _Muted('Sin gastos este mes.');
    final theme = Theme.of(context);
    final colors = context.appColors;
    final muted = theme.colorScheme.onSurfaceVariant;
    Widget row(
      Category c,
      int spent,
      int? budget, {
      required bool sub,
      bool group = false,
    }) => InkWell(
      onTap: () => onTap(c.id!),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: EdgeInsets.only(top: sub ? 4 : 8, bottom: sub ? 4 : 8),
        child: _categoryRow(
          c,
          spent,
          budget,
          theme,
          colors,
          muted,
          sub: sub,
          group: group,
        ),
      ),
    );
    // Cada principal con su total (y la suma de los presupuestos de sus
    // subcategorías) y, debajo, sus subcategorías (§5n).
    return Column(
      children: [
        for (final g in rows) ...[
          row(
            g.category,
            g.spent,
            g.budget,
            sub: false,
            group: g.subs.isNotEmpty,
          ),
          for (final r in g.subs)
            row(r.category, r.spent, r.category.budgetCents, sub: true),
        ],
      ],
    );
  }

  Widget _categoryRow(
    Category category,
    int spent,
    int? budget,
    ThemeData theme,
    AppColors colors,
    Color muted, {
    required bool sub,
    bool group = false,
  }) {
    final level = budget == null ? null : budgetLevel(spent, budget);
    final barColor = switch (level) {
      BudgetLevel.over => colors.expense,
      BudgetLevel.warning => colors.variable,
      _ => colors.income,
    };
    // Las subcategorías van sangradas y un poco más chicas.
    final indent = sub ? 44.0 : 0.0;
    final avatar = sub ? 24.0 : 32.0;
    // Las barras empiezan donde empieza el nombre.
    final barIndent = avatar + 12;
    return Padding(
      padding: EdgeInsets.only(left: indent),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // El monto se encoge si no cabe (en la subcategoría hay menos
          // ancho) y el nombre conserva al menos 56 dp.
          LayoutBuilder(
            builder: (context, box) {
              final moneyMax = box.maxWidth - avatar - 12 - 8 - 56;
              return Row(
              children: [
                CategoryAvatar(category: category, size: avatar),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    category.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: sub ? theme.textTheme.bodyMedium : null,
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
                        text: formatMoney(spent),
                        style: TextStyle(
                          fontFeatures: kTabularFigures,
                          fontSize: sub
                              ? theme.textTheme.bodyMedium?.fontSize
                              : null,
                        ),
                        children: [
                          if (budget != null)
                            TextSpan(
                              text:
                                  ' de ${formatMoney(budget, withCents: false)}',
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
              ],
            );
            },
          ),
          if (budget != null) ...[
            const SizedBox(height: 6),
            Padding(
              padding: EdgeInsets.only(left: barIndent),
              child: RoundedProgress(
                value: budget == 0 ? 1 : spent / budget,
                color: barColor,
                height: sub ? 4 : 6,
              ),
            ),
            // "Te pasaste" en la subcategoría que se pasó; el grupo solo pinta
            // su barra de rojo (menos cifras).
            if (level == BudgetLevel.over && !group)
              Padding(
                padding: EdgeInsets.only(left: barIndent, top: 4),
                child: Text(
                  'Te pasaste por ${formatMoney(spent - budget)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.expense,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

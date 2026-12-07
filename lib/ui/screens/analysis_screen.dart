import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/stats.dart';
import '../../state/txn_filter.dart';
import '../theme.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/period_switcher.dart';
import 'month_view.dart';

String _capitalized(String s) => s[0].toUpperCase() + s.substring(1);

/// Análisis con dos vistas: **Mes** (ver [MonthView]) y **Año** (tarjetas de
/// totales, cuatro gráficas y una tabla mes por mes; sirve para cualquier año
/// sin "reiniciar" nada).
class AnalysisScreen extends StatefulWidget {
  const AnalysisScreen({super.key, required this.onShowMovements});

  /// Al tocar una categoría en la vista Mes: abre Movimientos filtrado.
  final VoidCallback onShowMovements;

  @override
  State<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends State<AnalysisScreen> {
  bool _byYear = false;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.read(context);
    return Column(
      children: [
        AppBar(title: const Text('Análisis')),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Mes')),
                ButtonSegment(value: true, label: Text('Año')),
              ],
              selected: {_byYear},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _byYear = s.first),
            ),
          ),
        ),
        Expanded(
          child: _byYear
              ? const _YearView()
              : MonthView(
                  onShowCategory: (id) {
                    state.setFilter(state.categoryFilter(id));
                    widget.onShowMovements();
                  },
                ),
        ),
      ],
    );
  }
}

/// Análisis > Año (año seleccionado).
class _YearView extends StatefulWidget {
  const _YearView();

  @override
  State<_YearView> createState() => _YearViewState();
}

class _YearViewState extends State<_YearView> {
  /// `null` = el año en curso.
  int? _year;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final today = state.today;
    final year = _year ?? today.year;
    final s = yearSummary(state.txns, year);
    final colors = context.appColors;
    final last = lastMonthToChart(year, today);
    // Solo se usa cuando hay datos (ver `s.hasData` abajo).
    final first = s.firstMonthWithData ?? 1;

    return Column(
      children: [
        YearSwitcher(year: year, onChanged: (y) => setState(() => _year = y)),
        Expanded(
          child: !s.hasData
              ? EmptyState(
                  icon: Icons.insights_rounded,
                  title: 'Sin movimientos en $year',
                  message:
                      'Cuando registres movimientos de este año verás aquí '
                      'sus gráficas.',
                )
              : ListView(
                  padding: const EdgeInsets.only(bottom: 32),
                  children: [
                    _StatsGrid(
                      summary: s,
                      goalPercent: state.savingsGoalPercent,
                    ),
                    _ChartSection(
                      title: 'Ingresos y gastos por mes',
                      legend: [
                        (label: 'Ingresos', color: colors.income),
                        (label: 'Gastos', color: colors.expense),
                      ],
                      child: IncomeExpenseBars(summary: s),
                    ),
                    _ChartSection(
                      title: 'Gasto por tipo',
                      legend: [
                        for (final n in const [
                          Nature.fixed,
                          Nature.variable,
                          Nature.oneTime,
                        ])
                          (label: n.label, color: colors.nature(n)),
                      ],
                      child: NatureBars(summary: s),
                    ),
                    _ChartSection(
                      title: 'Gasto por categoría',
                      child: s.expense == 0
                          ? const _Muted('Sin gastos este año.')
                          : CategoryDonut(
                              // Por categoría principal (§5n).
                              slices: topCategories(
                                rollUpToTopCategories(
                                  s.expenseByCategory,
                                  state.categoryById,
                                ),
                                state.categoryById,
                              ),
                              total: s.expense,
                            ),
                    ),
                    _ChartSection(
                      title: 'Ahorro acumulado',
                      subtitle: year == today.year
                          ? 'hasta ${kMonthNames[today.month - 1]}'
                          : null,
                      // Solo hay datos en meses que aún no llegan (p. ej.
                      // un año futuro): no hay ahorro que graficar.
                      child: first > last
                          ? const _Muted('Todavía no hay meses que graficar.')
                          : SavingsLine(
                              cumulative: s.cumulativeSavings(last),
                              from: first - 1,
                            ),
                    ),
                    _ChartSection(
                      title: 'Mes por mes',
                      child: _MonthTable(
                        summary: s,
                        firstMonth: first,
                        lastMonth: last,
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

class _StatsGrid extends StatelessWidget {
  const _StatsGrid({required this.summary, required this.goalPercent});

  final YearSummary summary;
  final int goalPercent;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final s = summary;
    final rate = s.savingsRate;
    final avg = s.averageMonthlyExpense;
    final n = s.monthsWithData;
    final worst = s.mostExpensiveMonth;
    final cards = [
      (
        label: 'Ingresos',
        value: formatMoney(s.income),
        caption: null,
        color: colors.income,
      ),
      (
        label: 'Gastos',
        value: formatMoney(s.expense),
        caption: null,
        color: colors.expense,
      ),
      (
        label: 'Ahorro',
        value: formatMoney(s.savings),
        caption: null,
        color: s.savings < 0 ? colors.expense : onSurface,
      ),
      (
        label: '% de ahorro',
        value: rate == null ? '—' : formatPercent(rate),
        caption: 'meta $goalPercent %',
        color: rate != null && rate * 100 >= goalPercent
            ? colors.income
            : onSurface,
      ),
      (
        label: 'Gasto promedio al mes',
        value: avg == null ? '—' : formatMoney(avg),
        caption: n == 1 ? 'en 1 mes con datos' : 'en $n meses con datos',
        color: onSurface,
      ),
      (
        label: 'Mes más caro',
        value: worst == null ? '—' : _capitalized(kMonthNames[worst - 1]),
        caption: worst == null
            ? null
            : formatMoney(s.months[worst - 1].expense),
        color: onSurface,
      ),
      // El ahorro del año se parte en lo apartado y lo que quedó libre.
      if (s.netSaved != 0) ...[
        (
          label: 'Apartado',
          value: formatMoney(s.netSaved),
          caption: 'parte de tu ahorro',
          color: colors.saving,
        ),
        (
          label: 'Libre (sin apartar)',
          value: formatMoney(s.savings - s.netSaved),
          caption: 'el resto de tu ahorro',
          color: onSurface,
        ),
      ],
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 32 - 8) / 2;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in cards)
                SizedBox(
                  width: width,
                  child: _StatCard(
                    label: c.label,
                    value: c.value,
                    caption: c.caption,
                    color: c.color,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.color,
    this.caption,
  });

  final String label;
  final String value;
  final String? caption;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Card.filled(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(color: muted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ),
            Text(
              caption ?? '',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _ChartSection extends StatelessWidget {
  const _ChartSection({
    required this.title,
    required this.child,
    this.subtitle,
    this.legend,
  });

  final String title;
  final String? subtitle;
  final List<({String label, Color color})>? legend;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(
              text: title,
              style: theme.textTheme.titleMedium,
              children: [
                if (subtitle != null)
                  TextSpan(
                    text: ' · $subtitle',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          if (legend != null) ...[
            const SizedBox(height: 6),
            ChartLegend(items: legend!),
          ],
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// Tabla compacta: mes, ingresos, gastos y ahorro (en pesos, sin centavos),
/// con total.
class _MonthTable extends StatelessWidget {
  const _MonthTable({
    required this.summary,
    required this.firstMonth,
    required this.lastMonth,
  });

  final YearSummary summary;

  /// Del primer mes con datos al último transcurrido (1–12), más cualquier
  /// mes fuera de ese rango que tenga datos.
  final int firstMonth;
  final int lastMonth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final base = theme.textTheme.bodySmall?.copyWith(
      fontFeatures: kTabularFigures,
    );
    final bold = base?.copyWith(fontWeight: FontWeight.w600);
    final muted = base?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    Widget cell(String text, TextStyle? style, {bool end = true}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(
        text,
        style: style,
        textAlign: end ? TextAlign.end : TextAlign.start,
      ),
    );
    String money(int cents) => formatMoney(cents, withCents: false);
    Color savingsColor(int cents) => cents < 0 ? colors.expense : colors.income;

    TableRow row(String label, int income, int expense, {bool total = false}) {
      final style = total ? bold : base;
      return TableRow(
        decoration: total
            ? BoxDecoration(
                border: Border(
                  top: BorderSide(color: theme.colorScheme.outlineVariant),
                ),
              )
            : null,
        children: [
          cell(label, style, end: false),
          cell(money(income), style?.copyWith(color: colors.income)),
          cell(money(expense), style?.copyWith(color: colors.expense)),
          cell(
            money(income - expense),
            style?.copyWith(color: savingsColor(income - expense)),
          ),
        ],
      );
    }

    final months = summary.months;
    return Table(
      columnWidths: const {
        0: FixedColumnWidth(44),
        1: FlexColumnWidth(),
        2: FlexColumnWidth(),
        3: FlexColumnWidth(),
      },
      children: [
        TableRow(
          children: [
            cell('Mes', muted, end: false),
            cell('Ingresos', muted),
            cell('Gastos', muted),
            cell('Ahorro', muted),
          ],
        ),
        for (var i = 0; i < 12; i++)
          if ((i + 1 >= firstMonth && i < lastMonth) || months[i].hasData)
            row(
              _capitalized(kMonthShort[i]),
              months[i].income,
              months[i].expense,
            ),
        row('Total', summary.income, summary.expense, total: true),
      ],
    );
  }
}

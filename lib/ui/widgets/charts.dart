import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/stats.dart';
import '../theme.dart';
import 'category_avatar.dart';

/// Iniciales de los meses para el eje X.
const List<String> kMonthInitials = [
  'E',
  'F',
  'M',
  'A',
  'M',
  'J',
  'J',
  'A',
  'S',
  'O',
  'N',
  'D',
];

/// "Octubre" (índice 0 = enero).
String _monthTitle(int index) {
  final name = kMonthNames[index];
  return name[0].toUpperCase() + name.substring(1);
}

/// Paso "redondo" (1, 2 o 5 × 10ⁿ) para dividir `span` en unas `ticks`
/// partes en el eje Y.
double niceStep(double span, {int ticks = 4}) {
  if (span <= 0) return 1;
  final raw = span / ticks;
  final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  final norm = raw / mag;
  final nice = norm <= 1
      ? 1
      : norm <= 2
      ? 2
      : norm <= 5
      ? 5
      : 10;
  return nice * mag;
}

/// Tope del eje Y (múltiplo de su paso) para valores de 0 a `maxValue`.
({double max, double step}) niceAxis(double maxValue) {
  final step = niceStep(maxValue);
  final top = maxValue <= 0 ? step : (maxValue / step).ceil() * step;
  return (max: top, step: step);
}

FlTitlesData _monthTitles(BuildContext context, double yStep) {
  final style = Theme.of(context).textTheme.labelSmall
      ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
  const none = AxisTitles(sideTitles: SideTitles(showTitles: false));
  return FlTitlesData(
    topTitles: none,
    rightTitles: none,
    leftTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 44,
        interval: yStep,
        getTitlesWidget: (value, meta) => SideTitleWidget(
          meta: meta,
          child: Text(formatMoneyCompact((value * 100).round()), style: style),
        ),
      ),
    ),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 22,
        interval: 1,
        getTitlesWidget: (value, meta) {
          final i = value.round();
          return SideTitleWidget(
            meta: meta,
            child: Text(
              i >= 0 && i < 12 ? kMonthInitials[i] : '',
              style: style,
            ),
          );
        },
      ),
    ),
  );
}

FlGridData _grid(BuildContext context, double yStep) => FlGridData(
  drawVerticalLine: false,
  horizontalInterval: yStep,
  getDrawingHorizontalLine: (_) => FlLine(
    color: Theme.of(context).colorScheme.outlineVariant,
    strokeWidth: 1,
  ),
);

TextStyle _tooltipStyle(BuildContext context) => TextStyle(
  color: Theme.of(context).colorScheme.onInverseSurface,
  fontSize: 12,
  fontWeight: FontWeight.w500,
);

/// Leyenda: punto de color y nombre.
class ChartLegend extends StatelessWidget {
  const ChartLegend({super.key, required this.items});

  final List<({String label, Color color})> items;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    return Wrap(
      spacing: 16,
      runSpacing: 4,
      children: [
        for (final it in items)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: it.color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(it.label, style: style),
            ],
          ),
      ],
    );
  }
}

/// Barras agrupadas por mes: ingresos (verde) contra gastos (rojo).
class IncomeExpenseBars extends StatelessWidget {
  const IncomeExpenseBars({super.key, required this.summary});

  final YearSummary summary;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final scheme = Theme.of(context).colorScheme;
    final months = summary.months;
    final top = months.fold(
      0,
      (m, s) => math.max(m, math.max(s.income, s.expense)),
    );
    final axis = niceAxis(top / 100);
    const radius = BorderRadius.vertical(top: Radius.circular(2));
    return AspectRatio(
      aspectRatio: 1.5,
      child: BarChart(
        BarChartData(
          minY: 0,
          maxY: axis.max,
          alignment: BarChartAlignment.spaceAround,
          titlesData: _monthTitles(context, axis.step),
          gridData: _grid(context, axis.step),
          borderData: FlBorderData(show: false),
          barGroups: [
            for (var i = 0; i < 12; i++)
              BarChartGroupData(
                x: i,
                barsSpace: 2,
                barRods: [
                  BarChartRodData(
                    toY: months[i].income / 100,
                    color: colors.income,
                    width: 7,
                    borderRadius: radius,
                  ),
                  BarChartRodData(
                    toY: months[i].expense / 100,
                    color: colors.expense,
                    width: 7,
                    borderRadius: radius,
                  ),
                ],
              ),
          ],
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => scheme.inverseSurface,
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipItem: (group, _, _, rodIndex) {
                final m = months[group.x];
                return BarTooltipItem(
                  '${_monthTitle(group.x)}\n'
                  '${rodIndex == 0 ? 'Ingresos' : 'Gastos'}: '
                  '${formatMoney(rodIndex == 0 ? m.income : m.expense)}',
                  _tooltipStyle(context),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Barras apiladas por mes: gasto Fijo / Variable / Único.
class NatureBars extends StatelessWidget {
  const NatureBars({super.key, required this.summary});

  final YearSummary summary;

  static const _order = [Nature.fixed, Nature.variable, Nature.oneTime];

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final scheme = Theme.of(context).colorScheme;
    final months = summary.months;
    final top = months.fold(0, (m, s) => math.max(m, s.expense));
    final axis = niceAxis(top / 100);
    return AspectRatio(
      aspectRatio: 1.5,
      child: BarChart(
        BarChartData(
          minY: 0,
          maxY: axis.max,
          alignment: BarChartAlignment.spaceAround,
          titlesData: _monthTitles(context, axis.step),
          gridData: _grid(context, axis.step),
          borderData: FlBorderData(show: false),
          barGroups: [
            for (var i = 0; i < 12; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: months[i].expense / 100,
                    width: 14,
                    color: colors.fixed,
                    borderRadius: BorderRadius.zero,
                    rodStackItems: _stack(months[i], colors),
                  ),
                ],
              ),
          ],
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => scheme.inverseSurface,
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipItem: (group, _, _, _) {
                final m = months[group.x];
                if (m.expense == 0) return null;
                return BarTooltipItem(
                  [
                    _monthTitle(group.x),
                    for (final n in _order)
                      if (m.expenseByNature[n]! > 0)
                        '${n.label}: ${formatMoney(m.expenseByNature[n]!)}',
                  ].join('\n'),
                  _tooltipStyle(context),
                  textAlign: TextAlign.start,
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  List<BarChartRodStackItem> _stack(MonthSummary m, AppColors colors) {
    var from = 0.0;
    return [
      for (final n in _order)
        if (m.expenseByNature[n]! > 0)
          BarChartRodStackItem(
            from,
            from += m.expenseByNature[n]! / 100,
            colors.nature(n),
          ),
    ];
  }
}

/// Dona de gasto por categoría con el total al centro y, debajo, la lista
/// con monto y porcentaje.
class CategoryDonut extends StatelessWidget {
  const CategoryDonut({super.key, required this.slices, required this.total});

  final List<CategorySlice> slices;
  final int total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    Color colorOf(CategorySlice s) => s.category == null
        ? theme.colorScheme.outline
        : categoryColor(context, s.category);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 200,
          child: Stack(
            alignment: Alignment.center,
            children: [
              PieChart(
                PieChartData(
                  sectionsSpace: 2,
                  centerSpaceRadius: 58,
                  pieTouchData: PieTouchData(enabled: false),
                  sections: [
                    for (final s in slices)
                      PieChartSectionData(
                        value: s.cents.toDouble(),
                        color: colorOf(s),
                        radius: 32,
                        showTitle: false,
                      ),
                  ],
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Total',
                    style: theme.textTheme.labelSmall?.copyWith(color: muted),
                  ),
                  Text(
                    formatMoney(total, withCents: false),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (final s in slices)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: colorOf(s),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    s.category?.name ?? 'Otras',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatMoney(s.cents),
                  style: const TextStyle(fontFeatures: kTabularFigures),
                ),
                SizedBox(
                  width: 52,
                  child: Text(
                    formatPercent(total == 0 ? 0 : s.cents / total),
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Línea de ahorro acumulado mes a mes (`cumulative[0]` = enero), en centavos.
class SavingsLine extends StatelessWidget {
  const SavingsLine({super.key, required this.cumulative, this.from = 0});

  final List<int> cumulative;

  /// Primer mes a dibujar (0 = enero); antes de empezar a usar la app no hay
  /// nada que mostrar. Debe ser menor que `cumulative.length`.
  final int from;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final scheme = Theme.of(context).colorScheme;
    final values = [
      for (var i = from; i < cumulative.length; i++) cumulative[i] / 100,
    ];
    final low = math.min(0.0, values.reduce(math.min));
    final high = math.max(0.0, values.reduce(math.max));
    final step = niceStep(math.max(high - low, 1));
    final minY = (low / step).floor() * step;
    var maxY = (high / step).ceil() * step;
    if (maxY <= minY) maxY = minY + step;
    final color = values.last < 0 ? colors.expense : colors.income;
    return AspectRatio(
      aspectRatio: 1.5,
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: 11,
          minY: minY,
          maxY: maxY,
          titlesData: _monthTitles(context, step),
          gridData: _grid(context, step),
          borderData: FlBorderData(show: false),
          extraLinesData: ExtraLinesData(
            horizontalLines: [
              if (minY < 0)
                HorizontalLine(y: 0, color: scheme.outline, strokeWidth: 1),
            ],
          ),
          lineBarsData: [
            LineChartBarData(
              spots: [
                for (var i = 0; i < values.length; i++)
                  FlSpot((from + i).toDouble(), values[i]),
              ],
              isCurved: true,
              preventCurveOverShooting: true,
              color: color,
              barWidth: 3,
              dotData: const FlDotData(show: true),
              belowBarData: BarAreaData(
                show: true,
                color: color.withValues(alpha: 0.12),
              ),
            ),
          ],
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => scheme.inverseSurface,
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              getTooltipItems: (spots) => [
                for (final s in spots)
                  LineTooltipItem(
                    '${_monthTitle(s.x.round())}\n'
                    '${formatMoney(cumulative[s.x.round()])}',
                    _tooltipStyle(context),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Barra horizontal dividida en partes proporcionales (p. ej. gasto Fijo /
/// Variable / Único). Las partes en 0 no se dibujan.
class StackedBar extends StatelessWidget {
  const StackedBar({super.key, required this.parts, this.height = 14});

  final List<({int value, Color color})> parts;
  final double height;

  @override
  Widget build(BuildContext context) {
    final total = parts.fold(0, (sum, p) => sum + (p.value > 0 ? p.value : 0));
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      // Ancho completo siempre: si no, mientras crece la barra mediría lo
      // que su relleno.
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: total == 0
            ? ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
              )
            // Al aparecer, la barra crece de izquierda a derecha con sus
            // partes en proporción (§5l). El fondo es un DecoratedBox para no
            // sumar un ColoredBox más a las partes.
            : DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                ),
                child: _Fill(
                  target: 1,
                  builder: (t) => FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: t,
                    child: Row(
                      // Sin stretch, cada ColoredBox (sin hijo) mediría 0 de
                      // alto.
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final p in parts)
                          if (p.value > 0)
                            Expanded(
                              // Escala a 1000 para que partes chicas no
                              // desaparezcan.
                              flex: (p.value * 1000 / total).round().clamp(
                                1,
                                1000,
                              ),
                              child: ColoredBox(color: p.color),
                            ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// Duración y curva de los llenados animados de barras y porcentajes (§5l).
const Duration kFillDuration = Duration(milliseconds: 900);
const Curve kFillCurve = Curves.easeOutCubic;

/// Sin animación si el teléfono pide reducir animaciones.
Duration fillDurationOf(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : kFillDuration;

/// Anima un valor desde 0 hasta `target` al aparecer y de un valor a otro
/// cuando cambia (los llenados de §5l).
class _Fill extends StatelessWidget {
  const _Fill({required this.target, required this.builder});

  final double target;
  final Widget Function(double value) builder;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: target),
    duration: fillDurationOf(context),
    curve: kFillCurve,
    builder: (context, value, _) => builder(value),
  );
}

/// Número que sube desde 0 al aparecer, al mismo ritmo que las barras (p. ej.
/// "Te queda el 62 %"). `builder` recibe el valor de ese momento.
class CountUp extends StatelessWidget {
  const CountUp({super.key, required this.value, required this.builder});

  final double value;
  final Widget Function(BuildContext context, double value) builder;

  @override
  Widget build(BuildContext context) =>
      _Fill(target: value, builder: (v) => builder(context, v));
}

/// Barra de avance redondeada con fondo del mismo color, más tenue. Se llena
/// con una animación al aparecer y se desliza al cambiar (§5l); el relleno
/// lleva un degradado y un brillo arriba, como de vidrio.
class RoundedProgress extends StatelessWidget {
  const RoundedProgress({
    super.key,
    required this.value,
    required this.color,
    this.height = 8,
  });

  /// 0..1 (se recorta).
  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(height / 2);
    final target = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    return Semantics(
      value: '${(target * 100).round()} %',
      child: ClipRRect(
        borderRadius: radius,
        child: SizedBox(
          width: double.infinity,
          height: height,
          child: ColoredBox(
            color: color.withValues(alpha: 0.15),
            child: _Fill(
              target: target,
              builder: (v) => FractionallySizedBox(
                key: const ValueKey('progress-fill'),
                alignment: Alignment.centerLeft,
                widthFactor: v.clamp(0.0, 1.0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    gradient: LinearGradient(
                      colors: [
                        Color.lerp(color, Colors.white, 0.25)!,
                        color,
                      ],
                    ),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.white.withValues(alpha: 0.30),
                          Colors.white.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

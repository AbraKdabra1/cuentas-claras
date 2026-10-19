import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/dates.dart';

/// `‹ octubre 2026 ›`. Las flechas cambian de mes; tocar el mes abre un
/// selector de mes y año. Usa el mes compartido de [AppScope].
class PeriodSwitcher extends StatelessWidget {
  const PeriodSwitcher({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final m = state.month;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: 'Mes anterior',
          onPressed: () => state.shiftMonth(-1),
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Flexible(
          child: TextButton(
            onPressed: () async {
              final picked = await showMonthYearPicker(
                context,
                initial: m,
                today: state.today,
              );
              if (picked != null) state.setMonth(picked);
            },
            child: Text(
              formatMonthYear(m.year, m.month),
              style: Theme.of(context).textTheme.titleMedium,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Mes siguiente',
          onPressed: () => state.shiftMonth(1),
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}

/// `‹ 2026 ›` para pantallas por año (Análisis).
class YearSwitcher extends StatelessWidget {
  const YearSwitcher({super.key, required this.year, required this.onChanged});

  final int year;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: 'Año anterior',
          onPressed: year > 2000 ? () => onChanged(year - 1) : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text('$year', style: Theme.of(context).textTheme.titleMedium),
        ),
        IconButton(
          tooltip: 'Año siguiente',
          onPressed: year < 2100 ? () => onChanged(year + 1) : null,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}

/// Diálogo para elegir mes y año. Devuelve el día 1 del mes (UTC) o `null`.
Future<DateTime?> showMonthYearPicker(
  BuildContext context, {
  required DateTime initial,
  required DateTime today,
}) => showDialog<DateTime>(
  context: context,
  builder: (_) => _MonthYearPicker(initial: initial, today: today),
);

class _MonthYearPicker extends StatefulWidget {
  const _MonthYearPicker({required this.initial, required this.today});

  final DateTime initial;
  final DateTime today;

  @override
  State<_MonthYearPicker> createState() => _MonthYearPickerState();
}

class _MonthYearPickerState extends State<_MonthYearPicker> {
  static const _minYear = 2000;
  static const _maxYear = 2100;
  static const _cellWidth = 76.0;

  late int _year = widget.initial.year;

  @override
  Widget build(BuildContext context) {
    final nav = Navigator.of(context);
    return AlertDialog(
      // Más angosto que el margen normal para caber en teléfonos de 340 dp.
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      title: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            tooltip: 'Año anterior',
            onPressed: _year > _minYear ? () => setState(() => _year--) : null,
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Text('$_year'),
          IconButton(
            tooltip: 'Año siguiente',
            onPressed: _year < _maxYear ? () => setState(() => _year++) : null,
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
      // Wrap (no GridView): AlertDialog mide su contenido por intrínsecos.
      content: SizedBox(
        width: _cellWidth * 3 + 16,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var m = 1; m <= 12; m++)
              SizedBox(width: _cellWidth, child: _monthButton(m, nav)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () =>
              nav.pop(DateTime.utc(widget.today.year, widget.today.month)),
          child: const Text('Este mes'),
        ),
        TextButton(onPressed: nav.pop, child: const Text('Cancelar')),
      ],
    );
  }

  Widget _monthButton(int m, NavigatorState nav) {
    final label = kMonthShort[m - 1];
    final text = Text(label[0].toUpperCase() + label.substring(1));
    void pick() => nav.pop(DateTime.utc(_year, m));
    final selected = _year == widget.initial.year && m == widget.initial.month;
    final isCurrent = _year == widget.today.year && m == widget.today.month;
    if (selected) return FilledButton(onPressed: pick, child: text);
    if (isCurrent) return OutlinedButton(onPressed: pick, child: text);
    return TextButton(onPressed: pick, child: text);
  }
}

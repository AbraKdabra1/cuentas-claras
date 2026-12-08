/// Lo que muestra el widget de la pantalla de inicio (CLAUDE.md §5u): el
/// texto se arma aquí (puro) y el widget de Android solo lo pinta.
library;

import '../core/money.dart';
import '../core/periods.dart';
import 'period_stats.dart';

/// Color de la barra y del título: verde, ámbar (menos del 20 %), rojo (te
/// pasaste) o neutro.
enum WidgetLevel { ok, low, over, none }

class HomeWidgetData {
  const HomeWidgetData({
    required this.title,
    required this.subtitle,
    this.percent,
    this.level = WidgetLevel.none,
  });

  final String title;
  final String subtitle;

  /// Lo que se llena la barra (0 a 100); `null` = sin barra.
  final int? percent;
  final WidgetLevel level;

  Map<String, Object> toMap() => {
    'title': title,
    'subtitle': subtitle,
    'percent': percent ?? -1,
    'level': level.name,
  };

  @override
  bool operator ==(Object other) =>
      other is HomeWidgetData &&
      other.title == title &&
      other.subtitle == subtitle &&
      other.percent == percent &&
      other.level == level;

  @override
  int get hashCode => Object.hash(title, subtitle, percent, level);

  @override
  String toString() => 'HomeWidgetData($title | $subtitle | $percent)';
}

/// El widget según el periodo abierto (las mismas cifras de $, §5g). Con
/// `showAmounts` apagado no enseña cifras: solo el botón "+ Gasto".
HomeWidgetData homeWidgetData(
  PeriodSummary? s,
  DateTime today, {
  bool showAmounts = true,
}) {
  if (!showAmounts) {
    return const HomeWidgetData(
      title: 'Cuentas Claras',
      subtitle: 'Toca + Gasto para registrar uno',
    );
  }
  if (s == null) {
    return const HomeWidgetData(
      title: 'Registra tu último cobro',
      subtitle: 'Abre la app y toca "Me pagaron"',
    );
  }
  final until = formatDayMonthShort(s.nextPayday, today);
  final ratio = s.freeRatio;
  if (ratio == null) {
    return HomeWidgetData(
      title: 'Aún no entra nada',
      subtitle: 'Próximo cobro ≈ $until',
      percent: 0,
    );
  }
  if (ratio < 0) {
    return HomeWidgetData(
      title: 'Te pasaste por ${formatMoneyShort(-s.free)}',
      subtitle: 'Próximo cobro ≈ $until',
      percent: 0,
      level: WidgetLevel.over,
    );
  }
  return HomeWidgetData(
    title: 'Te queda el ${formatPercent(ratio)}',
    subtitle: 'Libre: ${formatMoneyShort(s.free)} · cobro ≈ $until',
    percent: (ratio * 100).round().clamp(0, 100),
    level: ratio < 0.2 ? WidgetLevel.low : WidgetLevel.ok,
  );
}

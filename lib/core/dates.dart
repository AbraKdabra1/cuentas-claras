/// Utilidades de fechas "solo día" (sin hora ni zona horaria).
///
/// Todas las fechas de la app se manejan como `DateTime.utc(año, mes, día)` a
/// medianoche, así sumar días nunca se ve afectado por el horario de verano.
/// En la base de datos se guardan como texto `yyyy-MM-dd`.
library;

const List<String> kMonthNames = [
  'enero',
  'febrero',
  'marzo',
  'abril',
  'mayo',
  'junio',
  'julio',
  'agosto',
  'septiembre',
  'octubre',
  'noviembre',
  'diciembre',
];

const List<String> kMonthShort = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

/// Índice 0 = lunes (como `DateTime.monday == 1`).
const List<String> kWeekdayShort = [
  'Lun',
  'Mar',
  'Mié',
  'Jue',
  'Vie',
  'Sáb',
  'Dom',
];

const List<String> kWeekdayNames = [
  'lunes',
  'martes',
  'miércoles',
  'jueves',
  'viernes',
  'sábado',
  'domingo',
];

/// Convierte cualquier `DateTime` (normalmente local) a su fecha "solo día".
DateTime dateOnly(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// Fecha "solo día" desde sus partes. Acepta desbordes (`día 0` = último del mes anterior).
DateTime ymdDate(int year, int month, int day) =>
    DateTime.utc(year, month, day);

DateTime addDays(DateTime d, int days) =>
    DateTime.utc(d.year, d.month, d.day + days);

/// Días de `a` a `b` (positivo si `b` es posterior).
int daysBetween(DateTime a, DateTime b) =>
    dateOnly(b).difference(dateOnly(a)).inDays;

int daysInMonth(int year, int month) => DateTime.utc(year, month + 1, 0).day;

/// La fecha `day` del mes indicado, topada al último día (31 → 30 de abril).
/// `month` puede salirse de 1..12; se normaliza al año correspondiente.
DateTime clampedDate(int year, int month, int day) {
  final first = DateTime.utc(year, month, 1);
  final last = daysInMonth(first.year, first.month);
  return DateTime.utc(first.year, first.month, day > last ? last : day);
}

/// Número de meses desde el año 0; útil para restar meses.
int monthIndex(DateTime d) => d.year * 12 + (d.month - 1);

String _two(int n) => n.toString().padLeft(2, '0');

/// `yyyy-MM-dd`
String toYmd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';

/// Lee `yyyy-MM-dd`. Lanza [FormatException] si no es válido.
DateTime parseYmd(String s) {
  final parts = s.split('-');
  if (parts.length != 3) throw FormatException('Fecha inválida', s);
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final d = int.tryParse(parts[2]);
  if (y == null || m == null || d == null || m < 1 || m > 12 || d < 1) {
    throw FormatException('Fecha inválida', s);
  }
  if (d > daysInMonth(y, m)) throw FormatException('Fecha inválida', s);
  return DateTime.utc(y, m, d);
}

DateTime? tryParseYmd(String? s) {
  if (s == null || s.isEmpty) return null;
  try {
    return parseYmd(s);
  } on FormatException {
    return null;
  }
}

DateTime maxDate(DateTime a, DateTime b) => a.isAfter(b) ? a : b;
DateTime minDate(DateTime a, DateTime b) => a.isBefore(b) ? a : b;

bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// "octubre 2026"
String formatMonthYear(int year, int month) =>
    '${kMonthNames[month - 1]} $year';

/// "Sáb 17 oct"
String formatDayShort(DateTime d) =>
    '${kWeekdayShort[d.weekday - 1]} ${d.day} ${kMonthShort[d.month - 1]}';

/// "17 oct 2026"
String formatDateMedium(DateTime d) =>
    '${d.day} ${kMonthShort[d.month - 1]} ${d.year}';

/// "5 de marzo"
String formatDayOfMonth(DateTime d) =>
    '${d.day} de ${kMonthNames[d.month - 1]}';

/// "5 de marzo", o "5 de marzo de 2025" si no es del año de `today`.
String formatDateLong(DateTime d, DateTime today) {
  final base = formatDayOfMonth(d);
  return d.year == today.year ? base : '$base de ${d.year}';
}

/// "Hoy", "Ayer", "Mañana" o "Sáb 17 oct" (con año si no es el de `today`).
String relativeDayLabel(DateTime d, DateTime today) {
  final diff = daysBetween(today, d);
  if (diff == 0) return 'Hoy';
  if (diff == -1) return 'Ayer';
  if (diff == 1) return 'Mañana';
  final base = formatDayShort(d);
  return d.year == today.year ? base : '$base ${d.year}';
}

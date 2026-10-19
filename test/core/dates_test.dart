import 'package:cuentas_claras/core/dates.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('yyyy-MM-dd ida y vuelta', () {
    final d = parseYmd('2026-02-05');
    expect(d, DateTime.utc(2026, 2, 5));
    expect(toYmd(d), '2026-02-05');
    expect(() => parseYmd('2026-02-30'), throwsFormatException);
    expect(() => parseYmd('2026/02/05'), throwsFormatException);
    expect(tryParseYmd(null), isNull);
    expect(tryParseYmd('x'), isNull);
  });

  test('aritmética de días y meses', () {
    expect(addDays(DateTime.utc(2026, 12, 31), 1), DateTime.utc(2027, 1, 1));
    expect(daysBetween(DateTime.utc(2026, 3, 1), DateTime.utc(2026, 4, 1)), 31);
    expect(daysInMonth(2028, 2), 29);
    expect(daysInMonth(2026, 2), 28);
    expect(clampedDate(2026, 4, 31), DateTime.utc(2026, 4, 30));
    expect(clampedDate(2026, 14, 31), DateTime.utc(2027, 2, 28));
    expect(
      dateOnly(DateTime(2026, 10, 18, 23, 59)),
      DateTime.utc(2026, 10, 18),
    );
  });

  test('textos en español', () {
    final today = DateTime.utc(2026, 10, 18);
    expect(formatMonthYear(2026, 10), 'octubre 2026');
    expect(formatDayShort(DateTime.utc(2026, 10, 17)), 'Sáb 17 oct');
    expect(formatDayOfMonth(DateTime.utc(2027, 3, 5)), '5 de marzo');
    expect(formatDateLong(DateTime.utc(2026, 3, 5), today), '5 de marzo');
    expect(
      formatDateLong(DateTime.utc(2027, 3, 5), today),
      '5 de marzo de 2027',
    );
    expect(relativeDayLabel(today, today), 'Hoy');
    expect(relativeDayLabel(DateTime.utc(2026, 10, 17), today), 'Ayer');
    expect(relativeDayLabel(DateTime.utc(2026, 10, 19), today), 'Mañana');
    expect(relativeDayLabel(DateTime.utc(2026, 10, 10), today), 'Sáb 10 oct');
    expect(
      relativeDayLabel(DateTime.utc(2025, 12, 31), today),
      'Mié 31 dic 2025',
    );
  });
}

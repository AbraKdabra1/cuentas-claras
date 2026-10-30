import 'package:cuentas_claras/core/periods.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int day) => DateTime.utc(y, m, day);

void main() {
  group('límites de los periodos', () {
    test('de cobro a cobro: cada uno cierra el día antes del siguiente', () {
      expect(periodBounds([d(2026, 10, 15), d(2026, 10, 31), d(2026, 9, 30)]), [
        (start: d(2026, 9, 30), end: d(2026, 10, 14)),
        (start: d(2026, 10, 15), end: d(2026, 10, 30)),
        (start: d(2026, 10, 31), end: null),
      ]);
    });

    test('un solo cobro deja el periodo abierto; sin cobros no hay', () {
      expect(periodBounds([d(2026, 10, 15)]), [
        (start: d(2026, 10, 15), end: null),
      ]);
      expect(periodBounds([]), isEmpty);
    });

    test('cruza meses y años', () {
      expect(periodBounds([d(2026, 12, 31), d(2027, 1, 15)]).first, (
        start: d(2026, 12, 31),
        end: d(2027, 1, 14),
      ));
      expect(
        periodBounds([d(2027, 2, 15), d(2027, 3, 1)]).first.end,
        d(2027, 2, 28),
      );
    });
  });

  group('duración estimada', () {
    test('15 días si no hay periodos cerrados', () {
      expect(estimatedPeriodDays([]), 15);
      expect(estimatedPeriodDays([(start: d(2026, 10, 15), end: null)]), 15);
    });

    test('promedio redondeado de los periodos cerrados', () {
      // 14 y 16 días.
      expect(
        estimatedPeriodDays(
          periodBounds([d(2026, 9, 1), d(2026, 9, 15), d(2026, 10, 1)]),
        ),
        15,
      );
      // 7 y 8 días: 7.5 se redondea a 8.
      expect(
        estimatedPeriodDays(
          periodBounds([d(2026, 9, 1), d(2026, 9, 8), d(2026, 9, 16)]),
        ),
        8,
      );
    });

    test('solo cuentan los 6 más recientes', () {
      // Uno viejo de 30 días y luego seis semanales.
      final paydays = [
        d(2026, 7, 1),
        for (var i = 0; i < 7; i++) d(2026, 7, 31 + 7 * i),
      ];
      expect(estimatedPeriodDays(periodBounds(paydays)), 7);
    });
  });

  test('textos', () {
    expect(
      periodRangeLabel(d(2026, 10, 15), d(2026, 10, 30)),
      '15 al 30 de octubre',
    );
    expect(
      periodRangeLabel(d(2026, 10, 31), d(2026, 11, 14)),
      '31 de octubre al 14 de noviembre',
    );
    expect(formatDayMonthShort(d(2026, 10, 31), d(2026, 10, 19)), '31 oct');
    expect(formatDayMonthShort(d(2027, 1, 2), d(2026, 10, 19)), '2 ene 2027');
  });
}

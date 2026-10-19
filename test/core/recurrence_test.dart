import 'package:cuentas_claras/core/dates.dart';
import 'package:cuentas_claras/core/recurrence.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int day) => DateTime.utc(y, m, day);
List<String> ymds(List<DateTime> list) => list.map(toYmd).toList();

void main() {
  group('mensual', () {
    test('día 31 se topa en febrero y abril', () {
      final r = occurrencesBetween(
        Frequency.monthly,
        31,
        d(2026, 1, 31),
        null,
        d(2026, 1, 1),
        d(2026, 5, 31),
      );
      expect(ymds(r), [
        '2026-01-31',
        '2026-02-28',
        '2026-03-31',
        '2026-04-30',
        '2026-05-31',
      ]);
    });

    test('día 31 en febrero bisiesto', () {
      final r = occurrencesBetween(
        Frequency.monthly,
        31,
        d(2028, 1, 31),
        null,
        d(2028, 2, 1),
        d(2028, 2, 29),
      );
      expect(ymds(r), ['2028-02-29']);
    });

    test('inicio a mitad de mes', () {
      final r = occurrencesBetween(
        Frequency.monthly,
        20,
        d(2026, 3, 20),
        null,
        d(2026, 1, 1),
        d(2026, 5, 19),
      );
      expect(ymds(r), ['2026-03-20', '2026-04-20']);
    });

    test('fecha de fin inclusiva', () {
      final r = occurrencesBetween(
        Frequency.monthly,
        10,
        d(2026, 1, 10),
        d(2026, 4, 10),
        d(2026, 1, 1),
        d(2026, 12, 31),
      );
      expect(ymds(r), ['2026-01-10', '2026-02-10', '2026-03-10', '2026-04-10']);
    });

    test('rango vacío', () {
      // `from` después de `to`
      expect(
        occurrencesBetween(
          Frequency.monthly,
          1,
          d(2026, 1, 1),
          null,
          d(2026, 6, 1),
          d(2026, 5, 1),
        ),
        isEmpty,
      );
      // el rango termina antes del primer pago
      expect(
        occurrencesBetween(
          Frequency.monthly,
          1,
          d(2026, 7, 1),
          null,
          d(2026, 1, 1),
          d(2026, 6, 30),
        ),
        isEmpty,
      );
      // la fecha de fin ya pasó
      expect(
        occurrencesBetween(
          Frequency.monthly,
          1,
          d(2026, 1, 1),
          d(2026, 3, 1),
          d(2026, 4, 1),
          d(2026, 12, 31),
        ),
        isEmpty,
      );
      // rango de un día sin pago
      expect(
        occurrencesBetween(
          Frequency.monthly,
          15,
          d(2026, 1, 15),
          null,
          d(2026, 3, 14),
          d(2026, 3, 14),
        ),
        isEmpty,
      );
    });

    test('rango de un día con pago', () {
      final r = occurrencesBetween(
        Frequency.monthly,
        15,
        d(2026, 1, 15),
        null,
        d(2026, 3, 15),
        d(2026, 3, 15),
      );
      expect(ymds(r), ['2026-03-15']);
    });
  });

  group('quincenal', () {
    test('día 15 → 15 y último día (incluye febrero)', () {
      final r = occurrencesBetween(
        Frequency.biweekly,
        15,
        d(2026, 1, 15),
        null,
        d(2026, 1, 1),
        d(2026, 4, 30),
      );
      expect(ymds(r), [
        '2026-01-15',
        '2026-01-31',
        '2026-02-15',
        '2026-02-28',
        '2026-03-15',
        '2026-03-31',
        '2026-04-15',
        '2026-04-30',
      ]);
    });

    test('día 5 → 5 y 20', () {
      final r = occurrencesBetween(
        Frequency.biweekly,
        5,
        d(2026, 2, 5),
        null,
        d(2026, 2, 1),
        d(2026, 3, 31),
      );
      expect(ymds(r), ['2026-02-05', '2026-02-20', '2026-03-05', '2026-03-20']);
    });

    test('día 20 equivale a 5 y 20; empieza en la segunda quincena', () {
      final r = occurrencesBetween(
        Frequency.biweekly,
        20,
        d(2026, 1, 20),
        null,
        d(2026, 1, 1),
        d(2026, 2, 28),
      );
      expect(ymds(r), ['2026-01-20', '2026-02-05', '2026-02-20']);
    });

    test('día 14 se topa al último de febrero', () {
      expect(ymds(biweeklyDaysInMonth(14, 2026, 2)), [
        '2026-02-14',
        '2026-02-28',
      ]);
      expect(ymds(biweeklyDaysInMonth(31, 2026, 4)), [
        '2026-04-15',
        '2026-04-30',
      ]);
    });
  });

  test('bimestral desde enero: ene, mar, may…', () {
    final r = occurrencesBetween(
      Frequency.bimonthly,
      10,
      d(2026, 1, 10),
      null,
      d(2026, 1, 1),
      d(2026, 12, 31),
    );
    expect(ymds(r), [
      '2026-01-10',
      '2026-03-10',
      '2026-05-10',
      '2026-07-10',
      '2026-09-10',
      '2026-11-10',
    ]);
  });

  test('bimestral consultado a mitad de año conserva la fase', () {
    final r = occurrencesBetween(
      Frequency.bimonthly,
      10,
      d(2026, 1, 10),
      null,
      d(2026, 6, 1),
      d(2027, 1, 31),
    );
    expect(ymds(r), ['2026-07-10', '2026-09-10', '2026-11-10', '2027-01-10']);
  });

  test('trimestral y semestral', () {
    expect(
      ymds(
        occurrencesBetween(
          Frequency.quarterly,
          1,
          d(2026, 2, 1),
          null,
          d(2026, 1, 1),
          d(2026, 12, 31),
        ),
      ),
      ['2026-02-01', '2026-05-01', '2026-08-01', '2026-11-01'],
    );
    expect(
      ymds(
        occurrencesBetween(
          Frequency.semiannual,
          30,
          d(2026, 8, 30),
          null,
          d(2026, 1, 1),
          d(2027, 12, 31),
        ),
      ),
      ['2026-08-30', '2027-02-28', '2027-08-30'],
    );
  });

  test('anual', () {
    final r = occurrencesBetween(
      Frequency.annual,
      5,
      d(2026, 3, 5),
      null,
      d(2025, 1, 1),
      d(2029, 3, 4),
    );
    expect(ymds(r), ['2026-03-05', '2027-03-05', '2028-03-05']);
    // 29 de febrero en años no bisiestos → 28
    expect(
      ymds(
        occurrencesBetween(
          Frequency.annual,
          29,
          d(2028, 2, 29),
          null,
          d(2028, 1, 1),
          d(2030, 12, 31),
        ),
      ),
      ['2028-02-29', '2029-02-28', '2030-02-28'],
    );
  });

  test('semanal (cruza cambio de año y de horario)', () {
    final r = occurrencesBetween(
      Frequency.weekly,
      0,
      d(2026, 12, 19),
      null,
      d(2026, 12, 20),
      d(2027, 1, 10),
    );
    expect(ymds(r), ['2026-12-26', '2027-01-02', '2027-01-09']);

    final spring = occurrencesBetween(
      Frequency.weekly,
      0,
      d(2026, 3, 1),
      null,
      d(2026, 3, 1),
      d(2026, 4, 30),
    );
    expect(spring, hasLength(9));
    expect(spring.every((x) => x.weekday == DateTime.sunday), isTrue);
  });

  test('semanal con fecha de fin', () {
    final r = occurrencesBetween(
      Frequency.weekly,
      0,
      d(2026, 10, 1),
      d(2026, 10, 15),
      d(2026, 1, 1),
      d(2026, 12, 31),
    );
    expect(ymds(r), ['2026-10-01', '2026-10-08', '2026-10-15']);
  });

  test('próximo pago', () {
    expect(
      nextOccurrence(Frequency.annual, 5, d(2026, 3, 5), null, d(2026, 10, 18)),
      d(2027, 3, 5),
    );
    expect(
      nextOccurrence(
        Frequency.monthly,
        1,
        d(2026, 1, 1),
        d(2026, 6, 1),
        d(2026, 10, 18),
      ),
      isNull,
    );
  });

  test('equivalente mensual', () {
    expect(monthlyEquivalent(120000, Frequency.weekly), 520000);
    expect(monthlyEquivalent(100000, Frequency.biweekly), 200000);
    expect(monthlyEquivalent(100000, Frequency.monthly), 100000);
    expect(monthlyEquivalent(100000, Frequency.bimonthly), 50000);
    expect(monthlyEquivalent(90000, Frequency.quarterly), 30000);
    expect(monthlyEquivalent(60000, Frequency.semiannual), 10000);
    expect(monthlyEquivalent(120000, Frequency.annual), 10000);
  });

  test('descripción de la frecuencia', () {
    expect(
      describeFrequency(Frequency.biweekly, 15, d(2026, 1, 15)),
      'Quincenal · días 15 y último',
    );
    expect(
      describeFrequency(Frequency.biweekly, 20, d(2026, 1, 20)),
      'Quincenal · días 5 y 20',
    );
    expect(
      describeFrequency(Frequency.annual, 5, d(2026, 3, 5)),
      'Anual · 5 de marzo',
    );
    expect(
      describeFrequency(Frequency.monthly, 10, d(2026, 1, 10)),
      'Mensual · día 10',
    );
    expect(
      describeFrequency(Frequency.weekly, 0, d(2026, 10, 17)),
      'Semanal · cada sábado',
    );
    expect(
      describeFrequency(Frequency.bimonthly, 12, d(2026, 9, 12)),
      'Bimestral · día 12 desde septiembre',
    );
    expect(
      describeFrequency(Frequency.bimonthly, 12, d(2026, 9, 12), short: true),
      'Bimestral · día 12',
    );
    expect(Frequency.fromCode('semiannual'), Frequency.semiannual);
  });
}

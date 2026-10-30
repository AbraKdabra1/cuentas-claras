import 'package:cuentas_claras/core/quincena.dart';
import 'package:cuentas_claras/core/recurrence.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int day) => DateTime.utc(y, m, day);

/// (inicio, fin, clave)
(DateTime, DateTime, String) span(Quincena q) => (q.start, q.end, q.key);

void main() {
  group('con 15 y último', () {
    test('cada quincena va del día de pago al día antes del siguiente', () {
      expect(span(Quincena.of(d(2026, 10, 19))), (
        d(2026, 10, 15),
        d(2026, 10, 30),
        '2026-10-1',
      ));
      expect(span(Quincena.of(d(2026, 10, 31))), (
        d(2026, 10, 31),
        d(2026, 11, 14),
        '2026-10-2',
      ));
      // Del 1 al 14 sigue la quincena del último día del mes anterior.
      expect(Quincena.of(d(2026, 11, 3)).key, '2026-10-2');
      expect(span(Quincena.of(d(2026, 11, 15))), (
        d(2026, 11, 15),
        d(2026, 11, 29),
        '2026-11-1',
      ));
    });

    test('febrero y diciembre a enero', () {
      expect(span(Quincena.at(2026, 2, 1)), (
        d(2026, 2, 15),
        d(2026, 2, 27),
        '2026-02-1',
      ));
      expect(span(Quincena.at(2026, 2, 2)), (
        d(2026, 2, 28),
        d(2026, 3, 14),
        '2026-02-2',
      ));
      final dec = Quincena.at(2026, 12, 2);
      expect(span(dec), (d(2026, 12, 31), d(2027, 1, 14), '2026-12-2'));
      expect(dec.next.key, '2027-01-1');
      expect(dec.next.previous, dec);
      expect(Quincena.at(2027, 1, 1).previous, dec);
    });

    test('textos', () {
      final today = d(2026, 10, 19);
      final q = Quincena.of(today);
      expect(q.title(today), 'Quincena del 15 oct');
      expect(q.rangeLabel, '15 al 30 de octubre');
      expect(q.next.rangeLabel, '31 de octubre al 14 de noviembre');
      expect(Quincena.at(2027, 1, 1).title(today), 'Quincena del 15 ene 2027');
    });
  });

  test('con sueldo los días 4 y 19', () {
    expect(span(Quincena.of(d(2026, 10, 19), payDay: 4)), (
      d(2026, 10, 19),
      d(2026, 11, 3),
      '2026-10-2',
    ));
    expect(span(Quincena.of(d(2026, 10, 10), payDay: 4)), (
      d(2026, 10, 4),
      d(2026, 10, 18),
      '2026-10-1',
    ));
    expect(Quincena.of(d(2026, 10, 3), payDay: 4).key, '2026-09-2');
    // La misma clave con otro día de pago: la marca no se pierde.
    expect(Quincena.fromKey('2026-10-2', payDay: 4)!.start, d(2026, 10, 19));
    expect(Quincena.fromKey('2026-10-2')!.start, d(2026, 10, 31));
  });

  test('claves inválidas', () {
    expect(Quincena.fromKey('2026-13-1'), isNull);
    expect(Quincena.fromKey('2026-10-3'), isNull);
    expect(Quincena.fromKey('otra cosa'), isNull);
  });

  test('parte por quincena según la frecuencia', () {
    expect(perQuincena(15000, Frequency.monthly), 7500);
    expect(
      perQuincena(21901, Frequency.monthly),
      10951,
      reason: 'hacia arriba',
    );
    expect(perQuincena(30000, Frequency.weekly), 65000);
    expect(perQuincena(200000, Frequency.biweekly), 200000);
    expect(perQuincena(100000, Frequency.bimonthly), 25000);
    expect(perQuincena(30000, Frequency.quarterly), 5000);
    expect(perQuincena(120000, Frequency.semiannual), 10000);
    expect(perQuincena(600000, Frequency.annual), 25000);
  });
}

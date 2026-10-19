import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/ui/widgets/form_fields.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int day) => DateTime.utc(y, m, day);

void main() {
  final today = d(2026, 10, 19);

  test('readAmount', () {
    expect(readAmount('1,234.5'), (cents: 123450, error: null));
    expect(readAmount('  '), (cents: null, error: 'Escribe el monto'));
    expect(readAmount('0'), (cents: null, error: 'Monto no válido'));
    expect(readAmount('1,2,3'), (cents: null, error: 'Monto no válido'));
  });

  group('recurringScheduleHelp', () {
    String help(Frequency f, DateTime start, {DateTime? end}) =>
        recurringScheduleHelp(
          frequency: f,
          start: start,
          end: end,
          today: today,
        );

    test('hoy', () {
      expect(
        help(Frequency.monthly, today),
        'Mensual · día 19. Hoy se registra el primer pago.',
      );
    });

    test('fecha futura', () {
      expect(
        help(Frequency.monthly, d(2026, 11, 1)),
        'Mensual · día 1. El primer pago se registrará solo el 1 de noviembre.',
      );
    });

    test('fecha pasada: dice cuántos pagos se registran', () {
      expect(
        help(Frequency.monthly, d(2026, 8, 15)),
        'Mensual · día 15. Como la fecha ya pasó, se registrarán de una vez '
        '3 pagos, desde el 15 de agosto.',
      );
      expect(
        help(Frequency.annual, d(2026, 3, 5)),
        'Anual · 5 de marzo. Como la fecha ya pasó, se registrará de una vez '
        'el pago del 5 de marzo.',
      );
    });

    test('con fecha de fin', () {
      expect(
        help(Frequency.monthly, d(2026, 11, 1), end: d(2027, 4, 1)),
        endsWith('Termina el 1 de abril de 2027.'),
      );
      expect(
        help(Frequency.monthly, d(2026, 11, 10), end: d(2026, 11, 5)),
        'Mensual · día 10. Con esas fechas no habrá ningún pago.',
      );
    });

    test('quincenal que empieza en un día que no es de pago', () {
      // Día 30 en un mes de 31: los pagos son el 15 y el último (31).
      expect(
        recurringScheduleHelp(
          frequency: Frequency.biweekly,
          start: d(2026, 10, 30),
          today: d(2026, 10, 30),
        ),
        'Quincenal · días 15 y último. El primer pago se registrará solo el '
        '31 de octubre.',
      );
    });
  });

  test('recurringCreatedMessage', () {
    expect(
      recurringCreatedMessage(0, d(2026, 11, 1), today),
      'Fijo creado. El primer pago se registrará solo el 1 de noviembre.',
    );
    expect(
      recurringCreatedMessage(1, today, today),
      'Fijo creado y registrado su primer pago.',
    );
    expect(
      recurringCreatedMessage(3, d(2026, 8, 15), today),
      'Fijo creado. Se registraron 3 pagos.',
    );
  });
}

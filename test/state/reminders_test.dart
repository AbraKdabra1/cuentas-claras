import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/reminders.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int day) => DateTime.utc(y, m, day);

/// Lunes 19 de octubre de 2026, 10:00 (hora local).
final now = DateTime(2026, 10, 19, 10);
final today = d(2026, 10, 19);

Recurring rec(
  int id,
  String name,
  int cents,
  DateTime start, {
  TxnKind kind = TxnKind.expense,
  Frequency frequency = Frequency.monthly,
}) => Recurring(
  id: id,
  name: name,
  kind: kind,
  categoryId: 1,
  amountCents: cents,
  frequency: frequency,
  day: start.day,
  startDate: start,
  generatedUntil: today,
);

final sueldo = rec(
  1,
  'Sueldo',
  1500000,
  d(2026, 1, 15),
  kind: TxnKind.income,
  frequency: Frequency.biweekly,
);
final renta = rec(2, 'Renta', 850000, d(2026, 1, 1));
final canva = rec(3, 'Canva', 15000, d(2026, 1, 3));
final internet = rec(4, 'Internet', 49900, d(2026, 1, 3));
final lavado = rec(
  5,
  'Lavado',
  20000,
  d(2026, 10, 21),
  frequency: Frequency.weekly,
);

List<Reminder> build(
  List<Recurring> recurring, {
  DateTime? payday,
  bool payments = true,
}) => buildReminders(
  now: now,
  recurring: recurring,
  payday: payday,
  payments: payments,
);

void main() {
  test('"¿Ya te pagaron?" a las 9:00 del día habitual de cobro', () {
    final list = build([sueldo], payday: d(2026, 10, 31), payments: false);
    expect(list.single.when, DateTime(2026, 10, 31, 9));
    expect(list.single.title, '¿Ya te pagaron?');
    expect(list.single.body, contains('"Me pagaron"'));
    expect(list.single.payload, kHomePayload);
  });

  test('sin aviso de cobro si ya pasó la hora, si está muy lejos o sin '
      'fecha', () {
    // Hoy a las 9:00 ya pasó (son las 10:00).
    expect(build([], payday: today), isEmpty);
    expect(build([], payday: d(2026, 12, 31)), isEmpty);
    expect(build([]), isEmpty);
  });

  test('un día antes de cada cobro, a las 19:00', () {
    final list = build([sueldo, renta, canva]);
    // Hasta 35 días: la renta del 1 dic queda fuera. El sueldo no avisa.
    expect(list.map((r) => (r.when, r.title)), [
      (DateTime(2026, 10, 31, 19), r'Mañana se cobra Renta: $8,500'),
      (DateTime(2026, 11, 2, 19), r'Mañana se cobra Canva: $150'),
    ]);
    expect(list.first.body, 'Se registrará solo en la app.');
  });

  test('los cobros del mismo día van juntos y los semanales no avisan', () {
    final list = build([sueldo, canva, internet, lavado]);
    expect(list.single.title, r'Mañana se cobran 2 pagos: $649');
    expect(list.single.body, r'Canva $150 y Internet $499.');
  });

  test('todos en orden de hora', () {
    final list = build([renta, canva], payday: d(2026, 10, 31));
    expect(list.map((r) => r.when), [
      DateTime(2026, 10, 31, 9),
      DateTime(2026, 10, 31, 19),
      DateTime(2026, 11, 2, 19),
    ]);
    expect(list.map((r) => r.id).toSet(), hasLength(3));
  });

  test('apagados no hay avisos', () {
    expect(build([sueldo, renta, canva], payments: false), isEmpty);
  });

  group('recordatorio diario (§5r)', () {
    List<Reminder> daily({
      DateTime? at,
      int minutes = kDailyReminderDefaultMinutes,
      bool logged = false,
    }) => buildReminders(
      now: at ?? now,
      recurring: const [],
      dailyAt: minutes,
      loggedToday: logged,
    );

    test('todos los días a las 21:00 de hoy a 35 días, abre la captura', () {
      final list = daily();
      expect(list, hasLength(36));
      expect(list.first.when, DateTime(2026, 10, 19, 21));
      expect(list.last.when, DateTime(2026, 11, 23, 21));
      expect(list.first.title, '¿Ya anotaste tus gastos de hoy?');
      expect(list.every((r) => r.payload == kCapturePayload), isTrue);
      expect(list.map((r) => r.id).toSet(), hasLength(36));
    });

    test('hoy no, si ya registraste algo o si ya pasó la hora', () {
      expect(daily(logged: true).first.when, DateTime(2026, 10, 20, 21));
      expect(
        daily(at: DateTime(2026, 10, 19, 22)).first.when,
        DateTime(2026, 10, 20, 21),
      );
    });

    test('a la hora elegida', () {
      final list = daily(minutes: 8 * 60 + 30);
      expect(list.first.when, DateTime(2026, 10, 20, 8, 30));
    });

    test('sin hora no hay recordatorio', () {
      expect(build([]), isEmpty);
    });

    test('la hora se escribe y se lee como 21:00', () {
      expect(formatHm(21 * 60), '21:00');
      expect(formatHm(9 * 60 + 5), '9:05');
      expect(parseHm('21:00'), 1260);
      expect(parseHm(' 9:05 '), 545);
      expect(parseHm('24:00'), isNull);
      expect(parseHm('9:60'), isNull);
      expect(parseHm('nada'), isNull);
      expect(parseHm(null), isNull);
    });
  });
}

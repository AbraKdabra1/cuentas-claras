import 'package:cuentas_claras/core/quincena.dart';
import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/quincena_plan.dart';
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
  List<SetAside> marks = const [],
  bool quincena = true,
  bool payments = true,
}) => buildReminders(
  now: now,
  recurring: recurring,
  planFor: (q) => quincenaPlan(
    q,
    recurring: recurring,
    txns: const [],
    setAsides: marks,
    today: today,
  ),
  payDay: 15,
  quincena: quincena,
  payments: payments,
);

void main() {
  test('el día de quincena, a las 9:00, cuánto apartar', () {
    final list = build([sueldo, renta, canva], payments: false);
    // La del 15 oct ya pasó; quedan la del 31 oct y la del 15 nov.
    expect(list.map((r) => r.when), [
      DateTime(2026, 10, 31, 9),
      DateTime(2026, 11, 15, 9),
    ]);
    expect(list.first.title, 'Llegó tu quincena');
    expect(
      list.first.body,
      r'Aparta $4,325 para tus fijos: Renta y Canva. Para variables te '
      r'quedan $10,675.',
    );
    expect(list.first.payload, kQuincenaPayload);
  });

  test('lo ya palomeado no se pide otra vez', () {
    final q = Quincena.of(d(2026, 10, 31));
    final list = build(
      [sueldo, renta, canva],
      payments: false,
      marks: [
        SetAside(
          recurringId: 2,
          quincena: q.key,
          amountCents: 425000,
          createdAt: DateTime(2026),
        ),
      ],
    );
    expect(list.first.body, startsWith(r'Aparta $75 para tus fijos: Canva.'));
  });

  test('un día antes de cada cobro, a las 19:00, con lo que llevas', () {
    final list = build([sueldo, renta, canva], quincena: false);
    // Hasta 35 días: la renta del 1 dic queda fuera.
    expect(list.map((r) => (r.when, r.title)), [
      (DateTime(2026, 10, 31, 19), r'Mañana se cobra Renta: $8,500'),
      (DateTime(2026, 11, 2, 19), r'Mañana se cobra Canva: $150'),
    ]);
    expect(list.first.body, 'Aún no apartas nada para este pago.');

    // Con la primera mitad de la renta palomeada.
    final marked = build(
      [sueldo, renta, canva],
      quincena: false,
      marks: [
        SetAside(
          recurringId: 2,
          quincena: '2026-10-1',
          amountCents: 425000,
          createdAt: DateTime(2026),
        ),
      ],
    );
    expect(marked.first.body, r'Llevas $4,250 apartados; te faltan $4,250.');
  });

  test('los cobros del mismo día van juntos y los semanales no avisan', () {
    final list = build([sueldo, canva, internet, lavado], quincena: false);
    expect(list.single.title, r'Mañana se cobran 2 pagos: $649');
    expect(
      list.single.body,
      r'Canva $150 y Internet $499. Te faltan $649 por juntar.',
    );
  });

  test('apagados no hay avisos', () {
    expect(
      build([sueldo, renta, canva], quincena: false, payments: false),
      isEmpty,
    );
  });
}

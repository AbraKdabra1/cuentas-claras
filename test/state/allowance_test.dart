import 'package:cuentas_claras/core/quincena.dart';
import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/quincena_plan.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int day) => DateTime.utc(y, m, day);

Recurring rec(int id, int cents, DateTime start, {TxnKind? kind}) => Recurring(
  id: id,
  name: 'r$id',
  kind: kind ?? TxnKind.expense,
  categoryId: 1,
  amountCents: cents,
  frequency: kind == TxnKind.income ? Frequency.biweekly : Frequency.monthly,
  day: start.day,
  startDate: start,
  generatedUntil: d(2026, 10, 19),
);

Txn spend(DateTime date, int cents) => Txn(
  date: date,
  kind: TxnKind.expense,
  nature: Nature.variable,
  categoryId: 1,
  amountCents: cents,
  createdAt: DateTime(2026),
);

final recurring = [
  rec(1, 1500000, d(2026, 1, 15), kind: TxnKind.income), // sueldo
  rec(2, 850000, d(2026, 1, 1)), // renta: $4,250 por quincena
  rec(3, 15000, d(2026, 1, 3)), // Canva: $75
];
final sueldo = Txn(
  date: d(2026, 10, 15),
  kind: TxnKind.income,
  nature: Nature.fixed,
  categoryId: 1,
  amountCents: 1500000,
  recurringId: 1,
  createdAt: DateTime(2026),
);

DailyAllowance? allowance(DateTime today, List<Txn> spent) {
  final txns = [sueldo, ...spent];
  final plan = quincenaPlan(
    Quincena.of(today),
    recurring: recurring,
    txns: txns,
    setAsides: const [],
    today: today,
  );
  return dailyAllowance(plan, txns, today);
}

void main() {
  test('reparte lo de variables entre los días que faltan', () {
    // $15,000 − $4,325 = $10,675 entre 12 días (19 al 30): $889.58 → $889.
    expect(allowance(d(2026, 10, 19), const []), (
      perDay: 88900,
      spentToday: 0,
      daysLeft: 12,
    ));
  });

  test('lo gastado antes reduce lo diario; lo de hoy se descuenta aparte', () {
    final a = allowance(d(2026, 10, 19), [
      spend(d(2026, 10, 17), 45000),
      spend(d(2026, 10, 19), 12000),
      spend(d(2026, 10, 20), 99999), // futuro: aún no cuenta
    ])!;
    // ($10,675 − $450) ÷ 12 = $852.08 → $852.
    expect(a, (perDay: 85200, spentToday: 12000, daysLeft: 12));
  });

  test('último día y quincena sin margen', () {
    expect(allowance(d(2026, 10, 30), const [])!.daysLeft, 1);
    final over = allowance(d(2026, 10, 19), [spend(d(2026, 10, 16), 1200000)])!;
    expect(over.perDay, lessThan(0));
  });

  test('sin ingresos en la quincena no hay monto diario', () {
    final today = d(2026, 10, 19);
    final plan = quincenaPlan(
      Quincena.of(today),
      recurring: const [],
      txns: const [],
      setAsides: const [],
      today: today,
    );
    expect(dailyAllowance(plan, const [], today), isNull);
  });
}

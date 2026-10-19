import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/stats.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int day) => DateTime.utc(y, m, day);

Recurring rec(
  int cents,
  Frequency f, {
  TxnKind kind = TxnKind.expense,
  DateTime? start,
  DateTime? end,
  bool active = true,
  DateTime? generatedUntil,
}) {
  final s = start ?? d(2026, 1, 15);
  return Recurring(
    id: 1,
    name: 'x',
    kind: kind,
    categoryId: 1,
    amountCents: cents,
    frequency: f,
    day: s.day,
    startDate: s,
    endDate: end,
    active: active,
    generatedUntil: generatedUntil,
  );
}

void main() {
  final today = d(2026, 10, 19);

  group('fixedMonthlyTotals', () {
    test('suma equivalentes mensuales por tipo', () {
      final t = fixedMonthlyTotals([
        rec(1250000, Frequency.biweekly, kind: TxnKind.income),
        rec(850000, Frequency.monthly),
        rec(120000, Frequency.annual),
        rec(30000, Frequency.weekly),
      ], today);
      expect(t.income, 2500000);
      expect(t.expense, 850000 + 10000 + 130000);
    });

    test('ignora pausados y los que ya terminaron', () {
      final t = fixedMonthlyTotals([
        rec(100, Frequency.monthly, active: false),
        rec(200, Frequency.monthly, end: d(2026, 10, 18)),
        rec(400, Frequency.monthly, end: d(2026, 10, 19)),
      ], today);
      expect(t.expense, 400);
    });
  });

  group('nextPayment', () {
    test('el siguiente después de lo ya registrado', () {
      final r = rec(1, Frequency.monthly, generatedUntil: today);
      expect(nextPayment(r, today), d(2026, 11, 15));
    });

    test('si nunca se generó, el primer pago', () {
      final r = rec(1, Frequency.monthly, start: d(2026, 12, 1));
      expect(nextPayment(r, today), d(2026, 12, 1));
    });

    test('pausado o terminado no tiene próximo pago', () {
      expect(
        nextPayment(
          rec(1, Frequency.monthly, active: false, generatedUntil: today),
          today,
        ),
        isNull,
      );
      expect(
        nextPayment(
          rec(1, Frequency.monthly, end: d(2026, 11, 1), generatedUntil: today),
          today,
        ),
        isNull,
      );
    });
  });
}

import 'package:cuentas_claras/core/afore.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int day) => DateTime.utc(y, m, day);

/// Fase 20 (CLAUDE.md §5q): calculadora de AFORE del IMSS.
void main() {
  test('renglón de la tabla: hasta 1 SM, por UMA y arriba de 4 UMA', () {
    expect(sbcBracket(kMinWageDailyCents), 0);
    // Un centavo arriba del mínimo ya son 2.69 UMA.
    expect(sbcBracket(kMinWageDailyCents + 1), 4);
    expect(sbcBracket(4 * kUmaDailyCents), 6);
    expect(sbcBracket(4 * kUmaDailyCents + 1), 7);
  });

  test('cesantía del patrón por año: sube hasta 2030 y ahí se queda', () {
    expect(employerCeavMilli(2026, 7), 7513);
    expect(employerCeavMilli(2029, 7), 10784);
    expect(employerCeavMilli(2030, 7), 11875);
    expect(employerCeavMilli(2040, 7), 11875);
    expect(employerCeavMilli(2020, 7), 4241);
    expect(employerCeavMilli(2026, 0), 3150);
    expect(formatMilliPercent(7513), '7.513 %');
    expect(formatMilliPercent(2000), '2 %');
    expect(formatMilliPercent(3150), '3.15 %');
    expect(formatMilliPercent(11875), '11.875 %');
  });

  test('salario base estimado con las prestaciones mínimas y su tope', () {
    // $20,000 × 12 ÷ 365 × 1.0493 = $689.95 diarios.
    expect(estimatedSbcDaily(2000000), 68995);
    expect(estimatedSbcDaily(100000000), kSbcCapDailyCents);
  });

  test('aportaciones del mes: patrón, trabajador y cuota social', () {
    final c = monthlyContribution(sbcDailyCents: 68995, year: 2026);
    expect((c.employer, c.worker, c.government, c.voluntary), (
      199640,
      23609,
      0,
      0,
    ));
    expect(contributionTotal(c), 223249);
    // En 2027 sube la parte del patrón.
    expect(monthlyContribution(sbcDailyCents: 68995, year: 2027).employer, 222514);
    // Con el salario mínimo sí hay cuota social.
    final low = monthlyContribution(
      sbcDailyCents: kMinWageDailyCents,
      year: 2026,
      voluntaryCents: 50000,
    );
    expect((low.employer, low.worker, low.government, low.voluntary), (
      49350,
      10780,
      32698,
      50000,
    ));
  });

  group('proyección', () {
    AforeInput input({
      required DateTime birth,
      int returnBp = kDefaultAforeReturnBp,
      int balance = 100000,
      int voluntary = 0,
      int retireAge = 65,
    }) => AforeInput(
      balanceCents: balance,
      balanceDate: d(2026, 12, 1),
      monthlySalaryCents: 2000000,
      birth: birth,
      retireAge: retireAge,
      returnBp: returnBp,
      voluntaryCents: voluntary,
    );

    test('sin rendimiento es la suma; la pensión, el saldo entre los meses', () {
      final p = projectAfore(
        input(birth: d(1962, 12, 7), returnBp: 0),
        d(2026, 12, 7),
      );
      expect(p.retirement, d(2027, 12, 7));
      expect(p.months, 12);
      // Diciembre con la tasa de 2026 y 11 meses con la de 2027.
      expect(p.balanceAtRetirement, 100000 + 223249 + 11 * 246123);
      expect(p.monthlyPension, (p.balanceAtRetirement / 240).round());
      // Cada peso voluntario se suma igual.
      final more = projectAfore(
        input(birth: d(1962, 12, 7), returnBp: 0),
        d(2026, 12, 7),
        extraMonthlyCents: 100000,
      );
      expect(more.balanceAtRetirement - p.balanceAtRetirement, 12 * 100000);
    });

    test('con 4 % real hasta los 65', () {
      final base = input(birth: d(2001, 5, 20), balance: 15000000);
      final p = projectAfore(base, d(2026, 12, 7));
      expect(p.months, 473);
      expect(p.sbcDailyCents, 68995);
      expect(p.balanceAtRetirement, closeTo(417651807, 2));
      expect(p.monthlyPension, closeTo(2515178, 2));
      final more = projectAfore(base, d(2026, 12, 7), extraMonthlyCents: 100000);
      expect(more.balanceAtRetirement, closeTo(530441049, 2));
      expect(more.monthlyPension, closeTo(3194415, 2));
      // A los 60 hay menos meses y la pensión se reparte en más años.
      final at60 = projectAfore(
        input(birth: d(2001, 5, 20), balance: 15000000, retireAge: 60),
        d(2026, 12, 7),
      );
      expect(at60.months, 413);
      expect(at60.balanceAtRetirement, lessThan(p.balanceAtRetirement));
    });

    test('si ya cumplió la edad, el saldo de hoy', () {
      final p = projectAfore(input(birth: d(1950, 1, 1)), d(2026, 12, 7));
      expect(p.months, 0);
      expect(p.balanceAtRetirement, 100000);
    });

    test('edad, meses completos y anualidad', () {
      expect(ageOn(d(2001, 5, 20), d(2026, 5, 19)), 24);
      expect(ageOn(d(2001, 5, 20), d(2026, 5, 20)), 25);
      expect(fullMonthsBetween(d(2026, 12, 7), d(2027, 1, 6)), 0);
      expect(fullMonthsBetween(d(2026, 12, 7), d(2027, 1, 7)), 1);
      expect(fullMonthsBetween(d(2027, 1, 7), d(2026, 12, 7)), 0);
      expect(annuityPayment(240000, 0, 240), 1000);
      expect(annuityPayment(1000000, monthlyRate(400), 240), closeTo(6022.19, 0.01));
    });
  });
}

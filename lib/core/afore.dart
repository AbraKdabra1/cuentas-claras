/// Calculadora de AFORE del IMSS (Ley 97): aportaciones obligatorias,
/// proyección al retiro y pensión estimada, en pesos de hoy (CLAUDE.md §5q).
/// Funciones puras.
library;

import 'dart:math' as math;

import 'dates.dart';

// --------------------------------------------- datos de 2026 (verificados)
// Actualizar cada año: UMA (INEGI, 1 de febrero) y salario mínimo
// (CONASAMI, 1 de enero).

/// UMA diaria de 2026, en centavos ($117.31).
const int kUmaDailyCents = 11731;

/// Salario mínimo general diario de 2026, en centavos ($315.04).
const int kMinWageDailyCents = 31504;

/// Tope del salario base de cotización: 25 UMA diarias.
const int kSbcCapDailyCents = 25 * kUmaDailyCents;

/// Factor de integración con las prestaciones mínimas de ley: aguinaldo de
/// 15 días y prima vacacional del 25 % sobre 12 días: (365 + 15 + 3) ÷ 365.
const double kIntegrationFactor = 1.0493;

/// Cuota del trabajador (cesantía y vejez), en milésimas de punto: 1.125 %.
const int kWorkerCeavMilli = 1125;

/// Cuota patronal de retiro: 2 %.
const int kEmployerRetiroMilli = 2000;

/// Primer año de la tabla de la reforma del 16-dic-2020.
const int kCeavFirstYear = 2023;

/// Año en que la cuota patronal llega a su nivel final.
const int kCeavLastYear = 2030;

/// Cuota patronal de cesantía y vejez por renglón (ver [sbcBracket]) y año
/// (2023 a 2030), en milésimas de punto.
const List<List<int>> kEmployerCeavMilli = [
  [3150, 3150, 3150, 3150, 3150, 3150, 3150, 3150], // 1.00 SM
  [3281, 3413, 3544, 3676, 3807, 3939, 4070, 4202], // 1.01 SM a 1.50 UMA
  [3575, 4000, 4426, 4851, 5276, 5701, 6126, 6552], // 1.51 a 2.00 UMA
  [3751, 4353, 4954, 5556, 6157, 6759, 7360, 7962], // 2.01 a 2.50 UMA
  [3869, 4588, 5307, 6026, 6745, 7464, 8183, 8902], // 2.51 a 3.00 UMA
  [3953, 4756, 5559, 6361, 7164, 7967, 8770, 9573], // 3.01 a 3.50 UMA
  [4016, 4882, 5747, 6613, 7479, 8345, 9211, 10077], // 3.51 a 4.00 UMA
  [4241, 5331, 6422, 7513, 8603, 9694, 10784, 11875], // 4.01 UMA en adelante
];

/// Cuota social del gobierno por día cotizado, en centavos, por renglón
/// (montos de la ley; solo hasta 4 UMA).
const List<int> kSocialQuotaCents = [1075, 1000, 925, 850, 775, 700, 625, 0];

/// Edad hasta la que se reparte el saldo para estimar la pensión.
const int kPayoutUntilAge = 85;

/// Rendimiento real anual por defecto: 4 % (en centésimas de punto).
const int kDefaultAforeReturnBp = 400;

/// Edad de retiro por defecto (vejez).
const int kDefaultRetireAge = 65;

// ------------------------------------------------------------------- tasas

/// Renglón de la tabla: 0 hasta 1 salario mínimo; luego 1.50, 2.00, 2.50,
/// 3.00, 3.50 y 4.00 UMA; 7 arriba de 4 UMA.
int sbcBracket(int sbcDailyCents) {
  if (sbcDailyCents <= kMinWageDailyCents) return 0;
  const limits = [150, 200, 250, 300, 350, 400];
  for (var i = 0; i < limits.length; i++) {
    if (sbcDailyCents * 100 <= limits[i] * kUmaDailyCents) return i + 1;
  }
  return 7;
}

/// Cuota patronal de cesantía y vejez de un año (antes de 2023, la de 2023;
/// desde 2030, la de 2030), en milésimas de punto.
int employerCeavMilli(int year, int bracket) {
  final y = year.clamp(kCeavFirstYear, kCeavLastYear) - kCeavFirstYear;
  return kEmployerCeavMilli[bracket][y];
}

/// Salario base de cotización diario estimado con el sueldo mensual bruto
/// y las prestaciones mínimas, topado a 25 UMA.
int estimatedSbcDaily(int monthlySalaryCents) => math.min(
  (monthlySalaryCents * 12 / 365 * kIntegrationFactor).round(),
  kSbcCapDailyCents,
);

/// "7.513 %", "2 %", "11.875 %" para una tasa en milésimas de punto.
String formatMilliPercent(int milli) {
  final whole = milli ~/ 1000;
  var frac = (milli % 1000).toString().padLeft(3, '0');
  while (frac.endsWith('0')) {
    frac = frac.substring(0, frac.length - 1);
  }
  return frac.isEmpty ? '$whole %' : '$whole.$frac %';
}

// ------------------------------------------------------------- aportaciones

/// Lo que entra a la AFORE en un mes, en centavos.
typedef AforeContribution = ({
  int employer,
  int worker,
  int government,
  int voluntary,
});

int contributionTotal(AforeContribution c) =>
    c.employer + c.worker + c.government + c.voluntary;

/// Aportaciones de un mes del año `year`: patrón (retiro + cesantía y
/// vejez), trabajador, cuota social (hasta 4 UMA) y la voluntaria.
AforeContribution monthlyContribution({
  required int sbcDailyCents,
  required int year,
  int voluntaryCents = 0,
}) {
  final base = sbcDailyCents * 365 / 12;
  final bracket = sbcBracket(sbcDailyCents);
  return (
    employer:
        (base * (kEmployerRetiroMilli + employerCeavMilli(year, bracket)) /
                100000)
            .round(),
    worker: (base * kWorkerCeavMilli / 100000).round(),
    government: sbcDailyCents <= 0
        ? 0
        : (kSocialQuotaCents[bracket] * 365 / 12).round(),
    voluntary: voluntaryCents,
  );
}

// --------------------------------------------------------------- proyección

/// Datos de la calculadora (los captura Abraham, §5q).
class AforeInput {
  const AforeInput({
    required this.balanceCents,
    required this.balanceDate,
    required this.monthlySalaryCents,
    required this.birth,
    this.retireAge = kDefaultRetireAge,
    this.returnBp = kDefaultAforeReturnBp,
    this.voluntaryCents = 0,
  });

  /// Saldo del estado de cuenta (retiro, cesantía y vejez, y voluntarias).
  final int balanceCents;
  final DateTime balanceDate;

  /// Sueldo mensual bruto.
  final int monthlySalaryCents;
  final DateTime birth;

  /// 60 (cesantía) o 65 (vejez).
  final int retireAge;

  /// Rendimiento real anual en centésimas de punto (400 = 4 %).
  final int returnBp;

  /// Aportación voluntaria al mes.
  final int voluntaryCents;
}

class AforeProjection {
  const AforeProjection({
    required this.retirement,
    required this.months,
    required this.balanceAtRetirement,
    required this.monthlyPension,
    required this.sbcDailyCents,
    required this.now,
  });

  /// El día que cumple la edad de retiro.
  final DateTime retirement;

  /// Meses de aquí al retiro (0 si ya llegó).
  final int months;

  /// Saldo estimado al retirarse, en pesos de hoy.
  final int balanceAtRetirement;

  /// Pensión mensual estimada hasta los 85, en pesos de hoy.
  final int monthlyPension;

  /// Salario base de cotización diario estimado.
  final int sbcDailyCents;

  /// Lo que entra este mes.
  final AforeContribution now;
}

/// Edad cumplida en `today`.
int ageOn(DateTime birth, DateTime today) {
  var age = today.year - birth.year;
  if (today.month < birth.month ||
      (today.month == birth.month && today.day < birth.day)) {
    age--;
  }
  return age;
}

/// Meses completos de `from` a `to` (0 si `to` ya pasó).
int fullMonthsBetween(DateTime from, DateTime to) {
  var m = (to.year - from.year) * 12 + to.month - from.month;
  if (to.day < from.day) m--;
  return m < 0 ? 0 : m;
}

/// Tasa mensual equivalente a un rendimiento anual en centésimas de punto.
double monthlyRate(int annualBp) =>
    math.pow(1 + annualBp / 10000, 1 / 12).toDouble() - 1;

/// Pago mensual de una anualidad de `n` meses que agota `balance` con la
/// tasa mensual `r`.
double annuityPayment(double balance, double r, int n) {
  if (n <= 0) return balance;
  if (r == 0) return balance / n;
  return balance * r / (1 - math.pow(1 + r, -n));
}

/// Proyecta el saldo mes a mes hasta la edad de retiro y estima la pensión.
/// `extraMonthlyCents` suma una aportación voluntaria más ("¿y si aportas
/// más?").
AforeProjection projectAfore(
  AforeInput input,
  DateTime today, {
  int extraMonthlyCents = 0,
}) {
  final t = dateOnly(today);
  final sbc = estimatedSbcDaily(input.monthlySalaryCents);
  final retirement = clampedDate(
    input.birth.year + input.retireAge,
    input.birth.month,
    input.birth.day,
  );
  final months = fullMonthsBetween(t, retirement);
  final r = monthlyRate(input.returnBp);
  var balance = input.balanceCents.toDouble();
  final voluntary = input.voluntaryCents + extraMonthlyCents;
  for (var m = 0; m < months; m++) {
    final year = t.year + (t.month - 1 + m) ~/ 12;
    final c = monthlyContribution(
      sbcDailyCents: sbc,
      year: year,
      voluntaryCents: voluntary,
    );
    balance = balance * (1 + r) + contributionTotal(c);
  }
  final payoutMonths = math.max(12, (kPayoutUntilAge - input.retireAge) * 12);
  return AforeProjection(
    retirement: retirement,
    months: months,
    balanceAtRetirement: balance.round(),
    monthlyPension: annuityPayment(balance, r, payoutMonths).round(),
    sbcDailyCents: sbc,
    now: monthlyContribution(
      sbcDailyCents: sbc,
      year: t.year,
      voluntaryCents: input.voluntaryCents,
    ),
  );
}

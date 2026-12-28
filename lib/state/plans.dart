/// Compras a meses con tarjeta y a abonos en tienda (CLAUDE.md §5p): sus
/// fechas, lo que falta, lo que viene y los intereses estimados. Funciones
/// puras.
library;

import '../core/dates.dart';
import '../core/money.dart';
import '../core/periods.dart';
import '../core/recurrence.dart';
import '../data/models.dart';

/// Una compra con las fechas de sus mensualidades o abonos.
class PlanSchedule {
  const PlanSchedule(this.plan, this.dates);

  final Plan plan;

  /// Una fecha por mensualidad o abono (vacía en una tarjeta sin día de
  /// corte).
  final List<DateTime> dates;

  int get total => plan.installments;

  /// Cuántas ya se registraron.
  int get paid => plan.generated > total ? total : plan.generated;

  /// Cuántas faltan.
  int get left => total - paid;
  bool get finished => paid >= total;

  /// Fecha y monto de la siguiente, o `null` si ya no hay.
  DateTime? get nextDate => paid < dates.length ? dates[paid] : null;
  int? get nextCents => finished ? null : plan.installmentCents(paid);

  /// La última fecha, o `null` sin fechas.
  DateTime? get endDate => dates.isEmpty ? null : dates.last;

  /// Lo que falta pagar.
  int get remainingCents => plan.remainingCents;

  /// Avance 0..1 por número de pagos.
  double get progress => total == 0 ? 1 : paid / total;

  /// "3 de 12": la última registrada (o "0 de 12").
  String get countText => '$paid de $total';
}

/// Una mensualidad o abono que todavía no se registra.
typedef Installment = ({
  PlanSchedule schedule,
  int index,
  DateTime date,
  int cents,
});

/// Fechas de todas las compras: las de tarjeta con su día de corte y sus
/// ciclos; las de tienda con su frecuencia.
List<PlanSchedule> planSchedules({
  required Iterable<Plan> plans,
  required Iterable<Debt> debts,
  required Iterable<CardCycle> cycles,
}) {
  final byId = {for (final d in debts) d.id: d};
  return [
    for (final p in plans)
      PlanSchedule(
        p,
        planDates(
          p,
          card: byId[p.debtId]?.type == DebtType.card ? byId[p.debtId] : null,
          cycles: cycles,
        ),
      ),
  ];
}

/// Mensualidades y abonos aún sin registrar entre `from` y `to`
/// (inclusivos), por fecha. Los de deudas en `skipDebts` (liquidadas) no
/// cuentan.
List<Installment> upcomingInstallments(
  Iterable<PlanSchedule> schedules,
  DateTime from,
  DateTime to, {
  Set<int> skipDebts = const {},
}) {
  final out = <Installment>[];
  for (final s in schedules) {
    if (skipDebts.contains(s.plan.debtId)) continue;
    for (var k = s.paid; k < s.dates.length; k++) {
      final d = s.dates[k];
      if (d.isAfter(to)) break;
      if (d.isBefore(from)) continue;
      out.add((
        schedule: s,
        index: k,
        date: d,
        cents: s.plan.installmentCents(k),
      ));
    }
  }
  out.sort((a, b) {
    final c = a.date.compareTo(b.date);
    return c != 0 ? c : a.schedule.plan.name.compareTo(b.schedule.plan.name);
  });
  return out;
}

/// "Celular · 3 de 12": el nombre y qué número de pago es.
String installmentLabel(Installment i) =>
    '${i.schedule.plan.name} · ${i.index + 1} de ${i.schedule.total}';

/// Mensualidad o abono de una compra nueva y su texto: "12 mensualidades de
/// $500" o "52 abonos semanales de $150".
String planSummaryText({
  required int totalCents,
  required int installments,
  Frequency? frequency,
}) {
  final each = (totalCents + installments - 1) ~/ installments;
  final amount = formatMoneyShort(each);
  if (frequency == null || frequency == Frequency.monthly) {
    return installments == 1
        ? '1 mensualidad de $amount'
        : '$installments mensualidades de $amount';
  }
  final weekly = frequency == Frequency.weekly;
  final how = installments == 1
      ? (weekly ? 'semanal' : 'quincenal')
      : (weekly ? 'semanales' : 'quincenales');
  return installments == 1
      ? '1 abono $how de $amount'
      : '$installments abonos $how de $amount';
}

/// "$150 cada semana": cuánto y cada cuánto se abona.
String storeEveryText(int cents, Frequency frequency) =>
    '${formatMoneyShort(cents)} ${switch (frequency) {
      Frequency.weekly => 'cada semana',
      Frequency.biweekly => 'cada quincena',
      _ => 'al mes',
    }}';

/// Primer abono sugerido: una frecuencia después de la compra (7 días, 15
/// días o un mes).
DateTime suggestedFirstInstallment(DateTime purchase, Frequency frequency) =>
    switch (frequency) {
      Frequency.weekly => addDays(purchase, 7),
      Frequency.biweekly => addDays(purchase, 15),
      _ => clampedDate(purchase.year, purchase.month + 1, purchase.day),
    };

/// Cuántos pagos de una compra ya pasaron (antes de hoy).
int elapsedInstallments(PlanSchedule s, DateTime today) =>
    s.dates.where((d) => d.isBefore(today)).length;

/// Una compra más vieja que esto se anota sin sus pagos pasados, salvo que se
/// pida (§5ac): una reciente apenas se está registrando.
const int kRecentPurchaseDays = 31;

/// Lo que se va a guardar de una compra nueva (§5ac): "12 mensualidades de
/// $500 · la primera en el corte del 12 nov" o, si solo cuentan las que
/// faltan, "Faltan 9 de 12 mensualidades de $500 · la siguiente el 15 ene".
String newPlanText(PlanSchedule s, DateTime today) {
  final p = s.plan;
  final all = planSummaryText(
    totalCents: p.totalCents,
    installments: p.installments,
    frequency: p.frequency,
  );
  final next = s.nextDate;
  if (next == null) return all;
  final monthly = p.isMonthly;
  final which = p.prior > 0
      ? (monthly ? 'la siguiente' : 'el siguiente')
      : (monthly ? 'la primera' : 'el primero');
  final when = p.isStore
      ? 'el ${formatDayMonthShort(next, today)}'
      : 'en el corte del ${formatDayMonthShort(next, today)}';
  final what = p.prior > 0
      ? '${s.left == 1 ? 'Falta' : 'Faltan'} ${s.left} de $all'
      : all;
  return '$what · $which $when';
}

/// Cada cuándo se paga una compra con un crédito de tienda o app.
const List<Frequency> kStoreFrequencies = [
  Frequency.monthly,
  Frequency.biweekly,
  Frequency.weekly,
];

/// Meses que se ofrecen para una compra a meses.
const List<int> kMsiMonths = [3, 6, 9, 12, 18, 24];

/// IVA de los intereses.
const double kInterestVat = 0.16;

/// Intereses aproximados de un saldo que se queda sin pagar `days` días:
/// saldo × tasa anual ÷ 360 × días, más IVA, redondeado al peso (§5p).
int estimatedInterest(int balanceCents, int rateBp, int days) {
  if (balanceCents <= 0 || rateBp <= 0 || days <= 0) return 0;
  final cents =
      balanceCents * (rateBp / 10000) / 360 * days * (1 + kInterestVat);
  return (cents / 100).round() * 100;
}

/// "52 %", "52.5 %", "74.25 %" para una tasa en centésimas de punto.
String formatRate(int bp) {
  final whole = bp ~/ 100;
  final frac = bp % 100;
  if (frac == 0) return '$whole %';
  final decimals = frac % 10 == 0
      ? '${frac ~/ 10}'
      : frac.toString().padLeft(2, '0');
  return '$whole.$decimals %';
}

/// Lee una tasa o CAT escritos ("52", "74,5 %") en centésimas de punto.
/// `null` si no se entiende o está fuera de 0–999.
int? parseRate(String text) {
  final clean = text.replaceAll('%', '').replaceAll(',', '.').trim();
  if (clean.isEmpty) return null;
  final value = double.tryParse(clean);
  if (value == null || value < 0 || value >= 1000) return null;
  return (value * 100).round();
}

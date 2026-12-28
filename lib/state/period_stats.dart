/// "Libre para gastar", lo que falta por pagar antes del próximo cobro y
/// cuándo preguntar "¿Ya te pagaron?" (CLAUDE.md §5f). Funciones puras.
library;

import '../core/dates.dart';
import '../core/periods.dart';
import '../data/models.dart';
import 'lendings.dart';
import 'plans.dart';
import 'stats.dart';

/// Lo que se ve en la tarjeta "Libre para gastar" del periodo abierto.
class PeriodSummary {
  const PeriodSummary({
    required this.period,
    required this.income,
    required this.expense,
    required this.netSaved,
    required this.nextPayday,
    required this.pending,
    this.installments = const [],
    this.lentOut = 0,
  });

  /// El periodo abierto.
  final Period period;

  /// Ingresos del periodo: el cobro que lo abrió y los demás.
  final int income;
  final int expense;

  /// Apartados menos retiros del periodo.
  final int netSaved;

  /// Lo prestado menos lo que le pagaron en el periodo (§5af).
  final int lentOut;

  /// Próximo cobro estimado: inicio del periodo + duración estimada.
  final DateTime nextPayday;

  /// Pagos de gastos y apartados fijos de mañana al día antes del próximo
  /// cobro estimado, por fecha.
  final List<UpcomingPayment> pending;

  /// Mensualidades y abonos de compras a meses o a abonos del mismo rango
  /// (§5p).
  final List<Installment> installments;

  /// Lo que pasó del periodo anterior (negativo = faltó).
  int get carry => period.carryCents;

  int get pendingCents =>
      pending.fold(0, (sum, p) => sum + p.recurring.amountCents) +
      installments.fold(0, (sum, i) => sum + i.cents);

  /// Con lo que cuentas en el periodo: ingresos más lo que pasó.
  int get available => income + carry;

  /// Lo que queda hoy, sin restar lo que falta por pagar (de aquí parte el
  /// calendario, §5ae).
  int get remaining => available - expense - netSaved - lentOut;

  /// Libre = ingresos + lo que pasó − gastos − apartado neto − lo prestado −
  /// pendientes.
  int get free => remaining - pendingCents;

  /// Parte de lo disponible que ya se gastó; `null` si no hay nada.
  double? get spentRatio => available <= 0 ? null : expense / available;

  /// Parte de lo que tienes que sigue libre para gastar (negativa si te
  /// pasaste); `null` si no hay nada (§5g).
  double? get freeRatio => available <= 0 ? null : free / available;

  /// Meta de ahorro del periodo: `percent` % de lo que entró en él (§5g).
  int savingsGoal(int percent) => (income * percent / 100).round();
}

PeriodSummary periodSummary({
  required Period open,
  required Iterable<Period> periods,
  required Iterable<Txn> txns,
  required Iterable<Recurring> recurring,
  required DateTime today,
  Iterable<PlanSchedule> plans = const [],
  Set<int> closedDebts = const {},
  Iterable<LendingMove> lendingMoves = const [],
  Set<int> savingAccounts = const {},
}) {
  var income = 0;
  var expense = 0;
  var netSaved = 0;
  for (final t in txns) {
    if (!open.contains(t.date)) continue;
    switch (t.kind) {
      case TxnKind.income:
        income += t.amountCents;
      case TxnKind.expense:
        expense += t.amountCents;
      case TxnKind.saving:
        netSaved += t.amountCents;
      case TxnKind.withdrawal:
        netSaved -= t.amountCents;
    }
  }
  final next = addDays(
    open.startDate,
    estimatedPeriodDays([for (final p in periods) p.bounds]),
  );
  // Lo de hoy ya se registró al abrir la app; si el cobro estimado ya pasó,
  // el rango queda vacío.
  final pending = [
    for (final p in upcomingPayments(
      recurring,
      addDays(today, 1),
      addDays(next, -1),
    ))
      if (p.recurring.kind == TxnKind.expense ||
          p.recurring.kind == TxnKind.saving)
        p,
  ];
  return PeriodSummary(
    period: open,
    income: income,
    expense: expense,
    netSaved: netSaved,
    nextPayday: next,
    pending: pending,
    installments: upcomingInstallments(
      plans,
      addDays(today, 1),
      addDays(next, -1),
      skipDebts: closedDebts,
    ),
    lentOut: lentOut([
      for (final m in lendingMoves)
        if (open.contains(m.date)) m,
    ], savingAccounts),
  );
}

/// Cuánto sobró en promedio en los últimos periodos cerrados (hasta
/// `count`), sin contar lo que pasó de uno a otro; `null` si no hay ninguno.
/// Ayuda a saber cuánto se puede dar de más a las deudas (§5ab).
({int cents, int periods})? averageLeftover(
  List<Period> periods,
  Iterable<Txn> txns, {
  int count = 3,
}) {
  final closed = [
    for (final p in periods)
      if (p.endDate != null) p,
  ];
  if (closed.isEmpty) return null;
  final last = closed.sublist(
    closed.length > count ? closed.length - count : 0,
  );
  var sum = 0;
  for (final t in txns) {
    if (last.any((p) => p.contains(t.date))) sum += t.signedCents;
  }
  return (cents: sum ~/ last.length, periods: last.length);
}

/// El fijo de cobro manual que marca la fecha habitual: el activo de mayor
/// monto, o `null` si no hay.
Recurring? paydaySourceOf(Iterable<Recurring> recurring) {
  Recurring? best;
  for (final r in recurring) {
    if (!r.manual || !r.active || r.kind != TxnKind.income) continue;
    if (best == null || r.amountCents > best.amountCents) best = r;
  }
  return best;
}

/// Fecha habitual del siguiente cobro: el próximo día del fijo de cobro
/// manual a más de [kEarlyPaydayDays] días del cobro que abrió el periodo
/// (si pagaron antes, ese día ya quedó cubierto); sin fijo, el próximo cobro
/// estimado.
DateTime expectedPayday({
  required Period open,
  required DateTime estimated,
  Recurring? source,
}) {
  final from = addDays(open.startDate, kEarlyPaydayDays + 1);
  return source?.nextFrom(from) ?? estimated;
}

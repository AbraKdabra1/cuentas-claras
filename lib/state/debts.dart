/// Saldos, avance e historial de las deudas. Funciones puras; las reglas
/// están en CLAUDE.md §5b.
library;

import '../core/dates.dart';
import '../core/money.dart';
import '../data/models.dart';
import 'plans.dart';
import 'stats.dart';

/// Efecto de un gasto ligado en el saldo de su deuda: en tarjeta es una
/// compra (lo sube); en las demás, un abono (lo baja). Los ingresos no cuentan.
int txnEffectOnDebt(Txn t, DebtType type) {
  if (!t.isExpense) return 0;
  return type.expenseIncreasesBalance ? t.amountCents : -t.amountCents;
}

/// Mensualidad de una compra a meses: saldo ÷ meses, redondeado hacia arriba
/// al centavo para que al final no quede un centavo pendiente.
int msiInstallment(int balanceCents, int months) =>
    (balanceCents + months - 1) ~/ months;

/// Pagos de `paymentCents` que hacen falta para cubrir `balanceCents`.
int paymentsNeeded(int balanceCents, int paymentCents) =>
    balanceCents <= 0 ? 0 : (balanceCents + paymentCents - 1) ~/ paymentCents;

/// Renglón del historial de una deuda.
sealed class DebtEntry {
  const DebtEntry();

  DateTime get date;
  DateTime get createdAt;

  /// Cuánto cambió el saldo: positivo lo subió, negativo lo bajó.
  int get effectCents;
}

/// Gasto ligado: abono o compra con tarjeta. Cuenta como gasto.
final class DebtTxnEntry extends DebtEntry {
  const DebtTxnEntry(this.txn, this.effectCents);

  final Txn txn;
  @override
  final int effectCents;
  @override
  DateTime get date => txn.date;
  @override
  DateTime get createdAt => txn.createdAt;
}

/// Compra a meses o a abonos con un crédito (§5p): sube el saldo por su
/// total, menos lo que ya se había pagado al anotarla (§5ac). No es gasto (lo
/// son sus pagos).
final class DebtPlanEntry extends DebtEntry {
  const DebtPlanEntry(this.schedule);

  final PlanSchedule schedule;
  @override
  int get effectCents => schedule.plan.totalCents - schedule.plan.priorCents;
  @override
  DateTime get date => schedule.plan.purchaseDate;
  @override
  DateTime get createdAt => schedule.plan.createdAt;
}

/// Pago sin gasto, préstamo adicional o ajuste. No cuenta como gasto.
final class DebtMoveEntry extends DebtEntry {
  const DebtMoveEntry(this.move);

  final DebtMove move;
  @override
  int get effectCents => move.amountCents;
  @override
  DateTime get date => move.date;
  @override
  DateTime get createdAt => move.createdAt;
}

class DebtStatus {
  const DebtStatus({
    required this.debt,
    required this.balanceCents,
    required this.paidCents,
    required this.chargedCents,
    required this.paymentsMade,
    required this.paymentsLeft,
    required this.plan,
    required this.nextPaymentDate,
    required this.estimatedEnd,
    required this.history,
    this.plans = const [],
  });

  final Debt debt;

  /// Restante por cubrir.
  final int balanceCents;

  /// Lo que ha bajado el saldo desde el inicial (abonos, pagos, ajustes a la
  /// baja), positivo.
  final int paidCents;

  /// Lo que ha subido (compras con tarjeta, préstamos adicionales, ajustes al
  /// alza), positivo.
  final int chargedCents;

  /// Abonos y pagos registrados desde el saldo inicial.
  final int paymentsMade;

  /// Pagos que faltan según el fijo ligado (o el número de pagos), o `null`
  /// si no se sabe.
  final int? paymentsLeft;

  /// Fijo ligado que sigue corriendo (préstamo, MSI o persona).
  final Recurring? plan;
  final DateTime? nextPaymentDate;

  /// Fecha del último pago según el fijo ligado, o `null`.
  final DateTime? estimatedEnd;

  /// Desde el saldo inicial, del más reciente al más antiguo.
  final List<DebtEntry> history;

  /// Tienda: sus compras a abonos (§5p).
  final List<PlanSchedule> plans;

  bool get isPaidOff => balanceCents <= 0;

  /// El mismo estado con otro saldo (el de una tarjeta configurada sale de
  /// sus ciclos, §5h).
  DebtStatus withBalance(int cents) => DebtStatus(
    debt: debt,
    balanceCents: cents,
    paidCents: paidCents,
    chargedCents: chargedCents,
    paymentsMade: paymentsMade,
    paymentsLeft: paymentsLeft,
    plan: plan,
    nextPaymentDate: nextPaymentDate,
    estimatedEnd: estimatedEnd,
    history: history,
    plans: plans,
  );

  /// Avance 0..1: lo pagado contra todo lo que se ha debido.
  double get progress {
    final total = debt.openingCents + chargedCents;
    if (total <= 0) return 1;
    return (paidCents / total).clamp(0.0, 1.0);
  }

  /// Lo que queda del límite de la tarjeta o de la línea de crédito, o `null`
  /// si no se capturó.
  int? get availableCents {
    final limit = debt.limitCents;
    if (limit == null) return null;
    return balanceCents <= 0 ? limit : limit - balanceCents;
  }

  /// Tarjeta: parte usada del límite (puede pasar de 1), o `null` sin límite.
  double? get limitUsage {
    final limit = debt.limitCents;
    if (limit == null || limit <= 0) return null;
    return balanceCents / limit;
  }
}

DebtStatus debtStatus(
  Debt d, {
  required Iterable<Txn> txns,
  required Iterable<DebtMove> moves,
  required Iterable<Recurring> recurring,
  required DateTime today,
  Iterable<PlanSchedule> plans = const [],
}) {
  // Tienda: sus compras a abonos y sus abonos cuentan siempre, aunque la
  // compra sea de antes del saldo inicial (§5p).
  final own = d.type == DebtType.store
      ? [
          for (final ps in plans)
            if (ps.plan.debtId == d.id) ps,
        ]
      : const <PlanSchedule>[];
  final ownIds = {for (final ps in own) ps.plan.id};
  final history = <DebtEntry>[
    // Solo desde el saldo inicial: lo anterior ya está incluido en él.
    for (final t in txns)
      if (t.debtId == d.id &&
          (!t.date.isBefore(d.openingDate) ||
              (t.planId != null && ownIds.contains(t.planId))))
        if (txnEffectOnDebt(t, d.type) case final e when e != 0)
          DebtTxnEntry(t, e),
    for (final m in moves)
      if (m.debtId == d.id && !m.date.isBefore(d.openingDate)) DebtMoveEntry(m),
    for (final ps in own) DebtPlanEntry(ps),
  ];
  history.sort((a, b) {
    final c = b.date.compareTo(a.date);
    return c != 0 ? c : b.createdAt.compareTo(a.createdAt);
  });

  var balance = d.openingCents;
  var paid = 0;
  var charged = 0;
  var payments = 0;
  for (final e in history) {
    balance += e.effectCents;
    if (e.effectCents < 0) {
      paid -= e.effectCents;
      final isPayment = switch (e) {
        DebtTxnEntry() => true,
        DebtMoveEntry(:final move) => move.kind == DebtMoveKind.payment,
        DebtPlanEntry() => false,
      };
      if (isPayment) payments++;
    } else {
      charged += e.effectCents;
    }
  }

  // En tarjetas un fijo ligado es una compra que se repite, no un plan de
  // pagos.
  Recurring? plan;
  if (!d.type.expenseIncreasesBalance) {
    for (final r in recurring) {
      if (r.debtId == d.id && isRecurringRunning(r, today)) {
        plan = r;
        break;
      }
    }
  }
  final next = plan == null ? null : nextPayment(plan, today);

  int? left;
  if (balance <= 0) {
    left = 0;
  } else if (plan != null && plan.amountCents > 0) {
    left = paymentsNeeded(balance, plan.amountCents);
  } else if (d.installments != null) {
    left = d.installments! - payments;
    if (left < 0) left = 0;
  }

  DateTime? end;
  if (plan != null && next != null && left != null && left > 0) {
    end = next;
    for (var i = 1; i < left && end != null; i++) {
      end = plan.nextFrom(addDays(end, 1));
    }
  }

  // Tienda con compras a abonos: los abonos que faltan, el siguiente y el
  // último.
  DateTime? nextAbono;
  final pendingPlans = [
    for (final ps in own)
      if (!ps.finished) ps,
  ];
  if (pendingPlans.isNotEmpty) {
    left = pendingPlans.fold<int>(0, (sum, ps) => sum + ps.left);
    for (final ps in pendingPlans) {
      final n = ps.nextDate;
      if (n != null && (nextAbono == null || n.isBefore(nextAbono))) {
        nextAbono = n;
      }
      final e = ps.endDate;
      if (e != null && (end == null || e.isAfter(end))) end = e;
    }
  }

  return DebtStatus(
    debt: d,
    balanceCents: balance,
    paidCents: paid,
    chargedCents: charged,
    paymentsMade: payments,
    paymentsLeft: left,
    plan: plan,
    nextPaymentDate: nextAbono ?? next,
    estimatedEnd: end,
    history: history,
    plans: own,
  );
}

/// Suma de lo que falta por pagar en las deudas abiertas (las que tienen
/// saldo a favor no restan).
int totalOwed(Iterable<DebtStatus> statuses) => statuses
    .where((s) => !s.debt.closed && s.balanceCents > 0)
    .fold(0, (sum, s) => sum + s.balanceCents);

/// Una línea de avance: "Faltan 8 pagos · termina en mayo 2027",
/// "Usado 45 % de tu límite", "Pagado 35 %".
String debtProgressText(DebtStatus s) {
  final d = s.debt;
  if (d.closed) return 'Liquidada';
  // Un crédito de tienda o app se sigue usando: solo cuenta si se usa.
  if (d.type == DebtType.store && s.isPaidOff) {
    final free = s.availableCents;
    return free == null
        ? 'No debes nada'
        : 'No debes nada · disponible ${formatMoneyShort(free)}';
  }
  if (s.isPaidOff) return '¡Ya la cubriste! Puedes marcarla como liquidada';
  switch (d.type) {
    case DebtType.card:
      final usage = s.limitUsage;
      return usage == null
          ? 'Sin límite registrado'
          : 'Usado ${formatPercent(usage)} de tu límite';
    case DebtType.loan || DebtType.msi || DebtType.person || DebtType.store:
      final left = s.paymentsLeft;
      final end = s.estimatedEnd;
      final store =
          d.type == DebtType.store &&
          s.plans.any((ps) => !ps.finished && !ps.plan.isMonthly);
      if (left != null && left > 0) {
        final pagos = store
            ? (left == 1 ? 'Falta 1 abono' : 'Faltan $left abonos')
            : (left == 1 ? 'Falta 1 pago' : 'Faltan $left pagos');
        return end == null
            ? pagos
            : '$pagos · termina en ${formatMonthYear(end.year, end.month)}';
      }
      return 'Pagado ${formatPercent(s.progress)}';
  }
}

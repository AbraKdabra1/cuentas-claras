/// Plan para salir de deudas (CLAUDE.md §5ab): en qué orden, cuándo terminas
/// y cuánto te ahorras si das un poco más. Funciones puras.
library;

import 'dart:math' as math;

import '../core/card_cycles.dart';
import '../core/dates.dart';
import '../core/money.dart';
import '../core/quincena.dart';
import '../core/recurrence.dart';
import '../data/models.dart';
import 'card_stats.dart';
import 'debts.dart';
import 'plans.dart';

/// Cuál deuda recibe primero el dinero extra.
enum PayoffOrder {
  /// La que más intereses cobra: es la que menos cuesta en total.
  interest('interest'),

  /// La más chica: se termina una pronto.
  smallest('small');

  const PayoffOrder(this.code);
  final String code;

  static PayoffOrder fromCode(String? code) => PayoffOrder.values.firstWhere(
    (o) => o.code == code,
    orElse: () => PayoffOrder.interest,
  );
}

/// Cómo se paga una deuda.
enum PayMode {
  /// Sus pagos se registran solos: un fijo ligado o los abonos de la tienda.
  auto,

  /// La paga a mano, tanto al mes.
  monthly,

  /// Tarjeta que se paga completa cada mes: no cobra intereses y no entra al
  /// plan.
  full,

  /// No se sabe cuánto le paga: hay que preguntarlo.
  unknown,
}

/// Hasta dónde se calcula: lo que tarde más, no termina.
const int kPayoffYears = 40;

/// Pagos que se repiten.
class PayStream {
  const PayStream(this.dates, this.cents, {this.own});

  /// En orden; puede no tener fin.
  final Iterable<DateTime> dates;
  final int cents;

  /// Tienda: los abonos que faltan de una compra, con su monto; después de
  /// ellos ese dinero queda libre. `null` = se paga hasta terminar la deuda.
  final List<int>? own;
}

/// Una deuda con lo que hace falta para calcular su plan.
class PayoffDebt {
  const PayoffDebt({
    required this.debt,
    required this.balanceCents,
    required this.mode,
    this.streams = const [],
    this.charges = const [],
    this.startCents = 0,
    this.rateBp,
    this.monthlyCents = 0,
    this.handPaidCents = 0,
    this.lastCharge,
  });

  final Debt debt;

  /// Lo que falta, como se ve en Dinero.
  final int balanceCents;
  final PayMode mode;
  final List<PayStream> streams;

  /// Tarjeta: mensualidades que entran a la deuda después de hoy.
  final List<({DateTime date, int cents})> charges;

  /// Con cuánto empieza el cálculo. En un préstamo con tasa es lo que se
  /// debe sin los intereses que aún no se generan.
  final double startCents;

  /// Tasa anual si cobra intereses mientras se debe; `null` si no cobra o no
  /// se sabe.
  final int? rateBp;

  /// Lo que se le paga al mes: al terminarla, pasa a la siguiente.
  final int monthlyCents;

  /// Lo que ya se le dio de más a mano en la quincena actual.
  final int handPaidCents;

  /// Tarjeta que se paga completa: cuándo termina su última compra a meses.
  final DateTime? lastCharge;

  int get id => debt.id!;

  /// Falta la tasa para calcular sus intereses.
  bool get needsRate =>
      debt.rateBp == null &&
      switch (debt.type) {
        DebtType.card => mode == PayMode.monthly || mode == PayMode.unknown,
        DebtType.loan => mode == PayMode.auto || mode == PayMode.monthly,
        _ => false,
      };

  double get _dailyRate =>
      rateBp == null ? 0 : rateBp! / 10000 / 360 * (1 + kInterestVat);

  /// Para ordenar por interés: una tarjeta que no se paga completa y sin
  /// tasa capturada va primero, porque suele ser lo más caro.
  double get _rank => debt.type == DebtType.card && rateBp == null
      ? double.infinity
      : (rateBp ?? 0).toDouble();
}

/// Resultado de un cálculo.
class PayoffRun {
  const PayoffRun({
    required this.finish,
    required this.paidCents,
    this.firstExtra = const [],
    this.firstExtraDate,
  });

  /// Cuándo se termina cada deuda, o `null` si nunca.
  final Map<int, DateTime?> finish;

  /// Todo lo que se paga de hoy al final.
  final int paidCents;

  /// A cuáles va el primer pago extra, y cuándo.
  final List<({int debtId, int cents})> firstExtra;
  final DateTime? firstExtraDate;

  /// Cuándo se termina la última, o `null` si alguna nunca se termina.
  DateTime? get end {
    DateTime? last;
    for (final d in finish.values) {
      if (d == null) return null;
      if (last == null || d.isAfter(last)) last = d;
    }
    return last;
  }
}

class PayoffPlan {
  const PayoffPlan({
    required this.debts,
    required this.fullCards,
    required this.current,
    required this.plan,
    required this.extraCents,
    required this.order,
  });

  /// Las del plan, en el orden en que reciben el dinero extra.
  final List<PayoffDebt> debts;

  /// Tarjetas que se pagan completas (fuera del plan).
  final List<PayoffDebt> fullCards;

  /// Como va hoy: cada una con sus pagos, sin dar de más.
  final PayoffRun current;

  /// Con el extra y pasando a la siguiente lo que se libera al terminar una.
  final PayoffRun plan;

  /// Lo que da de más cada quincena.
  final int extraCents;
  final PayoffOrder order;

  bool get isEmpty => debts.isEmpty;

  List<PayoffDebt> get unknown => [
    for (final d in debts)
      if (d.mode == PayMode.unknown) d,
  ];

  List<PayoffDebt> get withoutRate => [
    for (final d in debts)
      if (d.needsRate) d,
  ];

  /// Lo que se paga de menos, en pesos cerrados; 0 si no se puede comparar.
  int get savedCents {
    if (current.end == null || plan.end == null) return 0;
    final diff = current.paidCents - plan.paidCents;
    return diff < 100 ? 0 : (diff / 100).round() * 100;
  }

  /// Meses que se adelanta el final; 0 si no se puede comparar.
  int get monthsSooner {
    final a = current.end;
    final b = plan.end;
    return a == null || b == null ? 0 : monthIndex(a) - monthIndex(b);
  }

  PayoffDebt? byId(int id) {
    for (final d in debts) {
      if (d.id == id) return d;
    }
    return null;
  }

  /// La primera que se termina y la que recibe después sus pagos.
  ({PayoffDebt first, DateTime date, PayoffDebt next})? get firstFreed {
    PayoffDebt? first;
    DateTime? date;
    for (final d in debts) {
      final f = plan.finish[d.id];
      if (f != null && (date == null || f.isBefore(date))) {
        first = d;
        date = f;
      }
    }
    if (first == null || date == null || first.monthlyCents <= 0) return null;
    for (final d in debts) {
      if (d.id == first.id) continue;
      final f = plan.finish[d.id];
      if (f == null || f.isAfter(date)) {
        return (first: first, date: date, next: d);
      }
    }
    return null;
  }
}

/// Fechas de un pago que se repite sin fin, desde `from` (inclusivo).
Iterable<DateTime> _repeating(
  Frequency frequency,
  DateTime start,
  DateTime from, {
  int? day,
}) sync* {
  var lo = maxDate(start, from);
  while (true) {
    final hi = addDays(lo, 400);
    yield* occurrencesBetween(frequency, day ?? start.day, start, null, lo, hi);
    lo = addDays(hi, 1);
  }
}

/// Lo que paga a mano cada mes se cuenta el último día.
Iterable<DateTime> _monthEnds(DateTime from) =>
    _repeating(Frequency.monthly, from, from, day: 31);

/// Fechas límite de una tarjeta: la de su estado de cuenta (si aún no le
/// paga nada) y las que siguen.
Iterable<DateTime> _cardDueDates(CardStatus card, DateTime today) sync* {
  final st = card.statement;
  if (st != null && st.pending > 0 && st.paidAfterCut == 0) {
    yield maxDate(st.dueDate, today);
  }
  final open = card.open!;
  yield open.dueDate;
  var cut = open.cutDate;
  while (true) {
    cut = nextCut(cut, card.card.cutDay!);
    yield suggestedDueDate(cut, card.card.dueDays);
  }
}

/// Los días de quincena en que se da el extra: hoy si en la actual aún toca,
/// y el inicio de cada una de las siguientes.
Iterable<DateTime> _quincenaStarts(Quincena current) sync* {
  var q = current.next;
  while (true) {
    yield q.start;
    q = q.next;
  }
}

/// Lo que se debe hoy de un préstamo con tasa, sin los intereses que aún no
/// se generan: sus pagos que faltan, traídos a hoy. Es lo que cuenta al
/// adelantar pagos. `null` si son demasiados pagos.
double? loanPrincipal({
  required int balanceCents,
  required int paymentCents,
  required Iterable<DateTime> dates,
  required DateTime today,
  required int rateBp,
}) {
  if (balanceCents <= 0 || paymentCents <= 0) return null;
  final n = paymentsNeeded(balanceCents, paymentCents);
  if (n > 2100) return null;
  final days = dates.take(n).toList();
  final daily = rateBp / 10000 / 360 * (1 + kInterestVat);
  var value = 0.0;
  for (var k = n - 1; k >= 0; k--) {
    final cents = k == n - 1
        ? balanceCents - paymentCents * (n - 1)
        : paymentCents;
    final from = k == 0 ? today : days[k - 1];
    value = (value + cents) / (1 + daily * daysBetween(from, days[k]));
  }
  return value;
}

/// La tarjeta llegó a otro corte sin pagarse o ya venció: no se puede dar
/// por hecho que la paga completa.
bool _cardIsBehind(CardStatus card, DateTime today) {
  final st = card.statement;
  if (st == null) return false;
  return st.lateFrom != null ||
      (st.state == CycleState.due && st.dueDate.isBefore(today));
}

/// Lo que se pagó a mano de una deuda entre dos fechas (inclusivas): sin lo
/// que registró solo un fijo o una compra a abonos.
int handPaidIn(DebtStatus s, DateTime from, DateTime to) {
  var cents = 0;
  for (final e in s.history) {
    final byHand = switch (e) {
      DebtTxnEntry(:final txn) =>
        e.effectCents < 0 && txn.recurringId == null && txn.planId == null,
      DebtMoveEntry(:final move) => move.kind == DebtMoveKind.payment,
      DebtPlanEntry() => false,
    };
    if (byHand && !e.date.isBefore(from) && !e.date.isAfter(to)) {
      cents -= e.effectCents;
    }
  }
  return cents;
}

/// Cómo se paga una deuda abierta con saldo, o `null` si no debe nada.
/// `card` es su estado si es una tarjeta configurada; `schedules`, las
/// compras a meses y a abonos.
PayoffDebt? payoffDebt(
  DebtStatus s, {
  CardStatus? card,
  required Iterable<PlanSchedule> schedules,
  required DateTime today,
  required Quincena quincena,
}) {
  final d = s.debt;
  final balance = s.balanceCents;
  if (d.closed || balance <= 0) return null;

  final byHandThisQuincena = handPaidIn(s, quincena.start, today);
  final byHandThisMonth =
      handPaidIn(s, DateTime.utc(today.year, today.month), today) > 0;
  DateTime monthly() =>
      byHandThisMonth ? DateTime.utc(today.year, today.month + 1) : today;

  if (d.type == DebtType.card) {
    final configured = card != null && card.open != null;
    final charges = [
      if (configured)
        for (final i in upcomingInstallments(
          [
            for (final ps in schedules)
              if (ps.plan.debtId == d.id && !ps.plan.isStore) ps,
          ],
          addDays(card.open!.cutDate, 1),
          DateTime.utc(today.year + kPayoffYears),
        ))
          (date: i.date, cents: i.cents),
    ];
    final pay = d.payCents;
    final mode = pay == null
        ? (configured && !_cardIsBehind(card, today)
              ? PayMode.full
              : PayMode.unknown)
        : pay == 0
        ? PayMode.full
        : PayMode.monthly;
    return PayoffDebt(
      debt: d,
      balanceCents: balance,
      mode: mode,
      streams: [
        if (mode == PayMode.monthly)
          PayStream(
            configured ? _cardDueDates(card, today) : _monthEnds(monthly()),
            pay!,
          ),
      ],
      charges: charges,
      startCents: math.max(0, configured ? card.owed : balance).toDouble(),
      rateBp: d.rateBp,
      monthlyCents: mode == PayMode.monthly ? pay! : 0,
      handPaidCents: math.max(0, byHandThisQuincena - (pay ?? 0)),
      lastCharge: charges.lastOrNull?.date,
    );
  }

  final fixed = s.plan;
  final streams = <PayStream>[];
  var monthlyCents = 0;
  var mode = PayMode.unknown;
  if (fixed != null) {
    final done = fixed.generatedUntil;
    final from = done != null && done.isAfter(today) ? done : today;
    streams.add(
      PayStream(
        _repeating(
          fixed.frequency,
          fixed.startDate,
          addDays(from, 1),
          day: fixed.day,
        ),
        fixed.amountCents,
      ),
    );
    monthlyCents = fixed.monthlyCents;
    mode = PayMode.auto;
  }
  // Tienda: los abonos de cada compra y, aparte, lo que ya debía.
  var covered = 0;
  for (final ps in s.plans) {
    final next = ps.nextDate;
    if (next == null) continue;
    final plan = ps.plan;
    final own = [
      for (var k = ps.paid; k < ps.total; k++) plan.installmentCents(k),
    ];
    covered += own.fold(0, (sum, c) => sum + c);
    streams.add(
      PayStream(
        _repeating(plan.frequency!, plan.firstDate!, next),
        plan.installmentCents(0),
        own: own,
      ),
    );
    monthlyCents += monthlyEquivalent(
      plan.installmentCents(0),
      plan.frequency!,
    );
  }
  if (streams.isNotEmpty && (fixed != null || covered >= balance)) {
    mode = PayMode.auto;
  } else {
    // A mano: lo que dijo que paga al mes o, si se sabe cuántos pagos
    // faltan, lo que toca en cada uno.
    final left = s.paymentsLeft;
    final byHand =
        d.payCents ??
        (d.type.hasPaymentPlan && left != null && left > 0
            ? msiInstallment(balance, left)
            : 0);
    if (byHand > 0) {
      streams.add(PayStream(_monthEnds(monthly()), byHand));
      monthlyCents += byHand;
      mode = PayMode.monthly;
    }
  }

  // Un préstamo con tasa: el saldo trae los intereses de todos sus pagos;
  // al adelantar, los que faltan ya no se cobran.
  final rate = d.type == DebtType.loan && streams.length == 1 ? d.rateBp : null;
  final principal = rate == null || rate == 0
      ? null
      : loanPrincipal(
          balanceCents: balance,
          paymentCents: streams.single.cents,
          dates: streams.single.dates,
          today: today,
          rateBp: rate,
        );
  return PayoffDebt(
    debt: d,
    balanceCents: balance,
    mode: mode,
    streams: streams,
    startCents: principal ?? balance.toDouble(),
    rateBp: principal == null ? null : rate,
    monthlyCents: monthlyCents,
    handPaidCents: mode == PayMode.monthly
        ? math.max(0, byHandThisQuincena - streams.last.cents)
        : byHandThisQuincena,
  );
}

/// Una deuda durante el cálculo.
class _Live {
  _Live(this.d, DateTime today) : principal = d.startCents, last = today;

  final PayoffDebt d;
  double principal;
  double interest = 0;
  DateTime last;
  double paid = 0;
  int charged = 0;
  DateTime? finish;

  double get owed => principal + interest;
  bool get done => finish != null;
  DateTime? get nextCharge =>
      charged < d.charges.length ? d.charges[charged].date : null;

  /// Suma los intereses hasta `day` y las mensualidades que entran ese día.
  void advance(DateTime day) {
    if (done) return;
    interest += principal * d._dailyRate * daysBetween(last, day);
    last = day;
    while (nextCharge != null && !nextCharge!.isAfter(day)) {
      principal += d.charges[charged].cents;
      charged++;
    }
  }

  /// Los intereses que no se pagaron se suman a la deuda.
  void capitalize() {
    principal += interest;
    interest = 0;
  }

  /// Paga (primero los intereses) y devuelve lo que sobró.
  double pay(double cents) {
    final use = math.min(cents, owed);
    final toInterest = math.min(use, interest);
    interest -= toInterest;
    principal -= use - toInterest;
    paid += use;
    if (owed < 0.5) {
      principal = 0;
      interest = 0;
      if (nextCharge == null) finish = last;
    }
    return cents - use;
  }
}

/// Calcula los pagos día por día. Con `roll`, lo que sobra de un pago y lo
/// que se pagaba en una deuda terminada pasa a la primera de `order` que siga
/// debiendo, junto con `extraCents` cada quincena (`nowExtraCents` hoy).
PayoffRun simulatePayoff(
  List<PayoffDebt> order, {
  required DateTime today,
  required Quincena quincena,
  int extraCents = 0,
  int nowExtraCents = 0,
  bool roll = true,
}) {
  final live = [for (final d in order) _Live(d, today)];
  final heads = [
    for (final l in live)
      for (final s in l.d.streams) _Head(l, s, s.dates.iterator..moveNext()),
  ];
  final extraDays = _quincenaStarts(quincena).iterator..moveNext();
  final horizon = DateTime.utc(today.year + kPayoffYears, today.month);
  var firstExtra = const <({int debtId, int cents})>[];
  DateTime? firstExtraDate;

  /// Reparte en orden; anota a dónde fue el primer extra.
  void give(double cents, DateTime day, {required bool isExtra}) {
    var rest = cents;
    final to = <({int debtId, int cents})>[];
    for (final l in live) {
      if (rest < 0.5) break;
      if (l.done || l.owed <= 0) continue;
      final before = rest;
      rest = l.pay(rest);
      to.add((debtId: l.d.id, cents: (before - rest).round()));
    }
    if (isExtra && firstExtraDate == null && to.isNotEmpty) {
      firstExtra = to;
      firstExtraDate = day;
    }
  }

  if (nowExtraCents > 0) {
    give(nowExtraCents.toDouble(), today, isExtra: true);
  }
  while (live.any((l) => !l.done)) {
    DateTime? day;
    void consider(DateTime? d) {
      if (d != null && (day == null || d.isBefore(day!))) day = d;
    }

    for (final l in live) {
      if (!l.done) consider(l.nextCharge);
    }
    for (final h in heads) {
      if (roll || h.isOwn) consider(h.dates.current);
    }
    if (extraCents > 0) consider(extraDays.current);
    final now = day;
    if (now == null || now.isAfter(horizon)) break;

    for (final l in live) {
      l.advance(now);
    }
    // Primero lo que toca pagar ese día en cada deuda; lo que sobra y lo que
    // ya quedó libre se reparte después.
    var free = 0.0;
    for (final h in heads) {
      while (!h.dates.current.isAfter(now)) {
        if (h.isOwn) {
          h.live.capitalize();
          free += h.live.pay(h.cents.toDouble());
        } else {
          free += h.stream.cents;
        }
        h.next();
      }
    }
    if (roll) give(free, now, isExtra: false);
    if (extraCents > 0 && !extraDays.current.isAfter(now)) {
      give(extraCents.toDouble(), now, isExtra: true);
      extraDays.moveNext();
    }
  }
  return PayoffRun(
    finish: {for (final l in live) l.d.id: l.finish},
    paidCents: live.fold(0.0, (sum, l) => sum + l.paid).round(),
    firstExtra: firstExtra,
    firstExtraDate: firstExtraDate,
  );
}

/// Un pago que se repite y en cuál va.
class _Head {
  _Head(this.live, this.stream, this.dates);

  final _Live live;
  final PayStream stream;
  final Iterator<DateTime> dates;
  int index = 0;

  /// Todavía es un pago de su deuda (no dinero que ya quedó libre).
  bool get isOwn =>
      !live.done && (stream.own == null || index < stream.own!.length);
  int get cents => stream.own == null ? stream.cents : stream.own![index];

  void next() {
    index++;
    dates.moveNext();
  }
}

/// El plan con las deudas de `all`. `settledCents` es lo que se pagó a mano
/// en esta quincena en deudas que ya quedaron en cero: también es parte de lo
/// que se da de más.
PayoffPlan payoffPlan(
  Iterable<PayoffDebt> all, {
  required DateTime today,
  required Quincena quincena,
  required int extraCents,
  required PayoffOrder order,
  int settledCents = 0,
}) {
  final debts = [
    for (final d in all)
      if (d.mode != PayMode.full) d,
  ];
  int bySize(PayoffDebt a, PayoffDebt b) {
    final c = a.balanceCents.compareTo(b.balanceCents);
    return c != 0 ? c : a.id.compareTo(b.id);
  }

  debts.sort(
    order == PayoffOrder.smallest
        ? bySize
        : (a, b) {
            final c = b._rank.compareTo(a._rank);
            return c != 0 ? c : bySize(a, b);
          },
  );
  final given = debts.fold(settledCents, (sum, d) => sum + d.handPaidCents);
  return PayoffPlan(
    debts: debts,
    fullCards: [
      for (final d in all)
        if (d.mode == PayMode.full) d,
    ],
    current: simulatePayoff(
      debts,
      today: today,
      quincena: quincena,
      roll: false,
    ),
    plan: simulatePayoff(
      debts,
      today: today,
      quincena: quincena,
      extraCents: extraCents,
      nowExtraCents: math.max(0, extraCents - given),
    ),
    extraCents: extraCents,
    order: order,
  );
}

// ------------------------------------------------------------------- textos

/// "1 mes", "7 meses", "1 año", "2 años y 3 meses".
String monthsLabel(int months) {
  final years = months ~/ 12;
  final rest = months % 12;
  final y = years == 0 ? null : (years == 1 ? '1 año' : '$years años');
  final m = rest == 0 ? null : (rest == 1 ? '1 mes' : '$rest meses');
  return [?y, ?m].join(' y ');
}

String _names(Iterable<PayoffDebt> debts) {
  final names = [for (final d in debts) d.debt.name];
  if (names.length < 2) return names.join();
  return '${names.sublist(0, names.length - 1).join(', ')} y ${names.last}';
}

/// Lo que se gana con el plan contra seguir como hoy.
String payoffSummary(PayoffPlan p) {
  final unknown = p.unknown;
  if (p.plan.end == null) {
    if (unknown.isNotEmpty) {
      return 'Falta saber cuánto le pagas a ${_names(unknown)}.';
    }
    final stuck = [
      for (final d in p.debts)
        if (p.plan.finish[d.id] == null) d,
    ];
    return 'Con lo que pagas en ${_names(stuck)} no alcanza para sus '
        'intereses. Da un poco más cada quincena para que baje.';
  }
  if (p.current.end == null) {
    if (unknown.isEmpty) {
      return 'Como vas hoy no terminarías: tus pagos no alcanzan para los '
          'intereses.';
    }
    final many = unknown.length > 1;
    return p.extraCents == 0
        ? 'Supone que a ${_names(unknown)} no ${many ? 'les' : 'le'} das nada '
              'hasta terminar las demás.'
        : 'Sin dar de más, ${_names(unknown)} se '
              '${many ? 'quedarían' : 'quedaría'} igual.';
  }
  final months = p.monthsSooner;
  final saved = p.savedCents;
  final sooner = months > 0 ? '${monthsLabel(months)} antes que como vas' : '';
  final less = saved > 0
      ? '≈\u00A0${formatMoneyShort(saved)} menos de intereses'
      : '';
  if (sooner.isNotEmpty && less.isNotEmpty) return '$sooner y pagas $less.';
  if (sooner.isNotEmpty) return '$sooner.';
  if (less.isNotEmpty) return 'Pagas $less que como vas.';
  return p.extraCents == 0
      ? 'Es lo mismo que como vas hoy. Si das un poco más, terminas antes.'
      : 'Es casi lo mismo que como vas hoy: ya te falta poco.';
}

/// Una deuda del plan: "$500 al mes · termina en marzo 2027".
String payoffDebtText(PayoffPlan p, PayoffDebt d) {
  final finish = p.plan.finish[d.id];
  final pays = d.monthlyCents > 0
      ? '${formatMoneyShort((d.monthlyCents / 100).round() * 100)} al mes'
      : 'Toca para decir cuánto le pagas';
  if (finish == null) {
    return d.mode == PayMode.unknown ? pays : '$pays · así no termina';
  }
  return '$pays · termina en ${formatMonthYear(finish.year, finish.month)}';
}

/// Montos, pagos y estado de los ciclos de una tarjeta de crédito (CLAUDE.md
/// §5h). Funciones puras.
library;

import '../core/card_cycles.dart';
import '../core/dates.dart';
import '../data/models.dart';
import 'plans.dart';

enum CycleState {
  /// Hoy es su corte o todavía no llega.
  open,

  /// Ya cortó y debe algo.
  due,

  /// Ya cortó y está cubierto.
  paid,

  /// Llegó al siguiente corte sin pagarse: su pendiente pasó a ese corte.
  included,

  /// El primer ciclo sin monto real: no se sabe cuánto se debía.
  uncaptured,
}

/// Un ciclo con sus montos.
class CycleStatus {
  const CycleStatus({
    required this.cycle,
    required this.start,
    required this.estimate,
    required this.carried,
    required this.prepaid,
    required this.paidAfterCut,
    required this.pending,
    required this.state,
    this.lateFrom,
  });

  final CardCycle cycle;

  /// Primer día del ciclo (el siguiente al corte anterior).
  final DateTime start;

  /// Compras con la tarjeta en el ciclo + compras del ciclo sin registrar.
  final int estimate;

  /// Pendiente del ciclo anterior que se sumó a este (solo sin monto real).
  final int carried;

  /// Adelantos que cuentan: pagos hasta su corte (o sobrantes de antes). Con
  /// monto real no cuentan (BBVA ya los restó).
  final int prepaid;

  /// Pagos posteriores al corte que se le aplicaron.
  final int paidAfterCut;

  /// Lo que falta pagar (0 si está abierto, pagado, incluido o por capturar).
  final int pending;
  final CycleState state;

  /// Corte anterior que no se pagó a tiempo y llegó a este (generó
  /// intereses), o `null`.
  final CardCycle? lateFrom;

  DateTime get cutDate => cycle.cutDate;
  DateTime get dueDate => cycle.dueDate;
  bool get hasReal => cycle.realCents != null;

  /// Lo que tocaba pagar al cortar: el monto real o el estimado más lo
  /// arrastrado.
  int get statementCents => cycle.realCents ?? estimate + carried;
}

/// La tarjeta con sus ciclos.
class CardStatus {
  const CardStatus({
    required this.card,
    required this.cycles,
    required this.statement,
    required this.open,
    this.laterInstallments = 0,
  });

  final Debt card;

  /// Por fecha de corte.
  final List<CycleStatus> cycles;

  /// El último ciclo que ya cortó, o `null`.
  final CycleStatus? statement;

  /// El ciclo abierto hoy, o `null` si aún no hay ciclos.
  final CycleStatus? open;

  /// Mensualidades de compras a meses que caen después del ciclo abierto
  /// (§5p): se deben, pero aún no entran a ningún estado de cuenta.
  final int laterInstallments;

  /// Lo que se debe según los ciclos: pendiente del cortado + lo que va del
  /// abierto menos sus adelantos (negativo = a favor).
  int get owed =>
      (statement?.pending ?? 0) +
      (open == null ? 0 : open!.estimate - open!.prepaid);

  /// Todo lo que se debe de la tarjeta: [owed] más las mensualidades
  /// posteriores al ciclo abierto (Debes y Deudas, §5p).
  int get owedTotal => owed + laterInstallments;

  /// Hay que pagar el estado de cuenta.
  bool get paymentDue => statement?.state == CycleState.due;

  /// Días para pagar una compra de hoy (hasta la fecha límite del ciclo
  /// abierto), o `null` sin ciclos.
  int? daysToPayFrom(DateTime today) =>
      open == null ? null : daysBetween(today, open!.dueDate);
}

/// Corte al que entra una compra de `date`: el del ciclo guardado que la
/// contiene o, fuera de ellos, el que toca por el día de corte.
DateTime cardCutFor(Debt card, Iterable<CardCycle> cycles, DateTime date) =>
    cutForDate(date, card.cutDay ?? 1, cardCutsOf(card, cycles));

/// Los cortes guardados de la tarjeta, en orden.
List<DateTime> cardCutsOf(Debt card, Iterable<CardCycle> cycles) => [
  for (final c in cycles)
    if (c.debtId == card.id) c.cutDate,
]..sort();

typedef _Payment = ({DateTime date, DateTime createdAt, int cents});

CardStatus cardStatus({
  required Debt card,
  required Iterable<CardCycle> cycles,
  required Iterable<Txn> txns,
  required Iterable<DebtMove> moves,
  required DateTime today,
  Iterable<PlanSchedule> plans = const [],
}) {
  final rows = [
    for (final c in cycles)
      if (c.debtId == card.id) c,
  ]..sort((a, b) => a.cutDate.compareTo(b.cutDate));
  final n = rows.length;
  if (n == 0 || card.cutDay == null) {
    return CardStatus(
      card: card,
      cycles: const [],
      statement: null,
      open: null,
    );
  }
  final cutDay = card.cutDay!;
  final t = dateOnly(today);

  // Límites y estimado de cada ciclo.
  final starts = [
    for (var i = 0; i < n; i++)
      addDays(
        i == 0 ? previousCut(rows[0].cutDate, cutDay) : rows[i - 1].cutDate,
        1,
      ),
  ];
  bool inCycle(int i, DateTime d) =>
      !d.isBefore(starts[i]) && !d.isAfter(rows[i].cutDate);
  final estimate = List.filled(n, 0);
  for (final tx in txns) {
    if (tx.debtId != card.id || !tx.isExpense) continue;
    for (var i = 0; i < n; i++) {
      if (inCycle(i, tx.date)) {
        estimate[i] += tx.amountCents;
        break;
      }
    }
  }
  for (var i = 0; i < n; i++) {
    if (inCycle(i, card.openingDate)) estimate[i] += card.openingCents;
  }
  // Mensualidades de compras a meses que aún no se registran (§5p): las de
  // un ciclo guardado suman a su estimado; las posteriores, a lo que se debe.
  var later = 0;
  for (final ps in plans) {
    if (ps.plan.debtId != card.id || ps.plan.isStore) continue;
    for (var k = ps.paid; k < ps.dates.length; k++) {
      final d = ps.dates[k];
      final cents = ps.plan.installmentCents(k);
      if (d.isAfter(rows[n - 1].cutDate)) {
        later += cents;
        continue;
      }
      for (var i = 0; i < n; i++) {
        if (inCycle(i, d)) {
          estimate[i] += cents;
          break;
        }
      }
    }
  }

  // Pagos (los de hasta el primer corte ya están en su estado de cuenta).
  final payments =
      <_Payment>[
        for (final m in moves)
          if (m.debtId == card.id &&
              m.kind == DebtMoveKind.payment &&
              m.date.isAfter(rows[0].cutDate))
            (date: m.date, createdAt: m.createdAt, cents: -m.amountCents),
      ]..sort((a, b) {
        final c = a.date.compareTo(b.date);
        return c != 0 ? c : a.createdAt.compareTo(b.createdAt);
      });

  final pending = List.filled(n, 0);
  final prepaid = List.filled(n, 0);
  final paidAfter = List.filled(n, 0);
  final carried = List.filled(n, 0);
  final counted = List.filled(n, 0);
  final state = List<CycleState?>.filled(n, null);
  final lateFrom = List<int?>.filled(n, null);
  int? statement;
  var open = n;

  void pay(int cents, int openIndex) {
    var rest = cents;
    final s = statement;
    if (s != null && pending[s] > 0) {
      final use = rest < pending[s] ? rest : pending[s];
      pending[s] -= use;
      paidAfter[s] += use;
      rest -= use;
    }
    if (rest > 0 && openIndex < n) prepaid[openIndex] += rest;
  }

  void cut(int i) {
    final real = rows[i].realCents;
    final uncaptured = i == 0 && real == null;
    final s = statement;
    var carry = 0;
    if (s != null && pending[s] > 0) {
      // No se pagó antes de este corte: pasa a él (con intereses).
      lateFrom[i] = s;
      if (real == null) carry = pending[s];
      pending[s] = 0;
      state[s] = CycleState.included;
    }
    carried[i] = carry;
    if (uncaptured) {
      state[i] = CycleState.uncaptured;
    } else if (real != null) {
      // BBVA ya restó los pagos hasta el corte: los adelantos no cuentan.
      pending[i] = real;
    } else {
      final base = estimate[i] + carry;
      final credit = prepaid[i];
      if (credit >= base) {
        counted[i] = base;
        if (i + 1 < n) prepaid[i + 1] += credit - base;
      } else {
        counted[i] = credit;
        pending[i] = base - credit;
      }
    }
    statement = i;
  }

  var p = 0;
  for (var i = 0; i < n; i++) {
    while (p < payments.length && !payments[p].date.isAfter(rows[i].cutDate)) {
      pay(payments[p].cents, i);
      p++;
    }
    if (!rows[i].cutDate.isBefore(t)) {
      open = i;
      break;
    }
    cut(i);
  }
  while (p < payments.length) {
    pay(payments[p].cents, open);
    p++;
  }

  final list = [
    for (var i = 0; i < n; i++)
      CycleStatus(
        cycle: rows[i],
        start: starts[i],
        estimate: estimate[i],
        carried: carried[i],
        prepaid: i >= open ? prepaid[i] : counted[i],
        paidAfterCut: paidAfter[i],
        pending: i >= open ? 0 : pending[i],
        state: i >= open
            ? CycleState.open
            : state[i] ?? (pending[i] > 0 ? CycleState.due : CycleState.paid),
        lateFrom: lateFrom[i] == null ? null : rows[lateFrom[i]!],
      ),
  ];
  return CardStatus(
    card: card,
    cycles: list,
    statement: statement == null ? null : list[statement!],
    open: open < n ? list[open] : null,
    laterInstallments: later,
  );
}

/// Una compra de un ciclo para la lista de la pantalla Tarjeta: un gasto
/// ligado a la tarjeta (de contado o una mensualidad ya registrada) o una
/// mensualidad que aún no se registra.
typedef CardPurchase = ({
  DateTime date,
  int cents,
  int categoryId,
  String? label,
  Txn? txn,
  Installment? installment,
});

/// Compras de un ciclo, de la más reciente a la más antigua (§5p).
List<CardPurchase> cyclePurchases(
  CycleStatus cycle, {
  required Debt card,
  required Iterable<Txn> txns,
  Iterable<PlanSchedule> plans = const [],
}) {
  bool inside(DateTime d) =>
      !d.isBefore(cycle.start) && !d.isAfter(cycle.cutDate);
  final out = <CardPurchase>[
    for (final t in txns)
      if (t.debtId == card.id && t.isExpense && inside(t.date))
        (
          date: t.date,
          cents: t.amountCents,
          categoryId: t.categoryId,
          label: t.note,
          txn: t,
          installment: null,
        ),
    for (final i in upcomingInstallments(
      [
        for (final ps in plans)
          if (ps.plan.debtId == card.id && !ps.plan.isStore) ps,
      ],
      cycle.start,
      cycle.cutDate,
    ))
      (
        date: i.date,
        cents: i.cents,
        categoryId: i.schedule.plan.categoryId,
        label: installmentLabel(i),
        txn: null,
        installment: i,
      ),
  ];
  out.sort((a, b) {
    final c = b.date.compareTo(a.date);
    if (c != 0) return c;
    final ta = a.txn?.createdAt;
    final tb = b.txn?.createdAt;
    return ta == null || tb == null ? 0 : tb.compareTo(ta);
  });
  return out;
}

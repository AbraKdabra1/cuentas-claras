/// Calendario de pagos con proyección (CLAUDE.md §5ae): qué se cobra cada día
/// y cuánto quedaría hasta el siguiente cobro. Funciones puras.
library;

import '../core/dates.dart';
import '../core/periods.dart';
import '../data/models.dart';
import 'card_stats.dart';
import 'lendings.dart';
import 'period_stats.dart';
import 'plans.dart';
import 'stats.dart';

enum CalendarKind {
  /// Gasto o apartado fijo que se registra solo.
  fixed,

  /// Mensualidad o abono de una compra a meses.
  installment,

  /// Ingreso fijo que se registra solo.
  income,

  /// Cobro del sueldo: el próximo estimado o un día habitual posterior.
  payday,

  /// Fecha límite de una tarjeta. Informativo: esas compras ya se contaron.
  cardDue,

  /// Corte de una tarjeta. Informativo.
  cardCut,

  /// Alguien quedó de pagarle (§5af). No se suma: puede no pagar.
  lendingDue,
}

/// Algo que pasa un día del calendario.
class CalendarItem {
  const CalendarItem({
    required this.date,
    required this.kind,
    required this.name,
    this.cents,
    this.payment,
    this.first = false,
    this.installment,
    this.cardId,
    this.lendingId,
    this.dueDate,
  });

  final DateTime date;
  final CalendarKind kind;
  final String name;

  /// Monto (positivo), o `null` si no se sabe o no aplica (un corte).
  final int? cents;

  /// El pago, si es de un fijo.
  final UpcomingPayment? payment;

  /// Es el pago más próximo de ese fijo: se puede marcar como pagado.
  final bool first;
  final Installment? installment;

  /// La tarjeta, si es de una.
  final int? cardId;

  /// Quién quedó de pagarle.
  final int? lendingId;

  /// La fecha límite de verdad, si ya pasó sin pagarse (sale en hoy).
  final DateTime? dueDate;

  /// Dinero que sale ese día y baja lo que queda.
  int get out => kind == CalendarKind.fixed || kind == CalendarKind.installment
      ? cents ?? 0
      : 0;

  /// Dinero que entra solo ese día y lo sube.
  int get into => kind == CalendarKind.income ? cents ?? 0 : 0;
}

/// Lo que pasa cada día y lo que quedaría.
class PaymentCalendar {
  PaymentCalendar({
    required this.today,
    required Iterable<CalendarItem> items,
    this.start,
    this.nextPayday,
  }) {
    for (final i in items) {
      (_byDay[i.date] ??= []).add(i);
    }
    final last = projectedUntil;
    final base = start;
    if (last == null || base == null) return;
    var left = base;
    for (var d = today; !d.isAfter(last); d = addDays(d, 1)) {
      for (final i in itemsOn(d)) {
        left += i.into - i.out;
      }
      _left[d] = left;
    }
  }

  final DateTime today;

  /// Lo que queda hoy sin contar lo que falta por pagar; `null` sin periodos.
  final int? start;

  /// Próximo cobro estimado; `null` sin periodos.
  final DateTime? nextPayday;

  final Map<DateTime, List<CalendarItem>> _byDay = {};
  final Map<DateTime, int> _left = {};

  /// Último día con proyección: el anterior al próximo cobro (hoy, si el
  /// cobro ya debió llegar).
  DateTime? get projectedUntil {
    final next = nextPayday;
    return next == null ? null : maxDate(today, addDays(next, -1));
  }

  List<CalendarItem> itemsOn(DateTime day) => _byDay[day] ?? const [];

  /// Lo que quedaría al terminar ese día; `null` fuera de la proyección.
  int? leftOn(DateTime day) => _left[day];

  /// Con cuánto llega al próximo cobro.
  int? get atPayday => projectedUntil == null ? null : _left[projectedUntil];

  /// El primer día en que faltaría dinero, si lo hay.
  DateTime? get firstShortDay {
    for (final MapEntry(key: day, value: cents) in _left.entries) {
      if (cents < 0) return day;
    }
    return null;
  }

  /// Lo que se paga ese día (sin tarjetas: ya se contaron).
  int outOn(DateTime day) => itemsOn(day).fold(0, (sum, i) => sum + i.out);

  /// Lo que falta por pagar en un mes.
  int outInMonth(int year, int month) => _byDay.entries.fold(
    0,
    (sum, e) => e.key.year == year && e.key.month == month
        ? sum + e.value.fold(0, (s, i) => s + i.out)
        : sum,
  );
}

/// Arma el calendario de mañana a `to` (lo de hoy ya se registró al abrir la
/// app; de hoy solo salen las tarjetas). `installments` son las mensualidades
/// y abonos de ese rango; `paydayCents`, lo que se espera cobrar.
PaymentCalendar paymentCalendar({
  required DateTime today,
  required DateTime to,
  required Iterable<Recurring> recurring,
  required Iterable<Installment> installments,
  PeriodSummary? summary,
  Iterable<CardStatus> cards = const [],
  Iterable<LendingStatus> lendings = const [],
  int? paydayCents,
}) {
  final tomorrow = addDays(today, 1);
  final next = summary?.nextPayday;
  final items = <CalendarItem>[];
  final seen = <int?>{};
  for (final p in upcomingPayments(recurring, tomorrow, to)) {
    final r = p.recurring;
    switch (r.kind) {
      case TxnKind.expense || TxnKind.saving || TxnKind.withdrawal:
        items.add(
          CalendarItem(
            date: p.date,
            kind: CalendarKind.fixed,
            name: r.name,
            cents: r.amountCents,
            payment: p,
            first: seen.add(r.id),
          ),
        );
      case TxnKind.income when !r.manual:
        items.add(
          CalendarItem(
            date: p.date,
            kind: CalendarKind.income,
            name: r.name,
            cents: r.amountCents,
            payment: p,
          ),
        );
      case TxnKind.income:
        // Los días habituales de cobro después del estimado, sin repetirlo.
        if (next != null && !p.date.isAfter(addDays(next, kEarlyPaydayDays))) {
          continue;
        }
        items.add(
          CalendarItem(
            date: p.date,
            kind: CalendarKind.payday,
            name: r.name,
            cents: r.amountCents,
            payment: p,
          ),
        );
    }
  }
  for (final i in installments) {
    items.add(
      CalendarItem(
        date: i.date,
        kind: CalendarKind.installment,
        name: installmentLabel(i),
        cents: i.cents,
        installment: i,
      ),
    );
  }
  if (next != null && next.isAfter(today) && !next.isAfter(to)) {
    items.add(
      CalendarItem(
        date: next,
        kind: CalendarKind.payday,
        name: 'Próximo cobro',
        cents: paydayCents,
      ),
    );
  }
  for (final c in cards) {
    final id = c.card.id;
    final st = c.statement;
    if (st != null && c.paymentDue) {
      final late = st.dueDate.isBefore(today);
      items.add(
        CalendarItem(
          date: late ? today : st.dueDate,
          kind: CalendarKind.cardDue,
          name: c.card.name,
          cents: st.pending,
          cardId: id,
          dueDate: late ? st.dueDate : null,
        ),
      );
    }
    final open = c.open;
    if (open == null) continue;
    items.add(
      CalendarItem(
        date: open.cutDate,
        kind: CalendarKind.cardCut,
        name: c.card.name,
        cardId: id,
      ),
    );
    final soFar = open.estimate - open.prepaid;
    if (soFar > 0) {
      items.add(
        CalendarItem(
          date: open.dueDate,
          kind: CalendarKind.cardDue,
          name: c.card.name,
          cents: soFar,
          cardId: id,
        ),
      );
    }
  }
  for (final l in lendings) {
    final due = l.lending.dueDate;
    if (due == null || l.settled || due.isBefore(today)) continue;
    items.add(
      CalendarItem(
        date: due,
        kind: CalendarKind.lendingDue,
        name: l.lending.name,
        cents: l.owedCents,
        lendingId: l.lending.id,
      ),
    );
  }
  // En un día, primero lo que entra, luego lo que se paga y al final lo que
  // solo informa.
  int order(CalendarItem i) => switch (i.kind) {
    CalendarKind.payday => 0,
    CalendarKind.income => 1,
    CalendarKind.fixed => 2,
    CalendarKind.installment => 3,
    CalendarKind.cardDue => 4,
    CalendarKind.cardCut => 5,
    CalendarKind.lendingDue => 6,
  };
  items.sort((a, b) {
    final c = a.date.compareTo(b.date);
    if (c != 0) return c;
    final k = order(a).compareTo(order(b));
    return k != 0 ? k : a.name.compareTo(b.name);
  });
  return PaymentCalendar(
    today: today,
    items: [
      for (final i in items)
        if (!i.date.isAfter(to)) i,
    ],
    start: summary?.remaining,
    nextPayday: next,
  );
}

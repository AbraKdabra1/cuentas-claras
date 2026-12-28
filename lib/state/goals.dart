/// Metas de ahorro con nombre y fecha (CLAUDE.md §5aa). Funciones puras.
library;

import '../core/dates.dart';
import '../core/money.dart';
import '../core/periods.dart';
import '../core/quincena.dart';
import '../core/recurrence.dart';
import '../data/models.dart';

/// Cómo va una meta.
class GoalStatus {
  const GoalStatus({
    required this.goal,
    required this.savedCents,
    required this.quincenasLeft,
    required this.neededCents,
    required this.fixedCents,
    required this.overdue,
  });

  final Goal goal;

  /// Lo que ya se tenía más lo apartado para ella menos lo retirado.
  final int savedCents;

  /// Quincenas para apartar hasta la fecha: la actual cuenta si aún no se ha
  /// apartado nada en ella. 0 sin fecha.
  final int quincenasLeft;

  /// Lo que hace falta apartar a mano cada quincena; `null` sin fecha, si ya
  /// pasó, si ya se juntó o si con los apartados fijos alcanza.
  final int? neededCents;

  /// Lo que sus apartados fijos van a sumar de mañana a la fecha.
  final int fixedCents;

  /// La fecha ya pasó y falta dinero.
  final bool overdue;

  int get remainingCents {
    final left = goal.targetCents - savedCents;
    return left > 0 ? left : 0;
  }

  bool get reached => savedCents >= goal.targetCents;

  /// 0..1
  double get ratio => (savedCents / goal.targetCents).clamp(0, 1).toDouble();

  /// Sin llegar a 100 antes de tiempo.
  int get percent => (savedCents * 100 ~/ goal.targetCents).clamp(0, 100);

  /// [neededCents] en pesos cerrados.
  int? get suggestedCents => switch (neededCents) {
    final needed? => roundUpToPeso(needed),
    null => null,
  };
}

int roundUpToPeso(int cents) => (cents + 99) ~/ 100 * 100;

/// Los días en que toca apartar son los de las quincenas (§5d).
GoalStatus goalStatus(
  Goal g, {
  required Iterable<Txn> txns,
  required Iterable<Recurring> recurring,
  required DateTime today,
  int payDay = kDefaultPayDay,
}) {
  final current = Quincena.of(today, payDay: payDay);
  var saved = g.openingCents;
  var alreadyThisQuincena = false;
  if (g.id != null) {
    for (final t in txns) {
      if (t.goalId != g.id) continue;
      if (t.kind == TxnKind.saving) {
        saved += t.amountCents;
        if (current.contains(t.date)) alreadyThisQuincena = true;
      } else if (t.kind == TxnKind.withdrawal) {
        saved -= t.amountCents;
      }
    }
  }
  final date = g.targetDate;
  // Lo de hoy ya se registró; se cuentan los pagos que de verdad faltan, no
  // "su parte por quincena": un fijo puede empezar después o terminar antes.
  var fixed = 0;
  if (g.id != null && date != null) {
    for (final r in recurring) {
      if (r.goalId != g.id || !r.active || r.kind != TxnKind.saving) continue;
      final done = r.generatedUntil;
      final from = done != null && done.isAfter(today) ? done : today;
      fixed +=
          r.amountCents *
          occurrencesBetween(
            r.frequency,
            r.day,
            r.startDate,
            r.endDate,
            addDays(from, 1),
            date,
          ).length;
    }
  }

  final missing = g.targetCents - saved;
  final overdue = date != null && missing > 0 && date.isBefore(today);
  var left = 0;
  if (date != null && !date.isBefore(today)) {
    left = alreadyThisQuincena ? 0 : 1;
    for (var q = current.next; !q.start.isAfter(date); q = q.next) {
      left++;
    }
    // Si ya apartó y no hay otra quincena antes de la fecha, queda esta.
    if (left == 0) left = 1;
  }
  final byHand = missing - fixed;
  return GoalStatus(
    goal: g,
    savedCents: saved,
    quincenasLeft: left,
    neededCents: left == 0 || byHand <= 0 ? null : (byHand + left - 1) ~/ left,
    fixedCents: fixed,
    overdue: overdue,
  );
}

/// Qué toca hacer, en una frase.
String goalAdvice(GoalStatus s, DateTime today) {
  if (s.goal.closed) return 'Terminada.';
  if (s.reached) return '¡Ya lo juntaste!';
  final left = formatMoneyShort(s.remainingCents);
  final date = s.goal.targetDate;
  if (date == null) return 'Te faltan $left.';
  if (s.overdue) return 'La fecha ya pasó: te faltan $left.';
  final by = formatDayMonthShort(date, today);
  final more = s.suggestedCents;
  if (more == null) {
    return 'Vas bien: con tu apartado fijo lo tendrás el $by.';
  }
  if (s.fixedCents > 0) {
    return 'Además de tu apartado fijo, aparta ${formatMoneyShort(more)} por '
        'quincena para tenerlo el $by.';
  }
  if (s.quincenasLeft == 1) return 'Te faltan $left para el $by.';
  return 'Aparta ${formatMoneyShort(more)} por quincena para tenerlo el $by.';
}

/// Primer pago de un apartado fijo quincenal: el siguiente día de quincena
/// cuyo día da la misma regla (el 28 de febrero daría 13 y 28).
DateTime nextQuincenaStart(DateTime today, int payDay) {
  int rule(int day) {
    final a = day > 15 ? day - 15 : day;
    return a >= 15 ? 15 : a;
  }

  var q = Quincena.of(today, payDay: payDay).next;
  while (rule(q.start.day) != rule(payDay)) {
    q = q.next;
  }
  return q.start;
}

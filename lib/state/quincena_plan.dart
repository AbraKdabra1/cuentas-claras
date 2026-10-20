/// Cálculos de la vista Quincena (CLAUDE.md §5d). Funciones puras.
library;

import '../core/dates.dart';
import '../core/quincena.dart';
import '../core/recurrence.dart';
import '../data/models.dart';
import 'stats.dart';

/// Día de pago de las quincenas: el del ingreso fijo quincenal activo de
/// mayor monto (`source`), o 15 y último si no hay.
({int payDay, Recurring? source}) quincenaPayDay(
  Iterable<Recurring> recurring,
) {
  Recurring? best;
  for (final r in recurring) {
    if (r.kind != TxnKind.income ||
        r.frequency != Frequency.biweekly ||
        !r.active) {
      continue;
    }
    if (best == null || r.amountCents > best.amountCents) best = r;
  }
  return (payDay: best?.day ?? kDefaultPayDay, source: best);
}

/// Avance hacia el próximo pago de un fijo mensual o mayor.
typedef PaymentProgress = ({
  /// Fecha del pago.
  DateTime due,

  /// Lo palomeado para este pago.
  int saved,

  /// Monto del pago.
  int target,

  /// Parte por quincena que haría falta para llegar, si es mayor que la
  /// normal; `null` si con la normal alcanza o si el pago ya pasó.
  int? catchUp,

  /// Quincenas por palomear hasta el pago (la vista cuenta si no está
  /// palomeada).
  int quincenasLeft,
});

/// Un gasto fijo o apartado fijo en la quincena.
class QuincenaItem {
  const QuincenaItem({
    required this.recurring,
    required this.share,
    required this.due,
    this.mark,
    this.progress,
  });

  final Recurring recurring;

  /// Lo que toca apartar en la quincena ([perQuincena]).
  final int share;

  /// Próximo pago desde el inicio de la quincena.
  final DateTime due;

  /// La palomita, si ya se apartó.
  final SetAside? mark;

  /// Solo para mensual o mayor.
  final PaymentProgress? progress;

  bool get done => mark != null;
}

/// Resumen de una quincena.
class QuincenaPlan {
  const QuincenaPlan({
    required this.quincena,
    required this.items,
    required this.income,
    required this.spentOutsideFixed,
  });

  final Quincena quincena;

  /// Gastos fijos y apartados fijos, cada grupo por próximo pago.
  final List<QuincenaItem> items;

  /// Ingresos registrados en la quincena más ingresos fijos por registrar.
  final int income;

  /// Gastos de la quincena que no generó un fijo (variables, únicos…).
  final int spentOutsideFixed;

  /// Lo que hay que apartar para los fijos.
  int get needed => items.fold(0, (sum, i) => sum + i.share);

  /// Lo que ya se palomeó.
  int get setAside =>
      items.fold(0, (sum, i) => sum + (i.mark?.amountCents ?? 0));

  int get pendingCount => items.where((i) => !i.done).length;

  /// Lo que entra menos lo que hay que apartar para fijos.
  int get forVariables => income - needed;

  /// Lo que queda para variables después de lo ya gastado fuera de los fijos.
  int get left => forVariables - spentOutsideFixed;
}

/// "Hoy puedes gastar" (CLAUDE.md §5e).
typedef DailyAllowance = ({
  /// Lo que toca por día, en pesos cerrados hacia abajo (centavos). Puede ser
  /// negativo si lo de variables ya se acabó.
  int perDay,

  /// Gastado hoy fuera de los fijos.
  int spentToday,

  /// Días que faltan de la quincena, contando hoy.
  int daysLeft,
});

/// Reparte lo que queda para variables entre los días que faltan de la
/// quincena. `null` si `today` no está en la quincena o no entra nada en ella.
DailyAllowance? dailyAllowance(
  QuincenaPlan plan,
  Iterable<Txn> txns,
  DateTime today,
) {
  final q = plan.quincena;
  if (!q.contains(today) || plan.income <= 0) return null;
  var before = 0;
  var spentToday = 0;
  for (final t in txns) {
    if (t.kind != TxnKind.expense || t.recurringId != null) continue;
    if (!q.contains(t.date) || t.date.isAfter(today)) continue;
    if (t.date == today) {
      spentToday += t.amountCents;
    } else {
      before += t.amountCents;
    }
  }
  final daysLeft = daysBetween(today, q.end) + 1;
  final raw = (plan.forVariables - before) ~/ daysLeft;
  // A pesos cerrados: hacia abajo también para negativos.
  final perDay = (raw / 100).floor() * 100;
  return (perDay: perDay, spentToday: spentToday, daysLeft: daysLeft);
}

/// Fin del ciclo que cuenta para la quincena: un fijo entra si su próximo
/// pago cae a más tardar aquí (CLAUDE.md §5d).
DateTime _cycleLimit(Recurring r, Quincena q) {
  final step = r.frequency.monthStep;
  if (step != null) {
    return DateTime.utc(q.start.year, q.start.month + step, q.start.day);
  }
  return addDays(q.end, r.frequency == Frequency.weekly ? 7 : 16);
}

/// Pago anterior a `due`, o `null` si `due` es el primero.
DateTime? _previousPayment(Recurring r, DateTime due) {
  final list = occurrencesBetween(
    r.frequency,
    r.day,
    r.startDate,
    r.endDate,
    addDays(due, -400),
    addDays(due, -1),
  );
  return list.isEmpty ? null : list.last;
}

PaymentProgress _progress(
  Recurring r,
  Quincena q,
  DateTime due,
  int share,
  Map<String, SetAside> marksOfR,
  DateTime today,
) {
  final prev = _previousPayment(r, due);
  var saved = 0;
  for (final m in marksOfR.values) {
    final start = Quincena.fromKey(m.quincena, payDay: q.payDay)?.start;
    if (start == null || start.isAfter(due)) continue;
    if (prev != null && !start.isAfter(prev)) continue;
    saved += m.amountCents;
  }
  // Quincenas que quedan hasta el pago; la vista cuenta si no está palomeada.
  var left = marksOfR.containsKey(q.key) ? 0 : 1;
  for (var x = q.next; !x.start.isAfter(due); x = x.next) {
    left++;
  }
  final missing = r.amountCents - saved;
  int? catchUp;
  if (missing > 0 && left > 0 && !due.isBefore(today)) {
    final per = (missing + left - 1) ~/ left;
    if (per > share) catchUp = per;
  }
  return (
    due: due,
    saved: saved,
    target: r.amountCents,
    catchUp: catchUp,
    quincenasLeft: left,
  );
}

QuincenaPlan quincenaPlan(
  Quincena q, {
  required Iterable<Recurring> recurring,
  required Iterable<Txn> txns,
  required Iterable<SetAside> setAsides,
  required DateTime today,
}) {
  final marks = <int, Map<String, SetAside>>{};
  for (final s in setAsides) {
    (marks[s.recurringId] ??= {})[s.quincena] = s;
  }

  final items = <QuincenaItem>[];
  for (final r in recurring) {
    if (r.kind != TxnKind.expense && r.kind != TxnKind.saving) continue;
    if (!r.active) continue;
    final due = r.nextFrom(q.start);
    if (due == null || due.isAfter(_cycleLimit(r, q))) continue;
    final share = perQuincena(r.amountCents, r.frequency);
    final marksOfR = marks[r.id] ?? const <String, SetAside>{};
    items.add(
      QuincenaItem(
        recurring: r,
        share: share,
        due: due,
        mark: marksOfR[q.key],
        progress: r.frequency.monthStep == null
            ? null
            : _progress(r, q, due, share, marksOfR, today),
      ),
    );
  }
  items.sort((a, b) {
    final k = a.recurring.kind.index.compareTo(b.recurring.kind.index);
    if (k != 0) return k;
    final c = a.due.compareTo(b.due);
    if (c != 0) return c;
    return a.recurring.name.toLowerCase().compareTo(
      b.recurring.name.toLowerCase(),
    );
  });

  var income = 0;
  var spent = 0;
  for (final t in txns) {
    if (!q.contains(t.date)) continue;
    if (t.kind == TxnKind.income) income += t.amountCents;
    if (t.kind == TxnKind.expense && t.recurringId == null) {
      spent += t.amountCents;
    }
  }
  for (final p in upcomingPayments(recurring, q.start, q.end)) {
    if (p.recurring.kind == TxnKind.income) income += p.recurring.amountCents;
  }

  return QuincenaPlan(
    quincena: q,
    items: items,
    income: income,
    spentOutsideFixed: spent,
  );
}

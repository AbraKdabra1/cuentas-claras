/// Me deben (CLAUDE.md §5af): lo que prestó, lo que le han pagado y cuánto
/// falta. Funciones puras.
library;

import '../data/models.dart';

/// Cómo va lo que le debe alguien.
class LendingStatus {
  const LendingStatus({
    required this.lending,
    required this.moves,
    required this.lentCents,
    required this.paidCents,
    required this.forgivenCents,
  });

  final Lending lending;

  /// Del más reciente al más antiguo.
  final List<LendingMove> moves;

  /// Todo lo prestado, con lo que ya le debía al anotarlo.
  final int lentCents;
  final int paidCents;

  /// Lo que dio por perdido.
  final int forgivenCents;

  /// Lo que falta. Nunca negativo (pudo borrar un préstamo ya pagado).
  int get owedCents {
    final left = lentCents - paidCents - forgivenCents;
    return left > 0 ? left : 0;
  }

  bool get settled => owedCents == 0;

  /// Quedó de pagar un día que ya pasó.
  bool overdueOn(DateTime today) {
    final due = lending.dueDate;
    return !settled && due != null && due.isBefore(today);
  }

  /// Parte ya pagada; `null` si no hay nada prestado.
  double? get paidRatio =>
      lentCents <= 0 ? null : (paidCents / lentCents).clamp(0, 1).toDouble();
}

LendingStatus lendingStatus(Lending l, Iterable<LendingMove> all) {
  var lent = l.openingCents;
  var paid = 0;
  var forgiven = 0;
  final moves = [
    for (final m in all)
      if (m.lendingId == l.id) m,
  ];
  for (final m in moves) {
    switch (m.kind) {
      case LendingMoveKind.lend:
        lent += m.amountCents;
      case LendingMoveKind.collect:
        paid -= m.amountCents;
      case LendingMoveKind.forgive:
        forgiven -= m.amountCents;
    }
  }
  return LendingStatus(
    lending: l,
    moves: moves,
    lentCents: lent,
    paidCents: paid,
    forgivenCents: forgiven,
  );
}

/// Primero el que quedó de pagar antes; los que no tienen fecha, al final y
/// de mayor a menor.
int compareLendings(LendingStatus a, LendingStatus b) {
  final da = a.lending.dueDate;
  final db = b.lending.dueDate;
  if (da != null && db != null && da != db) return da.compareTo(db);
  if ((da == null) != (db == null)) return da == null ? 1 : -1;
  return b.owedCents.compareTo(a.owedCents);
}

/// Lo que estos movimientos bajan lo libre para gastar: lo prestado menos lo
/// que le pagaron. No cuenta lo que salió o entró de una cuenta de ahorro
/// (ese dinero no era para gastar) ni lo que dio por perdido (ya se había
/// restado al prestarlo).
int lentOut(Iterable<LendingMove> moves, Set<int> savingAccounts) {
  var cents = 0;
  for (final m in moves) {
    if (m.kind == LendingMoveKind.forgive) continue;
    if (savingAccounts.contains(m.accountId)) continue;
    cents += m.amountCents;
  }
  return cents;
}

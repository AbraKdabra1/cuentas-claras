import '../data/models.dart';

/// Cuentas (CLAUDE.md §5o): saldos, transferencias y rendimiento. Todo puro.

/// Una línea del historial de una cuenta, con su efecto en el saldo.
typedef AccountEntry = ({
  DateTime date,
  int cents,
  Txn? txn,
  AccountMove? move,
  DebtMove? debtMove,
  LendingMove? lendingMove,
});

/// Una cuenta con su saldo y, si es de ahorro con GAT, cuánto ganaría al mes.
typedef AccountStatus = ({
  Account account,
  int balanceCents,
  int? monthlyYieldCents,
  List<AccountEntry> history,
});

/// Efecto de un movimiento en la cuenta `id`: un ingreso entra, un gasto
/// sale; un apartado o un retiro sale de su cuenta de origen y entra a la de
/// destino. 0 si no la toca.
int txnEffectOn(Txn t, int id) {
  var cents = 0;
  switch (t.kind) {
    case TxnKind.income:
      if (t.accountId == id) cents += t.amountCents;
    case TxnKind.expense:
      if (t.accountId == id) cents -= t.amountCents;
    case TxnKind.saving || TxnKind.withdrawal:
      if (t.accountId == id) cents -= t.amountCents;
      if (t.toAccountId == id) cents += t.amountCents;
  }
  return cents;
}

/// ¿El movimiento toca la cuenta `id`?
bool txnTouches(Txn t, int id) => t.accountId == id || t.toAccountId == id;

/// Rendimiento estimado al mes: saldo × GAT ÷ 12, redondeado al peso.
int estimatedMonthlyYield(int balanceCents, int gatBp) {
  if (balanceCents <= 0 || gatBp <= 0) return 0;
  final cents = balanceCents * gatBp / 10000 / 12;
  return (cents / 100).round() * 100;
}

/// Saldo e historial de una cuenta: su saldo inicial más todo lo fechado
/// desde ese día (lo anterior ya está en el saldo inicial).
AccountStatus accountStatus(
  Account a, {
  required Iterable<Txn> txns,
  required Iterable<AccountMove> moves,
  required Iterable<DebtMove> debtMoves,
  Iterable<LendingMove> lendingMoves = const [],
}) {
  final id = a.id!;
  bool counts(DateTime d) => !d.isBefore(a.openingDate);
  final history = <AccountEntry>[
    for (final t in txns)
      if (txnTouches(t, id) && counts(t.date))
        (
          date: t.date,
          cents: txnEffectOn(t, id),
          txn: t,
          move: null,
          debtMove: null,
          lendingMove: null,
        ),
    for (final m in moves)
      if (m.accountId == id && counts(m.date))
        (
          date: m.date,
          cents: m.amountCents,
          txn: null,
          move: m,
          debtMove: null,
          lendingMove: null,
        ),
    for (final m in debtMoves)
      if (m.accountId == id && counts(m.date))
        (
          date: m.date,
          cents: m.amountCents,
          txn: null,
          move: null,
          debtMove: m,
          lendingMove: null,
        ),
    // Lo que prestó y lo que le pagaron (§5af).
    for (final m in lendingMoves)
      if (m.accountId == id && counts(m.date))
        (
          date: m.date,
          cents: m.cashCents,
          txn: null,
          move: null,
          debtMove: null,
          lendingMove: m,
        ),
  ]..sort((x, y) => y.date.compareTo(x.date));
  final balance = history.fold(a.openingCents, (sum, e) => sum + e.cents);
  final gat = a.gatBp;
  return (
    account: a,
    balanceCents: balance,
    monthlyYieldCents: a.type.isSaving && gat != null && gat > 0
        ? estimatedMonthlyYield(balance, gat)
        : null,
    history: history,
  );
}

/// Cómo se guarda una transferencia según los tipos de las cuentas.
enum TransferKind {
  /// De una para gastar a una de ahorro: apartado (baja lo libre).
  saving,

  /// De una de ahorro a una para gastar: retiro (vuelve a lo libre).
  withdrawal,

  /// Entre dos del mismo tipo: no cambia lo libre.
  neutral,
}

TransferKind transferKind(Account from, Account to) {
  if (!from.type.isSaving && to.type.isSaving) return TransferKind.saving;
  if (from.type.isSaving && !to.type.isSaving) return TransferKind.withdrawal;
  return TransferKind.neutral;
}

/// Lo que dice la hoja de transferir antes de guardar.
String transferKindText(TransferKind kind) => switch (kind) {
  TransferKind.saving =>
    'Cuenta como apartado: baja lo libre para gastar y suma a tu ahorro.',
  TransferKind.withdrawal =>
    'Cuenta como retiro de ahorro: vuelve a lo libre para gastar.',
  TransferKind.neutral =>
    'Solo mueve dinero entre tus cuentas: no cambia lo libre.',
};

/// Lo apartado que no está en ninguna cuenta: apartados sin destino menos
/// retiros sin origen, menos lo que ya se pasó a una cuenta. Nunca negativo.
int unassignedSaved(Iterable<Txn> txns, {int absorbedCents = 0}) {
  var cents = 0;
  for (final t in txns) {
    if (t.kind == TxnKind.saving && t.toAccountId == null) {
      cents += t.amountCents;
    } else if (t.kind == TxnKind.withdrawal && t.accountId == null) {
      cents -= t.amountCents;
    }
  }
  final left = cents - absorbedCents;
  return left > 0 ? left : 0;
}

/// "GAT 10.5 %" a partir de centésimas de punto.
String formatGat(int bp) {
  final whole = bp ~/ 100;
  final frac = bp % 100;
  if (frac == 0) return 'GAT $whole %';
  final decimals = frac % 10 == 0 ? '${frac ~/ 10}' : frac.toString().padLeft(2, '0');
  return 'GAT $whole.$decimals %';
}

/// Lee un GAT escrito ("10.5", "10,5 %") en centésimas de punto. `null` si
/// no se entiende o está fuera de 0–100.
int? parseGat(String text) {
  final clean = text.replaceAll('%', '').replaceAll(',', '.').trim();
  if (clean.isEmpty) return null;
  final value = double.tryParse(clean);
  if (value == null || value < 0 || value > 100) return null;
  return (value * 100).round();
}

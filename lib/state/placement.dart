/// Separar el dinero (CLAUDE.md §5ai): cuánto de los pagos de la quincena se
/// queda en la cuenta donde cobra, cuánto va a otra y cuánto en efectivo.
/// Funciones puras.
library;

import '../core/money.dart';
import '../core/quincena.dart';
import '../data/models.dart';
import 'card_stats.dart';
import 'plans.dart';
import 'quincena_plan.dart';

/// Un pago para el que hay que separar dinero en la quincena.
class PlacedItem {
  /// La parte de un gasto o apartado fijo (la misma de Fijos, §5d). Con
  /// `card`, se carga a esa tarjeta: el dinero se guarda para pagarla.
  PlacedItem.fixed(QuincenaItem item, {this.card})
    : fixed = item,
      name = item.recurring.name,
      due = item.due,
      share = item.share,
      statement = null,
      plan = null,
      count = 1,
      already = 0,
      mark = null;

  /// El estado de cuenta de una tarjeta, sin lo que ya se había apartado con
  /// las palomitas de los fijos que trae (`already`).
  PlacedItem.card(
    Debt this.card,
    CycleStatus this.statement, {
    required this.share,
    required this.already,
    this.mark,
  }) : fixed = null,
       plan = null,
       count = 1,
       name = card.name,
       due = statement.dueDate;

  /// Los abonos de una compra con crédito de tienda que caen en la quincena.
  PlacedItem.plan(
    PlanSchedule this.plan, {
    required this.due,
    required this.share,
    required this.count,
    this.mark,
  }) : fixed = null,
       card = null,
       statement = null,
       already = 0,
       name = plan.plan.name;

  final String name;

  /// Cuándo se cobra o hasta cuándo se puede pagar.
  final DateTime due;

  /// Lo que toca separar en la quincena.
  final int share;

  final QuincenaItem? fixed;
  final Debt? card;
  final CycleStatus? statement;
  final PlanSchedule? plan;

  /// Cuántos abonos son.
  final int count;
  final int already;

  /// La palomita de un estado de cuenta o de unos abonos.
  final PaymentMark? mark;

  /// Lo que se separa: lo que anotó, si apartó otro monto de un fijo.
  int get amount => fixed?.mark?.amountCents ?? share;

  /// Lo que falta separar. Si un estado de cuenta subió después de
  /// palomearlo, la diferencia.
  int get pending {
    final item = fixed;
    if (item != null) return item.done ? 0 : share;
    final left = share - (mark?.amountCents ?? 0);
    return left > 0 ? left : 0;
  }

  bool get done => pending == 0;

  /// Se puede palomear: no si ya estaba todo apartado con los fijos.
  bool get canMark => fixed != null || share > 0;
}

/// Lo que va en un lugar: una cuenta suya.
class PlaceGroup {
  const PlaceGroup({
    required this.account,
    required this.home,
    required this.items,
  });

  /// La cuenta, o `null` si no hay ninguna de ese tipo.
  final Account? account;

  /// Es donde le pagan: el dinero se queda ahí.
  final bool home;
  final List<PlacedItem> items;

  int get total => items.fold(0, (sum, i) => sum + i.amount);
  int get pending => items.fold(0, (sum, i) => sum + i.pending);
  bool get done => pending == 0;

  /// Solo trae apartados de ahorro (esos se pasan solos en su fecha).
  bool get onlySavings =>
      items.every((i) => i.fixed?.recurring.kind == TxnKind.saving);
}

/// Cómo se reparte la quincena.
class Placement {
  const Placement({required this.quincena, required this.groups});

  final Quincena quincena;

  /// Primero donde le pagan, luego las demás para gastar y al final las de
  /// ahorro.
  final List<PlaceGroup> groups;

  int get total => groups.fold(0, (sum, g) => sum + g.total);
  int get pending => groups.fold(0, (sum, g) => sum + g.pending);
  int get separated => total - pending;
  bool get isEmpty => groups.isEmpty;
}

/// Lo que ya se había apartado, con las palomitas de la quincena, para los
/// fijos que se cargaron a la tarjeta en el ciclo `c`. Ese dinero ya está
/// guardado: no se vuelve a pedir con el estado de cuenta.
int alreadySetAside(
  Debt card,
  CycleStatus c, {
  required Iterable<Txn> txns,
  required Iterable<Recurring> recurring,
  required Iterable<SetAside> setAsides,
  required int payDay,
}) {
  final byId = {for (final r in recurring) r.id: r};
  final marks = marksByRecurring(setAsides);
  var sum = 0;
  for (final t in txns) {
    if (t.debtId != card.id || !t.isExpense || t.recurringId == null) continue;
    if (t.date.isBefore(c.start) || t.date.isAfter(c.cutDate)) continue;
    final r = byId[t.recurringId];
    final marksOfR = marks[t.recurringId];
    if (r == null || marksOfR == null) continue;
    final saved = savedForPayment(r, t.date, marksOfR, payDay: payDay);
    sum += saved < t.amountCents ? saved : t.amountCents;
  }
  return sum;
}

/// Lo que falta separar de un estado de cuenta: su pendiente sin lo que ya
/// estaba apartado. Lo pagado se toma primero de lo apartado.
int statementShare(CycleStatus c, int already) {
  final rest = already - c.paidAfterCut;
  final share = c.pending - (rest > 0 ? rest : 0);
  return share > 0 ? share : 0;
}

/// Reparte los pagos de la quincena de `plan` entre las cuentas.
///
/// Con `fromNow` (la quincena para la que toca separar) entra también lo que
/// venció antes y sigue sin pagarse. En una quincena que ya pasó solo quedan
/// sus fijos.
Placement placementFor({
  required QuincenaPlan plan,
  required DateTime today,
  required bool fromNow,
  required Account? home,
  required List<Account> accounts,

  /// La cuenta de donde sale un gasto que dice (o no) su cuenta.
  required Account? Function(int? id) spendFrom,

  /// La de ahorro a la que va un apartado.
  required Account? Function(int? id) saveTo,
  required Map<int, Debt> cards,
  required Iterable<CardStatus> statements,
  required int Function(Debt card, CycleStatus c) already,
  required Iterable<PlanSchedule> stores,
  required Iterable<PaymentMark> marks,
}) {
  final q = plan.quincena;
  final byPlace = <(int?, bool), (Account?, List<PlacedItem>)>{};
  void add(Account? account, PlacedItem item, {bool saving = false}) {
    // Sin cuenta, lo de ahorro no se junta con los gastos.
    final key = (account?.id, account == null && saving);
    byPlace.putIfAbsent(key, () => (account, [])).$2.add(item);
  }

  for (final i in plan.items) {
    final r = i.recurring;
    if (r.kind == TxnKind.saving) {
      add(saveTo(r.toAccountId), PlacedItem.fixed(i), saving: true);
      continue;
    }
    final card = cards[r.debtId];
    add(
      spendFrom(card == null ? r.accountId : card.accountId),
      PlacedItem.fixed(i, card: card),
    );
  }

  if (!q.end.isBefore(today)) {
    bool falls(DateTime d) =>
        !d.isAfter(q.end) && (fromNow || !d.isBefore(q.start));
    PaymentMark? markOf(PaymentMarkKind kind, int id, String quincena) {
      for (final m in marks) {
        if (m.kind == kind && m.refId == id && m.quincena == quincena) return m;
      }
      return null;
    }

    for (final s in statements) {
      final c = s.statement;
      if (!s.paymentDue || c == null || !falls(c.dueDate)) continue;
      final saved = already(s.card, c);
      add(
        spendFrom(s.card.accountId),
        PlacedItem.card(
          s.card,
          c,
          share: statementShare(c, saved),
          already: saved,
          mark: markOf(PaymentMarkKind.card, c.cycle.id!, ''),
        ),
      );
    }
    for (final ps in stores) {
      var cents = 0;
      var count = 0;
      DateTime? first;
      for (var k = ps.paid; k < ps.dates.length; k++) {
        if (ps.dates[k].isAfter(q.end)) break;
        if (!falls(ps.dates[k])) continue;
        cents += ps.plan.installmentCents(k);
        count++;
        first ??= ps.dates[k];
      }
      if (first == null) continue;
      add(
        spendFrom(ps.plan.accountId),
        PlacedItem.plan(
          ps,
          due: first,
          share: cents,
          count: count,
          mark: markOf(PaymentMarkKind.plan, ps.plan.id!, q.key),
        ),
      );
    }
  }

  // Donde le pagan, las demás para gastar, las de ahorro y lo que no tiene
  // cuenta.
  int rank(Account? a) {
    if (a == null) return accounts.length + 1;
    if (a.id == home?.id) return -1;
    return accounts.indexWhere((x) => x.id == a.id);
  }

  final groups = [
    for (final (account, items) in byPlace.values)
      PlaceGroup(
        account: account,
        home: account != null && account.id == home?.id,
        items: items
          ..sort((a, b) {
            final c = a.due.compareTo(b.due);
            return c != 0
                ? c
                : a.name.toLowerCase().compareTo(b.name.toLowerCase());
          }),
      ),
  ]..sort((a, b) => rank(a.account).compareTo(rank(b.account)));
  return Placement(quincena: q, groups: groups);
}

/// "BBVA débito $2,300 · Efectivo $900": el reparto en un renglón.
String placementSummaryText(Placement p) => [
  for (final g in p.groups)
    if (g.total > 0)
      '${g.account?.name ?? (g.onlySavings ? 'Ahorro' : 'Sin cuenta')} '
          '${formatMoneyShort(g.total)}',
].join(' · ');

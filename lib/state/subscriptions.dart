/// Suscripciones (CLAUDE.md §5ah): cuánto suman al mes y al año, y si alguna
/// subió. Son gastos fijos marcados. Funciones puras.
library;

import '../core/dates.dart';
import '../core/money.dart';
import '../core/recurrence.dart';
import '../data/models.dart';
import 'stats.dart';

/// Hasta cuándo se busca el precio anterior: un año y un mes, para alcanzar
/// el cobro pasado de una anual.
const int kPriceWindowDays = 396;

/// Diferencias menores no son un cambio de precio (redondeos, otra moneda).
const int kPriceNoiseCents = 100;

/// Cambió de precio: cuánto costaba y desde qué cobro (`null` = aún no se
/// cobra con el precio nuevo).
typedef PriceChange = ({int beforeCents, int diffCents, DateTime? since});

/// Sus cobros recientes, del más nuevo al más viejo.
List<Txn> _charges(Recurring r, Iterable<Txn> txns, DateTime today) {
  final from = addDays(today, -kPriceWindowDays);
  return [
    for (final t in txns)
      if (t.recurringId == r.id && t.isExpense && t.date.isAfter(from)) t,
  ]..sort((a, b) {
    final c = b.date.compareTo(a.date);
    return c != 0 ? c : (b.id ?? 0).compareTo(a.id ?? 0);
  });
}

/// Compara lo que cuesta ahora con el último cobro registrado con otro
/// monto; `null` si no ha cambiado.
PriceChange? priceChange(Recurring r, Iterable<Txn> txns, DateTime today) {
  DateTime? since;
  for (final t in _charges(r, txns, today)) {
    final diff = r.amountCents - t.amountCents;
    if (diff.abs() >= kPriceNoiseCents) {
      return (beforeCents: t.amountCents, diffCents: diff, since: since);
    }
    since = t.date;
  }
  return null;
}

/// "Subió $30 en octubre (antes $219)" o, si aún no se cobra, "Sube $30 en el
/// próximo cobro (antes $219)".
String priceChangeText(PriceChange c, DateTime today) {
  final diff = formatMoneyShort(c.diffCents.abs());
  final before = '(antes ${formatMoneyShort(c.beforeCents)})';
  final up = c.diffCents > 0;
  final since = c.since;
  if (since == null) {
    return '${up ? 'Sube' : 'Baja'} $diff en el próximo cobro $before';
  }
  final when = since.year == today.year
      ? kMonthNames[since.month - 1]
      : formatMonthYear(since.year, since.month);
  return '${up ? 'Subió' : 'Bajó'} $diff en $when $before';
}

/// "Netflix subió $30: $360 más al año", al cambiar su monto.
String priceEditedText(Recurring old, Recurring now) {
  final diff = now.amountCents - old.amountCents;
  final year = yearlyEquivalent(diff.abs(), now.frequency);
  return '${now.name} ${diff > 0 ? 'subió' : 'bajó'} '
      '${formatMoneyShort(diff.abs())}: ${formatMoneyShort(year)} '
      '${diff > 0 ? 'más' : 'menos'} al año';
}

/// Lo que suman las suscripciones.
class SubscriptionSummary {
  const SubscriptionSummary({
    required this.active,
    required this.stopped,
    required this.monthlyCents,
    required this.yearlyCents,
    required this.raisedCents,
  });

  /// Las que se siguen cobrando, de la más cara a la más barata al mes.
  final List<Recurring> active;

  /// En pausa o terminadas.
  final List<Recurring> stopped;

  final int monthlyCents;
  final int yearlyCents;

  /// Cuánto más cuestan al mes que en su cobro más viejo del último año
  /// (negativo = bajaron).
  final int raisedCents;

  bool get isEmpty => active.isEmpty && stopped.isEmpty;
}

SubscriptionSummary subscriptionSummary(
  Iterable<Recurring> recurring,
  Iterable<Txn> txns,
  DateTime today,
) {
  final active = <Recurring>[];
  final stopped = <Recurring>[];
  for (final r in recurring) {
    if (!r.subscription) continue;
    (nextPayment(r, today) == null ? stopped : active).add(r);
  }
  int byCost(Recurring a, Recurring b) {
    final c = b.monthlyCents.compareTo(a.monthlyCents);
    return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  var raised = 0;
  for (final r in active) {
    final first = _charges(r, txns, today).lastOrNull;
    if (first == null) continue;
    if ((r.amountCents - first.amountCents).abs() < kPriceNoiseCents) continue;
    raised +=
        r.monthlyCents - monthlyEquivalent(first.amountCents, r.frequency);
  }
  return SubscriptionSummary(
    active: active..sort(byCost),
    stopped: stopped..sort(byCost),
    monthlyCents: active.fold(0, (sum, r) => sum + r.monthlyCents),
    yearlyCents: active.fold(
      0,
      (sum, r) => sum + yearlyEquivalent(r.amountCents, r.frequency),
    ),
    raisedCents: raised,
  );
}

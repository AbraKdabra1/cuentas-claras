/// Cálculos para resúmenes y gráficas. Funciones puras.
library;

import '../core/dates.dart';
import '../data/models.dart';

/// Ingresos y gastos (ambos positivos, en centavos).
typedef KindTotals = ({int income, int expense});

KindTotals sumByKind(Iterable<Txn> txns) {
  var income = 0;
  var expense = 0;
  for (final t in txns) {
    if (t.isExpense) {
      expense += t.amountCents;
    } else {
      income += t.amountCents;
    }
  }
  return (income: income, expense: expense);
}

/// `true` si el fijo sigue registrándose: activo y sin fecha de fin pasada.
bool isRecurringRunning(Recurring r, DateTime today) =>
    r.active && (r.endDate == null || !r.endDate!.isBefore(today));

/// Equivalente mensual de los fijos que siguen corriendo (ver
/// [isRecurringRunning]): semanal ×52/12, quincenal ×2, anual ÷12, etc.
KindTotals fixedMonthlyTotals(Iterable<Recurring> recurring, DateTime today) {
  var income = 0;
  var expense = 0;
  for (final r in recurring) {
    if (!isRecurringRunning(r, today)) continue;
    if (r.kind == TxnKind.expense) {
      expense += r.monthlyCents;
    } else {
      income += r.monthlyCents;
    }
  }
  return (income: income, expense: expense);
}

/// Próximo pago que todavía no se ha registrado, o `null` si el fijo está en
/// pausa o ya no tendrá más pagos.
DateTime? nextPayment(Recurring r, DateTime today) {
  if (!r.active) return null;
  final gu = r.generatedUntil;
  return r.nextFrom(gu == null ? r.startDate : addDays(gu, 1));
}

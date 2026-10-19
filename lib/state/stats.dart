/// Cálculos para resúmenes y gráficas. Funciones puras.
library;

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

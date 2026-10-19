/// Cálculos para resúmenes y gráficas. Funciones puras.
library;

import '../core/dates.dart';
import '../core/recurrence.dart';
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

/// Totales de un mes.
class MonthSummary {
  const MonthSummary({
    required this.income,
    required this.expense,
    required this.expenseByNature,
    required this.expenseByCategory,
    this.txnCount = 0,
  });

  final int income;
  final int expense;

  /// Movimientos del mes (gastos e ingresos).
  final int txnCount;

  bool get hasData => txnCount > 0;

  /// Gastos por tipo: Fijo / Variable / Único (todos presentes, aunque en 0).
  final Map<Nature, int> expenseByNature;

  /// Gastos por id de categoría (solo las que tienen gasto).
  final Map<int, int> expenseByCategory;

  /// Ingresos menos gastos.
  int get available => income - expense;

  /// Lo que no se gastó de lo que entró (0..1, negativo si se gastó de más);
  /// `null` sin ingresos.
  double? get savingsRate => income <= 0 ? null : (income - expense) / income;

  /// Parte de lo que entró que ya se gastó; `null` sin ingresos.
  double? get spentRatio => income <= 0 ? null : expense / income;
}

MonthSummary monthSummary(Iterable<Txn> txns, int year, int month) {
  var income = 0;
  var expense = 0;
  var count = 0;
  final byNature = {for (final n in Nature.values) n: 0};
  final byCategory = <int, int>{};
  for (final t in txns) {
    if (t.date.year != year || t.date.month != month) continue;
    count++;
    if (t.isExpense) {
      expense += t.amountCents;
      byNature[t.nature] = byNature[t.nature]! + t.amountCents;
      byCategory[t.categoryId] =
          (byCategory[t.categoryId] ?? 0) + t.amountCents;
    } else {
      income += t.amountCents;
    }
  }
  return MonthSummary(
    income: income,
    expense: expense,
    expenseByNature: byNature,
    expenseByCategory: byCategory,
    txnCount: count,
  );
}

/// Totales de un año, mes por mes.
class YearSummary {
  const YearSummary({
    required this.year,
    required this.months,
    required this.expenseByCategory,
  });

  final int year;

  /// Los 12 meses; índice 0 = enero.
  final List<MonthSummary> months;

  /// Gastos del año por id de categoría.
  final Map<int, int> expenseByCategory;

  int get income => months.fold(0, (sum, m) => sum + m.income);
  int get expense => months.fold(0, (sum, m) => sum + m.expense);

  /// Ingresos menos gastos del año.
  int get savings => income - expense;

  double? get savingsRate => income <= 0 ? null : savings / income;

  bool get hasData => months.any((m) => m.hasData);

  /// Meses con algún movimiento.
  int get monthsWithData => months.where((m) => m.hasData).length;

  /// Primer mes (1–12) con algún movimiento, o `null`. La tabla y la línea
  /// de ahorro empiezan ahí (el primer año se empieza a usar a medio año).
  int? get firstMonthWithData {
    for (var i = 0; i < 12; i++) {
      if (months[i].hasData) return i + 1;
    }
    return null;
  }

  /// Gasto promedio por mes, dividido entre los meses con datos (no entre
  /// 12: el primer año se empieza a usar a medio año). `null` sin datos.
  int? get averageMonthlyExpense =>
      monthsWithData == 0 ? null : (expense / monthsWithData).round();

  /// Mes (1–12) con más gasto, o `null` si no hubo gastos.
  int? get mostExpensiveMonth {
    int? best;
    for (var i = 0; i < 12; i++) {
      if (months[i].expense > 0 &&
          (best == null || months[i].expense > months[best - 1].expense)) {
        best = i + 1;
      }
    }
    return best;
  }

  /// Ahorro acumulado al cierre de cada mes, de enero a `upToMonth`.
  List<int> cumulativeSavings(int upToMonth) {
    var sum = 0;
    return [for (var i = 0; i < upToMonth; i++) sum += months[i].available];
  }
}

YearSummary yearSummary(Iterable<Txn> txns, int year) {
  final list = txns.where((t) => t.date.year == year).toList();
  final months = [for (var m = 1; m <= 12; m++) monthSummary(list, year, m)];
  final byCategory = <int, int>{};
  for (final m in months) {
    m.expenseByCategory.forEach(
      (id, cents) => byCategory[id] = (byCategory[id] ?? 0) + cents,
    );
  }
  return YearSummary(year: year, months: months, expenseByCategory: byCategory);
}

/// Último mes a mostrar en la línea de ahorro: 12 para años pasados, el mes
/// actual para el año en curso, 0 para años futuros.
int lastMonthToChart(int year, DateTime today) => year < today.year
    ? 12
    : year == today.year
    ? today.month
    : 0;

/// Rebanada de la dona de categorías; `category == null` es "Otras".
typedef CategorySlice = ({Category? category, int cents});

/// Las `top` categorías con más gasto y el resto juntas en "Otras".
List<CategorySlice> topCategories(
  Map<int, int> expenseByCategory,
  Category? Function(int id) lookup, {
  int top = 7,
}) {
  final known = <CategorySlice>[];
  var others = 0;
  for (final MapEntry(key: id, value: cents) in expenseByCategory.entries) {
    if (cents <= 0) continue;
    final c = lookup(id);
    if (c == null) {
      others += cents;
    } else {
      known.add((category: c, cents: cents));
    }
  }
  known.sort((a, b) => b.cents.compareTo(a.cents));
  for (final s in known.skip(top)) {
    others += s.cents;
  }
  return [...known.take(top), if (others > 0) (category: null, cents: others)];
}

/// Un pago de fijo que todavía no se registra.
typedef UpcomingPayment = ({Recurring recurring, DateTime date});

/// Pagos de fijos activos aún sin registrar (posteriores a su
/// `generated_until`) entre `from` y `to`, inclusivos, por fecha.
List<UpcomingPayment> upcomingPayments(
  Iterable<Recurring> recurring,
  DateTime from,
  DateTime to,
) {
  final out = <UpcomingPayment>[];
  for (final r in recurring) {
    if (!r.active) continue;
    final gu = r.generatedUntil;
    final notYet = gu == null ? r.startDate : addDays(gu, 1);
    for (final d in occurrencesBetween(
      r.frequency,
      r.day,
      r.startDate,
      r.endDate,
      maxDate(from, notYet),
      to,
    )) {
      out.add((recurring: r, date: d));
    }
  }
  out.sort((a, b) {
    final c = a.date.compareTo(b.date);
    return c != 0 ? c : a.recurring.name.compareTo(b.recurring.name);
  });
  return out;
}

/// Lo que falta por registrar de fijos en un mes: en el mes actual, lo que
/// queda; en meses futuros, el mes completo; en meses pasados, nada.
KindTotals pendingFixedInMonth(
  Iterable<Recurring> recurring,
  DateTime today,
  int year,
  int month,
) {
  final end = DateTime.utc(year, month + 1, 0);
  if (end.isBefore(today)) return (income: 0, expense: 0);
  var income = 0;
  var expense = 0;
  for (final p in upcomingPayments(
    recurring,
    DateTime.utc(year, month, 1),
    end,
  )) {
    if (p.recurring.kind == TxnKind.expense) {
      expense += p.recurring.amountCents;
    } else {
      income += p.recurring.amountCents;
    }
  }
  return (income: income, expense: expense);
}

/// Gasto del mes en una categoría de gastos.
typedef CategorySpend = ({Category category, int spent});

/// Categorías de gastos con gasto en el mes o con presupuesto (las
/// archivadas solo si tienen gasto), de la que más gastó a la que menos.
List<CategorySpend> categorySpending(
  MonthSummary summary,
  Iterable<Category> categories,
) {
  final rows = [
    for (final c in categories)
      if (c.kind == TxnKind.expense)
        if ((summary.expenseByCategory[c.id] ?? 0) case final spent
            when spent > 0 || (c.budgetCents != null && !c.archived))
          (category: c, spent: spent),
  ];
  rows.sort((a, b) {
    final c = b.spent.compareTo(a.spent);
    return c != 0 ? c : a.category.sort.compareTo(b.category.sort);
  });
  return rows;
}

enum BudgetLevel { ok, warning, over }

/// Verde hasta el 80 %, ámbar hasta el 100 %, rojo si se pasó.
BudgetLevel budgetLevel(int spent, int budget) {
  if (spent > budget) return BudgetLevel.over;
  if (spent * 5 >= budget * 4) return BudgetLevel.warning;
  return BudgetLevel.ok;
}

/// Libro de Excel de Cuentas Claras (CLAUDE.md §5s): movimientos, resumen
/// por mes, gasto por categoría y, al día de hoy, cuentas y deudas.
library;

import 'dart:typed_data';

import '../core/app_info.dart';
import '../core/dates.dart';
import 'backup.dart';
import 'models.dart';
import 'xlsx.dart';

String _two(int n) => n.toString().padLeft(2, '0');

abstract final class XlsxExport {
  static const mimeType =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  /// `CuentasClaras-2026.xlsx` o, todo, `CuentasClaras-todo-2026-12-07.xlsx`.
  static String suggestedFileName(DateTime now, {int? year}) {
    final app = kAppName.replaceAll(' ', '');
    return year != null
        ? '$app-$year.xlsx'
        : '$app-todo-${now.year}-${_two(now.month)}-${_two(now.day)}.xlsx';
  }

  /// Las hojas del libro. Con `year`, solo ese año (por mes); sin él, todo
  /// (por mes y, en categorías, por año). `accountBalances`, `debtBalances`
  /// y `lendingBalances`: saldo de hoy de las cuentas activas, lo que falta
  /// de las deudas abiertas y lo que le deben, por id.
  static List<XlsxSheet> sheets({
    required Iterable<Txn> txns,
    required Iterable<DebtMove> debtMoves,
    required List<Category> categories,
    required Iterable<Recurring> recurring,
    required List<Debt> debts,
    List<Account> accounts = const [],
    Iterable<AccountMove> accountMoves = const [],
    Map<int, int> accountBalances = const {},
    Map<int, int> debtBalances = const {},
    List<Lending> lendings = const [],
    Iterable<LendingMove> lendingMoves = const [],
    Map<int, int> lendingBalances = const {},
    required DateTime today,
    int? year,
  }) {
    final inRange = [
      for (final t in txns)
        if (year == null || t.date.year == year) t,
    ];
    final movements = CsvExport.table(
      txns: inRange,
      debtMoves: debtMoves,
      categories: categories,
      recurring: recurring,
      debts: debts,
      accounts: accounts,
      accountMoves: accountMoves,
      lendings: lendings,
      lendingMoves: lendingMoves,
      year: year,
    );
    return [
      XlsxSheet(
        'Movimientos',
        rows: [movements.header, ...movements.rows],
        widths: const [11, 17, 14, 16, 24, 28, 13, 16, 18, 18, 22, 16, 15, 14],
      ),
      _byMonth(inRange, year),
      _byCategory(inRange, categories, year),
      if (accountBalances.isNotEmpty ||
          debtBalances.isNotEmpty ||
          lendingBalances.isNotEmpty)
        _balances(
          accounts,
          debts,
          lendings,
          accountBalances,
          debtBalances,
          lendingBalances,
          today,
        ),
    ];
  }

  static Uint8List bytes({
    required Iterable<Txn> txns,
    required Iterable<DebtMove> debtMoves,
    required List<Category> categories,
    required Iterable<Recurring> recurring,
    required List<Debt> debts,
    List<Account> accounts = const [],
    Iterable<AccountMove> accountMoves = const [],
    Map<int, int> accountBalances = const {},
    Map<int, int> debtBalances = const {},
    List<Lending> lendings = const [],
    Iterable<LendingMove> lendingMoves = const [],
    Map<int, int> lendingBalances = const {},
    required DateTime today,
    int? year,
  }) => buildXlsx(
    sheets(
      txns: txns,
      debtMoves: debtMoves,
      categories: categories,
      recurring: recurring,
      debts: debts,
      accounts: accounts,
      accountMoves: accountMoves,
      accountBalances: accountBalances,
      debtBalances: debtBalances,
      lendings: lendings,
      lendingMoves: lendingMoves,
      lendingBalances: lendingBalances,
      today: today,
      year: year,
    ),
  );

  /// Meses a mostrar: los 12 del año o, con todo, del primer al último mes
  /// con movimientos.
  static List<DateTime> _months(List<Txn> txns, int? year) {
    if (year != null) {
      return [for (var m = 1; m <= 12; m++) DateTime.utc(year, m)];
    }
    if (txns.isEmpty) return const [];
    var first = txns.first.date;
    var last = txns.first.date;
    for (final t in txns) {
      if (t.date.isBefore(first)) first = t.date;
      if (t.date.isAfter(last)) last = t.date;
    }
    return [
      for (
        var m = DateTime.utc(first.year, first.month);
        !m.isAfter(DateTime.utc(last.year, last.month));
        m = DateTime.utc(m.year, m.month + 1)
      )
        m,
    ];
  }

  static String _monthLabel(DateTime m) =>
      '${kMonthShort[m.month - 1]} ${m.year}';

  static XlsxSheet _byMonth(List<Txn> txns, int? year) {
    final months = _months(txns, year);
    final index = {for (var i = 0; i < months.length; i++) months[i]: i};
    final n = months.length;
    final income = List.filled(n, 0);
    final expense = List.filled(n, 0);
    final saved = List.filled(n, 0);
    final byNature = {for (final k in Nature.values) k: List.filled(n, 0)};
    for (final t in txns) {
      final i = index[DateTime.utc(t.date.year, t.date.month)];
      if (i == null) continue;
      switch (t.kind) {
        case TxnKind.income:
          income[i] += t.amountCents;
        case TxnKind.expense:
          expense[i] += t.amountCents;
          byNature[t.nature]![i] += t.amountCents;
        case TxnKind.saving:
          saved[i] += t.amountCents;
        case TxnKind.withdrawal:
          saved[i] -= t.amountCents;
      }
    }
    Object? rate(int inc, int exp) =>
        inc <= 0 ? null : Percent((inc - exp) / inc);
    List<Object?> row(String label, int inc, int exp, int sav, List<int> nat) =>
        [
          label,
          Cents(inc),
          Cents(exp),
          Cents(inc - exp),
          rate(inc, exp),
          Cents(sav),
          Cents(nat[0]),
          Cents(nat[1]),
          Cents(nat[2]),
        ];
    int sum(List<int> l) => l.fold(0, (a, b) => a + b);
    final natures = [Nature.fixed, Nature.variable, Nature.oneTime];
    return XlsxSheet(
      'Por mes',
      rows: [
        const [
          'Mes',
          'Ingresos',
          'Gastos',
          'Ingresos menos gastos',
          '% de ahorro',
          'Apartado (neto)',
          'Gasto fijo',
          'Gasto variable',
          'Gasto único',
        ],
        for (var i = 0; i < n; i++)
          row(_monthLabel(months[i]), income[i], expense[i], saved[i], [
            for (final k in natures) byNature[k]![i],
          ]),
        if (n > 0)
          row('Total', sum(income), sum(expense), sum(saved), [
            for (final k in natures) sum(byNature[k]!),
          ]),
      ],
      widths: const [12, 14, 14, 20, 12, 16, 14, 15, 14],
      boldRows: {if (n > 0) n + 1},
      filter: false,
    );
  }

  static XlsxSheet _byCategory(
    List<Txn> txns,
    List<Category> categories,
    int? year,
  ) {
    // Columnas: los meses del año o, con todo, los años.
    final List<int> keys;
    final List<String> labels;
    int keyOf(DateTime d) => year != null ? d.month : d.year;
    if (year != null) {
      keys = [for (var m = 1; m <= 12; m++) m];
      labels = [for (final m in keys) kMonthShort[m - 1]];
    } else {
      final years = {for (final t in txns) t.date.year}.toList()..sort();
      keys = years;
      labels = [for (final y in years) '$y'];
    }
    final column = {for (var i = 0; i < keys.length; i++) keys[i]: i};
    final spent = <int, List<int>>{};
    for (final t in txns) {
      if (t.kind != TxnKind.expense) continue;
      final i = column[keyOf(t.date)];
      if (i == null) continue;
      (spent[t.categoryId] ??= List.filled(keys.length, 0))[i] +=
          t.amountCents;
    }
    // En el orden de la app: cada principal con sus subcategorías.
    final byId = {for (final c in categories) c.id!: c};
    final order = {for (var i = 0; i < categories.length; i++) categories[i].id!: i};
    (int, int) sortKey(int id) {
      final c = byId[id];
      if (c == null) return (1 << 30, id);
      final parent = c.parentId;
      return parent == null
          ? (order[id]!, -1)
          : (order[parent] ?? order[id]!, order[id]!);
    }
    final ids = spent.keys.toList()
      ..sort((a, b) {
        final ka = sortKey(a);
        final kb = sortKey(b);
        final c = ka.$1.compareTo(kb.$1);
        return c != 0 ? c : ka.$2.compareTo(kb.$2);
      });
    final totals = List.filled(keys.length, 0);
    final rows = <List<Object?>>[
      ['Categoría', 'Subcategoría', ...labels, 'Total'],
    ];
    for (final id in ids) {
      final c = byId[id];
      final parent = c?.parentId == null ? null : byId[c!.parentId];
      final values = spent[id]!;
      for (var i = 0; i < values.length; i++) {
        totals[i] += values[i];
      }
      rows.add([
        parent?.name ?? c?.name ?? 'Sin categoría',
        parent == null ? '' : c!.name,
        for (final v in values) v == 0 ? null : Cents(v),
        Cents(values.fold(0, (a, b) => a + b)),
      ]);
    }
    if (ids.isNotEmpty) {
      rows.add([
        'Total',
        '',
        for (final v in totals) Cents(v),
        Cents(totals.fold(0, (a, b) => a + b)),
      ]);
    }
    return XlsxSheet(
      'Por categoría',
      rows: rows,
      widths: [16, 24, for (final _ in keys) 12, 14],
      boldRows: {if (ids.isNotEmpty) rows.length - 1},
    );
  }

  static XlsxSheet _balances(
    List<Account> accounts,
    List<Debt> debts,
    List<Lending> lendings,
    Map<int, int> accountBalances,
    Map<int, int> debtBalances,
    Map<int, int> lendingBalances,
    DateTime today,
  ) {
    final rows = <List<Object?>>[
      ['Nombre', 'Tipo', 'Saldo al ${formatDateMedium(today)}'],
    ];
    final bold = <int>{};
    var have = 0;
    var owe = 0;
    for (final a in accounts) {
      final cents = accountBalances[a.id];
      if (cents == null) continue;
      have += cents;
      rows.add([a.name, 'Cuenta · ${a.type.label}', Cents(cents)]);
    }
    if (accountBalances.isNotEmpty) {
      bold.add(rows.length);
      rows
        ..add(['Tienes', '', Cents(have)])
        ..add(const []);
    }
    for (final d in debts) {
      final cents = debtBalances[d.id];
      if (cents == null) continue;
      owe += cents;
      rows.add([d.name, 'Deuda · ${d.type.label}', Cents(cents)]);
    }
    if (debtBalances.isNotEmpty) {
      bold.add(rows.length);
      rows
        ..add(['Debes', '', Cents(owe)])
        ..add(const []);
    }
    bold.add(rows.length);
    rows.add(['Neto (tienes menos debes)', '', Cents(have - owe)]);
    // Aparte: aún no lo tiene, así que no suma al neto (§5af).
    if (lendingBalances.isNotEmpty) {
      rows.add(const []);
      for (final l in lendings) {
        final cents = lendingBalances[l.id];
        if (cents != null) rows.add([l.name, 'Te debe', Cents(cents)]);
      }
      bold.add(rows.length);
      rows.add([
        'Te deben',
        '',
        Cents(lendingBalances.values.fold(0, (a, b) => a + b)),
      ]);
    }
    return XlsxSheet(
      'Cuentas y deudas',
      rows: rows,
      widths: const [28, 30, 18],
      boldRows: bold,
      filter: false,
    );
  }
}

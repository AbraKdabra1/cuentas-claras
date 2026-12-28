import 'dart:convert';
import 'dart:typed_data';

import '../core/app_info.dart';
import '../core/dates.dart';
import 'models.dart';
import 'repository.dart';
import 'xlsx.dart';

String _two(int n) => n.toString().padLeft(2, '0');

/// Respaldo completo en JSON (UTF-8).
abstract final class Backup {
  static Future<Uint8List> toJsonBytes(Repository repo) async {
    final snap = await repo.exportSnapshot();
    final json = const JsonEncoder.withIndent(' ').convert(snap);
    return Uint8List.fromList(utf8.encode(json));
  }

  static Future<void> restoreFromJsonBytes(
    Repository repo,
    List<int> bytes,
  ) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw BackupException('El archivo no es un respaldo válido (JSON).');
    }
    if (decoded is! Map<String, Object?>) {
      throw BackupException('El archivo no es un respaldo de la app.');
    }
    await repo.restoreSnapshot(decoded);
  }

  /// `CuentasClaras-respaldo-2026-10-18.json` (sin espacios en el nombre).
  static String suggestedFileName(DateTime now) =>
      '${kAppName.replaceAll(' ', '')}-respaldo-${now.year}-'
      '${_two(now.month)}-${_two(now.day)}.json';
}

/// Exportación de movimientos a CSV para abrir en Excel: UTF-8 con BOM (para
/// que respete acentos), coma como separador y punto decimal, como usa Excel
/// en México. Lo que no es gasto ni ingreso (apartados de ahorro y, al final
/// de cada día, movimientos de deudas) va sin "Monto con signo" para no
/// alterar las sumas.
abstract final class CsvExport {
  static const header = [
    'Fecha',
    'Tipo',
    'Naturaleza',
    'Categoría',
    'Subcategoría',
    'Concepto',
    'Monto',
    'Monto con signo',
    'Fijo',
    'Deuda',
    'Cuenta',
  ];

  /// Columnas que se agregan solo si algún movimiento se capturó en otra
  /// moneda (§5t).
  static const foreignHeader = [
    'Moneda original',
    'Monto original',
    'Tipo de cambio',
  ];

  /// Encabezado y filas de movimientos, ordenadas por fecha, con celdas
  /// tipadas: la fecha (`DateTime`), los montos ([Cents]), números con
  /// decimales fijos ([Decimal]), texto y `null` (vacía). El CSV y el libro
  /// de Excel (§5s) salen de aquí. Con `year`, solo ese año; sin él, todo.
  /// Si algún movimiento se capturó en otra moneda, agrega
  /// [foreignHeader].
  static ({List<String> header, List<List<Object?>> rows}) table({
    required Iterable<Txn> txns,
    required Iterable<DebtMove> debtMoves,
    required Iterable<Category> categories,
    required Iterable<Recurring> recurring,
    required Iterable<Debt> debts,
    Iterable<Account> accounts = const [],
    Iterable<AccountMove> accountMoves = const [],
    Iterable<Lending> lendings = const [],
    Iterable<LendingMove> lendingMoves = const [],
    int? year,
  }) {
    // Categoría principal y subcategoría por separado (§5n): en Excel se
    // puede filtrar o sumar por cualquiera de las dos.
    final byId = {for (final c in categories) c.id: c};
    (String, String) catNames(int id) {
      final c = byId[id];
      if (c == null) return ('', '');
      final parent = c.parentId == null ? null : byId[c.parentId];
      return parent == null ? (c.name, '') : (parent.name, c.name);
    }
    final recName = {for (final r in recurring) r.id: r.name};
    final debtName = {for (final d in debts) d.id: d.name};
    final lendingName = {for (final l in lendings) l.id: l.name};
    // Cuentas (§5o): en apartados y retiros, "De › A".
    final accountName = {for (final a in accounts) a.id: a.name};
    String accountOf(Txn t) {
      final from = accountName[t.accountId];
      final to = accountName[t.toAccountId];
      if (!t.kind.isSavings) return from ?? '';
      if (from == null && to == null) return '';
      return '${from ?? 'Sin cuenta'} › ${to ?? 'Sin cuenta'}';
    }

    bool inYear(DateTime d) => year == null || d.year == year;
    final foreign = txns.any((t) => t.isForeign && inYear(t.date));
    List<Object?> extra(Txn? t) => !foreign
        ? const []
        : t == null || !t.isForeign
        ? const ['', null, null]
        : [t.currency, Decimal(t.foreignCents!, 2), Decimal(t.rateE4!, 4)];

    final rows = <(DateTime, int, List<Object?>)>[
      for (final t in txns)
        if (inYear(t.date))
          (
            t.date,
            0,
            [
              t.date,
              t.kind.label,
              t.nature.label,
              catNames(t.categoryId).$1,
              catNames(t.categoryId).$2,
              t.note ?? '',
              Cents(t.amountCents),
              // Apartados y retiros no son ingreso ni gasto (CLAUDE.md §5c).
              t.kind.isSavings ? null : Cents(t.signedCents),
              recName[t.recurringId] ?? '',
              debtName[t.debtId] ?? '',
              accountOf(t),
              ...extra(t),
            ],
          ),
      for (final m in debtMoves)
        if (inYear(m.date))
          (
            m.date,
            1,
            [
              m.date,
              'Deuda',
              m.kind.label,
              '',
              '',
              m.note ?? '',
              Cents(m.amountCents.abs()),
              null,
              '',
              debtName[m.debtId] ?? '',
              accountName[m.accountId] ?? '',
              ...extra(null),
            ],
          ),
      // Transferencias, ajustes y rendimientos de cuentas: no son gasto ni
      // ingreso (§5o).
      for (final m in accountMoves)
        if (inYear(m.date))
          (
            m.date,
            2,
            [
              m.date,
              'Cuenta',
              m.kind.label,
              '',
              '',
              m.note ?? '',
              Cents(m.amountCents),
              null,
              '',
              '',
              accountName[m.accountId] ?? '',
              ...extra(null),
            ],
          ),
      // Lo que prestó y le pagaron: tampoco es gasto ni ingreso (§5af). Con
      // quién va en "Deuda".
      for (final m in lendingMoves)
        if (inYear(m.date))
          (
            m.date,
            3,
            [
              m.date,
              'Me deben',
              m.kind.label,
              '',
              '',
              m.note ?? '',
              Cents(m.amountCents.abs()),
              null,
              '',
              lendingName[m.lendingId] ?? '',
              accountName[m.accountId] ?? '',
              ...extra(null),
            ],
          ),
    ];
    rows.sort((a, b) {
      final c = a.$1.compareTo(b.$1);
      return c != 0 ? c : a.$2.compareTo(b.$2);
    });
    return (
      header: [...header, if (foreign) ...foreignHeader],
      rows: [for (final (_, _, cells) in rows) cells],
    );
  }

  /// El CSV completo. Con `year`, solo ese año; sin él, todo.
  static String build({
    required Iterable<Txn> txns,
    required Iterable<DebtMove> debtMoves,
    required Iterable<Category> categories,
    required Iterable<Recurring> recurring,
    required Iterable<Debt> debts,
    Iterable<Account> accounts = const [],
    Iterable<AccountMove> accountMoves = const [],
    Iterable<Lending> lendings = const [],
    Iterable<LendingMove> lendingMoves = const [],
    int? year,
  }) {
    String text(Object? cell) => switch (cell) {
      null => '',
      final DateTime d => toYmd(d),
      final Cents m => _decimal(m.cents),
      final Decimal n => n.text,
      _ => '$cell',
    };
    final t = table(
      txns: txns,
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
    final buf = StringBuffer()
      ..write('${t.header.map(_field).join(',')}\r\n');
    for (final cells in t.rows) {
      buf.write('${cells.map((c) => _field(text(c))).join(',')}\r\n');
    }
    return buf.toString();
  }

  /// Igual que [build], codificado en UTF-8 con BOM.
  static Uint8List bytes({
    required Iterable<Txn> txns,
    required Iterable<DebtMove> debtMoves,
    required Iterable<Category> categories,
    required Iterable<Recurring> recurring,
    required Iterable<Debt> debts,
    Iterable<Account> accounts = const [],
    Iterable<AccountMove> accountMoves = const [],
    Iterable<Lending> lendings = const [],
    Iterable<LendingMove> lendingMoves = const [],
    int? year,
  }) => Uint8List.fromList([
    0xEF,
    0xBB,
    0xBF,
    ...utf8.encode(
      build(
        txns: txns,
        debtMoves: debtMoves,
        categories: categories,
        recurring: recurring,
        debts: debts,
        accounts: accounts,
        accountMoves: accountMoves,
        lendings: lendings,
        lendingMoves: lendingMoves,
        year: year,
      ),
    ),
  ]);

  /// `CuentasClaras-movimientos-2026.csv` o, todo,
  /// `CuentasClaras-movimientos-todo-2026-10-19.csv`.
  static String suggestedFileName(DateTime now, {int? year}) {
    final app = kAppName.replaceAll(' ', '');
    return year != null
        ? '$app-movimientos-$year.csv'
        : '$app-movimientos-todo-${now.year}-${_two(now.month)}-'
              '${_two(now.day)}.csv';
  }

  /// Centavos como número decimal con punto y sin separador de miles:
  /// `-123450` → `-1234.50`.
  static String _decimal(int cents) {
    final sign = cents < 0 ? '-' : '';
    final abs = cents.abs();
    return '$sign${abs ~/ 100}.${_two(abs % 100)}';
  }

  /// Entre comillas si trae coma, comillas o saltos de línea.
  static String _field(String s) =>
      s.contains(RegExp('[",\r\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
}

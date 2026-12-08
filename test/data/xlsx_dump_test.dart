// Temporal (fase 22): imprime un libro de ejemplo en base64 para revisarlo
// fuera con openpyxl. Se borra en cuanto se revise.
import 'dart:convert';
import 'dart:math';

import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/data/xlsx_report.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int day) => DateTime.utc(y, m, day);

void main() {
  test('volcado del libro de ejemplo', () {
    const cats = [
      Category(id: 1, name: 'Hogar', kind: TxnKind.expense, icon: 'home',
          color: 0xFF0F766E),
      Category(id: 2, name: 'Despensa', kind: TxnKind.expense, icon: 'cart',
          color: 0xFF0F766E, parentId: 1),
      Category(id: 4, name: 'Mascotas', kind: TxnKind.expense, icon: 'pets',
          color: 0xFF0F766E),
      Category(id: 5, name: 'Sueldo', kind: TxnKind.income, icon: 'work',
          color: 0xFF0F766E),
    ];
    Txn t(DateTime date, int cents, int cat, TxnKind kind, String? note) => Txn(
      date: date,
      kind: kind,
      nature: Nature.variable,
      categoryId: cat,
      amountCents: cents,
      note: note,
      createdAt: DateTime(2026, 12, 7),
    );
    final bytes = XlsxExport.bytes(
      txns: [
        t(d(2026, 1, 15), 2000000, 5, TxnKind.income, 'Quincena'),
        t(d(2026, 1, 16), 150075, 2, TxnKind.expense, 'Súper & "más" <ok>'),
        t(d(2026, 3, 2), 25000, 4, TxnKind.expense, null),
      ],
      debtMoves: const [],
      categories: cats,
      recurring: const [],
      debts: [
        Debt(id: 1, name: 'BBVA Azul', type: DebtType.card, openingCents: 0,
            openingDate: d(2026, 1, 1)),
      ],
      accounts: [
        Account(id: 1, name: 'BBVA débito', type: AccountType.debit,
            openingCents: 0, openingDate: d(2026, 1, 1)),
      ],
      accountBalances: const {1: 1250000},
      debtBalances: const {1: 300000},
      today: d(2026, 12, 7),
      year: 2026,
    );
    final b64 = base64.encode(bytes);
    for (var i = 0; i < b64.length; i += 800) {
      // ignore: avoid_print
      print('XLSXDUMP ${b64.substring(i, min(i + 800, b64.length))}');
    }
  });
}

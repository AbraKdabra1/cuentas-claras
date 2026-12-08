import 'dart:convert';

import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/data/xlsx.dart';
import 'package:cuentas_claras/data/xlsx_report.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/unzip.dart';

DateTime d(int y, int m, int day) => DateTime.utc(y, m, day);

void main() {
  group('escritor de .xlsx', () {
    test('columnas y fechas de Excel', () {
      expect(xlsxColumn(0), 'A');
      expect(xlsxColumn(25), 'Z');
      expect(xlsxColumn(26), 'AA');
      expect(xlsxColumn(51), 'AZ');
      expect(xlsxColumn(52), 'BA');
      expect(xlsxColumn(701), 'ZZ');
      expect(xlsxColumn(702), 'AAA');
      expect(xlsxDateSerial(d(1900, 3, 1)), 61);
      expect(xlsxDateSerial(d(2026, 10, 19)), 46314);
    });

    test('CRC-32 del formato zip', () {
      expect(crc32(utf8.encode('123456789')), 0xCBF43926);
      expect(crc32(const []), 0);
    });

    test('un zip que se vuelve a leer igual', () {
      final zip = zipFiles({
        'a.txt': utf8.encode('hola'),
        'carpeta/b.xml': utf8.encode('<x>ñandú ${'z' * 5000}</x>'),
      });
      final files = unzipText(zip);
      expect(files.keys, ['a.txt', 'carpeta/b.xml']);
      expect(files['a.txt'], 'hola');
      expect(files['carpeta/b.xml'], startsWith('<x>ñandú zzz'));
      expect(zip.length, lessThan(5000), reason: 'va comprimido');
    });

    test('las partes del libro, celdas con tipo y estilos', () {
      final bytes = buildXlsx([
        XlsxSheet(
          'Hoja: 1/2 [prueba] con un nombre muy, muy largo',
          rows: [
            ['Fecha', 'Concepto', 'Monto', '%', 'N'],
            [d(2026, 10, 19), 'Tacos & "refresco" <2>', const Cents(-123450),
              const Percent(0.25), 3],
            [null, '', const Cents(5), null, 1.5],
          ],
          widths: const [11, 20],
          boldRows: const {2},
        ),
        XlsxSheet('Resumen', rows: [const ['Solo encabezado']]),
      ]);
      final files = unzipText(bytes);
      expect(
        files.keys.toSet(),
        {
          '[Content_Types].xml',
          '_rels/.rels',
          'xl/workbook.xml',
          'xl/_rels/workbook.xml.rels',
          'xl/styles.xml',
          'xl/worksheets/sheet1.xml',
          'xl/worksheets/sheet2.xml',
        },
      );
      final workbook = files['xl/workbook.xml']!;
      // Sin caracteres prohibidos y recortado a 31.
      expect(
        workbook,
        contains('<sheet name="Hoja  1 2  prueba  con un nombr" sheetId="1"'),
      );
      expect(workbook, contains('<sheet name="Resumen" sheetId="2"'));
      expect(workbook, contains('_xlnm._FilterDatabase'));
      expect(workbook, contains(r'!$A$1:$E$3'));

      final sheet = files['xl/worksheets/sheet1.xml']!;
      expect(sheet, contains('state="frozen"'));
      expect(sheet, contains('<autoFilter ref="A1:E3"/>'));
      expect(sheet, contains('<col min="1" max="1" width="11.0"'));
      // Encabezado en negritas (estilo 1), fecha (2), moneda (3), % (4).
      expect(sheet, contains('<c r="A1" t="inlineStr" s="1"><is><t>Fecha</t>'));
      expect(sheet, contains('<c r="A2" s="2"><v>46314</v></c>'));
      expect(
        sheet,
        contains('<t>Tacos &amp; &quot;refresco&quot; &lt;2&gt;</t>'),
      );
      expect(sheet, contains('<c r="C2" s="3"><v>-1234.50</v></c>'));
      expect(sheet, contains('<c r="D2" s="4"><v>0.25</v></c>'));
      expect(sheet, contains('<c r="E2"><v>3</v></c>'));
      // Fila en negritas: moneda en negritas (6) y número en negritas (5);
      // las vacías no se escriben.
      expect(sheet, contains('<c r="C3" s="6"><v>0.05</v></c>'));
      expect(sheet, contains('<c r="E3" s="5"><v>1.5</v></c>'));
      expect(sheet, isNot(contains('r="A3"')));
      expect(sheet, isNot(contains('r="B3"')));

      // Una hoja con solo encabezado no se congela ni lleva filtro.
      final sheet2 = files['xl/worksheets/sheet2.xml']!;
      expect(sheet2, isNot(contains('frozen')));
      expect(sheet2, isNot(contains('autoFilter')));

      expect(files['xl/styles.xml'], contains('formatCode="dd/mm/yyyy"'));
      expect(
        files['[Content_Types].xml'],
        contains('/xl/worksheets/sheet2.xml'),
      );
    });

    test('nombres de hoja repetidos', () {
      final files = unzipText(
        buildXlsx([
          XlsxSheet('Datos', rows: [const ['a']]),
          XlsxSheet('datos', rows: [const ['b']]),
        ]),
      );
      expect(files['xl/workbook.xml'], contains('name="datos (2)"'));
    });
  });

  group('libro de Cuentas Claras', () {
    final cats = [
      const Category(
        id: 1,
        name: 'Hogar',
        kind: TxnKind.expense,
        icon: 'home',
        color: 0xFF0F766E,
      ),
      const Category(
        id: 2,
        name: 'Despensa',
        kind: TxnKind.expense,
        icon: 'cart',
        color: 0xFF0F766E,
        parentId: 1,
      ),
      const Category(
        id: 3,
        name: 'Luz',
        kind: TxnKind.expense,
        icon: 'bolt',
        color: 0xFF0F766E,
        parentId: 1,
      ),
      const Category(
        id: 4,
        name: 'Mascotas',
        kind: TxnKind.expense,
        icon: 'pets',
        color: 0xFF0F766E,
      ),
      const Category(
        id: 5,
        name: 'Sueldo',
        kind: TxnKind.income,
        icon: 'work',
        color: 0xFF0F766E,
      ),
      const Category(
        id: 6,
        name: 'Ahorro',
        kind: TxnKind.saving,
        icon: 'savings',
        color: 0xFF0F766E,
      ),
    ];

    Txn t(
      DateTime date,
      int cents,
      int cat, {
      TxnKind kind = TxnKind.expense,
      Nature nature = Nature.variable,
    }) => Txn(
      date: date,
      kind: kind,
      nature: nature,
      categoryId: cat,
      amountCents: cents,
      createdAt: DateTime(2026, 12, 7),
    );

    final txns = [
      t(d(2025, 12, 31), 10000, 4),
      t(d(2026, 1, 15), 2000000, 5, kind: TxnKind.income, nature: Nature.fixed),
      t(d(2026, 1, 16), 150000, 2),
      t(d(2026, 1, 20), 45000, 3, nature: Nature.fixed),
      t(d(2026, 1, 30), 300000, 6, kind: TxnKind.saving),
      t(d(2026, 3, 2), 25000, 4, nature: Nature.oneTime),
      t(d(2026, 3, 5), 50000, 6, kind: TxnKind.withdrawal),
    ];

    List<XlsxSheet> sheets({int? year, bool balances = false}) =>
        XlsxExport.sheets(
          txns: txns,
          debtMoves: const [],
          categories: cats,
          recurring: const [],
          debts: [
            Debt(
              id: 1,
              name: 'BBVA Azul',
              type: DebtType.card,
              openingCents: 0,
              openingDate: d(2026, 1, 1),
            ),
          ],
          accounts: [
            Account(
              id: 1,
              name: 'BBVA débito',
              type: AccountType.debit,
              openingCents: 0,
              openingDate: d(2026, 1, 1),
            ),
          ],
          accountBalances: balances ? const {1: 1250000} : const {},
          debtBalances: balances ? const {1: 300000} : const {},
          today: d(2026, 12, 7),
          year: year,
        );

    test('nombre del archivo', () {
      expect(
        XlsxExport.suggestedFileName(DateTime(2026, 12, 7), year: 2026),
        'CuentasClaras-2026.xlsx',
      );
      expect(
        XlsxExport.suggestedFileName(DateTime(2026, 12, 7)),
        'CuentasClaras-todo-2026-12-07.xlsx',
      );
    });

    test('de un año: movimientos de ese año, 12 meses y totales', () {
      final s = sheets(year: 2026);
      expect(s.map((x) => x.name), ['Movimientos', 'Por mes', 'Por categoría']);

      final movs = s[0].rows;
      expect(movs.first.first, 'Fecha');
      expect(movs, hasLength(1 + 6), reason: 'sin el de 2025');
      expect(movs[1][0], d(2026, 1, 15));
      expect(movs[1][6], const Cents(2000000));

      final months = s[1].rows;
      expect(months, hasLength(1 + 12 + 1));
      expect(months[1], [
        'ene 2026',
        const Cents(2000000),
        const Cents(195000),
        const Cents(1805000),
        const Percent(1805000 / 2000000),
        const Cents(300000),
        const Cents(45000),
        const Cents(150000),
        const Cents(0),
      ]);
      expect(months[2][4], isNull, reason: 'sin ingresos no hay %');
      expect(months[3][5], const Cents(-50000), reason: 'retiro');
      expect(months.last[0], 'Total');
      expect(months.last[2], const Cents(220000));
      expect(s[1].boldRows, {13});

      final cats = s[2].rows;
      expect(cats.first, [
        'Categoría',
        'Subcategoría',
        'ene',
        'feb',
        'mar',
        'abr',
        'may',
        'jun',
        'jul',
        'ago',
        'sep',
        'oct',
        'nov',
        'dic',
        'Total',
      ]);
      // En el orden de la app: Hogar con sus subcategorías y luego Mascotas.
      expect([for (final r in cats.skip(1)) (r[0], r[1])], [
        ('Hogar', 'Despensa'),
        ('Hogar', 'Luz'),
        ('Mascotas', ''),
        ('Total', ''),
      ]);
      expect(cats[1][2], const Cents(150000));
      expect(cats[1][3], isNull);
      expect(cats[3][4], const Cents(25000));
      expect(cats.last.last, const Cents(220000));
    });

    test('con todo: del primer al último mes y categorías por año', () {
      final s = sheets();
      expect(s[0].rows, hasLength(1 + 7));
      final months = s[1].rows;
      expect([for (final r in months) r[0]], [
        'Mes',
        'dic 2025',
        'ene 2026',
        'feb 2026',
        'mar 2026',
        'Total',
      ]);
      expect(s[2].rows.first, ['Categoría', 'Subcategoría', '2025', '2026', 'Total']);
      expect(s[2].rows.last.last, const Cents(230000));
    });

    test('cuentas y deudas con su saldo de hoy', () {
      final s = sheets(year: 2026, balances: true);
      expect(s.last.name, 'Cuentas y deudas');
      final rows = s.last.rows;
      expect(rows.first, ['Nombre', 'Tipo', 'Saldo al 7 dic 2026']);
      expect(rows[1], ['BBVA débito', 'Cuenta · Débito', const Cents(1250000)]);
      expect(rows[2], ['Tienes', '', const Cents(1250000)]);
      expect(rows[4], [
        'BBVA Azul',
        'Deuda · Tarjeta de crédito',
        const Cents(300000),
      ]);
      expect(rows[5], ['Debes', '', const Cents(300000)]);
      expect(rows.last, [
        'Neto (tienes menos debes)',
        '',
        const Cents(950000),
      ]);
      expect(s.last.boldRows, {2, 5, 7});
    });

    test('el archivo se arma completo', () {
      final files = unzipText(
        XlsxExport.bytes(
          txns: txns,
          debtMoves: const [],
          categories: cats,
          recurring: const [],
          debts: const [],
          today: d(2026, 12, 7),
          year: 2026,
        ),
      );
      expect(files.keys, contains('xl/worksheets/sheet3.xml'));
      expect(files['xl/workbook.xml'], contains('name="Por categoría"'));
      expect(files['xl/worksheets/sheet1.xml'], contains('Despensa'));
    });
  });
}

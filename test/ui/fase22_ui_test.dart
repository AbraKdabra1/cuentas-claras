import 'package:cuentas_claras/data/xlsx_report.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_files.dart';
import '../support/harness.dart';
import '../support/test_state.dart';
import '../support/unzip.dart';

void main() {
  testWidgets('Ajustes exporta el libro de Excel del año y el de todo', (
    tester,
  ) async {
    final files = useFakeFiles();
    await pumpApp(
      tester,
      seed: (s) => s.saveTxn(
        txn(s, date: d(2026, 10, 18), cents: 4500, category: 'Restaurantes'),
      ),
    );
    await openTab(tester, 'Ajustes');
    final year = find.byKey(const ValueKey('xlsx-year'));
    await scrollDown(tester, year, 300);
    expect(find.text('Libro de Excel de 2026'), findsOneWidget);

    await tapAndSettle(tester, year);
    expect(find.text('Libro de Excel guardado'), findsOneWidget);
    final saved = files.saved.single;
    expect(saved.fileName, 'CuentasClaras-2026.xlsx');
    expect(saved.mimeType, XlsxExport.mimeType);
    final parts = unzipText(saved.bytes);
    expect(parts['xl/workbook.xml'], contains('name="Movimientos"'));
    expect(parts['xl/worksheets/sheet1.xml'], contains('Restaurantes'));

    final all = find.byKey(const ValueKey('xlsx-all'));
    await scrollDown(tester, all, 100);
    await tapAndSettle(tester, all);
    expect(files.saved.last.fileName, 'CuentasClaras-todo-2026-10-19.xlsx');
  });
}

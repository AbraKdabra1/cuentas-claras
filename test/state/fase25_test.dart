import 'dart:convert';

import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/state/pc_page.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

void main() {
  test('escapar HTML y leer el mes', () {
    expect(
      htmlEscape('<b>"Tacos" & \'más\'</b>'),
      '&lt;b&gt;&quot;Tacos&quot; &amp; &#39;más&#39;&lt;/b&gt;',
    );
    expect(parseYearMonth('2026-03'), DateTime.utc(2026, 3));
    expect(parseYearMonth('2026-13'), isNull);
    expect(parseYearMonth('marzo'), isNull);
    expect(parseYearMonth(null), isNull);
  });

  test('la página de entrada pide el código', () {
    final html = pcLoginHtml(error: 'Código <incorrecto>');
    expect(html, startsWith('<!DOCTYPE html>'));
    expect(html, contains('<form method="post" action="/entrar">'));
    expect(html, contains('name="codigo"'));
    expect(html, contains('Código &lt;incorrecto&gt;'));
    expect(html, isNot(contains('<script')));
  });

  group('con la app', () {
    late AppState s;

    setUp(() async => s = await openTestState());
    tearDown(() => s.repo.close());

    test('el panel del mes con lo de \$, categorías y movimientos', () async {
      await s.registerPayday(cents: 1000000, date: d(2026, 10, 15));
      await s.saveTxn(
        txn(
          s,
          date: d(2026, 10, 18),
          cents: 4500,
          category: 'Restaurantes',
          note: '<script>alert(1)</script>',
        ),
      );
      await s.saveTxn(
        txn(
          s,
          date: d(2026, 9, 2),
          cents: 1000,
          category: 'Mascotas',
        ).copyWith(
          currency: () => 'USD',
          foreignCents: () => 56,
          rateE4: () => 178500,
        ),
      );

      final d1 = s.pcDashboard();
      expect(d1.month, DateTime.utc(2026, 10));
      expect(d1.freeTitle, startsWith('Te queda el'));
      expect(d1.income, 1000000);
      expect(d1.expense, 4500);
      expect(d1.movements, hasLength(2));
      expect(d1.categories.single.name, 'Comida');
      expect(d1.yearRows, hasLength(12));
      expect(d1.yearRows[9].expense, 4500);
      expect(d1.yearRows[8].expense, 1000);

      final html = pcDashboardHtml(d1);
      expect(html, contains('octubre 2026'));
      expect(html, contains('href="/?mes=2026-09"'));
      expect(html, contains('href="/?mes=2026-11"'));
      expect(html, contains('/descargar?que=excel&amp;anio=2026'));
      expect(html, contains('&lt;script&gt;alert(1)&lt;/script&gt;'));
      expect(html, isNot(contains('<script')));
      expect(html, contains('Comida › Restaurantes'));

      final sep = s.pcDashboard(month: DateTime.utc(2026, 9));
      final mov = sep.movements.single;
      expect(mov.foreign, '0.56 USD');
      expect(pcDashboardHtml(sep), contains('(0.56 USD)'));
    });

    test('las descargas de la PC', () async {
      await s.saveTxn(
        txn(s, date: d(2026, 10, 18), cents: 4500, category: 'Restaurantes'),
      );
      final excel = await s.pcDownload('excel', 2026);
      expect(excel!.name, 'CuentasClaras-2026.xlsx');
      expect(excel.bytes.take(2), [0x50, 0x4B], reason: 'un .zip: "PK"');

      final csv = await s.pcDownload('csv', null);
      expect(csv!.name, startsWith('CuentasClaras-movimientos-todo-'));
      expect(utf8.decode(csv.bytes.skip(3).toList()), contains('Restaurantes'));

      expect(s.lastBackup, isNull);
      final backup = await s.pcDownload('respaldo', null);
      // Ya está en la PC: cuenta como respaldo (§5y).
      expect(s.lastBackup, s.today);
      expect(backup!.mimeType, 'application/json');
      final json = jsonDecode(utf8.decode(backup.bytes)) as Map;
      expect(json['txns'], hasLength(1));

      expect(await s.pcDownload('otra cosa', null), isNull);
    });
  });
}

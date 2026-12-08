import 'dart:convert';

import 'package:cuentas_claras/data/backup.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/data/repository.dart';
import 'package:cuentas_claras/data/xlsx.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

void main() {
  late AppState s;

  setUp(() async => s = await openTestState());
  tearDown(() => s.repo.close());

  Txn dollars(int foreignCents, int rateE4) => txn(
    s,
    date: d(2026, 10, 18),
    cents: (foreignCents * rateE4 / 10000).round(),
    category: 'Apps y software',
    note: 'Dominio',
  ).copyWith(
    currency: () => 'USD',
    foreignCents: () => foreignCents,
    rateE4: () => rateE4,
  );

  test('un gasto en dólares cuenta en pesos y guarda lo original', () async {
    await s.rememberRate('USD', 178500);
    await s.saveTxn(dollars(2000, 178500));
    final t = s.txns.single;
    expect(t.amountCents, 35700);
    expect((t.currency, t.foreignCents, t.rateE4), ('USD', 2000, 178500));
    expect(t.isForeign, isTrue);
    expect(s.lastRate('USD'), 178500);
    expect(s.settings[SettingKeys.fxRate('USD')], '178500');
    expect(s.lastRate('EUR'), isNull);
  });

  test('el respaldo conserva la moneda', () async {
    await s.saveTxn(dollars(2000, 178500));
    final bytes = await Backup.toJsonBytes(s.repo);
    final other = await openTestState();
    addTearDown(other.repo.close);
    await other.restoreBackup(bytes);
    final t = other.txns.single;
    expect((t.amountCents, t.currency, t.foreignCents, t.rateE4), (
      35700,
      'USD',
      2000,
      178500,
    ));
    final json = jsonDecode(utf8.decode(bytes)) as Map;
    expect((json['txns'] as List).single['currency'], 'USD');
  });

  test('CSV y Excel: columnas de la moneda solo si hay movimientos en otra '
      'moneda', () async {
    String csv() => CsvExport.build(
      txns: s.txns,
      debtMoves: s.debtMoves,
      categories: s.categories,
      recurring: s.recurring,
      debts: s.debts,
    );
    await s.saveTxn(
      txn(s, date: d(2026, 10, 17), cents: 4500, category: 'Restaurantes'),
    );
    expect(csv().split('\r\n').first, endsWith(',Cuenta'));

    await s.saveTxn(dollars(2000, 178500));
    final lines = csv().split('\r\n');
    expect(
      lines.first,
      endsWith(',Cuenta,Moneda original,Monto original,Tipo de cambio'),
    );
    expect(lines[1], endsWith(',,,'), reason: 'el de pesos, vacío');
    expect(lines[2], endsWith(',357.00,-357.00,,,,USD,20.00,17.8500'));

    final table = CsvExport.table(
      txns: s.txns,
      debtMoves: s.debtMoves,
      categories: s.categories,
      recurring: s.recurring,
      debts: s.debts,
    );
    expect(table.rows.last.sublist(11), [
      'USD',
      const Decimal(2000, 2),
      const Decimal(178500, 4),
    ]);
  });
}

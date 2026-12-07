import 'dart:convert';

import 'package:cuentas_claras/core/afore.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/data/repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

AforeInput aforeData({int balance = 15000000}) => AforeInput(
  balanceCents: balance,
  balanceDate: d(2026, 11, 30),
  monthlySalaryCents: 2000000,
  birth: d(2001, 5, 20),
);

/// Fase 20 (CLAUDE.md §5q): los datos de la AFORE en la app.
void main() {
  test('se guardan en ajustes, se proyectan y no suman a lo que tienes',
      () async {
    final s = await openTestState(clock: () => DateTime(2026, 12, 7, 10));
    addTearDown(s.repo.close);
    expect(s.afore, isNull);
    expect(s.aforeProjection, isNull);
    await s.saveAccount(
      Account(
        name: 'BBVA',
        type: AccountType.debit,
        openingCents: 500000,
        openingDate: s.today,
      ),
    );
    await s.saveAfore(aforeData());
    final a = s.afore!;
    expect((a.balanceCents, a.monthlySalaryCents, a.retireAge, a.returnBp), (
      15000000,
      2000000,
      65,
      400,
    ));
    expect(a.birth, d(2001, 5, 20));
    expect(s.settings[SettingKeys.aforeBalanceDate], '2026-11-30');
    final p = s.aforeProjection!;
    expect(p.months, 473);
    expect(p.balanceAtRetirement, closeTo(417651807, 2));
    // Aparte: no cambia Tienes, el neto ni el ahorro.
    expect(s.totalInAccounts, 500000);
    expect(s.savingsTotal, 0);
  });

  test('entran al respaldo y "Borrar todo" los borra', () async {
    final s = await openTestState(clock: () => DateTime(2026, 12, 7, 10));
    addTearDown(s.repo.close);
    await s.saveAfore(aforeData(balance: 100000));
    final snap = await s.repo.exportSnapshot();

    final other = await openTestState(clock: () => DateTime(2026, 12, 7, 10));
    addTearDown(other.repo.close);
    await other.restoreBackup(utf8.encode(jsonEncode(snap)));
    expect(other.afore!.balanceCents, 100000);

    await s.resetAll();
    expect(s.afore, isNull);
    for (final key in SettingKeys.afore) {
      expect(s.settings.containsKey(key), isFalse, reason: key);
    }
  });
}

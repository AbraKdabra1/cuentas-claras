import 'dart:convert';

import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/backup.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

/// Palomitas de la vista Quincena con la BD (CLAUDE.md §5d).
void main() {
  late AppState s;

  setUp(() async {
    s = await openTestState();
    await s.saveRecurring(
      Recurring(
        name: 'Canva',
        kind: TxnKind.expense,
        categoryId: categoryId(s, 'Suscripciones'),
        amountCents: 15000,
        frequency: Frequency.monthly,
        day: 3,
        startDate: d(2026, 10, 3),
      ),
    );
  });
  tearDown(() => s.repo.close());

  Future<void> toggle(bool done) {
    final q = s.quincena;
    return s.setSetAside(s.planFor(q).items.single, q, done);
  }

  test('palomear guarda la parte y no registra movimientos', () async {
    final txnsBefore = s.txns.length;
    await toggle(true);
    final m = s.setAsides.single;
    expect((m.quincena, m.amountCents), ('2026-10-1', 7500));
    expect(s.txns, hasLength(txnsBefore));
    expect(s.planFor(s.quincena).setAside, 7500);

    // Palomear dos veces no duplica.
    await toggle(true);
    expect(s.setAsides, hasLength(1));

    await toggle(false);
    expect(s.setAsides, isEmpty);
  });

  test('la quincena que se ve: moverse y regresar a la actual', () async {
    expect(s.quincena, s.currentQuincena);
    s.shiftQuincena(1);
    expect(s.quincena.key, '2026-10-2');
    s.shiftQuincena(-2);
    expect(s.quincena.key, '2026-09-2');
    s.setQuincena(s.currentQuincena);
    expect(s.quincena.key, '2026-10-1');
  });

  test('borrar el fijo borra sus palomitas', () async {
    await toggle(true);
    await s.deleteRecurring(s.recurring.single);
    expect(s.setAsides, isEmpty);
  });

  test('el respaldo incluye las palomitas', () async {
    await toggle(true);
    final bytes = await Backup.toJsonBytes(s.repo);
    final other = await openTestState();
    addTearDown(other.repo.close);
    await other.restoreBackup(bytes);
    expect(other.setAsides.single.amountCents, 7500);
    expect(other.planFor(other.quincena).items.single.done, isTrue);

    // Un respaldo de antes de la v4 no trae palomitas.
    final snap = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>
      ..remove('set_asides')
      ..['db_version'] = 3;
    await other.restoreBackup(utf8.encode(jsonEncode(snap)));
    expect(other.setAsides, isEmpty);
  });
}

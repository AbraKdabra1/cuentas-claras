import 'dart:convert';

import 'package:cuentas_claras/data/backup.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/state/calendar.dart';
import 'package:cuentas_claras/state/pc_page.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

Future<int> _lend(
  AppState s, {
  String name = 'Juan',
  int cents = 50000,
  DateTime? date,
  DateTime? due,
  int? account,
}) => s.addLending(
  Lending(name: name, openingDate: date ?? s.today, dueDate: due),
  first: LendingMove(
    lendingId: 0,
    date: date ?? s.today,
    kind: LendingMoveKind.lend,
    amountCents: cents,
    accountId: account,
    createdAt: s.clock(),
  ),
);

Future<void> _collect(
  AppState s,
  int id,
  int cents, {
  DateTime? date,
  int? account,
}) => s.saveLendingMove(
  LendingMove(
    lendingId: id,
    date: date ?? s.today,
    kind: LendingMoveKind.collect,
    amountCents: -cents,
    accountId: account,
    createdAt: s.clock(),
  ),
);

Future<int> _account(AppState s, String name, AccountType type, int cents) =>
    s.saveAccount(
      Account(
        name: name,
        type: type,
        openingCents: cents,
        openingDate: d(2026, 10, 1),
      ),
    );

int _balance(AppState s, int id) =>
    s.accountStatusOf(s.accountById(id)!).balanceCents;

/// Fase 36 (CLAUDE.md §5af). Hoy es lunes 19 de octubre; cobró $10,000 el 15.
void main() {
  late AppState s;
  setUp(() async {
    s = await openTestState();
    await s.registerPayday(cents: 1000000, date: d(2026, 10, 15));
  });
  tearDown(() => s.repo.close());

  test('prestar baja lo libre y la cuenta sin ser gasto; cobrar los sube sin '
      'ser ingreso', () async {
    final bank = await _account(s, 'BBVA', AccountType.debit, 800000);
    final id = await _lend(s, account: bank);
    expect(s.periodNow!.free, 950000);
    expect(s.periodNow!.expense, 0);
    expect(_balance(s, bank), 750000);
    expect(s.lendingById(id)!.owedCents, 50000);
    expect(s.txns, hasLength(1), reason: 'no es un movimiento');

    await _collect(s, id, 20000, account: bank);
    expect(s.periodNow!.free, 970000);
    expect(s.periodNow!.income, 1000000);
    expect(_balance(s, bank), 770000);
    final st = s.lendingById(id)!;
    expect((st.owedCents, st.paidCents, st.settled), (30000, 20000, false));
    expect(st.paidRatio, closeTo(0.4, 0.001));
    expect(s.accountStatusOf(s.accountById(bank)!).history, hasLength(2));

    await _collect(s, id, 30000);
    expect(s.lendingById(id)!.settled, isTrue);
    expect(s.openLendings, isEmpty);
    expect(s.periodNow!.free, 1000000);
  });

  test('lo que ya le debía y lo que da por perdido no mueven nada', () async {
    final id = await s.addLending(
      Lending(name: 'Ana', openingCents: 80000, openingDate: s.today),
    );
    expect(s.periodNow!.free, 1000000);
    expect(s.totalLentCents, 80000);
    await _collect(s, id, 30000);
    expect(s.periodNow!.free, 1030000, reason: 'lo que le pagan sí entra');

    await s.forgiveLending(s.lendingById(id)!);
    final st = s.lendingById(id)!;
    expect((st.owedCents, st.forgivenCents), (0, 50000));
    expect(s.periodNow!.free, 1030000);
  });

  test('desde una cuenta de ahorro no cambia lo libre', () async {
    final box = await _account(s, 'Caja', AccountType.savings, 300000);
    final id = await _lend(s, account: box);
    expect(s.periodNow!.free, 1000000);
    expect(_balance(s, box), 250000);
    // Si se lo pagan a la de gastar, ese dinero ya es para gastar.
    final bank = await _account(s, 'BBVA', AccountType.debit, 0);
    await _collect(s, id, 50000, account: bank);
    expect(s.periodNow!.free, 1050000);
  });

  test('en un periodo cerrado cambia lo que pasó al siguiente', () async {
    await s.registerPayday(cents: 1000000, date: d(2026, 10, 1));
    expect(s.periodNow!.carry, 1000000);
    final id = await _lend(s, date: d(2026, 10, 5));
    expect(s.periodNow!.carry, 950000);
    expect(s.periodNow!.free, 1950000);
    await _collect(s, id, 50000, date: d(2026, 10, 10));
    expect(s.periodNow!.carry, 1000000);
    // Lo que sale del ahorro tampoco cuenta ahí (la consulta SQL).
    final box = await _account(s, 'Caja', AccountType.savings, 300000);
    await _lend(s, name: 'Eva', date: d(2026, 10, 6), account: box);
    expect(s.periodNow!.carry, 1000000);
  });

  test('orden: primero quien quedó de pagar antes; los demás, de mayor a '
      'menor', () async {
    await _lend(s, name: 'Sin fecha', cents: 90000);
    await _lend(s, name: 'Poco', cents: 1000);
    await _lend(s, name: 'Después', due: d(2026, 12, 1));
    await _lend(s, name: 'Antes', due: d(2026, 11, 1));
    expect(
      [for (final l in s.openLendings) l.lending.name],
      ['Antes', 'Después', 'Sin fecha', 'Poco'],
    );
  });

  test('avisa el día que quedó de pagar y sale en el calendario sin '
      'sumarse', () async {
    final id = await _lend(s, due: d(2026, 10, 25));
    final r = s.pendingReminders.singleWhere(
      (r) => r.payload == 'prestamo:$id',
    );
    expect(r.title, r'Hoy quedó de pagarte Juan: $500');
    expect(r.when, DateTime(2026, 10, 25, 9));
    s.openFromReminder(r.payload);
    expect(s.lendingJump.value, id);

    final c = s.calendarFor(d(2026, 10, 1));
    final item = c.itemsOn(d(2026, 10, 25)).single;
    expect((item.kind, item.cents), (CalendarKind.lendingDue, 50000));
    expect((item.into, item.out), (0, 0));
    expect(c.atPayday, s.periodNow!.free);

    // Con el interruptor de pagos apagado, o ya pagado, no avisa.
    await s.setRemindPayments(false);
    expect(s.pendingReminders.where((r) => r.payload.startsWith('pre')), []);
    await s.setRemindPayments(true);
    await _collect(s, id, 50000);
    expect(s.pendingReminders.where((r) => r.payload.startsWith('pre')), []);
    expect(s.calendarFor(d(2026, 10, 1)).itemsOn(d(2026, 10, 25)), isEmpty);
  });

  test('borrar a alguien, un mes y todo', () async {
    final id = await _lend(s);
    await _lend(s, name: 'Ana', date: d(2026, 9, 10));
    await s.deleteLending(s.lendingById(id)!.lending);
    expect(s.periodNow!.free, 1000000);
    expect(s.lendingMoves, hasLength(1));

    expect(s.countInMonth(d(2026, 9, 1)).lendingMoves, 1);
    expect(await s.deleteMonth(d(2026, 9, 1)), 1);
    expect(s.lendingMoves, isEmpty);
    expect(s.lendings.single.name, 'Ana');

    await s.resetAll();
    expect(s.lendings, isEmpty);
  });

  test('una cuenta con préstamos se archiva en vez de borrarse', () async {
    final bank = await _account(s, 'BBVA', AccountType.debit, 0);
    await _lend(s, account: bank);
    expect(await s.deleteOrArchiveAccount(s.accountById(bank)!), isTrue);
  });

  test('respaldo: ida y vuelta, y uno de la v13 sin las tablas', () async {
    final id = await _lend(s, due: d(2026, 11, 1));
    await _collect(s, id, 10000);
    final bytes = await Backup.toJsonBytes(s.repo);
    final other = await openTestState();
    await other.restoreBackup(bytes);
    expect(other.lendingStatuses.single.owedCents, 40000);
    expect(other.lendings.single.dueDate, d(2026, 11, 1));
    expect(other.periodNow!.free, s.periodNow!.free);

    final old = (jsonDecode(utf8.decode(bytes)) as Map<String, Object?>)
      ..['db_version'] = 13
      ..remove('lendings')
      ..remove('lending_moves');
    await other.restoreBackup(utf8.encode(jsonEncode(old)));
    expect(other.lendings, isEmpty);
    expect(other.periodNow!.free, 1000000);
    await other.repo.close();
  });

  test('CSV, Excel y PC', () async {
    final id = await _lend(s);
    await _collect(s, id, 20000);
    final file = await s.pcDownload('csv', 2026);
    final lines = utf8.decode(file!.bytes).split('\r\n');
    expect(lines.where((l) => l.contains('Me deben')), [
      '2026-10-19,Me deben,Te pagó,,,,200.00,,,Juan,',
      '2026-10-19,Me deben,Le prestaste,,,,500.00,,,Juan,',
    ]);
    expect(s.xlsxBytes(year: 2026), isNotEmpty);
    final html = pcDashboardHtml(s.pcDashboard());
    expect(html, contains('Te deben (aparte)'));
    expect(html, contains(r'$300'));
  });
}

import 'dart:convert';

import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/backup.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/data/repository.dart';
import 'package:cuentas_claras/state/accounts.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

/// Fase 18 (CLAUDE.md §5o): cuentas, saldos, transferencias y rendimiento.

Account account(
  String name,
  AccountType type, {
  int cents = 0,
  DateTime? opening,
  int? gatBp,
  bool main = false,
}) => Account(
  name: name,
  type: type,
  openingCents: cents,
  openingDate: opening ?? d(2026, 10, 19),
  gatBp: gatBp,
  main: main,
);

void main() {
  group('puras', () {
    final debit = account('BBVA', AccountType.debit, cents: 500000)
        .copyWith(id: 1);
    final box = account('Mercado Pago', AccountType.savings, cents: 1000000)
        .copyWith(id: 2);
    Txn t(
      TxnKind kind,
      int cents, {
      int? from,
      int? to,
      DateTime? date,
    }) => Txn(
      date: date ?? d(2026, 10, 20),
      kind: kind,
      nature: Nature.variable,
      categoryId: 1,
      amountCents: cents,
      createdAt: DateTime(2026, 10, 20),
      accountId: from,
      toAccountId: to,
    );

    test('saldo: inicial más lo fechado desde ese día', () {
      final txns = [
        t(TxnKind.income, 1500000, from: 1),
        t(TxnKind.expense, 45000, from: 1),
        t(TxnKind.saving, 200000, from: 1, to: 2),
        t(TxnKind.withdrawal, 50000, from: 2, to: 1),
        // Antes de agregar la cuenta: ya está en su saldo inicial.
        t(TxnKind.expense, 99900, from: 1, date: d(2026, 10, 18)),
        // Sin cuenta: no mueve nada.
        t(TxnKind.expense, 12300),
      ];
      final moves = [
        AccountMove(
          accountId: 2,
          date: d(2026, 10, 31),
          kind: AccountMoveKind.earning,
          amountCents: 8750,
          createdAt: DateTime(2026, 10, 31),
        ),
      ];
      final debtMoves = [
        DebtMove(
          debtId: 7,
          date: d(2026, 10, 25),
          kind: DebtMoveKind.payment,
          amountCents: -100000,
          createdAt: DateTime(2026, 10, 25),
          accountId: 1,
        ),
      ];
      final a = accountStatus(
        debit,
        txns: txns,
        moves: moves,
        debtMoves: debtMoves,
      );
      expect(a.balanceCents, 500000 + 1500000 - 45000 - 200000 + 50000 - 100000);
      expect(a.history, hasLength(5));
      expect(a.history.first.debtMove, isNotNull); // el más reciente
      final b = accountStatus(
        box.copyWith(gatBp: () => 1050),
        txns: txns,
        moves: moves,
        debtMoves: debtMoves,
      );
      expect(b.balanceCents, 1000000 + 200000 - 50000 + 8750);
      // 11,587.50 × 10.5 % ÷ 12 = 101.39: ≈ $101 al mes.
      expect(b.monthlyYieldCents, 10100);
    });

    test('rendimiento estimado, GAT y tipo de transferencia', () {
      expect(estimatedMonthlyYield(1000000, 1050), 8800);
      expect(estimatedMonthlyYield(0, 1050), 0);
      expect(estimatedMonthlyYield(-500, 1050), 0);
      expect(formatGat(1050), 'GAT 10.5 %');
      expect(formatGat(1000), 'GAT 10 %');
      expect(formatGat(1025), 'GAT 10.25 %');
      expect(parseGat('10,5 %'), 1050);
      expect(parseGat('9'), 900);
      expect(parseGat('abc'), isNull);
      expect(parseGat('150'), isNull);
      final cash = account('Efectivo', AccountType.cash).copyWith(id: 3);
      final fund = account('Cetes', AccountType.investment).copyWith(id: 4);
      expect(transferKind(debit, box), TransferKind.saving);
      expect(transferKind(box, cash), TransferKind.withdrawal);
      expect(transferKind(debit, cash), TransferKind.neutral);
      expect(transferKind(box, fund), TransferKind.neutral);
    });

    test('lo apartado sin cuenta', () {
      final txns = [
        t(TxnKind.saving, 300000),
        t(TxnKind.saving, 200000, from: 1, to: 2), // ya en una cuenta
        t(TxnKind.withdrawal, 50000),
      ];
      expect(unassignedSaved(txns), 250000);
      expect(unassignedSaved(txns, absorbedCents: 250000), 0);
      expect(unassignedSaved(txns, absorbedCents: 999999), 0);
    });
  });

  group('con base de datos', () {
    late AppState s;

    setUp(() async => s = await openTestState());
    tearDown(() => s.repo.close());

    Future<Account> add(
      String name,
      AccountType type, {
      int cents = 0,
      bool main = false,
      int? gatBp,
    }) async {
      final id = await s.saveAccount(
        account(name, type, cents: cents, main: main, gatBp: gatBp),
      );
      return s.accountById(id)!;
    }

    test('sin cuentas no cambia nada', () {
      expect(s.hasAccounts, isFalse);
      expect(s.mainAccount, isNull);
      expect(s.defaultAccountsFor(TxnKind.expense), (from: null, to: null));
      expect(s.totalInAccounts, 0);
    });

    test('la primera para gastar es la principal; se puede cambiar y pasa a '
        'la siguiente si se archiva', () async {
      final box = await add('Mercado Pago', AccountType.savings);
      expect(s.mainAccount, isNull, reason: 'una de ahorro no es principal');
      final bbva = await add('BBVA', AccountType.debit, cents: 500000);
      expect(s.mainAccount?.id, bbva.id);
      final cash = await add('Efectivo', AccountType.cash, main: true);
      expect(s.mainAccount?.id, cash.id);
      expect(s.accounts.where((a) => a.main), hasLength(1));
      expect(s.activeAccounts.map((a) => a.name), [
        'BBVA',
        'Efectivo',
        'Mercado Pago',
      ]);

      // Con un movimiento se archiva y deja de ser la principal.
      await s.saveTxn(
        txn(
          s,
          date: s.today,
          cents: 5000,
          category: 'Restaurantes',
        ).copyWith(accountId: () => cash.id),
      );
      expect(await s.deleteOrArchiveAccount(s.accountById(cash.id)!), isTrue);
      expect(s.accountById(cash.id)!.archived, isTrue);
      expect(s.mainAccount?.id, bbva.id);
      // Sin movimientos, se borra.
      expect(await s.deleteOrArchiveAccount(box), isFalse);
      expect(s.accountById(box.id), isNull);
    });

    test('los fijos, "Ya lo pagué" y el cobro usan la principal; una compra '
        'con tarjeta no lleva cuenta', () async {
      final bbva = await add('BBVA', AccountType.debit, cents: 1000000);
      final box = await add('Mercado Pago', AccountType.savings);
      final cardId = await s.saveDebt(
        Debt(
          name: 'BBVA Azul',
          type: DebtType.card,
          openingCents: 0,
          openingDate: s.today,
        ),
      );
      Recurring fixed(String name, TxnKind kind, String cat, {int? debtId}) =>
          Recurring(
            name: name,
            kind: kind,
            categoryId: categoryId(s, cat),
            amountCents: 10000,
            frequency: Frequency.monthly,
            day: 19,
            startDate: s.today,
            debtId: debtId,
          );
      await s.saveRecurring(fixed('Netflix', TxnKind.expense, 'Streaming'));
      await s.saveRecurring(
        fixed('Spotify', TxnKind.expense, 'Streaming', debtId: cardId),
      );
      await s.saveRecurring(fixed('Ahorro', TxnKind.saving, 'Ahorro'));
      Txn of(String note) => s.txns.firstWhere((t) => t.note == note);
      expect(of('Netflix').accountId, bbva.id);
      expect(of('Spotify').accountId, isNull);
      expect((of('Ahorro').accountId, of('Ahorro').toAccountId), (
        bbva.id,
        box.id,
      ));
      expect(
        s.accountStatusOf(bbva).balanceCents,
        1000000 - 10000 - 10000,
      );
      expect(s.accountStatusOf(box).balanceCents, 10000);

      await s.registerPayday(cents: 1500000, date: s.today);
      final payday = s.txns.firstWhere((t) => t.kind == TxnKind.income);
      expect(payday.accountId, bbva.id);
    });

    test('transferir: apartado, retiro o transferencia neutra', () async {
      final bbva = await add('BBVA', AccountType.debit, cents: 1000000);
      final cash = await add('Efectivo', AccountType.cash);
      final box = await add('Mercado Pago', AccountType.savings);

      expect(
        await s.transfer(from: bbva, to: box, cents: 200000, date: s.today),
        TransferKind.saving,
      );
      final saving = s.txns.single;
      expect(
        (saving.kind, saving.accountId, saving.toAccountId),
        (TxnKind.saving, bbva.id, box.id),
      );
      expect(
        await s.transfer(from: box, to: cash, cents: 50000, date: s.today),
        TransferKind.withdrawal,
      );
      expect(
        await s.transfer(from: bbva, to: cash, cents: 30000, date: s.today),
        TransferKind.neutral,
      );
      expect(s.accountMoves, hasLength(2));
      expect(s.txns, hasLength(2), reason: 'la neutra no es movimiento');
      int balance(Account a) => s.accountStatusOf(a).balanceCents;
      expect(balance(bbva), 1000000 - 200000 - 30000);
      expect(balance(cash), 50000 + 30000);
      expect(balance(box), 200000 - 50000);
      expect(s.totalInAccounts, 1000000);
      expect(s.savingsTotal, 150000);

      // Borrar una mitad borra las dos.
      await s.deleteAccountMove(s.accountMoves.first);
      expect(s.accountMoves, isEmpty);
      expect(balance(bbva), 1000000 - 200000);
    });

    test('actualizar saldo: rendimiento en una de ahorro, ajuste en las '
        'demás', () async {
      final bbva = await add('BBVA', AccountType.debit, cents: 500000);
      final box = await add('Mercado Pago', AccountType.savings, cents: 1000000);
      expect(await s.updateAccountBalance(box, 1008750), 8750);
      expect(s.accountMoves.single.kind, AccountMoveKind.earning);
      expect(s.accountStatusOf(box).balanceCents, 1008750);
      expect(await s.updateAccountBalance(box, 1008750), 0);
      expect(await s.updateAccountBalance(bbva, 480000), -20000);
      expect(
        s.accountMoves.firstWhere((m) => m.accountId == bbva.id).kind,
        AccountMoveKind.adjust,
      );
      // El rendimiento no es ingreso: no cambia el mes.
      expect(s.txns, isEmpty);
    });

    test('lo apartado sin cuenta se pasa a la primera cuenta de ahorro', () async {
      await s.saveTxn(
        txn(
          s,
          date: d(2026, 10, 15),
          cents: 300000,
          category: 'Ahorro',
          kind: TxnKind.saving,
        ),
      );
      expect(s.unassignedSavedCents, 300000);
      expect(s.savingsTotal, 300000);
      final box = await add('Mercado Pago', AccountType.savings, cents: 300000);
      expect(s.savingsTotal, 600000, reason: 'aún sin pasar: cuenta doble');
      await s.absorbSavedInto(box, addToBalance: false);
      expect(s.unassignedSavedCents, 0);
      expect(s.savingsTotal, 300000);

      // "Súmalos": además sube su saldo.
      await s.saveTxn(
        txn(
          s,
          date: d(2026, 10, 16),
          cents: 100000,
          category: 'Ahorro',
          kind: TxnKind.saving,
        ),
      );
      await s.absorbSavedInto(box, addToBalance: true);
      expect(s.unassignedSavedCents, 0);
      expect(s.accountStatusOf(box).balanceCents, 400000);
    });

    test('pagos de deudas desde una cuenta y lo que debes', () async {
      final bbva = await add('BBVA', AccountType.debit, cents: 1000000);
      final moto = await s.saveDebt(
        Debt(
          name: 'Moto',
          type: DebtType.person,
          openingCents: 500000,
          openingDate: s.today,
        ),
      );
      final debt = s.debtById(moto)!;
      await s.addDebtPayment(
        debt,
        cents: 100000,
        date: s.today,
        countsAsExpense: false,
        accountId: bbva.id,
      );
      await s.addDebtPayment(
        debt,
        cents: 50000,
        date: s.today,
        countsAsExpense: true,
        accountId: bbva.id,
      );
      expect(s.accountStatusOf(bbva).balanceCents, 1000000 - 150000);
      expect(s.totalDebts, 350000);
    });

    test('borrar un mes y borrar todo', () async {
      final bbva = await add('BBVA', AccountType.debit, cents: 1000000);
      final cash = await add('Efectivo', AccountType.cash);
      await s.transfer(from: bbva, to: cash, cents: 1000, date: s.today);
      expect(s.countInMonth(s.today).accountMoves, 2);
      expect(await s.deleteMonth(s.today), 2);
      expect(s.accountMoves, isEmpty);
      expect(s.accounts, hasLength(2), reason: 'las cuentas se quedan');

      await s.repo.setSetting(SettingKeys.savingsAbsorbed, '5000');
      await s.resetAll();
      expect(s.accounts, isEmpty);
      expect(s.savingsAbsorbedCents, 0);
    });

    test('el respaldo y el CSV incluyen las cuentas', () async {
      final bbva = await add('BBVA', AccountType.debit, cents: 1000000);
      final box = await add('Mercado Pago', AccountType.savings, gatBp: 1050);
      await s.transfer(from: bbva, to: box, cents: 200000, date: s.today);
      await s.updateAccountBalance(box, 201000);
      await s.saveTxn(
        txn(
          s,
          date: s.today,
          cents: 4500,
          category: 'Restaurantes',
          note: 'Tacos',
        ).copyWith(accountId: () => bbva.id),
      );

      final bytes = await Backup.toJsonBytes(s.repo);
      final other = await openTestState();
      addTearDown(other.repo.close);
      await other.restoreBackup(bytes);
      expect(other.accounts.map((a) => (a.name, a.gatBp)), [
        ('BBVA', null),
        ('Mercado Pago', 1050),
      ]);
      expect(other.accountMoves, hasLength(1));
      expect(
        other.accountStatusOf(other.accounts.first).balanceCents,
        s.accountStatusOf(bbva).balanceCents,
      );

      // Un respaldo de antes de las cuentas se restaura sin ellas.
      final snap = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>
        ..remove('accounts')
        ..remove('account_moves')
        ..['db_version'] = 7;
      await other.restoreBackup(utf8.encode(jsonEncode(snap)));
      expect(other.accounts, isEmpty);
      expect(other.txns, hasLength(2));

      final lines = CsvExport.build(
        txns: s.txns,
        debtMoves: s.debtMoves,
        categories: s.categories,
        recurring: s.recurring,
        debts: s.debts,
        accounts: s.accounts,
        accountMoves: s.accountMoves,
      ).split('\r\n');
      expect(lines.first, endsWith(',Cuenta'));
      expect(lines, contains(endsWith(',Tacos,45.00,-45.00,,,BBVA')));
      expect(lines, contains(endsWith(',,,BBVA › Mercado Pago')));
      expect(
        lines,
        contains('2026-10-19,Cuenta,Rendimiento,,,,10.00,,,,Mercado Pago'),
      );
    });
  });
}

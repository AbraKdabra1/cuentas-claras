import 'dart:convert';

import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/state/goals.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

final today = d(2026, 10, 19);

Goal goal({
  int target = 1200000,
  DateTime? date,
  int opening = 0,
  bool closed = false,
}) => Goal(
  id: 1,
  name: 'Viaje',
  targetCents: target,
  targetDate: date,
  openingCents: opening,
  closed: closed,
  createdAt: DateTime(2026),
);

Txn move(DateTime date, int cents, {bool out = false, int goalId = 1}) => Txn(
  date: date,
  kind: out ? TxnKind.withdrawal : TxnKind.saving,
  nature: Nature.variable,
  categoryId: 1,
  amountCents: cents,
  createdAt: DateTime(2026),
  goalId: goalId,
);

Recurring fixed(
  int cents, {
  Frequency frequency = Frequency.biweekly,
  bool active = true,
  DateTime? end,
}) => Recurring(
  id: 9,
  name: 'Viaje',
  kind: TxnKind.saving,
  categoryId: 1,
  amountCents: cents,
  frequency: frequency,
  day: 31,
  startDate: d(2026, 10, 31),
  endDate: end,
  active: active,
  goalId: 1,
);

GoalStatus status(
  Goal g, {
  List<Txn> txns = const [],
  List<Recurring> recurring = const [],
  DateTime? on,
  int payDay = 15,
}) => goalStatus(
  g,
  txns: txns,
  recurring: recurring,
  today: on ?? today,
  payDay: payDay,
);

Future<Goal> addGoal(
  AppState s, {
  String name = 'Viaje',
  int cents = 1200000,
  DateTime? date,
  int opening = 0,
}) async {
  final id = await s.saveGoal(
    Goal(
      name: name,
      targetCents: cents,
      targetDate: date,
      openingCents: opening,
      createdAt: s.clock(),
    ),
  );
  return s.goalById(id)!;
}

/// Fase 30 (CLAUDE.md §5aa): metas de ahorro con nombre y fecha.
void main() {
  group('cuánto apartar', () {
    test('reparte lo que falta entre las quincenas, con la actual', () {
      // 15 oct (la actual), 31 oct, 15 y 30 nov, 15 y 31 dic.
      final g = goal(date: d(2026, 12, 31));
      final s = status(g);
      expect((s.savedCents, s.quincenasLeft, s.neededCents), (0, 6, 200000));
      expect(
        goalAdvice(s, today),
        r'Aparta $2,000 por quincena para tenerlo el 31 dic.',
      );
      // Ya apartó en esta: la cuenta por quincena sigue igual.
      final after = status(g, txns: [move(today, 200000)]);
      expect(
        (
          after.savedCents,
          after.quincenasLeft,
          after.neededCents,
          after.percent,
        ),
        (200000, 5, 200000, 16),
      );
    });

    test('lo que ya tenía, los retiros y lo de otra meta', () {
      final s = status(
        goal(opening: 50000),
        txns: [
          move(d(2026, 9, 1), 100000),
          move(d(2026, 10, 1), 30000, out: true),
          move(d(2026, 10, 1), 999900, goalId: 2),
        ],
      );
      expect((s.savedCents, s.quincenasLeft, s.neededCents), (120000, 0, null));
      expect(goalAdvice(s, today), r'Te faltan $10,800.');
    });

    test('se redondea hacia arriba a pesos', () {
      final s = status(goal(target: 1000000, date: d(2026, 12, 31)));
      expect(s.neededCents, 166667);
      expect(s.suggestedCents, 166700);
    });

    test('en la última quincena, lo que falta y ya', () {
      for (final txns in [
        const <Txn>[],
        [move(today, 100)],
      ]) {
        final s = status(goal(date: d(2026, 10, 30)), txns: txns);
        expect(s.quincenasLeft, 1);
        expect(goalAdvice(s, today), endsWith('para el 30 oct.'));
      }
    });

    test('con un apartado fijo: alcanza o cuánto más', () {
      final g = goal(date: d(2026, 12, 31));
      // 5 pagos (31 oct a 31 dic) y lo apartado hoy.
      final ok = status(
        g,
        recurring: [fixed(200000)],
        txns: [move(today, 200000)],
      );
      expect((ok.fixedCents, ok.suggestedCents), (1000000, null));
      expect(
        goalAdvice(ok, today),
        'Vas bien: con tu apartado fijo lo tendrás el 31 dic.',
      );
      // Sin apartar en esta quincena, los 5 pagos no alcanzan.
      expect(status(g, recurring: [fixed(200000)]).suggestedCents, 33400);
      // $3,000 al mes: 31 oct, 30 nov y 31 dic.
      final short = status(
        g,
        recurring: [fixed(300000, frequency: Frequency.monthly)],
      );
      expect(short.fixedCents, 900000);
      expect(
        goalAdvice(short, today),
        r'Además de tu apartado fijo, aparta $500 por quincena para tenerlo '
        'el 31 dic.',
      );
      // En pausa o terminado no cuenta.
      expect(
        status(g, recurring: [fixed(200000, active: false)]).fixedCents,
        0,
      );
      expect(
        status(g, recurring: [fixed(200000, end: d(2026, 10, 1))]).fixedCents,
        0,
      );
    });

    test('juntada, vencida y terminada', () {
      final done = status(goal(opening: 1200000, date: d(2026, 10, 1)));
      expect((done.reached, done.overdue, done.percent), (true, false, 100));
      expect(goalAdvice(done, today), '¡Ya lo juntaste!');
      final late = status(goal(date: d(2026, 10, 18), opening: 200000));
      expect(late.overdue, isTrue);
      expect(goalAdvice(late, today), r'La fecha ya pasó: te faltan $10,000.');
      expect(goalAdvice(status(goal(closed: true)), today), 'Terminada.');
      // 99.9 % no es 100 %, y 29 % es 29 %.
      expect(status(goal(opening: 1199999)).percent, 99);
      expect(status(goal(target: 10000, opening: 2900)).percent, 29);
    });

    test('el primer apartado fijo cae en un día de quincena que sirva', () {
      expect(nextQuincenaStart(today, 15), d(2026, 10, 31));
      expect(nextQuincenaStart(d(2026, 10, 31), 15), d(2026, 11, 15));
      // El 28 de febrero daría los días 13 y 28.
      expect(nextQuincenaStart(d(2027, 2, 20), 15), d(2027, 3, 15));
      expect(nextQuincenaStart(today, 4), d(2026, 11, 4));
    });
  });

  group('con la base de datos', () {
    late AppState s;
    setUp(() async => s = await openTestState());
    tearDown(() => s.repo.close());

    test('un apartado fijo de la meta le suma solo', () async {
      final g = await addGoal(s, date: d(2026, 12, 31));
      final draft = s.goalFixedDraft(g);
      expect(
        (draft.amountCents, draft.startDate, draft.endDate, draft.goalId),
        (240000, d(2026, 10, 31), d(2026, 12, 31), g.id),
      );
      await s.saveRecurring(draft);
      expect(
        goalAdvice(s.goalStatusOf(g), s.today),
        'Vas bien: con tu apartado fijo lo tendrás el 31 dic.',
      );
      // Si empezó antes: 30 sep y 15 oct ya registrados.
      await s.deleteRecurring(s.recurring.single, deleteTxns: true);
      await s.saveRecurring(
        draft.copyWith(amountCents: 200000, startDate: d(2026, 9, 30), day: 30),
      );
      expect(s.goalStatusOf(g).savedCents, 400000);
      expect(s.txns.every((t) => t.goalId == g.id), isTrue);
      // No es gasto: es apartado, como los demás.
      expect(s.savedBalance, 400000);
      expect(s.searchTexts.values.first, contains('viaje'));

      // Terminarla pausa su fijo; el dinero sigue ahí.
      await s.setGoalClosed(g, true);
      expect(s.recurring.single.active, isFalse);
      expect(s.openGoals, isEmpty);
      expect(s.goalsToPick(g.id).single.id, g.id);
      expect(s.savedBalance, 400000);
    });

    test('borrar la meta no borra lo apartado', () async {
      final g = await addGoal(s);
      await s.saveRecurring(s.goalFixedDraft(g).copyWith(amountCents: 5000));
      await s.saveTxn(
        txn(
          s,
          date: s.today,
          cents: 70000,
          category: 'Ahorro',
          kind: TxnKind.saving,
        ).copyWith(goalId: () => g.id),
      );
      await s.deleteGoal(g);
      expect(s.goals, isEmpty);
      expect(s.savedBalance, 70000);
      expect(s.txns.single.goalId, isNull);
      expect(s.recurring.single.goalId, isNull);
    });

    test('las metas van por fecha y las terminadas al final', () async {
      await addGoal(s, name: 'Sin fecha');
      await addGoal(s, name: 'Lejos', date: d(2027, 6, 1));
      final near = await addGoal(s, name: 'Cerca', date: d(2026, 12, 1));
      expect(
        [for (final g in s.goals) g.name],
        ['Cerca', 'Lejos', 'Sin fecha'],
      );
      await s.setGoalClosed(near, true);
      expect(
        [for (final g in s.goals) g.name],
        ['Lejos', 'Sin fecha', 'Cerca'],
      );
    });

    test('transferir a una cuenta de ahorro, para la meta', () async {
      Future<Account> account(String name, AccountType type) async {
        final id = await s.saveAccount(
          Account(
            name: name,
            type: type,
            openingCents: 1000000,
            openingDate: s.today,
          ),
        );
        return s.accountById(id)!;
      }

      final g = await addGoal(s);
      final bank = await account('BBVA', AccountType.debit);
      final box = await account('Caja', AccountType.savings);
      await s.transfer(
        from: bank,
        to: box,
        cents: 50000,
        date: s.today,
        goalId: g.id,
      );
      expect(s.goalStatusOf(g).savedCents, 50000);
      await s.transfer(
        from: box,
        to: bank,
        cents: 20000,
        date: s.today,
        goalId: g.id,
      );
      expect(s.goalStatusOf(g).savedCents, 30000);
    });

    test('respaldo con metas y respaldo de antes sin ellas', () async {
      final g = await addGoal(s, date: d(2027, 6, 15), opening: 800000);
      await s.saveTxn(
        txn(
          s,
          date: s.today,
          cents: 70000,
          category: 'Ahorro',
          kind: TxnKind.saving,
        ).copyWith(goalId: () => g.id),
      );
      final json = jsonEncode(await s.repo.exportSnapshot());

      final other = await openTestState();
      await other.repo.restoreSnapshot(
        Map<String, Object?>.from(jsonDecode(json) as Map),
      );
      await other.reload();
      final back = other.goals.single;
      expect(
        (back.name, back.targetCents, back.targetDate, back.openingCents),
        ('Viaje', 1200000, d(2027, 6, 15), 800000),
      );
      expect(other.goalStatusOf(back).savedCents, 870000);

      // Uno de la v10: sin tabla ni columnas.
      final old = Map<String, Object?>.from(jsonDecode(json) as Map)
        ..['db_version'] = 10
        ..remove('goals');
      for (final table in ['txns', 'recurring']) {
        for (final row in old[table]! as List) {
          (row as Map).remove('goal_id');
        }
      }
      await other.repo.restoreSnapshot(old);
      await other.reload();
      expect(other.goals, isEmpty);
      expect(other.txns.single.goalId, isNull);

      // "Borrar todo" también borra las metas.
      await s.repo.resetAll();
      await s.reload();
      expect(s.goals, isEmpty);
      await other.repo.close();
    });
  });
}

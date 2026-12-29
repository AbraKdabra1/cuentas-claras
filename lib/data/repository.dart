import 'package:sqflite/sqflite.dart';

import '../core/card_cycles.dart';
import '../core/dates.dart';
import '../core/periods.dart';
import '../core/recurrence.dart';
import 'database.dart';
import 'models.dart';
import 'seed.dart';

/// Claves de la tabla `settings`.
abstract final class SettingKeys {
  static const savingsGoal = 'savings_goal';
  static const lastBackup = 'last_backup';

  // Fase 10 (CLAUDE.md §5e). Los interruptores son '0'/'1'; si faltan,
  // están encendidos. Desde la fase 11 el de quincena es el de "¿Ya te
  // pagaron?" (§5f): se conserva la clave para no perder lo elegido.
  static const remindersQuincena = 'reminders_quincena';
  static const remindersPayments = 'reminders_payments';
  static const autoBackup = 'auto_backup';
  static const lastAutoBackup = 'last_auto_backup';
  static const notifPermissionAsked = 'notif_permission_asked';

  /// Fase 12 (§5g): bandas plegadas, separadas por comas.
  static const collapsed = 'collapsed_sections';

  /// Fase 13 (§5h): avisos de la tarjeta ('0'/'1', encendido si falta).
  static const remindersCard = 'reminders_card';

  /// Fase 14 (§5i): buscar actualizaciones al abrir ('0'/'1', encendido si
  /// falta), día de la última revisión y versión cuyo aviso se cerró.
  static const autoUpdateCheck = 'auto_update_check';
  static const lastUpdateCheck = 'last_update_check';
  static const updateDismissed = 'update_dismissed';

  /// Fase 18 (§5o): cuánto de lo apartado sin cuenta ya se pasó a una cuenta
  /// de ahorro (centavos).
  static const savingsAbsorbed = 'savings_absorbed';

  /// Fase 21 (§5r): recordatorio diario ('0'/'1', encendido si falta) y su
  /// hora ("21:00"); bloqueo con huella ('1' = encendido; apagado si falta) y
  /// cuántos segundos fuera de la app lo vuelven a pedir.
  static const remindersDaily = 'reminders_daily';
  static const dailyReminderTime = 'daily_reminder_time';
  static const appLock = 'app_lock';
  static const appLockAfter = 'app_lock_after';

  /// Fase 24 (§5u): cifras en el widget de inicio ('0'/'1', encendido si
  /// falta).
  static const widgetAmounts = 'widget_amounts';

  /// Fase 23 (§5t): último tipo de cambio usado de cada moneda
  /// (diezmilésimos de peso), p. ej. `fx_rate_USD`.
  static String fxRate(String code) => 'fx_rate_$code';

  /// Fase 20 (§5q): datos de la calculadora de AFORE.
  static const aforeBalance = 'afore_balance';
  static const aforeBalanceDate = 'afore_balance_date';
  static const aforeSalary = 'afore_salary';
  static const aforeBirth = 'afore_birth';
  static const aforeRetireAge = 'afore_retire_age';
  static const aforeReturnBp = 'afore_return_bp';
  static const aforeVoluntary = 'afore_voluntary';

  /// Fase 32 (§5ab): plan de deudas. Lo que da de más cada quincena
  /// (centavos) y cuál va primero ('interest' | 'small').
  static const debtExtra = 'debt_extra';
  static const debtOrder = 'debt_order';

  /// Los datos de la AFORE (§5q).
  static const afore = [
    aforeBalance,
    aforeBalanceDate,
    aforeSalary,
    aforeBirth,
    aforeRetireAge,
    aforeReturnBp,
    aforeVoluntary,
  ];
}

/// Cuentas que se usan cuando un movimiento no dice cuál (§5o): la principal
/// (ingresos, gastos y origen de apartados) y la primera de ahorro (destino
/// de apartados). Las archivadas y las tarjetas (compras a crédito) no
/// llevan cuenta.
typedef DefaultAccounts = ({
  int? main,
  int? saving,
  Set<int> archived,
  Set<int> cardDebts,
});

class BackupException implements Exception {
  BackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Acceso a la base de datos. Todo lo que escribe más de una fila va en
/// una transacción.
class Repository {
  Repository._(this.db, this._now);

  final Database db;
  final DateTime Function() _now;

  static Future<Repository> open({
    DatabaseFactory? factory,
    String? path,
    DateTime Function()? clock,
  }) async {
    final now = clock ?? DateTime.now;
    final db = await openAppDatabase(factory: factory, path: path, clock: now);
    return Repository._(db, now);
  }

  Future<void> close() => db.close();

  // ---------------------------------------------------------------- categorías

  Future<List<Category>> getCategories({bool includeArchived = true}) async {
    final rows = await db.query(
      'categories',
      where: includeArchived ? null : 'archived = 0',
      orderBy: 'kind, sort, id',
    );
    return rows.map(Category.fromMap).toList();
  }

  Future<int> insertCategory(Category c) => db.insert('categories', c.toMap());

  Future<void> updateCategory(Category c) =>
      db.update('categories', c.toMap(), where: 'id = ?', whereArgs: [c.id]);

  Future<bool> categoryInUse(int id) => _categoryInUse(db, id);

  static Future<bool> _categoryInUse(DatabaseExecutor ex, int id) async {
    final n = Sqflite.firstIntValue(
      await ex.rawQuery(
        'SELECT (SELECT COUNT(*) FROM txns WHERE category_id = ?)'
        ' + (SELECT COUNT(*) FROM recurring WHERE category_id = ?)',
        [id, id],
      ),
    );
    return (n ?? 0) > 0;
  }

  /// Borra la categoría, o la archiva si tiene movimientos o fijos. Una
  /// principal se lleva a sus subcategorías: cada una se borra o se archiva
  /// igual, y la principal se archiva si alguna se archivó (§5n). Devuelve
  /// `true` si algo se archivó.
  Future<bool> deleteOrArchiveCategory(int id) => db.transaction((tx) async {
    final children = [
      for (final row in await tx.query(
        'categories',
        columns: ['id'],
        where: 'parent_id = ?',
        whereArgs: [id],
      ))
        row['id']! as int,
    ];
    var archived = false;
    for (final c in [...children, id]) {
      if (await _categoryInUse(tx, c) || (c == id && archived)) {
        await tx.update(
          'categories',
          {'archived': 1},
          where: 'id = ?',
          whereArgs: [c],
        );
        archived = true;
      } else {
        await tx.delete('categories', where: 'id = ?', whereArgs: [c]);
      }
    }
    return archived;
  });

  /// Pasa los movimientos y fijos de una categoría a otra (p. ej. antes de
  /// archivar una vieja, §5n). Devuelve cuántos movimientos pasó.
  Future<int> moveCategoryUsage(int fromId, int toId) =>
      db.transaction((tx) async {
        final n = await tx.update(
          'txns',
          {'category_id': toId},
          where: 'category_id = ?',
          whereArgs: [fromId],
        );
        await tx.update(
          'recurring',
          {'category_id': toId},
          where: 'category_id = ?',
          whereArgs: [fromId],
        );
        return n;
      });

  /// Una principal con subcategorías no tiene movimientos propios (§5n): si
  /// `parentId` tenía movimientos, fijos o presupuesto (era una categoría sin
  /// subcategorías), pasan a su nueva subcategoría `childId`.
  Future<void> moveParentUsageTo(int parentId, int childId) =>
      db.transaction((tx) async {
        for (final table in ['txns', 'recurring']) {
          await tx.update(
            table,
            {'category_id': childId},
            where: 'category_id = ?',
            whereArgs: [parentId],
          );
        }
        final rows = await tx.query(
          'categories',
          columns: ['budget_cents'],
          where: 'id = ?',
          whereArgs: [parentId],
        );
        final budget = rows.isEmpty ? null : rows.first['budget_cents'];
        if (budget == null) return;
        await tx.rawUpdate(
          'UPDATE categories SET budget_cents = COALESCE(budget_cents, ?) '
          'WHERE id = ?',
          [budget, childId],
        );
        await tx.update(
          'categories',
          {'budget_cents': null},
          where: 'id = ?',
          whereArgs: [parentId],
        );
      });

  // -------------------------------------------------------------- movimientos

  Future<List<Txn>> getAllTxns() async {
    final rows = await db.query('txns', orderBy: 'date DESC, id DESC');
    return rows.map(Txn.fromMap).toList();
  }

  /// Inserta un movimiento. Si trae `id` (p. ej. al deshacer un borrado),
  /// lo conserva.
  Future<int> insertTxn(Txn t) => db.insert('txns', t.toMap());

  Future<void> updateTxn(Txn t) =>
      db.update('txns', t.toMap(), where: 'id = ?', whereArgs: [t.id]);

  Future<void> deleteTxn(int id) =>
      db.delete('txns', where: 'id = ?', whereArgs: [id]);

  /// Guarda las partes de un ticket (§5ag), todas o ninguna: la primera es la
  /// que se queda con el resto y su id las une. Las de `replacing` que ya no
  /// estén se borran. Con una sola parte deja de ser un ticket dividido.
  Future<void> saveSplit(
    List<Txn> parts, {
    Iterable<int> replacing = const [],
  }) => db.transaction((tx) async {
    final kept = {for (final p in parts) p.id};
    for (final id in replacing) {
      if (kept.contains(id)) continue;
      await tx.delete('txns', where: 'id = ?', whereArgs: [id]);
    }
    int? splitId;
    for (final (i, p) in parts.indexed) {
      final row = p.toMap()..['split_id'] = splitId;
      var id = p.id;
      if (id == null) {
        id = await tx.insert('txns', row);
      } else {
        await tx.update('txns', row, where: 'id = ?', whereArgs: [id]);
      }
      if (i == 0 && parts.length > 1) {
        splitId = id;
        await tx.update(
          'txns',
          {'split_id': id},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
    }
  });

  /// Borra las partes de un ticket, todas o ninguna.
  Future<void> deleteTxns(Iterable<int> ids) => db.transaction((tx) async {
    for (final id in ids) {
      await tx.delete('txns', where: 'id = ?', whereArgs: [id]);
    }
  });

  /// Las vuelve a insertar con su mismo id ("Deshacer").
  Future<void> insertTxns(Iterable<Txn> txns) => db.transaction((tx) async {
    for (final t in txns) {
      await tx.insert('txns', t.toMap());
    }
  });

  // -------------------------------------------------------------------- fijos

  Future<List<Recurring>> getRecurring() async {
    final rows = await db.query('recurring', orderBy: 'kind, name, id');
    return rows.map(Recurring.fromMap).toList();
  }

  Future<int> insertRecurring(Recurring r) => db.insert('recurring', r.toMap());

  /// Edita un fijo. Solo afecta pagos futuros: los movimientos ya creados no
  /// cambian y se conserva `generated_until`.
  Future<void> updateRecurring(Recurring r) async {
    final map = r.toMap()..remove('generated_until');
    await db.update('recurring', map, where: 'id = ?', whereArgs: [r.id]);
  }

  /// Pausar = `active = 0`. Al reactivar se retoma desde hoy (ver
  /// [resumeRecurring]) para no cobrar el periodo pausado.
  Future<void> setRecurringActive(int id, bool active, DateTime today) {
    return db.transaction((tx) async {
      await tx.update(
        'recurring',
        {'active': active ? 1 : 0},
        where: 'id = ?',
        whereArgs: [id],
      );
      if (active) await _resumeFrom(tx, id, today);
    });
  }

  /// Retoma un fijo (reactivado, o que dejó de ser de cobro manual) sin
  /// cobrar lo que pasó: `generated_until` = ayer, o el que tenía si ya iba
  /// más adelante por un pago adelantado con "Ya lo pagué".
  Future<void> resumeRecurring(int id, DateTime today) =>
      _resumeFrom(db, id, today);

  static Future<void> _resumeFrom(
    DatabaseExecutor db,
    int id,
    DateTime today,
  ) async {
    final rows = await db.query(
      'recurring',
      columns: ['generated_until'],
      where: 'id = ?',
      whereArgs: [id],
    );
    final yesterday = addDays(dateOnly(today), -1);
    final gu = rows.isEmpty
        ? null
        : tryParseYmd(rows.first['generated_until'] as String?);
    await db.update(
      'recurring',
      {
        'generated_until': toYmd(
          gu == null ? yesterday : maxDate(gu, yesterday),
        ),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Borra un fijo. Sus movimientos se conservan (con `recurring_id = NULL`)
  /// salvo que `deleteTxns` sea `true`. Sus palomitas de quincena se borran.
  Future<void> deleteRecurring(int id, {bool deleteTxns = false}) {
    return db.transaction((tx) async {
      await tx.delete('set_asides', where: 'recurring_id = ?', whereArgs: [id]);
      if (deleteTxns) {
        await tx.delete('txns', where: 'recurring_id = ?', whereArgs: [id]);
      } else {
        await tx.update(
          'txns',
          {'recurring_id': null},
          where: 'recurring_id = ?',
          whereArgs: [id],
        );
      }
      await tx.delete('recurring', where: 'id = ?', whereArgs: [id]);
    });
  }

  /// Las cuentas por defecto (ver [DefaultAccounts]).
  static Future<DefaultAccounts> defaultAccounts(DatabaseExecutor db) async {
    final accounts = (await db.query(
      'accounts',
      orderBy: 'sort, id',
    )).map(Account.fromMap).toList();
    final active = [
      for (final a in accounts)
        if (!a.archived) a,
    ];
    final cards = await db.query(
      'debts',
      columns: ['id'],
      where: "type = 'card'",
    );
    return (
      main: active.where((a) => a.main && !a.type.isSaving).firstOrNull?.id,
      saving: active.where((a) => a.type.isSaving).firstOrNull?.id,
      archived: {
        for (final a in accounts)
          if (a.archived) a.id!,
      },
      cardDebts: {for (final r in cards) r['id']! as int},
    );
  }

  /// Cuentas de un movimiento que no dice cuál (§5o): la que trae (si no
  /// está archivada) o la de [DefaultAccounts]. Un gasto ligado a una
  /// tarjeta es compra a crédito: sin cuenta.
  static ({int? from, int? to}) resolveAccounts({
    required TxnKind kind,
    required int? accountId,
    required int? toAccountId,
    required int? debtId,
    required DefaultAccounts defaults,
  }) {
    int? usable(int? id) =>
        id == null || defaults.archived.contains(id) ? null : id;
    if (kind == TxnKind.expense && defaults.cardDebts.contains(debtId)) {
      return (from: null, to: null);
    }
    return switch (kind) {
      TxnKind.income ||
      TxnKind.expense => (from: usable(accountId) ?? defaults.main, to: null),
      TxnKind.saving => (
        from: usable(accountId) ?? defaults.main,
        to: usable(toAccountId) ?? defaults.saving,
      ),
      TxnKind.withdrawal => (
        from: usable(accountId) ?? defaults.saving,
        to: usable(toAccountId) ?? defaults.main,
      ),
    };
  }

  /// El movimiento que registra un pago del fijo `r` en `date`.
  static Map<String, Object?> _paymentRow(
    Recurring r,
    DateTime date,
    String createdAt,
    DefaultAccounts defaults,
  ) {
    final accounts = resolveAccounts(
      kind: r.kind,
      accountId: r.accountId,
      toAccountId: r.toAccountId,
      debtId: r.debtId,
      defaults: defaults,
    );
    return {
      'date': toYmd(date),
      'kind': r.kind.code,
      'nature': Nature.fixed.code,
      'category_id': r.categoryId,
      'amount_cents': r.amountCents,
      'note': r.name,
      'recurring_id': r.id,
      'created_at': createdAt,
      'debt_id': r.debtId,
      'account_id': accounts.from,
      'to_account_id': accounts.to,
      'goal_id': r.goalId,
    };
  }

  /// Crea los movimientos de los fijos activos que vencieron en
  /// `(generated_until, today]` (o desde `start_date` si nunca se generó) y
  /// avanza `generated_until`. Idempotente: correrlo dos veces el mismo día no
  /// duplica nada. Los de cobro manual no se registran solos (§5f). Devuelve
  /// cuántos movimientos creó.
  Future<int> generateDue(DateTime today) {
    final t = dateOnly(today);
    final createdAt = _now().toIso8601String();
    return db.transaction((tx) async {
      final rows = await tx.query(
        'recurring',
        where: 'active = 1 AND manual = 0',
      );
      final defaults = await defaultAccounts(tx);
      var created = 0;
      for (final r in rows.map(Recurring.fromMap)) {
        final gu = r.generatedUntil;
        if (gu != null && !gu.isBefore(t)) continue;
        final from = gu == null ? r.startDate : addDays(gu, 1);
        final dates = occurrencesBetween(
          r.frequency,
          r.day,
          r.startDate,
          r.endDate,
          from,
          t,
        );
        for (final d in dates) {
          await tx.insert('txns', _paymentRow(r, d, createdAt, defaults));
        }
        created += dates.length;
        await tx.update(
          'recurring',
          {'generated_until': toYmd(t)},
          where: 'id = ?',
          whereArgs: [r.id],
        );
      }
      created += await _generatePlans(tx, t, createdAt, defaults);
      return created;
    });
  }

  /// Mensualidades y abonos de compras a meses o a abonos (§5p) con fecha
  /// hasta `today` que falten: un gasto por cada una; sube `generated`. Las
  /// de deudas liquidadas no se registran.
  static Future<int> _generatePlans(
    DatabaseExecutor tx,
    DateTime today,
    String createdAt,
    DefaultAccounts defaults,
  ) async {
    final plans = (await tx.query(
      'plans',
      where: 'generated < installments',
    )).map(Plan.fromMap).toList();
    if (plans.isEmpty) return 0;
    final debts = {
      for (final d in (await tx.query('debts')).map(Debt.fromMap)) d.id!: d,
    };
    final cycles = (await tx.query('card_cycles'))
        .map(CardCycle.fromMap)
        .toList();
    var created = 0;
    for (final p in plans) {
      final debt = debts[p.debtId];
      if (debt == null || debt.closed) continue;
      final dates = planDates(
        p,
        card: debt.type == DebtType.card ? debt : null,
        cycles: cycles,
      );
      final accounts = resolveAccounts(
        kind: TxnKind.expense,
        accountId: p.accountId,
        toAccountId: null,
        debtId: p.debtId,
        defaults: defaults,
      );
      var k = p.generated;
      while (k < dates.length && !dates[k].isAfter(today)) {
        await tx.insert('txns', {
          'date': toYmd(dates[k]),
          'kind': TxnKind.expense.code,
          'nature': Nature.fixed.code,
          'category_id': p.categoryId,
          'amount_cents': p.installmentCents(k),
          'note': '${p.name} (${k + 1} de ${p.installments})',
          'created_at': createdAt,
          'debt_id': p.debtId,
          'account_id': accounts.from,
          'plan_id': p.id,
        });
        k++;
      }
      if (k == p.generated) continue;
      created += k - p.generated;
      await tx.update(
        'plans',
        {'generated': k},
        where: 'id = ?',
        whereArgs: [p.id],
      );
    }
    return created;
  }

  // ----------------------------------------- compras a meses y abonos (§5p)

  Future<List<Plan>> getPlans() async {
    final rows = await db.query('plans', orderBy: 'purchase_date, id');
    return rows.map(Plan.fromMap).toList();
  }

  /// Guarda una compra a meses o a abonos. Con `replacingTxn`, quita el gasto
  /// de contado que se cambió a meses (§5ac).
  Future<int> insertPlan(Plan p, {int? replacingTxn}) =>
      db.transaction((tx) async {
        if (replacingTxn != null) {
          await tx.delete('txns', where: 'id = ?', whereArgs: [replacingTxn]);
        }
        return tx.insert('plans', p.toMap());
      });

  Future<void> updatePlan(Plan p) =>
      db.update('plans', p.toMap(), where: 'id = ?', whereArgs: [p.id]);

  /// Borra la compra; sus mensualidades o abonos registrados se conservan
  /// (desligados) salvo que `deleteTxns`.
  Future<void> deletePlan(int id, {bool deleteTxns = false}) {
    return db.transaction((tx) async {
      await _deleteMarks(tx, PaymentMarkKind.plan, id);
      if (deleteTxns) {
        await tx.delete('txns', where: 'plan_id = ?', whereArgs: [id]);
      } else {
        await tx.update(
          'txns',
          {'plan_id': null},
          where: 'plan_id = ?',
          whereArgs: [id],
        );
      }
      await tx.delete('plans', where: 'id = ?', whereArgs: [id]);
    });
  }

  /// "Ya lo pagué" (§5f): registra hoy el pago de `due` del fijo, igual que lo
  /// haría [generateDue], y lo da por generado para que no se repita.
  Future<void> payEarly(Recurring r, DateTime due, DateTime today) {
    return db.transaction((tx) async {
      await tx.insert(
        'txns',
        _paymentRow(
          r,
          dateOnly(today),
          _now().toIso8601String(),
          await defaultAccounts(tx),
        ),
      );
      await tx.update(
        'recurring',
        {'generated_until': toYmd(dateOnly(due))},
        where: 'id = ?',
        whereArgs: [r.id],
      );
    });
  }

  // ------------------------------------------------------------------ deudas

  Future<List<Debt>> getDebts() async {
    final rows = await db.query('debts', orderBy: 'closed, name, id');
    return rows.map(Debt.fromMap).toList();
  }

  Future<int> insertDebt(Debt d) => db.insert('debts', d.toMap());

  Future<void> updateDebt(Debt d) =>
      db.update('debts', d.toMap(), where: 'id = ?', whereArgs: [d.id]);

  /// Marca la deuda como liquidada (o la reabre). Al liquidarla pausa sus
  /// fijos ligados para que no sigan cobrando.
  Future<void> setDebtClosed(int id, bool closed) {
    return db.transaction((tx) async {
      await tx.update(
        'debts',
        {'closed': closed ? 1 : 0},
        where: 'id = ?',
        whereArgs: [id],
      );
      if (closed) {
        await tx.update(
          'recurring',
          {'active': 0},
          where: 'debt_id = ?',
          whereArgs: [id],
        );
      }
    });
  }

  /// Borra la deuda, sus `debt_moves`, ciclos y compras a meses o abonos.
  /// Sus gastos y fijos se conservan, solo se desligan.
  Future<void> deleteDebt(int id) {
    return db.transaction((tx) async {
      for (final t in ['txns', 'recurring']) {
        await tx.update(
          t,
          {'debt_id': null},
          where: 'debt_id = ?',
          whereArgs: [id],
        );
      }
      await tx.delete('debt_moves', where: 'debt_id = ?', whereArgs: [id]);
      for (final r in await tx.query(
        'card_cycles',
        columns: ['id'],
        where: 'debt_id = ?',
        whereArgs: [id],
      )) {
        await _deleteMarks(tx, PaymentMarkKind.card, r['id']! as int);
      }
      await tx.delete('card_cycles', where: 'debt_id = ?', whereArgs: [id]);
      // Sus compras a meses o abonos (§5p); sus gastos quedan desligados.
      final plans = await tx.query(
        'plans',
        columns: ['id'],
        where: 'debt_id = ?',
        whereArgs: [id],
      );
      for (final r in plans) {
        await _deleteMarks(tx, PaymentMarkKind.plan, r['id']! as int);
        await tx.update(
          'txns',
          {'plan_id': null},
          where: 'plan_id = ?',
          whereArgs: [r['id']],
        );
      }
      await tx.delete('plans', where: 'debt_id = ?', whereArgs: [id]);
      await tx.delete('debts', where: 'id = ?', whereArgs: [id]);
    });
  }

  // ------------------------------------------- ciclos de la tarjeta (§5h)

  Future<List<CardCycle>> getCardCycles() async {
    final rows = await db.query('card_cycles', orderBy: 'debt_id, cut_date');
    return rows.map(CardCycle.fromMap).toList();
  }

  /// Agrega a cada tarjeta configurada (y no liquidada) los ciclos que le
  /// falten hasta el abierto hoy, con la fecha límite sugerida. Una recién
  /// configurada empieza en su último corte.
  Future<void> ensureCardCycles(DateTime today) {
    return db.transaction((tx) async {
      final cards = await tx.query(
        'debts',
        where: "type = 'card' AND cut_day IS NOT NULL AND closed = 0",
      );
      for (final d in cards.map(Debt.fromMap)) {
        final last = await tx.rawQuery(
          'SELECT MAX(cut_date) AS c FROM card_cycles WHERE debt_id = ?',
          [d.id],
        );
        final cuts = missingCuts(
          cutDay: d.cutDay!,
          today: dateOnly(today),
          lastCut: tryParseYmd(last.first['c'] as String?),
        );
        for (final cut in cuts) {
          await tx.insert(
            'card_cycles',
            CardCycle(
              debtId: d.id!,
              cutDate: cut,
              dueDate: suggestedDueDate(cut, d.dueDays),
            ).toMap(),
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
      }
    });
  }

  /// La tarjeta cambió de día de corte o de días a la fecha límite: los
  /// ciclos que aún no cortan se rehacen (otro día de corte) o mueven su
  /// fecha límite si no se editó a mano (otros días). Los que ya cortaron no
  /// cambian.
  Future<void> reconfigureCard(
    Debt card, {
    required bool cutDayChanged,
    required DateTime today,
  }) {
    final t = toYmd(dateOnly(today));
    return db.transaction((tx) async {
      if (cutDayChanged) {
        await tx.delete(
          'card_cycles',
          where: 'debt_id = ? AND cut_date >= ?',
          whereArgs: [card.id, t],
        );
        return;
      }
      final open = await tx.query(
        'card_cycles',
        where: 'debt_id = ? AND cut_date >= ? AND due_manual = 0',
        whereArgs: [card.id, t],
      );
      for (final c in open.map(CardCycle.fromMap)) {
        await tx.update(
          'card_cycles',
          {'due_date': toYmd(suggestedDueDate(c.cutDate, card.dueDays))},
          where: 'id = ?',
          whereArgs: [c.id],
        );
      }
    });
  }

  /// Guarda la fecha límite y el monto real de un ciclo.
  Future<void> updateCardCycle(CardCycle c) =>
      db.update('card_cycles', c.toMap(), where: 'id = ?', whereArgs: [c.id]);

  Future<List<DebtMove>> getDebtMoves() async {
    final rows = await db.query('debt_moves', orderBy: 'date DESC, id DESC');
    return rows.map(DebtMove.fromMap).toList();
  }

  Future<int> insertDebtMove(DebtMove m) => db.insert('debt_moves', m.toMap());

  Future<void> updateDebtMove(DebtMove m) =>
      db.update('debt_moves', m.toMap(), where: 'id = ?', whereArgs: [m.id]);

  Future<void> deleteDebtMove(int id) =>
      db.delete('debt_moves', where: 'id = ?', whereArgs: [id]);

  // ---------------------------------------------------------- cuentas (§5o)

  Future<List<Account>> getAccounts() async {
    final rows = await db.query('accounts', orderBy: 'archived, sort, id');
    return rows.map(Account.fromMap).toList();
  }

  /// Agrega o edita una cuenta. Si queda como principal, las demás dejan de
  /// serlo; si no queda ninguna principal activa de débito o efectivo, lo es
  /// la primera. Devuelve su id.
  Future<int> saveAccount(Account a) => db.transaction((tx) async {
    final int id;
    if (a.id == null) {
      id = await tx.insert('accounts', a.toMap());
    } else {
      id = a.id!;
      await tx.update('accounts', a.toMap(), where: 'id = ?', whereArgs: [id]);
    }
    if (a.main && !a.archived && !a.type.isSaving) {
      await tx.update(
        'accounts',
        {'main': 0},
        where: 'id != ?',
        whereArgs: [id],
      );
    }
    await _ensureMainAccount(tx);
    return id;
  });

  /// Deja exactamente una principal: la marcada (activa, de débito o
  /// efectivo) o, si no hay, la primera de esas.
  static Future<void> _ensureMainAccount(DatabaseExecutor tx) async {
    final spend = (await tx.query(
      'accounts',
      where: "archived = 0 AND type IN ('debit', 'cash')",
      orderBy: 'sort, id',
    )).map(Account.fromMap).toList();
    final main = spend.where((a) => a.main).firstOrNull ?? spend.firstOrNull;
    await tx.update(
      'accounts',
      {'main': 0},
      where: main == null ? null : 'id != ?',
      whereArgs: main == null ? null : [main.id],
    );
    if (main != null && !main.main) {
      await tx.update(
        'accounts',
        {'main': 1},
        where: 'id = ?',
        whereArgs: [main.id],
      );
    }
  }

  static Future<bool> _accountInUse(DatabaseExecutor ex, int id) async {
    final n = Sqflite.firstIntValue(
      await ex.rawQuery(
        'SELECT (SELECT COUNT(*) FROM txns '
        'WHERE account_id = ? OR to_account_id = ?)'
        ' + (SELECT COUNT(*) FROM account_moves WHERE account_id = ?)'
        ' + (SELECT COUNT(*) FROM debt_moves WHERE account_id = ?)'
        ' + (SELECT COUNT(*) FROM lending_moves WHERE account_id = ?)',
        [id, id, id, id, id],
      ),
    );
    return (n ?? 0) > 0;
  }

  /// Borra la cuenta o, si tiene movimientos, la archiva (y deja de ser la
  /// principal). Los fijos, abonos y tarjetas que se pagaban con ella pasan a
  /// la principal. Devuelve `true` si se archivó.
  Future<bool> deleteOrArchiveAccount(int id) => db.transaction((tx) async {
    final inUse = await _accountInUse(tx, id);
    if (inUse) {
      await tx.update(
        'accounts',
        {'archived': 1, 'main': 0},
        where: 'id = ?',
        whereArgs: [id],
      );
    } else {
      await tx.delete('accounts', where: 'id = ?', whereArgs: [id]);
    }
    for (final (table, column) in [
      ('recurring', 'account_id'),
      ('recurring', 'to_account_id'),
      ('plans', 'account_id'),
      ('debts', 'account_id'),
    ]) {
      await tx.update(
        table,
        {column: null},
        where: '$column = ?',
        whereArgs: [id],
      );
    }
    await _ensureMainAccount(tx);
    return inUse;
  });

  Future<List<AccountMove>> getAccountMoves() async {
    final rows = await db.query('account_moves', orderBy: 'date DESC, id DESC');
    return rows.map(AccountMove.fromMap).toList();
  }

  Future<int> insertAccountMove(AccountMove m) =>
      db.insert('account_moves', m.toMap());

  /// Transferencia entre dos cuentas del mismo tipo (dos para gastar o dos de
  /// ahorro): sale de una y entra a la otra, sin ser gasto ni apartado.
  Future<void> insertTransfer({
    required int fromId,
    required int toId,
    required int cents,
    required DateTime date,
    String? note,
  }) => db.transaction((tx) async {
    final createdAt = _now();
    final first = await tx.insert(
      'account_moves',
      AccountMove(
        accountId: fromId,
        date: date,
        kind: AccountMoveKind.transfer,
        amountCents: -cents,
        note: note,
        createdAt: createdAt,
      ).toMap(),
    );
    await tx.update(
      'account_moves',
      {'transfer_id': first},
      where: 'id = ?',
      whereArgs: [first],
    );
    await tx.insert(
      'account_moves',
      AccountMove(
        accountId: toId,
        date: date,
        kind: AccountMoveKind.transfer,
        amountCents: cents,
        transferId: first,
        note: note,
        createdAt: createdAt,
      ).toMap(),
    );
  });

  /// Borra un movimiento de cuenta; si es una transferencia, sus dos mitades.
  Future<void> deleteAccountMove(AccountMove m) => db.delete(
    'account_moves',
    where: m.transferId == null ? 'id = ?' : 'id = ? OR transfer_id = ?',
    whereArgs: m.transferId == null ? [m.id] : [m.id, m.transferId],
  );

  // ------------------------------------------------------------ metas (§5aa)

  /// Las abiertas primero, por fecha (las que no tienen, al final).
  Future<List<Goal>> getGoals() async {
    final rows = await db.query(
      'goals',
      orderBy: 'closed, target_date IS NULL, target_date, id',
    );
    return rows.map(Goal.fromMap).toList();
  }

  Future<int> insertGoal(Goal g) => db.insert('goals', g.toMap());

  Future<void> updateGoal(Goal g) =>
      db.update('goals', g.toMap(), where: 'id = ?', whereArgs: [g.id]);

  /// Termina una meta (o la reabre). Al terminarla pausa sus apartados fijos.
  Future<void> setGoalClosed(int id, bool closed) => db.transaction((tx) async {
    await tx.update(
      'goals',
      {'closed': closed ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
    if (closed) {
      await tx.update(
        'recurring',
        {'active': 0},
        where: 'goal_id = ?',
        whereArgs: [id],
      );
    }
  });

  /// Borra la meta. Sus apartados, retiros y fijos se conservan, solo se
  /// desligan: el dinero sigue ahorrado.
  Future<void> deleteGoal(int id) => db.transaction((tx) async {
    for (final table in ['txns', 'recurring']) {
      await tx.update(
        table,
        {'goal_id': null},
        where: 'goal_id = ?',
        whereArgs: [id],
      );
    }
    await tx.delete('goals', where: 'id = ?', whereArgs: [id]);
  });

  // --------------------------------------------------------- me deben (§5af)

  Future<List<Lending>> getLendings() async {
    final rows = await db.query('lendings', orderBy: 'name, id');
    return rows.map(Lending.fromMap).toList();
  }

  /// Anota a alguien que le debe. `first` es el préstamo de ahora (sin él, ya
  /// le debía: solo el saldo inicial). Devuelve su id.
  Future<int> insertLending(Lending l, {LendingMove? first}) => db.transaction((
    tx,
  ) async {
    final id = await tx.insert('lendings', l.toMap());
    if (first != null) {
      await tx.insert('lending_moves', {...first.toMap(), 'lending_id': id});
    }
    return id;
  });

  Future<void> updateLending(Lending l) =>
      db.update('lendings', l.toMap(), where: 'id = ?', whereArgs: [l.id]);

  /// La borra con su historial.
  Future<void> deleteLending(int id) => db.transaction((tx) async {
    await tx.delete('lending_moves', where: 'lending_id = ?', whereArgs: [id]);
    await tx.delete('lendings', where: 'id = ?', whereArgs: [id]);
  });

  Future<List<LendingMove>> getLendingMoves() async {
    final rows = await db.query('lending_moves', orderBy: 'date DESC, id DESC');
    return rows.map(LendingMove.fromMap).toList();
  }

  Future<int> insertLendingMove(LendingMove m) =>
      db.insert('lending_moves', m.toMap());

  Future<void> updateLendingMove(LendingMove m) =>
      db.update('lending_moves', m.toMap(), where: 'id = ?', whereArgs: [m.id]);

  Future<void> deleteLendingMove(int id) =>
      db.delete('lending_moves', where: 'id = ?', whereArgs: [id]);

  // ------------------------------------------------ palomitas de quincena (§5d)

  Future<List<SetAside>> getSetAsides() async {
    final rows = await db.query('set_asides', orderBy: 'quincena, id');
    return rows.map(SetAside.fromMap).toList();
  }

  /// Palomea un fijo en una quincena (si ya estaba, reemplaza el monto).
  Future<void> markSetAside(SetAside s) => db.insert(
    'set_asides',
    s.toMap()..remove('id'),
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  Future<void> unmarkSetAside(int recurringId, String quincena) => db.delete(
    'set_asides',
    where: 'recurring_id = ? AND quincena = ?',
    whereArgs: [recurringId, quincena],
  );

  // ---------------------------- palomitas de otros pagos (§5ai)

  Future<List<PaymentMark>> getPaymentMarks() async {
    final rows = await db.query('payment_marks', orderBy: 'id');
    return rows.map(PaymentMark.fromMap).toList();
  }

  /// Palomea varios pagos de una vez, todos o ninguno: los fijos en
  /// `set_asides` y los demás en `payment_marks`. Si alguno ya estaba,
  /// reemplaza su monto.
  Future<void> markAll({
    Iterable<SetAside> fixed = const [],
    Iterable<PaymentMark> others = const [],
  }) => db.transaction((tx) async {
    for (final s in fixed) {
      await tx.insert(
        'set_asides',
        s.toMap()..remove('id'),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    for (final m in others) {
      await tx.insert(
        'payment_marks',
        m.toMap()..remove('id'),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  });

  Future<void> unmarkPayment(PaymentMark m) => db.delete(
    'payment_marks',
    where: 'kind = ? AND ref_id = ? AND quincena = ?',
    whereArgs: [m.kind.code, m.refId, m.quincena],
  );

  static Future<void> _deleteMarks(
    DatabaseExecutor tx,
    PaymentMarkKind kind,
    int refId,
  ) => tx.delete(
    'payment_marks',
    where: 'kind = ? AND ref_id = ?',
    whereArgs: [kind.code, refId],
  );

  // -------------------------------------------------------- periodos (§5f)

  /// Del más antiguo al abierto.
  Future<List<Period>> getPeriods() async {
    final rows = await db.query('periods', orderBy: 'start_date, id');
    return rows.map(Period.fromMap).toList();
  }

  /// "Me pagaron": registra el ingreso y abre su periodo; el que contenía esa
  /// fecha se cierra el día anterior (si la fecha cae en uno ya cerrado, lo
  /// parte en dos). Devuelve el id del periodo nuevo.
  Future<int> registerPayday(Txn income) {
    return db.transaction((tx) async {
      final txnId = await tx.insert('txns', income.toMap());
      final id = await tx.insert('periods', {
        'start_date': toYmd(income.date),
        'income_txn_id': txnId,
        'carry_cents': 0,
      });
      await _recalcPeriods(tx);
      return id;
    });
  }

  /// Vuelve a poner un periodo (al deshacer el borrado de su cobro).
  Future<void> insertPeriod(Period p) => db.insert('periods', p.toMap());

  /// Anota qué se hizo con el sobrante de un periodo cerrado. Con `saving`
  /// (el apartado del sobrante) también lo registra.
  Future<void> setLeftover(int periodId, Leftover leftover, {Txn? saving}) {
    return db.transaction((tx) async {
      if (saving != null) await tx.insert('txns', saving.toMap());
      await tx.update(
        'periods',
        {'leftover': leftover.code},
        where: 'id = ?',
        whereArgs: [periodId],
      );
      await _recalcPeriods(tx);
    });
  }

  /// Recalcula los límites de los periodos con las fechas de sus cobros y lo
  /// que pasó de cada uno al siguiente (en cadena desde el primero, que
  /// empieza en 0). Quita los periodos cuyo cobro ya no existe.
  Future<void> recalcPeriods() => db.transaction(_recalcPeriods);

  static Future<void> _recalcPeriods(Transaction tx) async {
    await tx.delete(
      'periods',
      where: 'income_txn_id NOT IN (SELECT id FROM txns)',
    );
    final rows = await tx.rawQuery(
      'SELECT p.*, t.date AS paid_on FROM periods p '
      'JOIN txns t ON t.id = p.income_txn_id ORDER BY t.date, p.id',
    );
    final bounds = periodBounds([
      for (final r in rows) parseYmd(r['paid_on']! as String),
    ]);
    var carry = 0;
    for (final (i, r) in rows.indexed) {
      final b = bounds[i];
      final values = <String, Object?>{
        'start_date': toYmd(b.start),
        'end_date': b.end == null ? null : toYmd(b.end!),
        'carry_cents': carry,
      };
      if (values.entries.any((e) => r[e.key] != e.value)) {
        await tx.update(
          'periods',
          values,
          where: 'id = ?',
          whereArgs: [r['id']],
        );
      }
      // Lo que sobró (o faltó) de este periodo pasa al siguiente.
      if (b.end case final end?) carry += await _netBetween(tx, b.start, end);
    }
  }

  /// Ingresos + retiros − gastos − apartados entre dos fechas (inclusivas),
  /// menos lo prestado neto (igual que `lentOut`, §5af).
  static Future<int> _netBetween(
    DatabaseExecutor db,
    DateTime from,
    DateTime to,
  ) async {
    final rows = await db.rawQuery(
      "SELECT COALESCE(SUM(CASE WHEN kind IN ('income', 'withdrawal') "
      'THEN amount_cents ELSE -amount_cents END), 0) AS net '
      'FROM txns WHERE date >= ? AND date <= ?',
      [toYmd(from), toYmd(to)],
    );
    final lent = await db.rawQuery(
      'SELECT COALESCE(SUM(amount_cents), 0) AS net FROM lending_moves '
      "WHERE kind != 'forgive' AND date >= ? AND date <= ? "
      'AND (account_id IS NULL OR account_id NOT IN '
      "(SELECT id FROM accounts WHERE type IN ('savings', 'investment')))",
      [toYmd(from), toYmd(to)],
    );
    return (rows.first['net']! as num).toInt() -
        (lent.first['net']! as num).toInt();
  }

  // ------------------------------------------------------------------ ajustes

  Future<String?> getSetting(String key) async {
    final rows = await db.query('settings', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<Map<String, String>> getAllSettings() async {
    final rows = await db.query('settings');
    return {
      for (final r in rows)
        if (r['value'] != null) r['key'] as String: r['value'] as String,
    };
  }

  Future<void> setSetting(String key, String? value) => db.insert('settings', {
    'key': key,
    'value': value,
  }, conflictAlgorithm: ConflictAlgorithm.replace);

  // ------------------------------------------------------------ borrar (§5j)

  /// Borra los movimientos y los pagos o cambios de deudas, de cuentas y de
  /// lo prestado fechados entre `from` y `to` (inclusivos). Los periodos de
  /// los cobros borrados se quitan
  /// al recalcular. Fijos, deudas, categorías y ajustes no cambian; los pagos
  /// fijos borrados no se vuelven a registrar (su `generated_until` sigue).
  Future<({int txns, int debtMoves, int accountMoves, int lendingMoves})>
  deleteBetween(DateTime from, DateTime to) => db.transaction((tx) async {
    final args = [toYmd(from), toYmd(to)];
    const where = 'date >= ? AND date <= ?';
    final txns = await tx.delete('txns', where: where, whereArgs: args);
    final moves = await tx.delete('debt_moves', where: where, whereArgs: args);
    // Transferencias, ajustes y rendimientos de cuentas (§5o).
    final accountMoves = await tx.delete(
      'account_moves',
      where: where,
      whereArgs: args,
    );
    final lendingMoves = await tx.delete(
      'lending_moves',
      where: where,
      whereArgs: args,
    );
    await _recalcPeriods(tx);
    return (
      txns: txns,
      debtMoves: moves,
      accountMoves: accountMoves,
      lendingMoves: lendingMoves,
    );
  });

  /// Deja la app como recién instalada: sin movimientos, fijos, deudas,
  /// periodos, palomitas, ciclos, cuentas ni compras a meses, y con las categorías de fábrica (más
  /// "Ahorro"). Los ajustes (meta de ahorro, avisos, respaldo automático) se
  /// conservan.
  Future<void> resetAll() => db.transaction((tx) async {
    for (final t in _tables) {
      if (t != 'settings') await tx.delete(t);
    }
    final batch = tx.batch();
    for (final c in seedCategories()) {
      batch.insert('categories', c.toMap());
    }
    await batch.commit(noResult: true);
    await tx.execute(kEnsureSavingCategorySql);
    await applyCategoryGroupsV7(tx);
    // Sin cuentas, nada de lo apartado está pasado a una (§5o); los datos
    // de la AFORE y del plan de deudas son datos, no ajustes (§5q, §5ab).
    for (final key in [
      SettingKeys.savingsAbsorbed,
      SettingKeys.debtExtra,
      SettingKeys.debtOrder,
      ...SettingKeys.afore,
    ]) {
      await tx.delete('settings', where: 'key = ?', whereArgs: [key]);
    }
  });

  // ----------------------------------------------------------------- respaldo

  static const _tables = [
    'categories',
    'recurring',
    'txns',
    'settings',
    'debts',
    'debt_moves',
    'set_asides',
    'periods',
    'card_cycles',
    'accounts',
    'account_moves',
    'plans',
    'goals',
    'lendings',
    'lending_moves',
    'payment_marks',
  ];
  static const backupFormat = 'cuentas_claras_backup';
  static const backupFormatVersion = 1;

  /// Foto completa de la BD, lista para convertir a JSON.
  Future<Map<String, Object?>> exportSnapshot() async {
    return {
      'format': backupFormat,
      'format_version': backupFormatVersion,
      'db_version': kDbVersion,
      'exported_at': _now().toIso8601String(),
      for (final t in _tables) t: await db.query(t, orderBy: _orderFor(t)),
    };
  }

  static String _orderFor(String table) => table == 'settings' ? 'key' : 'id';

  /// Reemplaza **todo** el contenido con el de un respaldo. Valida antes de
  /// borrar y lo hace en una transacción: si algo falla, no se pierde nada.
  Future<void> restoreSnapshot(Map<String, Object?> snap) async {
    if (snap['format'] != backupFormat) {
      throw BackupException('El archivo no es un respaldo de la app.');
    }
    final dbVersion = snap['db_version'];
    if (dbVersion is! int || dbVersion > kDbVersion) {
      throw BackupException(
        'El respaldo es de una versión más nueva de la app. Actualiza la app.',
      );
    }
    final data = <String, List<Map<String, Object?>>>{};
    try {
      for (final t in _tables) {
        final list = snap[t] as List<Object?>? ?? const [];
        data[t] = [
          for (final row in list) Map<String, Object?>.from(row! as Map),
        ];
      }
      // Valida que cada fila se pueda leer antes de tocar la BD.
      data['categories']!.forEach(Category.fromMap);
      data['recurring']!.forEach(Recurring.fromMap);
      data['txns']!.forEach(Txn.fromMap);
      // Los respaldos de la v1 no traen deudas: quedan vacías.
      data['debts']!.forEach(Debt.fromMap);
      data['debt_moves']!.forEach(DebtMove.fromMap);
      // Los de antes de la v4 no traen palomitas de quincena: quedan vacías.
      data['set_asides']!.forEach(SetAside.fromMap);
      // Los de antes de la v5 no traen periodos: se arman al restaurar.
      data['periods']!.forEach(Period.fromMap);
      // Los de antes de la v6 no traen ciclos de tarjeta: quedan vacíos.
      data['card_cycles']!.forEach(CardCycle.fromMap);
      // Los de antes de la v8 no traen cuentas: quedan vacías.
      data['accounts']!.forEach(Account.fromMap);
      data['account_moves']!.forEach(AccountMove.fromMap);
      // Los de antes de la v9 no traen compras a meses: quedan vacías.
      data['plans']!.forEach(Plan.fromMap);
      // Los de antes de la v11 no traen metas: quedan vacías.
      data['goals']!.forEach(Goal.fromMap);
      // Los de antes de la v14 no traen a quién le prestó: queda vacío.
      data['lendings']!.forEach(Lending.fromMap);
      data['lending_moves']!.forEach(LendingMove.fromMap);
      // Los de antes de la v17 no traen estas palomitas: quedan vacías.
      data['payment_marks']!.forEach(PaymentMark.fromMap);
    } catch (e) {
      throw BackupException('El respaldo está dañado o incompleto.');
    }

    await db.transaction((tx) async {
      for (final t in _tables) {
        await tx.delete(t);
      }
      final batch = tx.batch();
      for (final t in _tables) {
        for (final row in data[t]!) {
          batch.insert(t, row);
        }
      }
      await batch.commit(noResult: true);
      // Un respaldo anterior a los apartados (v1–v2) no trae categoría de
      // ahorro.
      await tx.execute(kEnsureSavingCategorySql);
      // Uno anterior a la v5 se pone al día como en la migración: cobro
      // manual y primer periodo.
      if (dbVersion < 5) await applyPeriodsV5(tx, _now());
      // Uno anterior a la v7 agrupa sus categorías como en la migración.
      if (dbVersion < 7) await applyCategoryGroupsV7(tx);
      // Uno anterior a la v16 no dice cuáles fijos son suscripciones.
      if (dbVersion < 16) await applySubscriptionsV16(tx);
      // Lo que hay ahora es justo lo de ese respaldo: cuenta como respaldado
      // ese día (si no, el aviso de respaldo saldría en cuanto se restaura).
      final exported = DateTime.tryParse('${snap['exported_at']}');
      if (exported != null) {
        await tx.insert('settings', {
          'key': SettingKeys.lastBackup,
          'value': toYmd(dateOnly(exported)),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }
}

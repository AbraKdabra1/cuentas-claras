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
}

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

  /// El movimiento que registra un pago del fijo `r` en `date`.
  static Map<String, Object?> _paymentRow(
    Recurring r,
    DateTime date,
    String createdAt,
  ) => {
    'date': toYmd(date),
    'kind': r.kind.code,
    'nature': Nature.fixed.code,
    'category_id': r.categoryId,
    'amount_cents': r.amountCents,
    'note': r.name,
    'recurring_id': r.id,
    'created_at': createdAt,
    'debt_id': r.debtId,
  };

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
          await tx.insert('txns', _paymentRow(r, d, createdAt));
        }
        created += dates.length;
        await tx.update(
          'recurring',
          {'generated_until': toYmd(t)},
          where: 'id = ?',
          whereArgs: [r.id],
        );
      }
      return created;
    });
  }

  /// "Ya lo pagué" (§5f): registra hoy el pago de `due` del fijo, igual que lo
  /// haría [generateDue], y lo da por generado para que no se repita.
  Future<void> payEarly(Recurring r, DateTime due, DateTime today) {
    return db.transaction((tx) async {
      await tx.insert(
        'txns',
        _paymentRow(r, dateOnly(today), _now().toIso8601String()),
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

  /// Borra la deuda y sus `debt_moves`. Sus gastos y fijos se conservan, solo
  /// se desligan.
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
      await tx.delete('card_cycles', where: 'debt_id = ?', whereArgs: [id]);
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

  /// Ingresos + retiros − gastos − apartados entre dos fechas (inclusivas).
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
    return (rows.first['net']! as num).toInt();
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

  /// Borra los movimientos y los pagos o cambios de deudas fechados entre
  /// `from` y `to` (inclusivos). Los periodos de los cobros borrados se quitan
  /// al recalcular. Fijos, deudas, categorías y ajustes no cambian; los pagos
  /// fijos borrados no se vuelven a registrar (su `generated_until` sigue).
  Future<({int txns, int debtMoves})> deleteBetween(
    DateTime from,
    DateTime to,
  ) => db.transaction((tx) async {
    final args = [toYmd(from), toYmd(to)];
    const where = 'date >= ? AND date <= ?';
    final txns = await tx.delete('txns', where: where, whereArgs: args);
    final moves = await tx.delete('debt_moves', where: where, whereArgs: args);
    await _recalcPeriods(tx);
    return (txns: txns, debtMoves: moves);
  });

  /// Deja la app como recién instalada: sin movimientos, fijos, deudas,
  /// periodos, palomitas ni ciclos, y con las categorías de fábrica (más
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

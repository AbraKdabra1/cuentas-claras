import 'package:sqflite/sqflite.dart';

import '../core/dates.dart';
import '../core/recurrence.dart';
import 'database.dart';
import 'models.dart';

/// Claves de la tabla `settings`.
abstract final class SettingKeys {
  static const savingsGoal = 'savings_goal';
  static const lastBackup = 'last_backup';

  // Fase 10 (CLAUDE.md §5e). Los interruptores son '0'/'1'; si faltan,
  // están encendidos.
  static const remindersQuincena = 'reminders_quincena';
  static const remindersPayments = 'reminders_payments';
  static const autoBackup = 'auto_backup';
  static const lastAutoBackup = 'last_auto_backup';
  static const notifPermissionAsked = 'notif_permission_asked';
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
    final db = await openAppDatabase(factory: factory, path: path);
    return Repository._(db, clock ?? DateTime.now);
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

  Future<bool> categoryInUse(int id) async {
    final n = Sqflite.firstIntValue(
      await db.rawQuery(
        'SELECT (SELECT COUNT(*) FROM txns WHERE category_id = ?)'
        ' + (SELECT COUNT(*) FROM recurring WHERE category_id = ?)',
        [id, id],
      ),
    );
    return (n ?? 0) > 0;
  }

  /// Borra la categoría, o la archiva si tiene movimientos o fijos.
  /// Devuelve `true` si se archivó.
  Future<bool> deleteOrArchiveCategory(int id) async {
    if (await categoryInUse(id)) {
      await db.update(
        'categories',
        {'archived': 1},
        where: 'id = ?',
        whereArgs: [id],
      );
      return true;
    }
    await db.delete('categories', where: 'id = ?', whereArgs: [id]);
    return false;
  }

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

  /// Pausar = `active = 0`. Al reactivar, `generated_until = ayer` para no
  /// cobrar el periodo pausado.
  Future<void> setRecurringActive(int id, bool active, DateTime today) async {
    await db.update(
      'recurring',
      {
        'active': active ? 1 : 0,
        if (active) 'generated_until': toYmd(addDays(dateOnly(today), -1)),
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

  /// Crea los movimientos de los fijos activos que vencieron en
  /// `(generated_until, today]` (o desde `start_date` si nunca se generó) y
  /// avanza `generated_until`. Idempotente: correrlo dos veces el mismo día no
  /// duplica nada. Devuelve cuántos movimientos creó.
  Future<int> generateDue(DateTime today) {
    final t = dateOnly(today);
    final createdAt = _now().toIso8601String();
    return db.transaction((tx) async {
      final rows = await tx.query('recurring', where: 'active = 1');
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
          await tx.insert('txns', {
            'date': toYmd(d),
            'kind': r.kind.code,
            'nature': Nature.fixed.code,
            'category_id': r.categoryId,
            'amount_cents': r.amountCents,
            'note': r.name,
            'recurring_id': r.id,
            'created_at': createdAt,
            'debt_id': r.debtId,
          });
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
      await tx.delete('debts', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<List<DebtMove>> getDebtMoves() async {
    final rows = await db.query('debt_moves', orderBy: 'date DESC, id DESC');
    return rows.map(DebtMove.fromMap).toList();
  }

  Future<int> insertDebtMove(DebtMove m) => db.insert('debt_moves', m.toMap());

  Future<void> updateDebtMove(DebtMove m) =>
      db.update('debt_moves', m.toMap(), where: 'id = ?', whereArgs: [m.id]);

  Future<void> deleteDebtMove(int id) =>
      db.delete('debt_moves', where: 'id = ?', whereArgs: [id]);

  // ------------------------------------------------------- quincena (§5d)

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

  // ----------------------------------------------------------------- respaldo

  static const _tables = [
    'categories',
    'recurring',
    'txns',
    'settings',
    'debts',
    'debt_moves',
    'set_asides',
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

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../core/dates.dart';
import 'seed.dart';

const String kDbFileName = 'cuentas_claras.db';

/// Versión actual del esquema. Para cambiarlo: súbela y agrega la migración
/// correspondiente en [_migrations]; nunca borres ni recrees tablas con datos.
const int kDbVersion = 17;

/// Datos de la v5 (CLAUDE.md §5f): los ingresos fijos quincenales pasan a
/// cobro manual y, si no hay periodos, el primero empieza en el último
/// ingreso de sueldo hasta `today` (de un fijo de cobro manual o de la
/// categoría "Sueldo"). Lo usan la migración v5 y la restauración de
/// respaldos viejos.
Future<void> applyPeriodsV5(DatabaseExecutor db, DateTime today) async {
  await db.execute(
    'UPDATE recurring SET manual = 1 '
    "WHERE kind = 'income' AND frequency = 'biweekly'",
  );
  final periods = Sqflite.firstIntValue(
    await db.rawQuery('SELECT COUNT(*) FROM periods'),
  );
  if ((periods ?? 0) > 0) return;
  final last = await db.rawQuery(
    '''
SELECT id, date FROM txns
WHERE kind = 'income' AND date <= ?
  AND (recurring_id IN (SELECT id FROM recurring WHERE manual = 1)
       OR category_id IN
         (SELECT id FROM categories WHERE kind = 'income' AND name = 'Sueldo'))
ORDER BY date DESC, id DESC
LIMIT 1''',
    [toYmd(dateOnly(today))],
  );
  if (last.isEmpty) return;
  await db.insert('periods', {
    'start_date': last.first['date'],
    'income_txn_id': last.first['id'],
    'carry_cents': 0,
  });
}

/// Nombre de una categoría general de la v1 que se queda como subcategoría
/// de su grupo: sin lo de los paréntesis y, si así se llama el grupo,
/// "Otros" (para no ver "Salud › Salud"). "Servicios (luz, agua, gas,
/// internet)" queda "Servicios"; "Vehículo (moto/auto)" en Vehículo, "Otros".
String keptSubcategoryName(String oldName, String groupName) {
  final base = oldName.replaceFirst(RegExp(r'\s*\(.*\)\s*$'), '').trim();
  return base == groupName ? 'Otros' : base;
}

/// Datos de la v7 (CLAUDE.md §5n): agrupa las categorías de gastos de la v1
/// en [kCategoryGroupsV7]. Las que se convierten en subcategoría se
/// renombran y conservan sus movimientos; las generales que se reparten se
/// quedan como subcategoría si tienen movimientos, fijos o presupuesto (con
/// [keptSubcategoryName]), y si no se borran. Las demás (Mascotas, Regalos… y las propias de Abraham)
/// quedan como principales sin subcategorías, después de los grupos. Lo usan
/// la migración v7, la restauración de respaldos viejos y "Borrar todo". No
/// hace nada si ya hay subcategorías.
Future<void> applyCategoryGroupsV7(DatabaseExecutor db) async {
  final grouped = Sqflite.firstIntValue(
    await db.rawQuery(
      'SELECT COUNT(*) FROM categories WHERE parent_id IS NOT NULL',
    ),
  );
  if ((grouped ?? 0) > 0) return;

  // Las de la v1 por nombre, antes de crear grupos que se llaman igual
  // (Transporte, Salud, Suscripciones).
  final old = <String, Map<String, Object?>>{};
  for (final row in await db.query(
    'categories',
    where: "kind = 'expense' AND parent_id IS NULL",
  )) {
    old.putIfAbsent(row['name']! as String, () => row);
  }
  Future<bool> used(int id) async =>
      (Sqflite.firstIntValue(
            await db.rawQuery(
              'SELECT (SELECT COUNT(*) FROM txns WHERE category_id = ?)'
              ' + (SELECT COUNT(*) FROM recurring WHERE category_id = ?)',
              [id, id],
            ),
          ) ??
          0) >
      0;

  final groupIds = <int>[];
  for (final (gi, g) in kCategoryGroupsV7.indexed) {
    final groupId = await db.insert('categories', {
      'name': g.name,
      'kind': 'expense',
      'icon': g.icon,
      'color': g.color,
      'sort': gi,
      'archived': 0,
    });
    groupIds.add(groupId);
    for (final (si, sub) in g.subs.indexed) {
      final from = sub.from == null ? null : old[sub.from];
      if (from != null) {
        await db.update(
          'categories',
          {
            'name': sub.name,
            'icon': sub.icon,
            'color': g.color,
            'sort': si,
            'parent_id': groupId,
          },
          where: 'id = ?',
          whereArgs: [from['id']],
        );
      } else {
        await db.insert('categories', {
          'name': sub.name,
          'kind': 'expense',
          'icon': sub.icon,
          'color': g.color,
          'sort': si,
          'archived': 0,
          'parent_id': groupId,
        });
      }
    }
    for (final (ri, name) in g.replaces.indexed) {
      final row = old[name];
      if (row == null) continue;
      final id = row['id']! as int;
      if (row['budget_cents'] != null || await used(id)) {
        await db.update(
          'categories',
          {
            'name': keptSubcategoryName(name, g.name),
            'color': g.color,
            'sort': g.subs.length + ri,
            'parent_id': groupId,
          },
          where: 'id = ?',
          whereArgs: [id],
        );
      } else {
        await db.delete('categories', where: 'id = ?', whereArgs: [id]);
      }
    }
  }
  // Las principales que quedan sin grupo van después de los grupos.
  final rest = await db.query(
    'categories',
    columns: ['id'],
    where:
        "kind = 'expense' AND parent_id IS NULL "
        'AND id NOT IN (${List.filled(groupIds.length, '?').join(', ')})',
    whereArgs: groupIds,
    orderBy: 'sort, id',
  );
  for (final (i, row) in rest.indexed) {
    await db.update(
      'categories',
      {'sort': groupIds.length + i},
      where: 'id = ?',
      whereArgs: [row['id']],
    );
  }
}

/// Crea la categoría "Ahorro" (tipo apartado) si no hay ninguna de ese tipo.
/// Lo usan la migración v3 y la restauración de respaldos viejos.
const String kEnsureSavingCategorySql = '''
INSERT INTO categories(name, kind, icon, color, sort, archived)
SELECT 'Ahorro', 'saving', 'savings', 4278225275, 0, 0
WHERE NOT EXISTS (SELECT 1 FROM categories WHERE kind = 'saving')''';

const List<String> _schemaV1 = [
  '''
CREATE TABLE categories(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  kind TEXT NOT NULL,
  icon TEXT NOT NULL,
  color INTEGER NOT NULL,
  budget_cents INTEGER,
  sort INTEGER NOT NULL DEFAULT 0,
  archived INTEGER NOT NULL DEFAULT 0
)''',
  '''
CREATE TABLE recurring(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  kind TEXT NOT NULL,
  category_id INTEGER NOT NULL,
  amount_cents INTEGER NOT NULL,
  frequency TEXT NOT NULL,
  day INTEGER NOT NULL,
  start_date TEXT NOT NULL,
  end_date TEXT,
  active INTEGER NOT NULL DEFAULT 1,
  generated_until TEXT,
  note TEXT
)''',
  '''
CREATE TABLE txns(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  date TEXT NOT NULL,
  kind TEXT NOT NULL,
  nature TEXT NOT NULL,
  category_id INTEGER NOT NULL,
  amount_cents INTEGER NOT NULL,
  note TEXT,
  recurring_id INTEGER,
  created_at TEXT NOT NULL
)''',
  'CREATE INDEX idx_txns_date ON txns(date)',
  'CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT)',
];

/// Migraciones: la clave es la versión a la que llevan el esquema. Las BD
/// nuevas se crean con v1 y aplican todas, así ambos caminos dan lo mismo.
const Map<int, List<String>> _migrations = {
  // v2: deudas (fase 3b).
  2: [
    '''
CREATE TABLE debts(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  type TEXT NOT NULL,
  opening_cents INTEGER NOT NULL,
  opening_date TEXT NOT NULL,
  installments INTEGER,
  limit_cents INTEGER,
  closed INTEGER NOT NULL DEFAULT 0,
  note TEXT
)''',
    '''
CREATE TABLE debt_moves(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  debt_id INTEGER NOT NULL,
  date TEXT NOT NULL,
  kind TEXT NOT NULL,
  amount_cents INTEGER NOT NULL,
  note TEXT,
  created_at TEXT NOT NULL
)''',
    'ALTER TABLE txns ADD COLUMN debt_id INTEGER',
    'ALTER TABLE recurring ADD COLUMN debt_id INTEGER',
  ],
  // v3: apartados de ahorro (fase 8). `kind` ya es texto: solo hace falta
  // una categoría de ahorro para empezar.
  3: [kEnsureSavingCategorySql],
  // v4: palomitas de la vista Quincena (fase 9).
  4: [
    '''
CREATE TABLE set_asides(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  recurring_id INTEGER NOT NULL,
  quincena TEXT NOT NULL,
  amount_cents INTEGER NOT NULL,
  created_at TEXT NOT NULL,
  UNIQUE(recurring_id, quincena)
)''',
  ],
  // v5: periodos de cobro a cobro y cobro manual (fase 11). Después corre
  // [applyPeriodsV5].
  5: [
    '''
CREATE TABLE periods(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  start_date TEXT NOT NULL,
  end_date TEXT,
  income_txn_id INTEGER NOT NULL UNIQUE,
  carry_cents INTEGER NOT NULL DEFAULT 0,
  leftover TEXT
)''',
    'ALTER TABLE recurring ADD COLUMN manual INTEGER NOT NULL DEFAULT 0',
  ],
  // v6: ciclos de la tarjeta de crédito (fase 13, §5h).
  6: [
    'ALTER TABLE debts ADD COLUMN cut_day INTEGER',
    'ALTER TABLE debts ADD COLUMN due_days INTEGER NOT NULL DEFAULT 20',
    '''
CREATE TABLE card_cycles(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  debt_id INTEGER NOT NULL,
  cut_date TEXT NOT NULL,
  due_date TEXT NOT NULL,
  due_manual INTEGER NOT NULL DEFAULT 0,
  real_cents INTEGER,
  UNIQUE(debt_id, cut_date)
)''',
  ],
  // v7: subcategorías (fase 17, §5n). Después corre [applyCategoryGroupsV7].
  7: ['ALTER TABLE categories ADD COLUMN parent_id INTEGER'],
  // v8: cuentas (fase 18, §5o). No crea ninguna: las agrega Abraham.
  8: [
    '''
CREATE TABLE accounts(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  type TEXT NOT NULL,
  opening_cents INTEGER NOT NULL,
  opening_date TEXT NOT NULL,
  gat_bp INTEGER,
  main INTEGER NOT NULL DEFAULT 0,
  sort INTEGER NOT NULL DEFAULT 0,
  archived INTEGER NOT NULL DEFAULT 0,
  note TEXT
)''',
    '''
CREATE TABLE account_moves(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  account_id INTEGER NOT NULL,
  date TEXT NOT NULL,
  kind TEXT NOT NULL,
  amount_cents INTEGER NOT NULL,
  transfer_id INTEGER,
  note TEXT,
  created_at TEXT NOT NULL
)''',
    'ALTER TABLE txns ADD COLUMN account_id INTEGER',
    'ALTER TABLE txns ADD COLUMN to_account_id INTEGER',
    'ALTER TABLE recurring ADD COLUMN account_id INTEGER',
    'ALTER TABLE recurring ADD COLUMN to_account_id INTEGER',
    'ALTER TABLE debt_moves ADD COLUMN account_id INTEGER',
  ],
  // v9: tarjetas completas (fase 19, §5p): tasa y CAT, pago mínimo e
  // intereses del corte, compras a meses y a abonos.
  9: [
    'ALTER TABLE debts ADD COLUMN rate_bp INTEGER',
    'ALTER TABLE debts ADD COLUMN cat_bp INTEGER',
    'ALTER TABLE card_cycles ADD COLUMN min_cents INTEGER',
    'ALTER TABLE card_cycles ADD COLUMN interest_txn_id INTEGER',
    '''
CREATE TABLE plans(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  debt_id INTEGER NOT NULL,
  name TEXT NOT NULL,
  category_id INTEGER NOT NULL,
  purchase_date TEXT NOT NULL,
  total_cents INTEGER NOT NULL,
  installments INTEGER NOT NULL,
  frequency TEXT,
  first_date TEXT,
  account_id INTEGER,
  generated INTEGER NOT NULL DEFAULT 0,
  note TEXT,
  created_at TEXT NOT NULL
)''',
    'ALTER TABLE txns ADD COLUMN plan_id INTEGER',
  ],
  // v10: gastos en otra moneda (fase 23, §5t): la moneda, el monto en ella
  // y el tipo de cambio; amount_cents sigue en pesos.
  10: [
    'ALTER TABLE txns ADD COLUMN currency TEXT',
    'ALTER TABLE txns ADD COLUMN foreign_cents INTEGER',
    'ALTER TABLE txns ADD COLUMN rate_e4 INTEGER',
  ],
  // v11: metas de ahorro con nombre y fecha (fase 30, §5aa).
  11: [
    '''
CREATE TABLE goals(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  target_cents INTEGER NOT NULL,
  target_date TEXT,
  opening_cents INTEGER NOT NULL DEFAULT 0,
  closed INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL
)''',
    'ALTER TABLE txns ADD COLUMN goal_id INTEGER',
    'ALTER TABLE recurring ADD COLUMN goal_id INTEGER',
  ],
  // v12: lo que se le paga al mes a una deuda, para el plan (fase 32, §5ab).
  12: ['ALTER TABLE debts ADD COLUMN pay_cents INTEGER'],
  // v13: mensualidades que ya se habían pagado al registrar la compra (fase
  // 33, §5ac).
  13: ['ALTER TABLE plans ADD COLUMN prior INTEGER NOT NULL DEFAULT 0'],
  // v14: dinero que prestó y los pagos que recibe (fase 36, §5af).
  14: [
    '''
CREATE TABLE lendings(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  opening_cents INTEGER NOT NULL DEFAULT 0,
  opening_date TEXT NOT NULL,
  due_date TEXT,
  note TEXT
)''',
    '''
CREATE TABLE lending_moves(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  lending_id INTEGER NOT NULL,
  date TEXT NOT NULL,
  kind TEXT NOT NULL,
  amount_cents INTEGER NOT NULL,
  account_id INTEGER,
  note TEXT,
  created_at TEXT NOT NULL
)''',
  ],
  // v15: un ticket dividido en varias categorías (fase 37, §5ag).
  15: ['ALTER TABLE txns ADD COLUMN split_id INTEGER'],
  // v16: qué gastos fijos son suscripciones (fase 38, §5ah). Después corre
  // [applySubscriptionsV16].
  16: [
    'ALTER TABLE recurring ADD COLUMN subscription INTEGER NOT NULL DEFAULT 0',
  ],
  // v17: separar el dinero (fase 39, §5ai): de qué cuenta se paga cada tarjeta
  // y las palomitas de los estados de cuenta y abonos (los fijos ya tienen las
  // suyas en set_asides).
  17: [
    'ALTER TABLE debts ADD COLUMN account_id INTEGER',
    '''
CREATE TABLE payment_marks(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  kind TEXT NOT NULL,
  ref_id INTEGER NOT NULL,
  quincena TEXT NOT NULL,
  amount_cents INTEGER NOT NULL,
  created_at TEXT NOT NULL,
  UNIQUE(kind, ref_id, quincena)
)''',
  ],
};

Future<void> _migrate(
  Database db,
  int from,
  int to,
  DateTime Function() clock,
) async {
  for (var v = from + 1; v <= to; v++) {
    for (final sql in _migrations[v] ?? const <String>[]) {
      await db.execute(sql);
    }
    if (v == 5) await applyPeriodsV5(db, clock());
    if (v == 7) await applyCategoryGroupsV7(db);
    if (v == 16) await applySubscriptionsV16(db);
  }
}

/// Marca como suscripción los gastos fijos de la categoría Suscripciones y sus
/// subcategorías. Lo usan la migración v16 y la restauración de respaldos
/// viejos.
Future<void> applySubscriptionsV16(DatabaseExecutor db) => db.execute('''
UPDATE recurring SET subscription = 1
WHERE kind = 'expense' AND category_id IN (
  SELECT c.id FROM categories c LEFT JOIN categories p ON p.id = c.parent_id
  WHERE '$kSubscriptionsCategory' IN (c.name, p.name)
)''');

/// Abre (o crea) la base de datos. `factory` y `path` permiten usar
/// `databaseFactoryFfi` + `inMemoryDatabasePath` en las pruebas; `version`
/// solo se cambia en pruebas de migración (crear una BD vieja). `clock` da
/// el "hoy" de la migración v5.
Future<Database> openAppDatabase({
  DatabaseFactory? factory,
  String? path,
  int version = kDbVersion,
  DateTime Function() clock = DateTime.now,
}) async {
  final f = factory ?? databaseFactory;
  final dbPath = path ?? p.join(await f.getDatabasesPath(), kDbFileName);
  return f.openDatabase(
    dbPath,
    options: OpenDatabaseOptions(
      version: version,
      // Cada apertura en memoria (pruebas) debe ser una BD independiente.
      singleInstance: dbPath != inMemoryDatabasePath,
      onCreate: (db, version) async {
        final batch = db.batch();
        for (final sql in _schemaV1) {
          batch.execute(sql);
        }
        for (final c in seedCategories()) {
          // La columna parent_id llega hasta la v7.
          batch.insert('categories', c.toMap()..remove('parent_id'));
        }
        await batch.commit(noResult: true);
        await _migrate(db, 1, version, clock);
      },
      onUpgrade: (db, from, to) => _migrate(db, from, to, clock),
    ),
  );
}

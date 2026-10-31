import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../core/dates.dart';
import 'seed.dart';

const String kDbFileName = 'cuentas_claras.db';

/// Versión actual del esquema. Para cambiarlo: súbela y agrega la migración
/// correspondiente en [_migrations]; nunca borres ni recrees tablas con datos.
const int kDbVersion = 6;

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
  }
}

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
          batch.insert('categories', c.toMap());
        }
        await batch.commit(noResult: true);
        await _migrate(db, 1, version, clock);
      },
      onUpgrade: (db, from, to) => _migrate(db, from, to, clock),
    ),
  );
}

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'seed.dart';

const String kDbFileName = 'cuentas_claras.db';

/// Versión actual del esquema. Para cambiarlo: súbela y agrega la migración
/// correspondiente en [_migrations]; nunca borres ni recrees tablas con datos.
const int kDbVersion = 4;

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
};

Future<void> _migrate(Database db, int from, int to) async {
  for (var v = from + 1; v <= to; v++) {
    for (final sql in _migrations[v] ?? const <String>[]) {
      await db.execute(sql);
    }
  }
}

/// Abre (o crea) la base de datos. `factory` y `path` permiten usar
/// `databaseFactoryFfi` + `inMemoryDatabasePath` en las pruebas; `version`
/// solo se cambia en pruebas de migración (crear una BD vieja).
Future<Database> openAppDatabase({
  DatabaseFactory? factory,
  String? path,
  int version = kDbVersion,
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
        await _migrate(db, 1, version);
      },
      onUpgrade: _migrate,
    ),
  );
}

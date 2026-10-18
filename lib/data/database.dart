import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'seed.dart';

const String kDbFileName = 'cuentas_claras.db';

/// Versión actual del esquema. Para cambiarlo: súbela y agrega la migración
/// correspondiente en [_migrations]; nunca borres ni recrees tablas con datos.
const int kDbVersion = 1;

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

/// Migraciones: la clave es la versión a la que llevan el esquema.
/// Ejemplo futuro: `2: ['ALTER TABLE txns ADD COLUMN account_id INTEGER']`.
const Map<int, List<String>> _migrations = {};

Future<void> _migrate(Database db, int from, int to) async {
  for (var v = from + 1; v <= to; v++) {
    for (final sql in _migrations[v] ?? const <String>[]) {
      await db.execute(sql);
    }
  }
}

/// Abre (o crea) la base de datos. `factory` y `path` permiten usar
/// `databaseFactoryFfi` + `inMemoryDatabasePath` en las pruebas.
Future<Database> openAppDatabase({
  DatabaseFactory? factory,
  String? path,
}) async {
  final f = factory ?? databaseFactory;
  final dbPath = path ?? p.join(await f.getDatabasesPath(), kDbFileName);
  return f.openDatabase(
    dbPath,
    options: OpenDatabaseOptions(
      version: kDbVersion,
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

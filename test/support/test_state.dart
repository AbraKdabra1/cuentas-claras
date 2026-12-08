import 'package:cuentas_claras/data/auto_backup_gateway.dart';
import 'package:cuentas_claras/data/home_widget_gateway.dart';
import 'package:cuentas_claras/data/lock_gateway.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/data/reminder_scheduler.dart';
import 'package:cuentas_claras/data/repository.dart';
import 'package:cuentas_claras/data/update_gateway.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// "Hoy" en las pruebas: lunes 19 de octubre de 2026, 10:00.
DateTime testNow() => DateTime(2026, 10, 19, 10);

DateTime d(int y, int m, int day) => DateTime.utc(y, m, day);

/// Estado con BD en memoria. Sin isolate: todas las operaciones se resuelven
/// en microtareas, así las pruebas de widgets no dependen de E/S real.
Future<AppState> openTestState({
  DateTime Function() clock = testNow,
  ReminderScheduler? reminders,
  AutoBackupGateway? autoBackup,
  UpdateGateway? updates,
  LockGateway? lock,
  HomeWidgetGateway? homeWidget,
  String currentVersion = '1.4.0',
}) async {
  sqfliteFfiInit();
  final repo = await Repository.open(
    factory: databaseFactoryFfiNoIsolate,
    path: inMemoryDatabasePath,
    clock: clock,
  );
  final state = AppState(
    repo,
    clock: clock,
    reminders: reminders,
    autoBackup: autoBackup,
    updates: updates,
    lock: lock,
    homeWidget: homeWidget,
    currentVersion: currentVersion,
  );
  await state.init();
  return state;
}

int categoryId(AppState state, String name) =>
    state.categories.firstWhere((c) => c.name == name).id!;

Txn txn(
  AppState state, {
  required DateTime date,
  required int cents,
  required String category,
  TxnKind kind = TxnKind.expense,
  Nature nature = Nature.variable,
  String? note,
}) => Txn(
  date: date,
  kind: kind,
  nature: nature,
  categoryId: categoryId(state, category),
  amountCents: cents,
  note: note,
  createdAt: state.clock(),
);

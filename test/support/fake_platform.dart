import 'dart:typed_data';

import 'package:cuentas_claras/data/auto_backup_gateway.dart';
import 'package:cuentas_claras/data/reminder_scheduler.dart';
import 'package:cuentas_claras/state/reminders.dart';

/// Doble de los avisos: guarda lo que se programó.
class FakeReminders implements ReminderScheduler {
  /// Cada llamada a [replaceAll], en orden.
  final calls = <List<Reminder>>[];
  int permissionRequests = 0;
  bool grant = true;

  List<Reminder> get scheduled => calls.isEmpty ? const [] : calls.last;

  @override
  Future<void> init({required void Function(String payload) onTap}) async {}

  @override
  Future<String?> launchPayload() async => null;

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return grant;
  }

  @override
  Future<void> replaceAll(List<Reminder> reminders) async =>
      calls.add(List.of(reminders));
}

/// Doble del respaldo automático: guarda en memoria o falla a propósito.
class FakeAutoBackup implements AutoBackupGateway {
  final saved = <({String fileName, Uint8List bytes, int keep})>[];
  Object? error;

  @override
  Future<String> save(String fileName, Uint8List bytes, {int keep = 8}) async {
    if (error case final e?) throw e;
    saved.add((fileName: fileName, bytes: bytes, keep: keep));
    return '$kAutoBackupFolder/$fileName';
  }
}

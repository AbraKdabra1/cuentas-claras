import 'dart:async';

import 'package:flutter/material.dart';

import 'app.dart';
import 'data/auto_backup_gateway.dart';
import 'data/reminder_scheduler.dart';
import 'data/repository.dart';
import 'state/app_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final repo = await Repository.open();
  final reminders = LocalNotificationsScheduler();
  final state = AppState(
    repo,
    reminders: reminders,
    autoBackup: const MediaStoreAutoBackup(),
  );
  // Si los avisos fallan, la app sigue funcionando sin ellos.
  try {
    await reminders.init(onTap: (_) => state.requestShowQuincena());
    if (await reminders.launchPayload() != null) state.requestShowQuincena();
  } catch (_) {}
  await state.init();
  runApp(CuentasClarasApp(state: state));
  unawaited(state.runAutoBackupIfDue());
}

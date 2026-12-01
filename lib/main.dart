import 'dart:async';

import 'package:flutter/material.dart';

import 'app.dart';
import 'data/auto_backup_gateway.dart';
import 'data/reminder_scheduler.dart';
import 'data/repository.dart';
import 'data/update_gateway.dart';
import 'state/app_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final repo = await Repository.open();
  final reminders = LocalNotificationsScheduler();
  const updates = GitHubUpdateGateway();
  final state = AppState(
    repo,
    reminders: reminders,
    autoBackup: const MediaStoreAutoBackup(),
    updates: updates,
  );
  // Si los avisos fallan, la app sigue funcionando sin ellos.
  try {
    await reminders.init(onTap: state.openFromReminder);
    final launched = await reminders.launchPayload();
    if (launched != null) state.openFromReminder(launched);
  } catch (_) {}
  await state.init();
  runApp(CuentasClarasApp(state: state));
  unawaited(state.runAutoBackupIfDue());
  // Si la app viene de actualizarse, el APK descargado ya no sirve.
  unawaited(updates.cleanUp());
  unawaited(state.checkForUpdateIfDue(onStart: true));
}

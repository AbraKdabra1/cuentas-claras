import 'dart:async';

import 'package:flutter/material.dart';

import 'app.dart';
import 'data/auto_backup_gateway.dart';
import 'data/home_widget_gateway.dart';
import 'data/lock_gateway.dart';
import 'data/reminder_scheduler.dart';
import 'data/repository.dart';
import 'data/update_gateway.dart';
import 'state/app_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final repo = await Repository.open();
  final reminders = LocalNotificationsScheduler();
  const updates = GitHubUpdateGateway();
  final widget = AndroidHomeWidget();
  final state = AppState(
    repo,
    reminders: reminders,
    autoBackup: const MediaStoreAutoBackup(),
    updates: updates,
    lock: LocalAuthGateway(),
    homeWidget: widget,
  );
  // Si los avisos fallan, la app sigue funcionando sin ellos.
  try {
    await reminders.init(onTap: state.openFromReminder);
    final launched = await reminders.launchPayload();
    if (launched != null) state.openFromReminder(launched);
  } catch (_) {}
  await state.init();
  // "+ Gasto" del widget (§5u): con la app cerrada llega como acción de
  // arranque; con la app abierta, por el canal.
  try {
    widget.onAction(state.openFromReminder);
    final action = await widget.takeLaunchAction();
    if (action != null) state.openFromReminder(action);
  } catch (_) {}
  runApp(CuentasClarasApp(state: state));
  // Lo que no urge espera a que Inicio ya se dibujó y se asentó, para no
  // competir con los primeros cuadros (§5l): respaldo automático, limpiar el
  // APK de una actualización ya instalada y buscar versión nueva.
  unawaited(
    Future<void>.delayed(kStartupWorkDelay, () async {
      await state.runAutoBackupIfDue();
      await updates.cleanUp();
      await state.checkForUpdateIfDue(onStart: true);
    }),
  );
}

/// Espera antes de las tareas de fondo al abrir la app.
const Duration kStartupWorkDelay = Duration(seconds: 3);

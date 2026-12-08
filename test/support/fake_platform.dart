import 'dart:typed_data';

import 'package:cuentas_claras/core/updates.dart';
import 'package:cuentas_claras/data/auto_backup_gateway.dart';
import 'package:cuentas_claras/data/home_widget_gateway.dart';
import 'package:cuentas_claras/data/lock_gateway.dart';
import 'package:cuentas_claras/data/reminder_scheduler.dart';
import 'package:cuentas_claras/data/update_gateway.dart';
import 'package:cuentas_claras/state/home_widget_data.dart';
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

/// Versión publicada de prueba.
ReleaseInfo fakeRelease(String version, {int size = 25 * 1024 * 1024}) =>
    ReleaseInfo(
      version: version,
      apkName: 'CuentasClaras-$version.apk',
      apkUrl:
          'https://github.com/AbraKdabra1/cuentas-claras/releases/download/'
          'v$version/CuentasClaras-$version.apk',
      sizeBytes: size,
    );

/// Doble de las actualizaciones: responde lo que se le diga y anota qué se
/// descargó e instaló.
class FakeUpdates implements UpdateGateway {
  ReleaseInfo? release;
  Object? error;
  Object? downloadError;
  bool allowed = true;
  int checks = 0;
  int settingsOpened = 0;
  int cleanUps = 0;
  final downloads = <ReleaseInfo>[];
  final installed = <String>[];

  /// Avances que reportó la descarga, en orden.
  final progress = <double?>[];

  @override
  Future<ReleaseInfo?> latest() async {
    checks++;
    if (error case final e?) throw e;
    return release;
  }

  @override
  Future<String> download(
    ReleaseInfo release, {
    void Function(double? progress)? onProgress,
  }) async {
    downloads.add(release);
    if (downloadError case final e?) throw e;
    for (final p in [0.0, 0.5, 1.0]) {
      progress.add(p);
      onProgress?.call(p);
    }
    return '/cache/updates/${release.apkName}';
  }

  @override
  Future<bool> canInstall() async => allowed;

  @override
  Future<void> openInstallSettings() async {
    settingsOpened++;
  }

  @override
  Future<void> install(String path) async {
    installed.add(path);
  }

  @override
  Future<void> cleanUp() async {
    cleanUps++;
  }
}

/// Doble del bloqueo con huella: responde [next] y anota cada motivo.
class FakeLock implements LockGateway {
  bool supported = true;
  LockResult next = LockResult.success;
  final reasons = <String>[];

  @override
  Future<bool> isSupported() async => supported;

  @override
  Future<LockResult> authenticate(String reason) async {
    reasons.add(reason);
    return next;
  }
}

/// Doble del widget de inicio: guarda cada actualización.
class FakeHomeWidget implements HomeWidgetGateway {
  final updates = <HomeWidgetData>[];
  String? launchAction;
  void Function(String action)? handler;

  HomeWidgetData? get shown => updates.isEmpty ? null : updates.last;

  @override
  Future<void> update(HomeWidgetData data) async => updates.add(data);

  @override
  Future<String?> takeLaunchAction() async {
    final a = launchAction;
    launchAction = null;
    return a;
  }

  @override
  void onAction(void Function(String action) handler) => this.handler = handler;
}

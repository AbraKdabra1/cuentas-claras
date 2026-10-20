import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../state/reminders.dart';

/// Programa los avisos en el teléfono (CLAUDE.md §5e). Las pruebas usan un
/// doble; la app usa [LocalNotificationsScheduler].
abstract class ReminderScheduler {
  /// Prepara los avisos. `onTap` recibe el `payload` del aviso tocado
  /// mientras la app está abierta o en segundo plano.
  Future<void> init({required void Function(String payload) onTap});

  /// El `payload` del aviso que abrió la app, o `null` si no la abrió un aviso.
  Future<String?> launchPayload();

  /// Pide el permiso de notificaciones (Android 13+). `true` si lo tiene.
  Future<bool> requestPermission();

  /// Cambia todos los avisos programados por estos.
  Future<void> replaceAll(List<Reminder> reminders);
}

/// Avisos locales con alarmas de Android: no necesitan servicios de Google.
class LocalNotificationsScheduler implements ReminderScheduler {
  final _plugin = FlutterLocalNotificationsPlugin();

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<void> init({required void Function(String payload) onTap}) async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
      ),
      onDidReceiveNotificationResponse: (r) => onTap(r.payload ?? ''),
    );
  }

  @override
  Future<String?> launchPayload() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details == null || !details.didNotificationLaunchApp) return null;
    return details.notificationResponse?.payload ?? '';
  }

  @override
  Future<bool> requestPermission() async =>
      await _android?.requestNotificationsPermission() ?? false;

  @override
  Future<void> replaceAll(List<Reminder> reminders) async {
    // Solo los programados: los que ya se ven en la barra se quedan.
    await _plugin.cancelAllPendingNotifications();
    for (final r in reminders) {
      await _plugin.zonedSchedule(
        id: r.id,
        title: r.title,
        body: r.body,
        payload: r.payload,
        // La hora local ya trae las reglas de horario del teléfono; en UTC
        // no hace falta la base de datos de zonas horarias.
        scheduledDate: tz.TZDateTime.from(r.when.toUtc(), tz.UTC),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'recordatorios',
            'Quincena y pagos',
            channelDescription:
                'Cuánto apartar el día de quincena y qué se cobra mañana',
            styleInformation: BigTextStyleInformation(r.body),
          ),
        ),
        // Inexacta: puede llegar unos minutos tarde, pero no pide el
        // permiso de alarmas exactas.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }
}

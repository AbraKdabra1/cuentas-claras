import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/app_info.dart';
import '../../data/auto_backup_gateway.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/reminders.dart';
import '../backup_actions.dart';
import '../reset_actions.dart';
import '../update_actions.dart';
import '../widgets/glass.dart';
import 'categories_screen.dart';
import 'pc_screen.dart';

/// Ajustes: categorías, meta de ahorro, avisos, respaldo, exportación a
/// Excel, versión y actualizaciones y, hasta abajo, borrar datos. Desde la
/// fase 16 es una pantalla que se abre con el engrane de Inicio (§5m).
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  /// Valor del deslizador mientras se arrastra; se guarda al soltar.
  double? _goal;

  /// Enciende o apaga un aviso; al encenderlo pide el permiso si falta.
  Future<void> _setReminder(
    Future<void> Function(bool on) save,
    bool on,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final state = AppScope.read(context);
    await save(on);
    if (!on || await state.requestNotificationPermission()) return;
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'Activa las notificaciones de Cuentas Claras en los ajustes del '
          'teléfono.',
        ),
      ),
    );
  }

  /// Enciende el bloqueo (pide la huella para confirmar) o lo apaga.
  Future<void> _setLock(bool on) async {
    final messenger = ScaffoldMessenger.of(context);
    final r = await AppScope.read(context).setLockEnabled(on);
    final text = switch (r) {
      LockResult.success => null,
      LockResult.notAvailable =>
        'Primero configura una huella o un bloqueo de pantalla (PIN, patrón '
            'o contraseña) en tu teléfono.',
      LockResult.canceled => 'No se activó: no se confirmó la huella.',
      LockResult.error => 'No se pudo pedir la huella en este teléfono.',
    };
    if (text != null) {
      messenger.showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _pickDailyTime() async {
    final state = AppScope.read(context);
    final m = state.dailyReminderMinutes;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
      helpText: 'Hora del recordatorio',
    );
    if (picked == null) return;
    await state.setDailyReminderMinutes(picked.hour * 60 + picked.minute);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final goal = _goal ?? state.savingsGoalPercent.toDouble();
    // Solo las principales; las subcategorías van aparte (§5n).
    int activeOf(TxnKind kind) => state.categories
        .where((c) => c.kind == kind && !c.archived && c.parentId == null)
        .length;
    final subcats = state.categories
        .where((c) => !c.archived && c.parentId != null)
        .length;
    final expenseCats = activeOf(TxnKind.expense);
    final incomeCats = activeOf(TxnKind.income);
    final savingCats = activeOf(TxnKind.saving);
    final year = state.today.year;
    final last = state.lastBackup;
    final update = state.availableUpdate;

    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );

    // Pantalla propia (se abre con el engrane de Inicio, §5m), con su fondo
    // de cristal y el botón Atrás.
    return GlassScaffold(
      appBar: AppBar(title: const Text('Ajustes')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 48),
        children: [
          header('Categorías'),
          ListTile(
            leading: const Icon(Icons.category_rounded),
            title: const Text('Categorías'),
            subtitle: Text(
              '$expenseCats de gastos ($subcats subcategorías) · '
              '$incomeCats de ingresos · $savingCats de ahorro',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const CategoriesScreen(),
              ),
            ),
          ),
          header('Meta de ahorro'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Ahorrar el ${goal.round()} % de lo que entra cada mes. '
              'Inicio y Análisis te muestran cómo vas.',
            ),
          ),
          SliderTheme(
            // Sin las 50 marquitas: el valor ya se lee arriba.
            data: SliderTheme.of(context)
                .copyWith(tickMarkShape: SliderTickMarkShape.noTickMark),
            child: Slider(
              value: goal,
              max: 50,
              divisions: 50,
              label: '${goal.round()} %',
              onChanged: (v) => setState(() => _goal = v),
              onChangeEnd: (v) async {
                await state.setSavingsGoal(v.round());
                if (mounted) setState(() => _goal = null);
              },
            ),
          ),
          if (state.canLock) ...[
            header('Seguridad'),
            SwitchListTile(
              key: const ValueKey('lock-switch'),
              secondary: const Icon(Icons.fingerprint_rounded),
              title: const Text('Bloquear con huella'),
              subtitle: const Text(
                'Al abrir la app la pide; si falla, usa el PIN o patrón de '
                'tu teléfono.',
              ),
              value: state.lockEnabled,
              onChanged: (v) => unawaited(_setLock(v)),
            ),
            if (state.lockEnabled)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Pedirla de nuevo al volver a la app:'),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final secs in kLockAfterOptions)
                          ChoiceChip(
                            key: ValueKey('lock-after-$secs'),
                            label: Text(lockAfterLabel(secs)),
                            selected: state.lockAfter.inSeconds == secs,
                            onSelected: (_) =>
                                unawaited(state.setLockAfterSeconds(secs)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
          header('Avisos'),
          SwitchListTile(
            key: const ValueKey('daily-switch'),
            secondary: const Icon(Icons.edit_note_rounded),
            title: const Text('Registrar tus gastos'),
            subtitle: Text(
              'A las ${formatHm(state.dailyReminderMinutes)} todos los días, '
              'solo si ese día no registraste nada.',
            ),
            value: state.remindDaily,
            onChanged: (v) => _setReminder(state.setRemindDaily, v),
          ),
          if (state.remindDaily)
            ListTile(
              key: const ValueKey('daily-time'),
              contentPadding: const EdgeInsets.only(left: 72, right: 24),
              title: const Text('Hora del recordatorio'),
              trailing: Text(
                formatHm(state.dailyReminderMinutes),
                style: theme.textTheme.titleMedium,
              ),
              onTap: () => unawaited(_pickDailyTime()),
            ),
          SwitchListTile(
            secondary: const Icon(Icons.notifications_active_outlined),
            title: const Text('¿Ya te pagaron?'),
            subtitle: const Text(
              'A las 9:00 del día en que sueles cobrar, si aún no '
              'registras el cobro.',
            ),
            value: state.remindPayday,
            onChanged: (v) => _setReminder(state.setRemindPayday, v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.event_note_outlined),
            title: const Text('Un día antes de cada pago'),
            subtitle: const Text('A las 19:00: qué se cobra mañana.'),
            value: state.remindPayments,
            onChanged: (v) => _setReminder(state.setRemindPayments, v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.credit_card_rounded),
            title: const Text('Tarjeta de crédito'),
            subtitle: const Text(
              'A las 9:00: el día de corte, 3 días antes del límite y ese '
              'día si aún no pagas.',
            ),
            value: state.remindCard,
            onChanged: (v) => _setReminder(state.setRemindCard, v),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Si no te llegan en un Huawei: Ajustes del teléfono, '
              'Batería, Inicio de aplicaciones, Cuentas Claras. Apaga '
              '"Gestionar automáticamente" y deja encendidas las tres '
              'opciones.',
              style: muted,
            ),
          ),
          header('Widget'),
          SwitchListTile(
            key: const ValueKey('widget-amounts'),
            secondary: const Icon(Icons.widgets_outlined),
            title: const Text('Mostrar cifras en el widget'),
            subtitle: Text(
              state.lockEnabled
                  ? 'Cuánto te queda, a la vista en la pantalla de inicio '
                        'aunque la app esté bloqueada. Apagado, solo el botón '
                        '+ Gasto.'
                  : 'Cuánto te queda y el botón + Gasto. Apagado, solo el '
                        'botón.',
            ),
            value: state.widgetShowAmounts,
            onChanged: (v) => unawaited(state.setWidgetShowAmounts(v)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Para ponerlo: mantén presionada la pantalla de inicio del '
              'teléfono, toca Widgets y busca Cuentas Claras.',
              style: muted,
            ),
          ),
          header('Respaldo'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Icon(
                  state.backupReminderDue
                      ? Icons.warning_amber_rounded
                      : Icons.verified_user_outlined,
                  size: 20,
                  color: state.backupReminderDue
                      ? theme.colorScheme.error
                      : theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(lastBackupText(last, state.today))),
              ],
            ),
          ),
          ListTile(
            leading: const Icon(Icons.save_alt_rounded),
            title: const Text('Guardar respaldo'),
            subtitle: const Text(
              'Un archivo .json con todo: guárdalo fuera del teléfono '
              '(Drive, correo, la PC).',
            ),
            onTap: () => unawaited(saveBackup(context)),
          ),
          ListTile(
            leading: const Icon(Icons.restore_rounded),
            title: const Text('Restaurar respaldo'),
            subtitle: const Text('Reemplaza todo con un respaldo .json.'),
            onTap: () => unawaited(restoreBackup(context)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.update_rounded),
            title: const Text('Respaldo automático semanal'),
            subtitle: Text(
              state.autoBackupError != null
                  ? 'No se pudo guardar: ${state.autoBackupError}'
                  : state.autoBackupEnabled
                  ? 'En $kAutoBackupFolder (se queda en el teléfono). '
                        '${lastAutoBackupText(state.lastAutoBackup, state.today)}.'
                  : 'Apagado.',
              style: state.autoBackupError != null
                  ? TextStyle(color: theme.colorScheme.error)
                  : null,
            ),
            isThreeLine: true,
            value: state.autoBackupEnabled,
            onChanged: (v) => unawaited(state.setAutoBackup(v)),
          ),
          header('Exportar a Excel'),
          ListTile(
            key: const ValueKey('xlsx-year'),
            leading: const Icon(Icons.grid_on_rounded),
            title: Text('Libro de Excel de $year'),
            subtitle: const Text(
              'Movimientos, cada mes, por categoría y tus cuentas y deudas '
              '(.xlsx).',
            ),
            onTap: () => unawaited(exportXlsx(context, year: year)),
          ),
          ListTile(
            key: const ValueKey('xlsx-all'),
            leading: const Icon(Icons.grid_view_rounded),
            title: const Text('Libro de Excel con todo'),
            subtitle: const Text('Todos los años en un solo archivo (.xlsx).'),
            onTap: () => unawaited(exportXlsx(context)),
          ),
          ListTile(
            leading: const Icon(Icons.table_view_rounded),
            title: Text('Movimientos de $year (.csv)'),
            onTap: () => unawaited(exportCsv(context, year: year)),
          ),
          ListTile(
            leading: const Icon(Icons.table_view_outlined),
            title: const Text('Todos los movimientos (.csv)'),
            onTap: () => unawaited(exportCsv(context)),
          ),
          header('Tu PC'),
          ListTile(
            key: const ValueKey('pc-tile'),
            leading: const Icon(Icons.computer_rounded),
            title: const Text('Ver en la PC'),
            subtitle: const Text(
              'Tu resumen y las descargas en el navegador de tu PC, por '
              'Wi-Fi.',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => unawaited(openPcScreen(context)),
          ),
          header('Versión y actualizaciones'),
          ListTile(
            leading: const Icon(Icons.info_outline_rounded),
            title: Text('$kAppName $kAppVersion'),
            subtitle: const Text(
              'Tus datos se guardan solo en este teléfono. Guarda un '
              'respaldo de vez en cuando.',
            ),
          ),
          if (state.canUpdate) ...[
            ListTile(
              key: const ValueKey('update-tile'),
              leading: Icon(
                update == null
                    ? Icons.system_update_outlined
                    : Icons.system_update_rounded,
                color: update == null ? null : theme.colorScheme.primary,
              ),
              title: Text(
                update == null
                    ? 'Buscar actualización'
                    : 'Actualizar a la ${update.version}',
              ),
              subtitle: Text(
                state.checkingUpdate
                    ? 'Buscando…'
                    : state.downloadingUpdate
                    ? 'Descargando…'
                    : lastUpdateCheckText(
                        state.lastUpdateCheck,
                        state.today,
                      ),
              ),
              onTap: state.checkingUpdate || state.downloadingUpdate
                  ? null
                  : () => unawaited(
                      update == null
                          ? checkForUpdates(context)
                          : startUpdate(context),
                    ),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.travel_explore_rounded),
              title: const Text('Buscar al abrir la app'),
              subtitle: const Text(
                'Si hay una versión nueva te avisa en Inicio.',
              ),
              value: state.autoUpdateCheck,
              onChanged: (v) => unawaited(state.setAutoUpdateCheck(v)),
            ),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              '${state.txns.length} movimientos · '
              '${state.recurring.length} fijos · '
              '${state.debts.length} deudas',
              style: muted,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 32, 16, 4),
            child: Text(
              'Borrar datos',
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Antes de borrar se guarda un respaldo en '
              '$kAutoBackupFolder.',
              style: muted,
            ),
          ),
          ListTile(
            leading: Icon(
              Icons.delete_sweep_outlined,
              color: theme.colorScheme.error,
            ),
            title: const Text('Borrar movimientos de un mes'),
            subtitle: const Text(
              'Eliges el mes y ves qué se borra antes de confirmar.',
            ),
            onTap: () => unawaited(deleteMonthData(context)),
          ),
          ListTile(
            leading: Icon(
              Icons.delete_forever_outlined,
              color: theme.colorScheme.error,
            ),
            title: Text(
              'Borrar todos los datos',
              style: TextStyle(color: theme.colorScheme.error),
            ),
            subtitle: const Text(
              'Deja la app como recién instalada. Pide escribir '
              '$kResetWord.',
            ),
            onTap: () => unawaited(deleteAllData(context)),
          ),
        ],
      ),
    );
  }
}

/// "Al salir", "1 minuto", "5 minutos".
String lockAfterLabel(int seconds) => switch (seconds) {
  0 => 'Al salir',
  60 => '1 minuto',
  _ when seconds % 60 == 0 => '${seconds ~/ 60} minutos',
  _ => '$seconds segundos',
};

/// Abre Ajustes encima de las pestañas (engrane de Inicio, §5m).
Future<void> openSettings(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));

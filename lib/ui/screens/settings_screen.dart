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

/// Las páginas de Ajustes (CLAUDE.md §5w).
enum SettingsPage {
  goal('Meta de ahorro'),
  alerts('Avisos'),
  backup('Respaldo'),
  export('Excel y PC'),
  security('Seguridad y widget'),
  version('Versión y actualizaciones'),
  reset('Borrar datos');

  const SettingsPage(this.title);
  final String title;
}

/// Ajustes (engrane de Inicio, §5m): un menú corto con el estado de cada cosa
/// (§5w). Con `page`, esa página.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.page});

  /// `null` = el menú.
  final SettingsPage? page;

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
    final page = widget.page;
    // Pantalla propia, con su fondo de cristal y el botón Atrás.
    return GlassScaffold(
      appBar: AppBar(title: Text(page?.title ?? 'Ajustes')),
      body: ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 48),
        children: switch (page) {
          null => _menu(state),
          SettingsPage.goal => _goalPage(state),
          SettingsPage.alerts => _alertsPage(state),
          SettingsPage.backup => _backupPage(state),
          SettingsPage.export => _exportPage(state),
          SettingsPage.security => _securityPage(state),
          SettingsPage.version => _versionPage(state),
          SettingsPage.reset => _resetPage(),
        },
      ),
    );
  }

  /// Texto de ayuda en gris.
  Widget _help(String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ menú

  List<Widget> _menu(AppState state) {
    final scheme = Theme.of(context).colorScheme;
    // Solo las principales; las subcategorías van aparte (§5n).
    int activeOf(TxnKind kind) => state.categories
        .where((c) => c.kind == kind && !c.archived && c.parentId == null)
        .length;
    final alerts = [
      state.remindDaily,
      state.remindPayday,
      state.remindPayments,
      state.remindCard,
    ];
    final on = alerts.where((v) => v).length;
    final goal = state.savingsGoalPercent;
    final update = state.availableUpdate;

    Widget item({
      required IconData icon,
      required String title,
      required String status,
      required VoidCallback onTap,
      Color? color,
      bool alert = false,
    }) => ListTile(
      leading: Icon(icon, color: color),
      title: Text(title, style: color == null ? null : TextStyle(color: color)),
      subtitle: Text(
        status,
        style: alert ? TextStyle(color: scheme.error) : null,
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );
    VoidCallback open(SettingsPage page) =>
        () => unawaited(openSettings(context, page: page));
    Widget group(List<Widget> items) => GlassCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(children: items),
    );

    return [
      group([
        item(
          icon: Icons.category_rounded,
          title: 'Categorías y presupuestos',
          status:
              '${activeOf(TxnKind.expense)} de gastos · '
              '${activeOf(TxnKind.income)} de ingresos',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const CategoriesScreen()),
          ),
        ),
        item(
          icon: Icons.flag_rounded,
          title: SettingsPage.goal.title,
          status: goal == 0 ? 'Sin meta' : '$goal % de lo que entra',
          onTap: open(SettingsPage.goal),
        ),
        item(
          icon: Icons.notifications_active_outlined,
          title: SettingsPage.alerts.title,
          status: on == 0
              ? 'Apagados'
              : on == alerts.length
              ? 'Todos encendidos'
              : '$on de ${alerts.length} encendidos',
          onTap: open(SettingsPage.alerts),
        ),
      ]),
      group([
        item(
          icon: Icons.save_alt_rounded,
          title: SettingsPage.backup.title,
          status: lastBackupText(state.lastBackup, state.today),
          alert: state.backupReminderDue || state.autoBackupError != null,
          onTap: open(SettingsPage.backup),
        ),
        item(
          icon: Icons.grid_on_rounded,
          title: SettingsPage.export.title,
          status: 'Exporta o míralo en tu computadora',
          onTap: open(SettingsPage.export),
        ),
        item(
          icon: Icons.fingerprint_rounded,
          title: SettingsPage.security.title,
          status: state.lockEnabled ? 'Bloqueo con huella' : 'Sin bloqueo',
          onTap: open(SettingsPage.security),
        ),
        item(
          icon: Icons.system_update_outlined,
          title: SettingsPage.version.title,
          status: update == null
              ? '$kAppName $kAppVersion'
              : 'Hay una nueva: ${update.version}',
          onTap: open(SettingsPage.version),
        ),
      ]),
      group([
        item(
          icon: Icons.delete_outline_rounded,
          title: SettingsPage.reset.title,
          status: 'Un mes o todo, con respaldo antes',
          color: scheme.error,
          onTap: open(SettingsPage.reset),
        ),
      ]),
      const SizedBox(height: 16),
      Text(
        'Tus datos se guardan solo en este teléfono.\n'
        '${state.txns.length} movimientos · ${state.recurring.length} fijos · '
        '${state.debts.length} deudas',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: scheme.onSurfaceVariant),
      ),
    ];
  }

  // --------------------------------------------------------------- páginas

  List<Widget> _goalPage(AppState state) {
    final theme = Theme.of(context);
    final goal = _goal ?? state.savingsGoalPercent.toDouble();
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Text(
          '${goal.round()} %',
          textAlign: TextAlign.center,
          style: theme.textTheme.displayMedium,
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
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Text(
          'Ahorrar el ${goal.round()} % de lo que entra cada mes. '
          'Inicio y Análisis te muestran cómo vas.',
        ),
      ),
    ];
  }

  List<Widget> _alertsPage(AppState state) => [
    SwitchListTile(
      key: const ValueKey('daily-switch'),
      secondary: const Icon(Icons.edit_note_rounded),
      title: const Text('Registrar tus gastos'),
      subtitle: Text(
        'A las ${formatHm(state.dailyReminderMinutes)}, si ese día no '
        'registraste nada.',
      ),
      value: state.remindDaily,
      onChanged: (v) => _setReminder(state.setRemindDaily, v),
    ),
    if (state.remindDaily)
      ListTile(
        key: const ValueKey('daily-time'),
        contentPadding: const EdgeInsets.only(left: 56, right: 24),
        title: const Text('Hora del recordatorio'),
        trailing: Text(
          formatHm(state.dailyReminderMinutes),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        onTap: () => unawaited(_pickDailyTime()),
      ),
    SwitchListTile(
      secondary: const Icon(Icons.payments_outlined),
      title: const Text('¿Ya te pagaron?'),
      subtitle: const Text(
        'A las 9:00 del día en que sueles cobrar, si aún no registras el '
        'cobro.',
      ),
      value: state.remindPayday,
      onChanged: (v) => _setReminder(state.setRemindPayday, v),
    ),
    SwitchListTile(
      secondary: const Icon(Icons.event_note_outlined),
      title: const Text('Un día antes de cada pago'),
      subtitle: const Text(
        'A las 19:00: qué se cobra mañana. También, a las 9:00, si alguien '
        'quedó de pagarte ese día.',
      ),
      value: state.remindPayments,
      onChanged: (v) => _setReminder(state.setRemindPayments, v),
    ),
    SwitchListTile(
      secondary: const Icon(Icons.credit_card_rounded),
      title: const Text('Tarjeta de crédito'),
      subtitle: const Text(
        'A las 9:00: el día de corte, 3 días antes del límite y ese día si '
        'aún no pagas.',
      ),
      value: state.remindCard,
      onChanged: (v) => _setReminder(state.setRemindCard, v),
    ),
    const SizedBox(height: 8),
    _help(
      'Si no te llegan en un Huawei: Ajustes del teléfono, Batería, Inicio de '
      'aplicaciones, Cuentas Claras. Apaga "Gestionar automáticamente" y deja '
      'encendidas las tres opciones.',
    ),
  ];

  List<Widget> _backupPage(AppState state) {
    final theme = Theme.of(context);
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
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
            Expanded(
              child: Text(lastBackupText(state.lastBackup, state.today)),
            ),
          ],
        ),
      ),
      ListTile(
        leading: const Icon(Icons.cloud_upload_outlined),
        title: const Text('Enviar respaldo fuera del teléfono'),
        subtitle: const Text(
          'A Huawei Drive, a tu correo o a WhatsApp contigo. Si pierdes el '
          'teléfono, con él recuperas todo.',
        ),
        onTap: () => unawaited(sendBackup(context)),
      ),
      ListTile(
        leading: const Icon(Icons.save_alt_rounded),
        title: const Text('Guardar respaldo'),
        subtitle: const Text(
          'El mismo archivo .json en la carpeta que elijas.',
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
      _help(
        'El archivo no lleva contraseña: mándalo solo a un lugar tuyo. La '
        'copia de seguridad de Huawei no guarda tus descargas; por eso '
        'conviene enviarlo.',
      ),
    ];
  }

  List<Widget> _exportPage(AppState state) {
    final year = state.today.year;
    return [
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
      const Divider(height: 24, indent: 16, endIndent: 16),
      ListTile(
        key: const ValueKey('pc-tile'),
        leading: const Icon(Icons.computer_rounded),
        title: const Text('Ver en la PC'),
        subtitle: const Text(
          'Tu resumen y las descargas en el navegador de tu PC, por Wi-Fi.',
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => unawaited(openPcScreen(context)),
      ),
    ];
  }

  List<Widget> _securityPage(AppState state) => [
    if (state.canLock) ...[
      SwitchListTile(
        key: const ValueKey('lock-switch'),
        secondary: const Icon(Icons.fingerprint_rounded),
        title: const Text('Bloquear con huella'),
        subtitle: const Text(
          'Al abrir la app la pide; si falla, usa el PIN o patrón de tu '
          'teléfono.',
        ),
        value: state.lockEnabled,
        onChanged: (v) => unawaited(_setLock(v)),
      ),
      if (state.lockEnabled)
        Padding(
          padding: const EdgeInsets.fromLTRB(56, 0, 16, 8),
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
    SwitchListTile(
      key: const ValueKey('widget-amounts'),
      secondary: const Icon(Icons.widgets_outlined),
      title: const Text('Mostrar cifras en el widget'),
      subtitle: Text(
        state.lockEnabled
            ? 'Cuánto te queda, a la vista en la pantalla de inicio aunque la '
                  'app esté bloqueada. Apagado, solo el botón + Gasto.'
            : 'Cuánto te queda y el botón + Gasto. Apagado, solo el botón.',
      ),
      value: state.widgetShowAmounts,
      onChanged: (v) => unawaited(state.setWidgetShowAmounts(v)),
    ),
    _help(
      'Para poner el widget: mantén presionada la pantalla de inicio del '
      'teléfono, toca Widgets y busca Cuentas Claras.',
    ),
  ];

  List<Widget> _versionPage(AppState state) {
    final update = state.availableUpdate;
    return [
      const ListTile(
        leading: Icon(Icons.info_outline_rounded),
        title: Text('$kAppName $kAppVersion'),
        subtitle: Text('Actualizar conserva todos tus datos.'),
      ),
      if (state.canUpdate) ...[
        ListTile(
          key: const ValueKey('update-tile'),
          leading: Icon(
            update == null
                ? Icons.system_update_outlined
                : Icons.system_update_rounded,
            color: update == null
                ? null
                : Theme.of(context).colorScheme.primary,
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
                : lastUpdateCheckText(state.lastUpdateCheck, state.today),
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
          subtitle: const Text('Si hay una versión nueva te avisa en Inicio.'),
          value: state.autoUpdateCheck,
          onChanged: (v) => unawaited(state.setAutoUpdateCheck(v)),
        ),
      ],
    ];
  }

  List<Widget> _resetPage() {
    final error = Theme.of(context).colorScheme.error;
    return [
      _help('Antes de borrar se guarda un respaldo en $kAutoBackupFolder.'),
      ListTile(
        leading: Icon(Icons.delete_sweep_outlined, color: error),
        title: const Text('Borrar movimientos de un mes'),
        subtitle: const Text(
          'Eliges el mes y ves qué se borra antes de confirmar.',
        ),
        onTap: () => unawaited(deleteMonthData(context)),
      ),
      ListTile(
        leading: Icon(Icons.delete_forever_outlined, color: error),
        title: Text('Borrar todos los datos', style: TextStyle(color: error)),
        subtitle: const Text(
          'Deja la app como recién instalada. Pide escribir $kResetWord.',
        ),
        onTap: () => unawaited(deleteAllData(context)),
      ),
    ];
  }
}

/// "Al salir", "1 minuto", "5 minutos".
String lockAfterLabel(int seconds) => switch (seconds) {
  0 => 'Al salir',
  60 => '1 minuto',
  _ when seconds % 60 == 0 => '${seconds ~/ 60} minutos',
  _ => '$seconds segundos',
};

/// Abre Ajustes encima de las pestañas (engrane de Inicio, §5m) o, con
/// `page`, directo en esa página.
Future<void> openSettings(BuildContext context, {SettingsPage? page}) =>
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => SettingsScreen(page: page)));

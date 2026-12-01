import 'dart:async';

import 'package:flutter/material.dart';

import '../app.dart';
import '../core/updates.dart';

void _say(ScaffoldMessengerState messenger, String text) => messenger
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// "Buscar actualización" de Ajustes (CLAUDE.md §5i): revisa GitHub y, si hay
/// una versión nueva, ofrece instalarla.
Future<void> checkForUpdates(BuildContext context) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final ReleaseInfo? found;
  try {
    found = await state.checkForUpdate();
  } catch (e) {
    _say(messenger, 'No se pudo buscar la actualización. $e');
    return;
  }
  if (found == null) {
    _say(
      messenger,
      'Ya tienes la versión más reciente (${state.currentVersion}).',
    );
    return;
  }
  if (!context.mounted) return;
  await startUpdate(context);
}

/// Confirma, pide el permiso de instalar si falta, descarga y abre el
/// instalador de Android (que pide confirmar la actualización).
Future<void> startUpdate(BuildContext context) async {
  final state = AppScope.read(context);
  final release = state.availableUpdate;
  if (release == null || state.downloadingUpdate) return;
  final messenger = ScaffoldMessenger.of(context);
  final size = formatBytes(release.sizeBytes);

  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.system_update_rounded),
      title: Text('Versión ${release.version} disponible'),
      content: Text(
        'Tienes la ${state.currentVersion}. Se descarga '
        '${size.isEmpty ? 'de GitHub' : '($size)'} y Android te pide '
        'confirmar la actualización. Tus datos se conservan.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Ahora no'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Actualizar'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;

  if (!await state.canInstallUpdates()) {
    if (!context.mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.admin_panel_settings_outlined),
        title: const Text('Permite instalar actualizaciones'),
        content: const Text(
          'Android lo pide una sola vez. En la siguiente pantalla activa '
          '«Permitir de esta fuente» para Cuentas Claras, regresa y toca '
          'Actualizar otra vez.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Abrir ajustes'),
          ),
        ],
      ),
    );
    if (go == true) await state.openInstallSettings();
    return;
  }
  if (!context.mounted) return;

  final nav = Navigator.of(context);
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DownloadDialog(
        version: release.version,
        progress: state.updateProgress,
      ),
    ),
  );
  try {
    await state.downloadAndInstallUpdate();
  } catch (e) {
    _say(messenger, 'No se pudo actualizar. $e');
  } finally {
    nav.pop();
  }
}

/// Avance de la descarga; no se puede cerrar mientras baja.
class _DownloadDialog extends StatelessWidget {
  const _DownloadDialog({required this.version, required this.progress});

  final String version;
  final ValueNotifier<double?> progress;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text('Descargando la $version'),
        content: ValueListenableBuilder<double?>(
          valueListenable: progress,
          builder: (context, p, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LinearProgressIndicator(value: p ?? 0),
              const SizedBox(height: 12),
              Text(
                p == null
                    ? 'Preparando…'
                    : '${(p * 100).round()} % · no cierres la app',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

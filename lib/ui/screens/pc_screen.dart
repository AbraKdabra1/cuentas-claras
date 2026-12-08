import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../data/pc_server.dart';
import '../../state/app_state.dart';
import '../../state/pc_page.dart';
import '../theme.dart';
import '../widgets/glass.dart';

/// El servidor ya prendido y las direcciones del teléfono en la red.
typedef PcStart = ({PcServer server, List<String> addresses});

/// Prende el servidor de "Ver en la PC" con los datos de la app.
Future<PcStart> startPcServer(AppState state) async {
  final server = PcServer(
    dashboard: (month) => pcDashboardHtml(state.pcDashboard(month: month)),
    download: state.pcDownload,
  );
  await server.start();
  return (server: server, addresses: await localNetworkAddresses());
}

const _screen = MethodChannel('cuentas_claras/screen');

Future<void> _keepScreenOn(bool on) async {
  try {
    await _screen.invokeMethod<void>('keepOn', on);
  } catch (_) {}
}

/// "Ver en la PC" (CLAUDE.md §5v): mientras está abierta, la PC (en la misma
/// red Wi-Fi) ve el resumen y descarga Excel, CSV o el respaldo desde su
/// navegador, con el código que se muestra aquí.
class PcScreen extends StatefulWidget {
  const PcScreen({super.key, this.start = startPcServer});

  final Future<PcStart> Function(AppState state) start;

  @override
  State<PcScreen> createState() => _PcScreenState();
}

class _PcScreenState extends State<PcScreen> {
  late final AppState _state = AppScope.read(context);
  PcServer? _server;
  List<String> _addresses = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_start());
    });
  }

  Future<void> _start() async {
    _state.locked.addListener(_onLocked);
    try {
      final r = await widget.start(_state);
      if (!mounted) {
        await r.server.stop();
        return;
      }
      r.server.addListener(_onChange);
      setState(() {
        _server = r.server;
        _addresses = r.addresses;
      });
      await _keepScreenOn(true);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  /// Si la app se bloquea, la PC deja de ver los datos.
  void _onLocked() {
    if (_state.locked.value && mounted) {
      unawaited(Navigator.of(context).maybePop());
    }
  }

  @override
  void dispose() {
    _state.locked.removeListener(_onLocked);
    final server = _server;
    server?.removeListener(_onChange);
    unawaited(server?.stop());
    unawaited(_keepScreenOn(false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final server = _server;
    final port = server?.port;
    final big = theme.textTheme.headlineSmall?.copyWith(
      fontWeight: FontWeight.w700,
      color: theme.colorScheme.primary,
    );

    final List<Widget> body;
    if (_error != null) {
      body = [
        GlassCard(
          child: Text(
            'No se pudo abrir la conexión. Revisa que el teléfono esté en '
            'una red Wi-Fi e intenta de nuevo. ($_error)',
          ),
        ),
      ];
    } else if (server == null || port == null) {
      body = [
        const Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    } else {
      final code = server.code;
      body = [
        if (_addresses.isEmpty)
          GlassCard(
            tint: theme.colorScheme.error,
            child: const Text(
              'Conecta tu teléfono a una red Wi-Fi: la misma que usa tu PC.',
            ),
          )
        else
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('1. En el navegador de tu PC abre:', style: muted),
                const SizedBox(height: 4),
                SelectableText(
                  'http://${_addresses.first}:$port',
                  key: const ValueKey('pc-address'),
                  style: big,
                ),
                for (final other in _addresses.skip(1))
                  Text('o http://$other:$port', style: muted),
                const SizedBox(height: 16),
                Text('2. Escribe este código:', style: muted),
                const SizedBox(height: 4),
                Text(
                  '${code.substring(0, 3)} ${code.substring(3)}',
                  key: const ValueKey('pc-code'),
                  style: big?.copyWith(letterSpacing: 4),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Icon(
                      server.sessions == 0
                          ? Icons.hourglass_empty_rounded
                          : Icons.check_circle_rounded,
                      size: 20,
                      color: server.sessions == 0
                          ? theme.colorScheme.onSurfaceVariant
                          : context.appColors.income,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        server.sessions == 0
                            ? 'Esperando a tu PC…'
                            : server.sessions == 1
                            ? 'Tu PC ya entró.'
                            : '${server.sessions} navegadores entraron.',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('pc-new-code'),
                onPressed: server.newCode,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Cambiar código'),
              ),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.stop_circle_outlined),
                label: const Text('Terminar'),
              ),
            ],
          ),
        ),
      ];
    }

    return GlassScaffold(
      appBar: AppBar(title: const Text('Ver en la PC')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          ...body,
          GlassCard(
            child: Text(
              'Desde la PC ves cuánto te queda, tus cuentas, el mes y el año, y '
              'descargas Excel, CSV o el respaldo. No se puede cambiar nada '
              'desde ahí. Solo funciona mientras esta pantalla esté abierta '
              '(la pantalla no se apaga) y con la PC en la misma red Wi-Fi. '
              'Cambiar el código saca a los navegadores que ya entraron. '
              'Úsalo en la red de tu casa, no en una red pública.',
              style: muted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Abre "Ver en la PC".
Future<void> openPcScreen(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => const PcScreen()));

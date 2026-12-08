import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../state/app_state.dart';
import 'glass.dart';

/// Tapa toda la app (pestañas, pantallas, hojas y diálogos) con la pantalla
/// de bloqueo mientras [AppState.locked] (CLAUDE.md §5r). Va en
/// `MaterialApp.builder`, por encima del Navigator, para que lo de abajo
/// conserve su estado.
class LockGate extends StatelessWidget {
  const LockGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.read(context);
    return ValueListenableBuilder<bool>(
      valueListenable: state.locked,
      builder: (context, locked, _) => Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            excluding: locked,
            child: TickerMode(enabled: !locked, child: child),
          ),
          if (locked) const Positioned.fill(child: LockScreen()),
        ],
      ),
    );
  }
}

/// Pantalla de bloqueo: pide la huella (o el PIN o patrón del teléfono) al
/// aparecer y deja reintentar con "Desbloquear".
class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  bool _busy = false;
  LockResult? _last;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_unlock());
    });
  }

  Future<void> _unlock() async {
    if (_busy) return;
    setState(() => _busy = true);
    final r = await AppScope.read(context).unlock();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _last = r;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final noLock = _last == LockResult.notAvailable;
    final message = switch (_last) {
      LockResult.notAvailable =>
        'Tu teléfono ya no tiene huella ni bloqueo de pantalla.',
      LockResult.error => 'No se pudo pedir la huella. Intenta de nuevo.',
      _ => 'Usa tu huella o el PIN o patrón de tu teléfono.',
    };
    return Material(
      type: MaterialType.transparency,
      child: GlassBackground(
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.lock_rounded,
                      size: 44,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Cuentas Claras está bloqueada',
                    style: theme.textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    message,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    key: const ValueKey('lock-unlock'),
                    onPressed: _busy ? null : _unlock,
                    icon: const Icon(Icons.fingerprint_rounded),
                    label: const Text('Desbloquear'),
                  ),
                  if (noLock) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      key: const ValueKey('lock-disable'),
                      onPressed: () => unawaited(
                        AppScope.read(context).disableLockWithoutPhoneLock(),
                      ),
                      child: const Text('Entrar y quitar el bloqueo'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

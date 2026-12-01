import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import 'glass.dart';

/// Banda con título que se pliega o despliega al tocar su encabezado y
/// recuerda cómo quedó (CLAUDE.md §5g). `id` es una de las claves de
/// `Sections`.
class CollapsibleSection extends StatelessWidget {
  const CollapsibleSection({
    super.key,
    required this.id,
    required this.title,
    required this.child,
    this.trailing,
    this.glass = false,
    this.padChild = true,
  });

  final String id;
  final String title;
  final Widget child;

  /// Botones junto al título (p. ej. ‹ › o +).
  final Widget? trailing;

  /// Con desenfoque de fondo (en Inicio). Sin él también es de cristal:
  /// translúcida y con borde claro.
  final bool glass;

  /// Los ListTile ya traen su margen; el resto se alinea a 16.
  final bool padChild;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final collapsed = state.isCollapsed(id);

    final header = InkWell(
      onTap: () => unawaited(state.setCollapsed(id, !collapsed)),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, trailing == null ? 12 : 4, 8, 4),
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  vertical: trailing == null ? 0 : 8,
                ),
                child: Text(title, style: theme.textTheme.titleMedium),
              ),
            ),
            ?trailing,
            Padding(
              padding: const EdgeInsets.all(8),
              child: AnimatedRotation(
                turns: collapsed ? -0.25 : 0,
                duration: const Duration(milliseconds: 200),
                child: Icon(
                  Icons.expand_more_rounded,
                  semanticLabel: collapsed ? 'Desplegar' : 'Plegar',
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final body = AnimatedSize(
      duration: const Duration(milliseconds: 200),
      alignment: Alignment.topCenter,
      child: collapsed
          ? const SizedBox(width: double.infinity, height: 8)
          : Padding(
              padding: padChild
                  ? const EdgeInsets.fromLTRB(16, 4, 16, 16)
                  : const EdgeInsets.only(bottom: 8),
              child: child,
            ),
    );

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [header, body],
    );

    // Siempre de cristal (§5k); el desenfoque solo donde se pide, porque
    // cuesta más y sobre el fondo de manchas casi no se nota.
    return GlassCard(padding: EdgeInsets.zero, blur: glass, child: content);
  }
}

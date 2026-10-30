/// Efecto de cristal esmerilado, como en iOS (CLAUDE.md §5g): una tarjeta
/// translúcida que difumina lo que tiene detrás. Necesita un fondo con color
/// detrás ([GlassBackground]); sobre un fondo liso se ve como una tarjeta
/// clara.
library;

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../theme.dart';

const double _kGlassRadius = 24;

/// Fondo con manchas de color suaves para que el cristal tenga qué difuminar.
class GlassBackground extends StatelessWidget {
  const GlassBackground({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.appColors;
    final dark = scheme.brightness == Brightness.dark;

    Widget blob(Alignment at, double size, Color color) => Align(
      alignment: at,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              color.withValues(alpha: dark ? 0.32 : 0.30),
              color.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [scheme.surface, scheme.surfaceContainerLow],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Los colores de la app: verde azulado, azul y morado.
          blob(const Alignment(-1.3, -0.95), 380, colors.saving),
          blob(const Alignment(1.5, -0.3), 340, colors.fixed),
          blob(const Alignment(-1.1, 0.8), 360, colors.oneTime),
        ],
      ),
    );
  }
}

/// Tarjeta de cristal. `tint` le da un toque de color (p. ej. un aviso).
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.margin = const EdgeInsets.fromLTRB(16, 12, 16, 0),
    this.padding = const EdgeInsets.all(16),
    this.tint,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry margin;
  final EdgeInsetsGeometry padding;
  final Color? tint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = tint ?? Colors.white;
    final radius = BorderRadius.circular(_kGlassRadius);
    return Padding(
      padding: margin,
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  base.withValues(alpha: dark ? 0.16 : 0.62),
                  base.withValues(alpha: dark ? 0.06 : 0.34),
                ],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: dark ? 0.16 : 0.75),
              ),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: onTap,
                child: Padding(padding: padding, child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Botón de cristal (p. ej. "Me pagaron").
class GlassButton extends StatelessWidget {
  const GlassButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GlassCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      tint: scheme.primary,
      onTap: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: scheme.primary),
          const SizedBox(width: 8),
          Text(
            label,
            style: Theme.of(context).textTheme.labelLarge
                ?.copyWith(color: scheme.primary, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

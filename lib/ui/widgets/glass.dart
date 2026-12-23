/// Cristal esmerilado tipo iOS en toda la app (CLAUDE.md §5g y §5k): un
/// fondo con manchas de color suaves ([GlassBackground], [GlassScaffold]) y,
/// encima, paneles translúcidos con borde claro ([GlassCard]) y hojas con
/// desenfoque ([showGlassSheet]). Los colores salen de `theme.dart`.
library;

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Fondo con manchas de color suaves para que el cristal tenga qué difuminar.
/// `child` va encima (p. ej. un `Scaffold` transparente).
class GlassBackground extends StatelessWidget {
  const GlassBackground({super.key, this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.appColors;
    final dark = scheme.brightness == Brightness.dark;

    Widget blob(Alignment at, double size, Color color, [double scale = 1]) =>
        Align(
          alignment: at,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  color.withValues(alpha: (dark ? 0.16 : 0.12) * scale),
                  color.withValues(alpha: 0),
                ],
              ),
            ),
          ),
        );

    // El fondo va en su propia capa (RepaintBoundary): se dibuja una vez y
    // no se vuelve a pintar al desplazar listas o deslizar pestañas (§5l).
    final background = RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            // En claro, un fondo apenas más oscuro que el blanco de los
            // paneles para que se distingan.
            colors: dark
                ? [scheme.surface, scheme.surfaceContainerLow]
                : [scheme.surfaceContainerLow, scheme.surfaceContainer],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Los colores de la app: verde azulado, azul y morado.
            blob(const Alignment(-1.3, -0.95), 380, colors.saving),
            blob(const Alignment(1.5, -0.3), 340, colors.fixed),
            blob(const Alignment(-1.1, 0.8), 360, colors.oneTime),
            blob(const Alignment(1.4, 1.15), 320, colors.saving, 0.8),
          ],
        ),
      ),
    );
    if (child == null) return background;
    return Stack(fit: StackFit.expand, children: [background, ?child]);
  }
}

/// `Scaffold` transparente sobre [GlassBackground]: así cada pantalla pinta
/// su propio fondo y las transiciones entre pantallas se ven limpias.
class GlassScaffold extends StatelessWidget {
  const GlassScaffold({
    super.key,
    this.appBar,
    required this.body,
    this.floatingActionButton,
    this.bottomNavigationBar,
  });

  final PreferredSizeWidget? appBar;
  final Widget body;
  final Widget? floatingActionButton;
  final Widget? bottomNavigationBar;

  @override
  Widget build(BuildContext context) => GlassBackground(
    child: Scaffold(
      backgroundColor: Colors.transparent,
      appBar: appBar,
      body: body,
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bottomNavigationBar,
    ),
  );
}

/// Tarjeta de cristal: relleno translúcido con degradado y borde claro.
/// `tint` le da un toque de color (p. ej. un aviso). `blur` difumina de verdad
/// lo que hay detrás con un `BackdropFilter`; está apagado porque se recalcula
/// en cada cuadro al desplazar y trababa Inicio, y sobre el fondo de manchas
/// casi no se nota (§5l). Úsalo solo en algo fijo que no se desplace.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.margin = const EdgeInsets.fromLTRB(16, 12, 16, 0),
    this.padding = const EdgeInsets.all(16),
    this.tint,
    this.onTap,
    this.blur = false,
  });

  final Widget child;
  final EdgeInsetsGeometry margin;
  final EdgeInsetsGeometry padding;
  final Color? tint;
  final VoidCallback? onTap;
  final bool blur;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final dark = brightness == Brightness.dark;
    final base = tint ?? Colors.white;
    final radius = BorderRadius.circular(kGlassRadius);
    final panel = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            // Con `tint`, el color apenas asoma; sin él, casi opaco para que
            // el texto se lea sin competir con el fondo (§5w).
            base.withValues(alpha: dark ? 0.12 : (tint == null ? 0.86 : 0.20)),
            base.withValues(alpha: dark ? 0.07 : (tint == null ? 0.70 : 0.12)),
          ],
        ),
        border: Border.all(color: glassBorder(brightness)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
    return Padding(
      padding: margin,
      child: ClipRRect(
        borderRadius: radius,
        child: blur
            ? BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                child: panel,
              )
            : panel,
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

/// Hoja inferior de cristal: difumina la pantalla de atrás. Todas las hojas
/// de la app (captura, editores, cobro…) se abren con esta función, que
/// también la hace de alto variable, respeta la barra de estado y dibuja su
/// asa.
Future<T?> showGlassSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  elevation: 0,
  builder: (ctx) => _GlassSheet(child: builder(ctx)),
);

class _GlassSheet extends StatelessWidget {
  const _GlassSheet({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    const radius = BorderRadius.vertical(top: Radius.circular(28));
    final fill = dark
        ? scheme.surfaceContainerHigh
        : scheme.surfaceContainerLowest;
    final animation = ModalRoute.of(context)?.animation;
    final content = _SheetBody(scheme: scheme, child: child);
    // El desenfoque solo cuando la hoja ya terminó de subir (§5m): mientras
    // se mueve, recalcularlo en cada cuadro la trababa. El BackdropFilter se
    // queda en su lugar y solo se apaga, para no perder el estado de la hoja.
    return ClipRRect(
      borderRadius: radius,
      child: animation == null
          ? _panel(theme, fill, dark, blur: true, child: content)
          : AnimatedBuilder(
              animation: animation,
              builder: (context, content) => _panel(
                theme,
                fill,
                dark,
                blur: animation.status == AnimationStatus.completed,
                child: content!,
              ),
              child: content,
            ),
    );
  }

  static Widget _panel(
    ThemeData theme,
    Color fill,
    bool dark, {
    required bool blur,
    required Widget child,
  }) => BackdropFilter(
    enabled: blur,
    filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
    // Sin borderRadius aquí: un borde solo arriba no admite esquinas
    // redondas; ya las recorta el ClipRRect. Sin desenfoque, más opaca.
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: fill.withValues(
          alpha: blur ? (dark ? 0.82 : 0.84) : (dark ? 0.94 : 0.95),
        ),
        border: Border(top: BorderSide(color: glassBorder(theme.brightness))),
      ),
      child: child,
    ),
  );
}

/// Asa y contenido de la hoja. El Material transparente va encima del
/// relleno: los ListTile pintan su fondo y sus toques en él (si no, el relleno
/// los taparía).
class _SheetBody extends StatelessWidget {
  const _SheetBody({required this.scheme, required this.child});

  final ColorScheme scheme;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Asa, como la de Material pero más baja.
          SizedBox(
            height: 28,
            child: Center(
              child: Container(
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
          Flexible(child: child),
        ],
      ),
    );
  }
}

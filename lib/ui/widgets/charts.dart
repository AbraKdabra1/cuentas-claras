import 'package:flutter/material.dart';

/// Barra horizontal dividida en partes proporcionales (p. ej. gasto Fijo /
/// Variable / Único). Las partes en 0 no se dibujan.
class StackedBar extends StatelessWidget {
  const StackedBar({super.key, required this.parts, this.height = 14});

  final List<({int value, Color color})> parts;
  final double height;

  @override
  Widget build(BuildContext context) {
    final total = parts.fold(0, (sum, p) => sum + (p.value > 0 ? p.value : 0));
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: SizedBox(
        height: height,
        child: total == 0
            ? ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
              )
            : Row(
                // Sin stretch, cada ColoredBox (sin hijo) mediría 0 de alto.
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final p in parts)
                    if (p.value > 0)
                      Expanded(
                        // Escala a 1000 para que partes chicas no desaparezcan.
                        flex: (p.value * 1000 / total).round().clamp(1, 1000),
                        child: ColoredBox(color: p.color),
                      ),
                ],
              ),
      ),
    );
  }
}

/// Barra de avance redondeada con fondo del mismo color, más tenue.
class RoundedProgress extends StatelessWidget {
  const RoundedProgress({
    super.key,
    required this.value,
    required this.color,
    this.height = 8,
  });

  /// 0..1 (se recorta).
  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: LinearProgressIndicator(
        value: value.clamp(0.0, 1.0),
        minHeight: height,
        color: color,
        backgroundColor: color.withValues(alpha: 0.15),
      ),
    );
  }
}

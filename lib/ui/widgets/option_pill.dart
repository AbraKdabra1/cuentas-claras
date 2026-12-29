import 'package:flutter/material.dart';

/// Pastilla sin borde: ícono opcional y nombre. Elegida, se llena de color.
/// La usan las categorías recientes y las fechas (Hoy, Ayer…).
class OptionPill extends StatelessWidget {
  const OptionPill({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.iconColor,
    this.selected = false,
    this.fill,
    this.onFill,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? iconColor;
  final bool selected;

  /// Su color al elegirla y el del texto encima; sin ellos, el tono suave de
  /// los demás selectores.
  final Color? fill;
  final Color? onFill;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = selected ? onFill ?? scheme.onSecondaryContainer : null;
    final icon = this.icon;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected
            ? fill ?? scheme.secondaryContainer
            : scheme.surfaceContainerLowest.withValues(alpha: 0.75),
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: icon == null
                ? const EdgeInsets.symmetric(horizontal: 12, vertical: 10)
                : const EdgeInsets.fromLTRB(11, 10, 14, 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: 18,
                    color: text ?? iconColor ?? scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 7),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: text,
                      fontWeight: selected ? FontWeight.w600 : null,
                      letterSpacing: 0,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

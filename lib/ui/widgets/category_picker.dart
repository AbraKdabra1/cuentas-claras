import 'package:flutter/material.dart';

import '../../data/models.dart';
import 'category_avatar.dart';

/// Selector de la categoría de un movimiento o un fijo (§5ad).
///
/// - **Eligiendo:** las principales en una cuadrícula de íconos, todas a la
///   vista (sin listas que se desplacen por dentro). Tocar una con
///   subcategorías las despliega justo debajo de su renglón; las que no
///   tienen se eligen de un toque. Con `recentIds`, arriba van las
///   subcategorías usadas hace poco.
/// - **Elegida:** todo se pliega en un renglón con la categoría y "Cambiar".
///
/// Solo se puede elegir una subcategoría, o una principal que no tiene.
/// `onSelected(null)` = se abrió otra principal y aún no se elige.
class CategoryPicker extends StatefulWidget {
  const CategoryPicker({
    super.key,
    required this.categories,
    required this.selectedId,
    required this.onSelected,
    this.showError = false,
    this.recentIds = const [],
    this.initialOpenId,
  });

  /// Principal que sale abierta si aún no hay nada elegido.
  final int? initialOpenId;

  /// Las de un tipo, principales y subcategorías mezcladas.
  final List<Category> categories;
  final int? selectedId;
  final ValueChanged<int?> onSelected;
  final bool showError;
  final List<int> recentIds;

  @override
  State<CategoryPicker> createState() => _CategoryPickerState();
}

/// Ancho mínimo de cada categoría de la cuadrícula: cuatro por renglón en un
/// teléfono y tres con la letra grande.
const double _minCell = 76;

class _CategoryPickerState extends State<CategoryPicker> {
  /// Principal abierta (con sus subcategorías a la vista).
  int? _open;

  /// La cuadrícula está a la vista; si no, solo el renglón de la elegida.
  late bool _choosing;

  final _panelKey = GlobalKey();

  Map<int, Category> get _byId => {for (final c in widget.categories) c.id!: c};

  /// La principal de una subcategoría (si está en la lista).
  int? _parentOf(int? id) {
    final parent = id == null ? null : _byId[id]?.parentId;
    return parent != null && _byId.containsKey(parent) ? parent : null;
  }

  @override
  void initState() {
    super.initState();
    _open = widget.selectedId == null
        ? widget.initialOpenId
        : _parentOf(widget.selectedId);
    if (!_byId.containsKey(_open)) _open = null;
    _choosing = !_byId.containsKey(widget.selectedId);
  }

  @override
  void didUpdateWidget(CategoryPicker old) {
    super.didUpdateWidget(old);
    if (widget.selectedId != old.selectedId) {
      _choosing = widget.selectedId == null;
      if (widget.selectedId != null) _open = _parentOf(widget.selectedId);
    }
    final known = _byId;
    // Cambió el tipo (gasto, ingreso, ahorro): son otras categorías.
    if (!known.containsKey(_open)) _open = null;
    if (!known.containsKey(widget.selectedId)) _choosing = true;
  }

  void _pick(int id) {
    setState(() {
      _open = _parentOf(id);
      _choosing = false;
    });
    widget.onSelected(id);
  }

  void _toggle(int id) {
    final opening = _open != id;
    setState(() => _open = opening ? id : null);
    // Abrir otra principal deja la elección pendiente.
    if (opening && _parentOf(widget.selectedId) != id) widget.onSelected(null);
  }

  /// Que lo recién desplegado no quede debajo del botón o del teclado.
  void _reveal(BuildContext? target, ScrollPositionAlignmentPolicy policy) {
    if (!mounted || target == null || !target.mounted) return;
    Scrollable.ensureVisible(
      target,
      duration: _duration,
      curve: Curves.easeOutCubic,
      alignmentPolicy: policy,
    );
  }

  /// Casi cero con "reducir animaciones": `AnimatedSize` no admite cero.
  Duration get _duration => MediaQuery.disableAnimationsOf(context)
      ? const Duration(milliseconds: 1)
      : const Duration(milliseconds: 220);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final byId = _byId;
    final chosen = byId[widget.selectedId];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedSize(
          duration: _duration,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          onEnd: () {
            if (!_choosing) {
              _reveal(
                context,
                ScrollPositionAlignmentPolicy.keepVisibleAtStart,
              );
            }
          },
          child: _choosing || chosen == null
              ? _grid(theme, byId)
              : _ChosenCategory(
                  category: chosen,
                  parent: byId[_parentOf(chosen.id)],
                  onTap: () => setState(() => _choosing = true),
                ),
        ),
        if (widget.showError)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _open != null ? 'Elige una subcategoría' : 'Elige una categoría',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
      ],
    );
  }

  Widget _grid(ThemeData theme, Map<int, Category> byId) {
    final children = <int, List<Category>>{};
    final tops = <Category>[];
    for (final c in widget.categories) {
      final parent = c.parentId;
      if (parent != null && byId.containsKey(parent)) {
        (children[parent] ??= []).add(c);
      } else {
        tops.add(c);
      }
    }
    final recents = [
      for (final id in widget.recentIds)
        if (byId[id] case final c? when _parentOf(id) != null) c,
    ];

    return LayoutBuilder(
      builder: (context, box) {
        final minCell =
            _minCell * MediaQuery.textScalerOf(context).scale(12) / 12;
        final columns = (box.maxWidth / minCell).floor().clamp(2, 6);
        final cell = box.maxWidth / columns;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (recents.isNotEmpty) ...[
              Text(
                'Recientes',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              _FadedEnd(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.only(right: _fadeWidth),
                  child: Row(
                    children: [
                      for (final (i, c) in recents.indexed) ...[
                        if (i > 0) const SizedBox(width: 8),
                        CategoryPill(
                          key: ValueKey('category-recent-${c.id}'),
                          category: c,
                          selected: c.id == widget.selectedId,
                          onTap: () => _pick(c.id!),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            for (var start = 0; start < tops.length; start += columns)
              ..._row(
                tops.skip(start).take(columns).toList(),
                children,
                columns,
                cell,
              ),
          ],
        );
      },
    );
  }

  /// Un renglón de la cuadrícula y, debajo, las subcategorías de la que esté
  /// abierta en él.
  List<Widget> _row(
    List<Category> tops,
    Map<int, List<Category>> children,
    int columns,
    double cell,
  ) {
    final openAt = tops.indexWhere(
      (c) => c.id == _open && children[c.id] != null,
    );
    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final c in tops)
            SizedBox(
              width: cell,
              child: CategoryTile(
                category: c,
                // Abierta, la de la subcategoría elegida, o la elegida.
                selected:
                    c.id == _open ||
                    (_open == null &&
                        (c.id == widget.selectedId ||
                            c.id == _parentOf(widget.selectedId))),
                expanded: children[c.id] == null ? null : c.id == _open,
                onTap: () =>
                    children[c.id] == null ? _pick(c.id!) : _toggle(c.id!),
              ),
            ),
        ],
      ),
      AnimatedSize(
        duration: _duration,
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        onEnd: () {
          if (openAt >= 0) {
            _reveal(
              _panelKey.currentContext,
              ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
            );
          }
        },
        child: openAt < 0
            ? const SizedBox(width: double.infinity)
            : _SubcategoryPanel(
                key: _panelKey,
                parent: tops[openAt],
                pointerX: cell * (openAt + 0.5),
                children: [
                  for (final c in children[tops[openAt].id]!)
                    CategoryPill(
                      category: c,
                      selected: c.id == widget.selectedId,
                      onTap: () => _pick(c.id!),
                    ),
                ],
              ),
      ),
    ];
  }
}

const double _fadeWidth = 28;

/// Desvanece la orilla derecha: se nota que la fila sigue, sin un corte.
class _FadedEnd extends StatelessWidget {
  const _FadedEnd({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (rect) => LinearGradient(
      colors: const [Colors.white, Colors.white, Colors.transparent],
      stops: [0, 1 - (_fadeWidth / rect.width).clamp(0, 1), 1],
    ).createShader(rect),
    child: child,
  );
}

/// Texto o ícono legible encima de un color lleno.
Color _on(Color color) =>
    ThemeData.estimateBrightnessForColor(color) == Brightness.dark
    ? Colors.white
    : Colors.black87;

/// Una categoría de la cuadrícula: su ícono en un círculo y el nombre debajo.
/// Elegida o abierta, el círculo se llena con su color.
class CategoryTile extends StatelessWidget {
  const CategoryTile({
    super.key,
    required this.category,
    required this.selected,
    required this.onTap,
    this.expanded,
  });

  final Category category;
  final bool selected;
  final VoidCallback onTap;

  /// Si tiene subcategorías, si están a la vista.
  final bool? expanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = categoryColor(context, category);
    return Semantics(
      selected: selected,
      expanded: expanded,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(2, 6, 2, 8),
          child: Column(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: selected ? color : color.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  categoryIcon(category.icon),
                  color: selected ? _on(color) : color,
                  size: 23,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                category.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  letterSpacing: 0,
                  height: 1.15,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Una subcategoría: ícono y nombre, sin borde. Elegida, se llena con su
/// color.
class CategoryPill extends StatelessWidget {
  const CategoryPill({
    super.key,
    required this.category,
    required this.selected,
    required this.onTap,
  });

  final Category category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = categoryColor(context, category);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected
            ? color
            : theme.colorScheme.surfaceContainerLowest.withValues(alpha: 0.75),
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(11, 10, 14, 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  categoryIcon(category.icon),
                  size: 18,
                  color: selected ? _on(color) : color,
                ),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    category.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: selected ? _on(color) : null,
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

/// Las subcategorías de la principal abierta, sobre un tono suave de su
/// color, con una punta que la señala. Solo existe mientras hay una abierta.
class _SubcategoryPanel extends StatelessWidget {
  const _SubcategoryPanel({
    super.key,
    required this.parent,
    required this.pointerX,
    required this.children,
  });

  final Category parent;
  final double pointerX;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final color = categoryColor(context, parent).withValues(alpha: 0.13);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: CustomPaint(
        painter: _BubblePainter(color: color, pointerX: pointerX),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, _pointer + 12, 12, 12),
          child: SizedBox(
            width: double.infinity,
            child: Wrap(spacing: 8, runSpacing: 8, children: children),
          ),
        ),
      ),
    );
  }
}

/// Alto de la punta del panel.
const double _pointer = 7;

class _BubblePainter extends CustomPainter {
  const _BubblePainter({required this.color, required this.pointerX});

  final Color color;
  final double pointerX;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromLTRBR(
          0,
          _pointer,
          size.width,
          size.height,
          const Radius.circular(20),
        ),
      )
      ..moveTo(pointerX - 9, _pointer)
      ..lineTo(pointerX, 0)
      ..lineTo(pointerX + 9, _pointer)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_BubblePainter old) =>
      old.color != color || old.pointerX != pointerX;
}

/// La categoría ya elegida, en un renglón. Tocarlo vuelve a la cuadrícula.
class _ChosenCategory extends StatelessWidget {
  const _ChosenCategory({
    required this.category,
    required this.parent,
    required this.onTap,
  });

  final Category category;
  final Category? parent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = categoryColor(context, category);
    return Semantics(
      button: true,
      child: InkWell(
        key: const ValueKey('category-chosen'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                child: Icon(
                  categoryIcon(category.icon),
                  color: _on(color),
                  size: 23,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      category.name,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (parent != null)
                      Text(
                        parent!.name,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Cambiar',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}

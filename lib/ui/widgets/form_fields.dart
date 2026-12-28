import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/recurrence.dart';
import '../../data/models.dart';
import '../theme.dart';
import 'category_avatar.dart';

/// Lee el monto escrito. Devuelve los centavos o el mensaje de error.
({int? cents, String? error}) readAmount(String text) {
  final t = text.trim();
  if (t.isEmpty) return (cents: null, error: 'Escribe el monto');
  final cents = parseMoney(t);
  if (cents == null || cents == 0) {
    return (cents: null, error: 'Monto no válido');
  }
  return (cents: cents, error: null);
}

/// Pregunta un monto en un diálogo ("Otro" en AFORE y en el plan de deudas).
/// Devuelve los centavos, o `null` si se cancela o no es válido.
Future<int?> askAmount(
  BuildContext context, {
  required String title,
  required Key fieldKey,
}) {
  var text = '';
  return showDialog<int>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        key: fieldKey,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(
          prefixText: r'$ ',
          border: OutlineInputBorder(),
        ),
        onChanged: (v) => text = v,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(readAmount(text).cents),
          child: const Text('Calcular'),
        ),
      ],
    ),
  );
}

/// Campo grande de monto con teclado numérico. Acepta "1234.5", "1,234.50" o
/// "12,5" (ver [parseMoney]).
class AmountField extends StatelessWidget {
  const AmountField({
    super.key,
    required this.controller,
    required this.color,
    this.autofocus = false,
    this.errorText,
    this.onChanged,
    this.prefix = r'$',
  });

  final TextEditingController controller;
  final Color color;

  /// Lo que va antes del monto: "$" o, en otra moneda, su código (§5t).
  final String prefix;
  final bool autofocus;
  final String? errorText;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.displaySmall?.copyWith(
      color: color,
      fontWeight: FontWeight.w600,
      fontFeatures: kTabularFigures,
    );
    return TextField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9.,]'))],
      textInputAction: TextInputAction.done,
      style: style,
      decoration: InputDecoration(
        // prefixIcon (no prefixText) para que el "$" se vea aunque el campo
        // esté vacío y sin foco.
        prefixIcon: Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Text(prefix, style: style),
        ),
        prefixIconConstraints: const BoxConstraints(),
        hintText: '0.00',
        errorText: errorText,
      ),
      onChanged: onChanged,
    );
  }
}

/// Selector de la categoría de un movimiento o un fijo (§5n; diseño de
/// Abraham del 7-dic-2026): a la izquierda la lista de categorías y, al
/// elegir una que tiene subcategorías, a un lado la lista de sus
/// subcategorías. Todas son rectángulos del mismo ancho y alto con bordes
/// redondeados ([CategoryTile]). Solo se puede elegir una subcategoría, o una
/// principal que no tiene. Con `recentIds`, arriba van las subcategorías
/// usadas hace poco, para elegirlas en un toque; se ocultan mientras hay una
/// principal abierta (así ningún nombre sale dos veces). Si ninguna
/// categoría tiene subcategorías (ingresos, ahorro), van en dos columnas.
/// `onSelected(null)` = se abrió otra principal y aún no se elige.
class CategoryChips extends StatefulWidget {
  const CategoryChips({
    super.key,
    required this.categories,
    required this.selectedId,
    required this.onSelected,
    this.showError = false,
    this.recentIds = const [],
  });

  /// Las de un tipo, principales y subcategorías mezcladas.
  final List<Category> categories;
  final int? selectedId;
  final ValueChanged<int?> onSelected;
  final bool showError;
  final List<int> recentIds;

  @override
  State<CategoryChips> createState() => _CategoryChipsState();
}

/// Alto de cada rectángulo y espacio entre ellos.
const double kCategoryTileHeight = 52;
const double _tileGap = 6;

/// Cuántos rectángulos caben a la vista en cada lista antes de desplazar.
const double _visibleTiles = 5.5;

class _CategoryChipsState extends State<CategoryChips> {
  /// Principal abierta (con sus subcategorías a la vista).
  int? _open;

  Map<int, Category> get _byId => {
    for (final c in widget.categories) c.id!: c,
  };

  /// La principal de una subcategoría (si está en la lista).
  int? _parentOf(int? id) {
    final parent = id == null ? null : _byId[id]?.parentId;
    return parent != null && _byId.containsKey(parent) ? parent : null;
  }

  @override
  void initState() {
    super.initState();
    _open = _parentOf(widget.selectedId);
  }

  @override
  void didUpdateWidget(CategoryChips old) {
    super.didUpdateWidget(old);
    final parent = _parentOf(widget.selectedId);
    if (widget.selectedId != old.selectedId && parent != null) _open = parent;
  }

  /// Una lista de rectángulos que se desplaza si no cabe.
  Widget _column(List<Widget> tiles, double height) => SizedBox(
    height: height,
    child: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, t) in tiles.indexed) ...[
            if (i > 0) const SizedBox(height: _tileGap),
            t,
          ],
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final byId = _byId;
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
    final open = _open;
    final openSubs = open == null ? null : children[open];
    final recents = [
      if (open == null)
        for (final id in widget.recentIds)
          if (byId[id] case final c? when _parentOf(id) != null) c,
    ];
    final muted = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    Widget topTile(Category c) {
      final hasSubs = children[c.id] != null;
      return CategoryTile(
        category: c,
        // Abierta, o la de la subcategoría elegida; o la elegida sin
        // subcategorías.
        selected: hasSubs
            ? open == c.id || _parentOf(widget.selectedId) == c.id
            : c.id == widget.selectedId,
        trailing: hasSubs ? Icons.chevron_right_rounded : null,
        onTap: () {
          if (hasSubs) {
            final opening = open != c.id;
            if (!opening) return;
            setState(() => _open = c.id);
            // Abrir otra principal deja la elección pendiente.
            if (_parentOf(widget.selectedId) != c.id) widget.onSelected(null);
          } else {
            setState(() => _open = null);
            widget.onSelected(c.id);
          }
        },
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final half = (width - 8) / 2;
        final hasGroups = tops.any((c) => children[c.id] != null);
        final listHeight =
            (tops.length.clamp(1, _visibleTiles.ceil()) *
                    (kCategoryTileHeight + _tileGap) -
                _tileGap)
                .clamp(kCategoryTileHeight, _visibleTiles * 58)
                .toDouble();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (recents.isNotEmpty) ...[
              Text('Recientes', style: muted),
              const SizedBox(height: 6),
              SizedBox(
                height: kCategoryTileHeight,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: recents.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final c = recents[i];
                    return SizedBox(
                      width: half,
                      child: CategoryTile(
                        category: c,
                        selected: c.id == widget.selectedId,
                        onTap: () {
                          setState(() => _open = c.parentId);
                          widget.onSelected(c.id);
                        },
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (!hasGroups)
              // Sin subcategorías: dos columnas iguales.
              Wrap(
                spacing: 8,
                runSpacing: _tileGap,
                children: [
                  for (final c in tops)
                    SizedBox(width: half, child: topTile(c)),
                ],
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _column([for (final c in tops) topTile(c)], listHeight),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      child: openSubs == null
                          ? SizedBox(
                              key: const ValueKey('category-subs-empty'),
                              height: listHeight,
                              child: _SubsHint(
                                text: widget.selectedId != null &&
                                        _parentOf(widget.selectedId) == null
                                    ? 'Sin subcategorías'
                                    : 'Toca una categoría',
                              ),
                            )
                          : KeyedSubtree(
                              key: ValueKey('category-subs-$open'),
                              child: _column(
                                [
                                  for (final c in openSubs)
                                    CategoryTile(
                                      category: c,
                                      selected: c.id == widget.selectedId,
                                      onTap: () => widget.onSelected(c.id),
                                    ),
                                ],
                                listHeight,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            if (widget.showError)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  openSubs != null
                      ? 'Elige una subcategoría'
                      : 'Elige una categoría',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Lo que dice el lado de las subcategorías mientras no hay ninguna a la
/// vista.
class _SubsHint extends StatelessWidget {
  const _SubsHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

/// Un rectángulo de categoría: todos del mismo alto y con bordes redondeados;
/// el nombre ocupa hasta dos renglones. Elegido, se tiñe con el color de la
/// categoría.
class CategoryTile extends StatelessWidget {
  const CategoryTile({
    super.key,
    required this.category,
    required this.selected,
    required this.onTap,
    this.trailing,
  });

  final Category category;
  final bool selected;
  final VoidCallback onTap;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = categoryColor(context, category);
    final radius = BorderRadius.circular(14);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected
            ? color.withValues(alpha: 0.18)
            : scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected ? color : scheme.outlineVariant,
            width: selected ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: kCategoryTileHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  Icon(categoryIcon(category.icon), color: color, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      category.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: selected ? FontWeight.w600 : null,
                        height: 1.15,
                      ),
                    ),
                  ),
                  if (trailing != null)
                    Icon(
                      trailing,
                      size: 18,
                      color: selected ? color : scheme.onSurfaceVariant,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lista desplegable de frecuencias (Semanal… Anual).
class FrequencyField extends StatelessWidget {
  const FrequencyField({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final Frequency value;
  final ValueChanged<Frequency> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<Frequency>(
      initialValue: value,
      decoration: const InputDecoration(
        labelText: 'Frecuencia',
        border: OutlineInputBorder(),
      ),
      items: [
        for (final f in Frequency.values)
          DropdownMenuItem(value: f, child: Text(f.label)),
      ],
      onChanged: (f) {
        if (f != null) onChanged(f);
      },
    );
  }
}

/// Chips "Hoy", "Ayer" y "Otra fecha" (abre el calendario).
class DateChips extends StatelessWidget {
  const DateChips({
    super.key,
    required this.value,
    required this.today,
    required this.onChanged,
    this.helpText,
  });

  final DateTime value;
  final DateTime today;
  final ValueChanged<DateTime> onChanged;
  final String? helpText;

  @override
  Widget build(BuildContext context) {
    final yesterday = addDays(today, -1);
    final isOther = value != today && value != yesterday;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ChoiceChip(
          label: const Text('Hoy'),
          selected: value == today,
          onSelected: (_) => onChanged(today),
        ),
        ChoiceChip(
          label: const Text('Ayer'),
          selected: value == yesterday,
          onSelected: (_) => onChanged(yesterday),
        ),
        ChoiceChip(
          avatar: const Icon(Icons.calendar_today_rounded),
          label: Text(isOther ? formatDateMedium(value) : 'Otra fecha'),
          selected: isOther,
          showCheckmark: false,
          onSelected: (_) async {
            final d = await pickDate(
              context,
              initial: value,
              today: today,
              helpText: helpText,
            );
            if (d != null) onChanged(d);
          },
        ),
      ],
    );
  }
}

/// Selector de fecha en español. Devuelve la fecha "solo día" o `null`.
Future<DateTime?> pickDate(
  BuildContext context, {
  required DateTime initial,
  required DateTime today,
  String? helpText,
  DateTime? firstDate,
}) async {
  final picked = await showDatePicker(
    context: context,
    initialDate: DateTime(initial.year, initial.month, initial.day),
    firstDate: firstDate ?? DateTime(2000),
    lastDate: DateTime(today.year + 10, 12, 31),
    helpText: helpText,
  );
  return picked == null ? null : dateOnly(picked);
}

/// Explica cuándo se registrará un fijo nuevo, p. ej. "Mensual · día 15.
/// Como la fecha ya pasó, se registrarán de una vez 3 pagos, desde el 15 de
/// agosto."
String recurringScheduleHelp({
  required Frequency frequency,
  required DateTime start,
  DateTime? end,
  required DateTime today,
}) {
  final when = describeFrequency(frequency, start.day, start);
  final ends = end == null ? '' : ' Termina el ${formatDateLong(end, today)}.';
  final first = nextOccurrence(frequency, start.day, start, end, start);
  if (first == null) return '$when. Con esas fechas no habrá ningún pago.';
  final firstText = formatDateLong(first, today);
  if (first.isAfter(today)) {
    return '$when. El primer pago se registrará solo el $firstText.$ends';
  }
  final n = occurrencesBetween(
    frequency,
    start.day,
    start,
    end,
    start,
    today,
  ).length;
  if (n == 1 && first == today) {
    return '$when. Hoy se registra el primer pago.$ends';
  }
  return n == 1
      ? '$when. Como la fecha ya pasó, se registrará de una vez el pago del '
            '$firstText.$ends'
      : '$when. Como la fecha ya pasó, se registrarán de una vez $n pagos, '
            'desde el $firstText.$ends';
}

/// Aviso al crear un fijo: cuántos pagos se registraron o cuándo será el
/// primero.
String recurringCreatedMessage(int created, DateTime? first, DateTime today) =>
    switch (created) {
      0 when first != null =>
        'Fijo creado. El primer pago se registrará solo el '
            '${formatDateLong(first, today)}.',
      0 => 'Fijo creado.',
      1 => 'Fijo creado y registrado su primer pago.',
      _ => 'Fijo creado. Se registraron $created pagos.',
    };

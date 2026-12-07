import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/money.dart';
import '../../core/text.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../widgets/category_avatar.dart';
import '../widgets/common.dart';
import '../widgets/glass.dart';

/// Colores para elegir (ARGB). Incluye los de las categorías sembradas.
const List<int> kCategoryPalette = [
  0xFF5C6BC0,
  0xFF1E88E5,
  0xFF039BE5,
  0xFF00ACC1,
  0xFF00897B,
  0xFF2E7D32,
  0xFF43A047,
  0xFF7CB342,
  0xFFF9A825,
  0xFFEF6C00,
  0xFFE53935,
  0xFFEC407A,
  0xFFD81B60,
  0xFFAD1457,
  0xFF8E24AA,
  0xFF7E57C2,
  0xFF8D6E63,
  0xFF6D4C41,
  0xFF546E7A,
  0xFF757575,
];

/// Abre el editor de una categoría nueva (del tipo `kind`; con `parentId`,
/// una subcategoría de esa principal) o existente.
Future<void> showCategoryEditor(
  BuildContext context, {
  Category? category,
  required TxnKind kind,
  int? parentId,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final message = await showGlassSheet<String>(
    context: context,
    builder: (_) => CategoryEditorSheet(
      category: category,
      kind: kind,
      parentId: parentId,
    ),
  );
  if (message == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

class CategoryEditorSheet extends StatefulWidget {
  const CategoryEditorSheet({
    super.key,
    this.category,
    required this.kind,
    this.parentId,
  });

  final Category? category;
  final TxnKind kind;

  /// Principal de una subcategoría nueva.
  final int? parentId;

  @override
  State<CategoryEditorSheet> createState() => _CategoryEditorSheetState();
}

class _CategoryEditorSheetState extends State<CategoryEditorSheet> {
  late final AppState _state = AppScope.read(context);
  late final TextEditingController _name;
  late final TextEditingController _budget;
  late String _icon;
  late int _color;
  late bool _archived;

  /// Principal elegida; `null` = es principal (§5n).
  late int? _parentId;

  String? _nameError;
  String? _budgetError;
  String? _saveError;
  bool _saving = false;

  Category? get _old => widget.category;
  bool get _isNew => _old == null;
  TxnKind get _kind => _old?.kind ?? widget.kind;

  @override
  void initState() {
    super.initState();
    final c = _old;
    _name = TextEditingController(text: c?.name ?? '');
    final budget = c?.budgetCents;
    _budget = TextEditingController(
      text: budget == null ? '' : formatMoneyInput(budget),
    );
    _parentId = c?.parentId ?? widget.parentId;
    final parent = _parentId == null ? null : _state.categoryById(_parentId!);
    // Una subcategoría nueva toma el color de su principal.
    _icon = c?.icon ?? 'more';
    _color = c?.color ?? parent?.color ?? kCategoryPalette.first;
    _archived = c?.archived ?? false;
  }

  /// ¿Es una principal con subcategorías? Entonces no tiene principal ni
  /// presupuesto propio (es la suma de las suyas).
  bool get _isGroup => _old != null && _state.hasSubcategories(_old!.id!);

  /// Principales del mismo tipo donde puede ir (no ella misma).
  List<Category> get _parentChoices => [
    for (final c in _state.categoriesFor(_kind, including: _parentId))
      if (c.parentId == null && c.id != _old?.id) c,
  ];

  int _txnCount(int categoryId) =>
      _state.txns.where((t) => t.categoryId == categoryId).length;

  @override
  void dispose() {
    _name.dispose();
    _budget.dispose();
    super.dispose();
  }

  Category get _draft => Category(
    id: _old?.id,
    name: _name.text.trim(),
    kind: _kind,
    icon: _icon,
    color: _color,
    budgetCents: _old?.budgetCents,
    sort: _old?.sort ?? 0,
    archived: _archived,
    parentId: _parentId,
  );

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    final folded = foldForSearch(name);
    // Sin repetir nombre junto a sus hermanas (misma principal).
    final duplicate = _state.categories.any(
      (c) =>
          c.kind == _kind &&
          c.parentId == _parentId &&
          c.id != _old?.id &&
          foldForSearch(c.name) == folded,
    );
    final budgetText = _budget.text.trim();
    final budget = budgetText.isEmpty ? null : parseMoney(budgetText);
    final nameError = name.isEmpty
        ? 'Escribe un nombre'
        : duplicate
        ? 'Ya tienes una categoría con ese nombre'
        : null;
    final budgetError = budgetText.isNotEmpty && budget == null
        ? 'Monto no válido'
        : null;
    if (nameError != null || budgetError != null) {
      setState(() {
        _nameError = nameError;
        _budgetError = budgetError;
      });
      return;
    }

    final nav = Navigator.of(context);
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await _state.saveCategory(
        // Presupuesto de 0 = sin presupuesto. Solo gastos tienen presupuesto,
        // y una principal con subcategorías no: es la suma de las suyas.
        _draft.copyWith(
          budgetCents: () =>
              _kind == TxnKind.expense &&
                  !_isGroup &&
                  budget != null &&
                  budget > 0
              ? budget
              : null,
        ),
      );
      nav.pop(
        _isNew
            ? (_parentId == null ? 'Categoría creada' : 'Subcategoría creada')
            : _old!.archived && !_archived
            ? 'Categoría reactivada'
            : 'Cambios guardados',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'No se pudo guardar. Intenta de nuevo. ($e)';
      });
    }
  }

  Future<void> _delete() async {
    final c = _old!;
    final nav = Navigator.of(context);
    final inUse = await _state.repo.categoryInUse(c.id!);
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Eliminar «${c.name}»?'),
        content: Text(
          _isGroup
              ? 'Se va con sus subcategorías. Las que tienen movimientos se '
                    'archivan (su historial se conserva) y las demás se borran.'
              : inUse
              ? 'Tiene movimientos o fijos, así que se archiva: ya no '
                    'aparecerá para registrar, pero su historial se conserva.'
              : 'No tiene movimientos; se borra por completo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(ctx).colorScheme.error,
            ),
            child: Text(inUse ? 'Archivar' : 'Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _saving = true);
    try {
      final archived = await _state.deleteOrArchiveCategory(c);
      nav.pop(archived ? 'Categoría archivada' : 'Categoría eliminada');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'No se pudo eliminar. Intenta de nuevo. ($e)';
      });
    }
  }

  /// "Pasar sus movimientos a…": elige otra subcategoría (o principal sin
  /// subcategorías) del mismo tipo y le pasa movimientos y fijos (§5n).
  Future<void> _moveUsage() async {
    final c = _old!;
    final nav = Navigator.of(context);
    final targets = [
      for (final t in _state.categoriesFor(_kind))
        if (t.id != c.id && !_state.hasSubcategories(t.id!)) t,
    ];
    final picked = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Pasar los movimientos de «${c.name}» a…'),
        children: [
          for (final t in targets)
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(t.id),
              child: Row(
                children: [
                  CategoryAvatar(category: t, size: 28),
                  const SizedBox(width: 12),
                  Expanded(child: Text(_state.categoryLabel(t.id!))),
                ],
              ),
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final n = await _state.moveCategoryUsage(c.id!, picked);
      nav.pop(
        '${n == 1 ? 'Se pasó 1 movimiento' : 'Se pasaron $n movimientos'} '
        'a «${_state.categoryLabel(picked)}»',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'No se pudo. Intenta de nuevo. ($e)';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final preview = _draft;

    return SheetBody(
      fields: [
        Text(
          _parentId == null
              ? (_isNew ? 'Nueva categoría' : 'Editar categoría')
              : (_isNew ? 'Nueva subcategoría' : 'Editar subcategoría'),
          style: theme.textTheme.titleLarge,
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 16),
          child: Text(switch (_kind) {
            TxnKind.expense => 'Categoría de gastos',
            TxnKind.income => 'Categoría de ingresos',
            _ => 'Categoría de ahorro: a dónde va lo que apartas',
          }, style: muted),
        ),
        Row(
          children: [
            CategoryAvatar(category: preview, size: 48),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                key: const ValueKey('category-name'),
                controller: _name,
                autofocus: _isNew,
                textCapitalization: TextCapitalization.sentences,
                maxLength: 40,
                decoration: InputDecoration(
                  labelText: 'Nombre',
                  border: const OutlineInputBorder(),
                  errorText: _nameError,
                  counterText: '',
                ),
                onChanged: (_) => setState(() => _nameError = null),
              ),
            ),
          ],
        ),
        if (_isGroup)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _state.subcategoriesOf(_old!.id!).length == 1
                  ? 'Tiene 1 subcategoría; sus movimientos van en ella.'
                  : 'Tiene ${_state.subcategoriesOf(_old!.id!).length} '
                        'subcategorías; sus movimientos van en ellas.',
              style: muted,
            ),
          )
        else ...[
          const SectionLabel('Dentro de'),
          DropdownButtonFormField<int?>(
            key: const ValueKey('category-parent'),
            initialValue: _parentId,
            isExpanded: true,
            decoration: const InputDecoration(border: OutlineInputBorder()),
            items: [
              const DropdownMenuItem<int?>(
                value: null,
                child: Text('Ninguna: es una categoría principal'),
              ),
              for (final p in _parentChoices)
                DropdownMenuItem<int?>(
                  value: p.id,
                  child: Text(p.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() {
              _parentId = v;
              _nameError = null;
            }),
          ),
          if (_parentId case final p?
              when _old?.parentId != p && _txnCount(p) > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _txnCount(p) == 1
                    ? '«${_state.categoryById(p)?.name}» tiene 1 movimiento '
                          'sin subcategoría: pasará a esta.'
                    : '«${_state.categoryById(p)?.name}» tiene '
                          '${_txnCount(p)} movimientos sin subcategoría: '
                          'pasarán a esta.',
                style: muted,
              ),
            ),
        ],
        const SectionLabel('Ícono'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final MapEntry(key: key, value: icon)
                in kCategoryIcons.entries)
              _Choice(
                selected: key == _icon,
                tooltip: key,
                color: scheme.surfaceContainerHighest,
                borderColor: scheme.primary,
                onTap: () => setState(() => _icon = key),
                child: Icon(icon, color: categoryColor(context, preview)),
              ),
          ],
        ),
        const SectionLabel('Color'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final argb in kCategoryPalette)
              _Choice(
                selected: argb == _color,
                tooltip: 'Color',
                color: Color(argb),
                borderColor: scheme.onSurface,
                onTap: () => setState(() => _color = argb),
                child: argb == _color
                    ? const Icon(Icons.check_rounded, color: Colors.white)
                    : null,
              ),
          ],
        ),
        if (_kind == TxnKind.expense && _isGroup)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              'Su presupuesto es la suma de los de sus subcategorías.',
              style: muted,
            ),
          )
        else if (_kind == TxnKind.expense) ...[
          const SectionLabel('Presupuesto mensual (opcional)'),
          TextField(
            key: const ValueKey('category-budget'),
            controller: _budget,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
            ],
            decoration: InputDecoration(
              prefixText: r'$ ',
              hintText: 'Sin presupuesto',
              border: const OutlineInputBorder(),
              errorText: _budgetError,
            ),
            onChanged: (_) => setState(() => _budgetError = null),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'En Inicio su barra se pone ámbar al 80 % y roja si te pasas.',
              style: muted,
            ),
          ),
        ],
        if (!_isNew && !_isGroup && _txnCount(_old!.id!) > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _saving ? null : _moveUsage,
              icon: const Icon(Icons.drive_file_move_outlined),
              label: Text(
                _txnCount(_old!.id!) == 1
                    ? 'Pasar su movimiento a…'
                    : 'Pasar sus ${_txnCount(_old!.id!)} movimientos a…',
              ),
            ),
          ),
        if (_old?.archived ?? false)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Archivada'),
            subtitle: const Text(
              'No aparece para registrar; su historial se conserva.',
            ),
            value: _archived,
            onChanged: (v) => setState(() => _archived = v),
          ),
        if (_saveError != null) ErrorText(_saveError!),
      ],
      actions: [
        if (!_isNew) ...[
          TextButton.icon(
            onPressed: _saving ? null : _delete,
            icon: const Icon(Icons.delete_outline_rounded),
            label: const Text('Eliminar'),
            style: TextButton.styleFrom(foregroundColor: scheme.error),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_isNew ? 'Guardar categoría' : 'Guardar cambios'),
          ),
        ),
      ],
    );
  }
}

/// Círculo seleccionable (ícono o color).
class _Choice extends StatelessWidget {
  const _Choice({
    required this.selected,
    required this.tooltip,
    required this.color,
    required this.borderColor,
    required this.onTap,
    this.child,
  });

  final bool selected;
  final String tooltip;
  final Color color;
  final Color borderColor;
  final VoidCallback onTap;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      label: tooltip,
      button: true,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? borderColor : Colors.transparent,
              width: 2.5,
            ),
          ),
          alignment: Alignment.center,
          child: child,
        ),
      ),
    );
  }
}

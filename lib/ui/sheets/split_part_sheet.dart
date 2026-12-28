import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../widgets/category_picker.dart';
import '../widgets/common.dart';
import '../widgets/form_fields.dart';
import '../widgets/glass.dart';

/// Una parte de un ticket dividido (§5ag). `old`: el movimiento que ya la
/// guardaba, al editar.
typedef SplitPart = ({Txn? old, int categoryId, int cents});

/// Pide el monto y la categoría de una parte del ticket. `availableCents`: lo
/// que hay para repartir; `mainName`: la categoría que se queda con el resto.
Future<SplitPart?> showSplitPartSheet(
  BuildContext context, {
  SplitPart? part,
  required int availableCents,
  String? mainName,
}) => showGlassSheet<SplitPart>(
  context: context,
  builder: (_) => SplitPartSheet(
    part: part,
    availableCents: availableCents,
    mainName: mainName,
  ),
);

class SplitPartSheet extends StatefulWidget {
  const SplitPartSheet({
    super.key,
    this.part,
    required this.availableCents,
    this.mainName,
  });

  final SplitPart? part;
  final int availableCents;
  final String? mainName;

  @override
  State<SplitPartSheet> createState() => _SplitPartSheetState();
}

class _SplitPartSheetState extends State<SplitPartSheet> {
  late final _amount = TextEditingController(
    text: widget.part == null ? '' : formatMoneyInput(widget.part!.cents),
  );
  late int? _categoryId = widget.part?.categoryId;
  String? _amountError;
  bool _showCategoryError = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final amount = readAmount(_amount.text);
    final cents = amount.cents;
    final error =
        amount.error ??
        (cents! < widget.availableCents
            ? null
            : 'Debe ser menos de ${formatMoneyShort(widget.availableCents)}, '
                  'lo que queda del ticket');
    if (error != null || _categoryId == null) {
      setState(() {
        _amountError = error;
        _showCategoryError = _categoryId == null;
      });
      return;
    }
    Navigator.of(context).pop<SplitPart>((
      old: widget.part?.old,
      categoryId: _categoryId!,
      cents: cents!,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final cents = readAmount(_amount.text).cents;
    final left = widget.availableCents - (cents ?? 0);
    final main = widget.mainName;
    return SheetBody(
      fields: [
        Text(
          widget.part == null ? 'Otra categoría del ticket' : 'Cambiar parte',
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        AmountField(
          key: const ValueKey('split-amount'),
          controller: _amount,
          color: theme.colorScheme.onSurface,
          autofocus: widget.part == null,
          errorText: _amountError,
          onChanged: (_) => setState(() => _amountError = null),
        ),
        if (left > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Quedan ${formatMoneyShort(left)}'
              '${main == null ? '' : ' para $main'}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        const SectionLabel('Categoría'),
        CategoryPicker(
          categories: state.categoriesFor(
            TxnKind.expense,
            including: _categoryId,
          ),
          selectedId: _categoryId,
          recentIds: state.recentSubcategoryIds(TxnKind.expense),
          showError: _showCategoryError,
          onSelected: (id) => setState(() {
            _categoryId = id;
            _showCategoryError = false;
          }),
        ),
      ],
      actions: [
        Expanded(
          child: FilledButton(
            onPressed: _save,
            child: Text(widget.part == null ? 'Agregar' : 'Guardar cambios'),
          ),
        ),
      ],
    );
  }
}

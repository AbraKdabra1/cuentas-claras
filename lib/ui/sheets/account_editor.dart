import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/money.dart';
import '../../core/text.dart';
import '../../data/models.dart';
import '../../state/accounts.dart';
import '../../state/app_state.dart';
import '../widgets/account_widgets.dart';
import '../widgets/common.dart';
import '../widgets/form_fields.dart';
import '../widgets/glass.dart';

/// Lo que devuelve el editor al cerrarse.
typedef _AccountResult = ({String message, Account? created});

/// Abre el editor de una cuenta nueva (con `type`, ya elegido) o existente
/// (§5o). Si la nueva es la primera de ahorro o inversión y hay algo apartado
/// sin cuenta, pregunta qué hacer con eso. Devuelve la cuenta agregada, si la
/// hubo.
Future<Account?> showAccountEditor(
  BuildContext context, {
  Account? account,
  AccountType? type,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final state = AppScope.read(context);
  final hadSavingAccount = state.savingAccounts.isNotEmpty;
  final result = await showGlassSheet<_AccountResult>(
    context: context,
    builder: (_) => AccountEditorSheet(account: account, type: type),
  );
  if (result == null) return null;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(result.message)));
  final created = result.created;
  if (created != null &&
      created.type.isSaving &&
      !hadSavingAccount &&
      state.unassignedSavedCents > 0 &&
      context.mounted) {
    await offerToMoveSaved(context, created);
  }
  return created;
}

/// "Tienes $X apartados sin cuenta": darlos por pasados a `account` (ya
/// están ahí), sumarlos a su saldo o dejarlo para después (§5o).
Future<void> offerToMoveSaved(BuildContext context, Account account) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final cents = state.unassignedSavedCents;
  if (cents <= 0) return;
  final choice = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Tienes ${formatMoney(cents)} apartados sin cuenta'),
      content: Text(
        '¿Ese dinero ya está en «${account.name}» o lo vas a pasar ahí? Si '
        'ya está, el saldo que capturaste ya lo incluye.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Ahora no'),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Súmalos a esta cuenta'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Ya están en esta cuenta'),
        ),
      ],
    ),
  );
  if (choice == null) return;
  await state.absorbSavedInto(account, addToBalance: !choice);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          choice
              ? 'Listo: lo apartado ya cuenta en «${account.name}»'
              : 'Se sumaron ${formatMoney(cents)} a «${account.name}»',
        ),
      ),
    );
}

class AccountEditorSheet extends StatefulWidget {
  const AccountEditorSheet({super.key, this.account, this.type});

  final Account? account;
  final AccountType? type;

  @override
  State<AccountEditorSheet> createState() => _AccountEditorSheetState();
}

class _AccountEditorSheetState extends State<AccountEditorSheet> {
  late final TextEditingController _name;
  late final TextEditingController _balance;
  late final TextEditingController _gat;
  late AccountType _type;
  late bool _main;
  bool _saving = false;
  String? _nameError;
  String? _balanceError;
  String? _gatError;
  String? _saveError;

  Account? get _old => widget.account;
  bool get _isNew => _old == null;
  AppState get _state => AppScope.read(context);

  @override
  void initState() {
    super.initState();
    final a = _old;
    _name = TextEditingController(
      text:
          a?.name ??
          (widget.type == AccountType.cash ? AccountType.cash.label : ''),
    );
    _balance = TextEditingController();
    final gat = a?.gatBp;
    _gat = TextEditingController(
      text: gat == null ? '' : formatGat(gat).replaceAll(RegExp('[^0-9.]'), ''),
    );
    _type = a?.type ?? widget.type ?? AccountType.debit;
    // La primera de débito o efectivo es la principal.
    _main = a?.main ?? false;
  }

  @override
  void dispose() {
    _name.dispose();
    _balance.dispose();
    _gat.dispose();
    super.dispose();
  }

  bool get _canBeMain => !_type.isSaving;

  /// La primera para gastar queda como principal aunque no se marque.
  bool get _willBeMain =>
      _canBeMain && (_main || _state.spendAccounts.every((a) => a.id == _old?.id));

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    final folded = foldForSearch(name);
    final duplicate = _state.accounts.any(
      (a) => a.id != _old?.id && foldForSearch(a.name) == folded,
    );
    final balanceText = _balance.text.trim();
    final balance = balanceText.isEmpty ? 0 : parseMoney(balanceText);
    final gatText = _gat.text.trim();
    final gat = gatText.isEmpty ? null : parseGat(gatText);
    final nameError = name.isEmpty
        ? 'Escribe un nombre'
        : duplicate
        ? 'Ya tienes una cuenta con ese nombre'
        : null;
    final balanceError = _isNew && balance == null ? 'Monto no válido' : null;
    final gatError = _type.isSaving && gatText.isNotEmpty && gat == null
        ? 'Escribe un porcentaje, p. ej. 10.5'
        : null;
    if (nameError != null || balanceError != null || gatError != null) {
      setState(() {
        _nameError = nameError;
        _balanceError = balanceError;
        _gatError = gatError;
      });
      return;
    }

    final nav = Navigator.of(context);
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final draft = Account(
        id: _old?.id,
        name: name,
        type: _type,
        openingCents: _old?.openingCents ?? balance!,
        openingDate: _old?.openingDate ?? _state.today,
        gatBp: _type.isSaving ? gat : null,
        main: _canBeMain && _main,
        sort: _old?.sort ?? 0,
        archived: _old?.archived ?? false,
        note: _old?.note,
      );
      final id = await _state.saveAccount(draft);
      nav.pop<_AccountResult>((
        message: _isNew ? 'Cuenta agregada' : 'Cambios guardados',
        created: _isNew ? draft.copyWith(id: id) : null,
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'No se pudo guardar. Intenta de nuevo. ($e)';
      });
    }
  }

  Future<void> _delete() async {
    final a = _old!;
    final nav = Navigator.of(context);
    final balance = _state.accountStatusOf(a).balanceCents;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Quitar «${a.name}»?'),
        content: Text(
          'Si tiene movimientos se archiva: su historial se conserva y deja '
          'de contar en lo que tienes'
          '${balance != 0 ? ' (hoy tiene ${formatMoney(balance)})' : ''}. Si '
          'no tiene, se borra.',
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
            child: const Text('Quitar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _saving = true);
    try {
      final archived = await _state.deleteOrArchiveAccount(a);
      nav.pop<_AccountResult>((
        message: archived ? 'Cuenta archivada' : 'Cuenta eliminada',
        created: null,
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'No se pudo. Intenta de nuevo. ($e)';
      });
    }
  }

  Future<void> _unarchive() async {
    final nav = Navigator.of(context);
    setState(() => _saving = true);
    await _state.saveAccount(_old!.copyWith(archived: false));
    nav.pop<_AccountResult>((message: 'Cuenta reactivada', created: null));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    return SheetBody(
      fields: [
        Text(
          _isNew ? 'Nueva cuenta' : 'Editar cuenta',
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('account-name'),
          controller: _name,
          autofocus: _isNew,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: 'Nombre',
            hintText: 'BBVA débito, Efectivo, Mercado Pago…',
            errorText: _nameError,
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) {
            if (_nameError != null) setState(() => _nameError = null);
          },
        ),
        const SectionLabel('Tipo'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final t in AccountType.values)
              ChoiceChip(
                avatar: Icon(accountIcon(t)),
                label: Text(t.label),
                selected: _type == t,
                showCheckmark: false,
                onSelected: (_) => setState(() => _type = t),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            _type.isSaving
                ? 'De ahorro: mover dinero aquí es apartar.'
                : 'Para gastar: de aquí salen tus gastos.',
            style: muted,
          ),
        ),
        if (_isNew) ...[
          const SectionLabel('Saldo de hoy'),
          AmountField(
            key: const ValueKey('account-balance'),
            controller: _balance,
            color: scheme.primary,
            errorText: _balanceError,
            onChanged: (_) {
              if (_balanceError != null) setState(() => _balanceError = null);
            },
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Lo que tiene hoy. Lo anterior no cuenta: desde hoy suman y '
              'restan los movimientos con esta cuenta.',
              style: muted,
            ),
          ),
        ] else
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'Para cambiar el saldo usa "Actualizar saldo" en su pantalla.',
              style: muted,
            ),
          ),
        if (_type.isSaving) ...[
          const SectionLabel('Rendimiento (opcional)'),
          TextField(
            key: const ValueKey('account-gat'),
            controller: _gat,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('[0-9.,%]')),
            ],
            decoration: InputDecoration(
              labelText: 'GAT anual',
              suffixText: '%',
              helperText: 'Para estimar cuánto gana al mes.',
              errorText: _gatError,
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) {
              if (_gatError != null) setState(() => _gatError = null);
            },
          ),
        ],
        if (_canBeMain && !(_old?.archived ?? false))
          SwitchListTile(
            key: const ValueKey('account-main'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Cuenta principal'),
            subtitle: const Text('Viene elegida al registrar gastos e ingresos.'),
            value: _willBeMain,
            onChanged: (v) => setState(() => _main = v),
          ),
        if (_saveError != null) ErrorText(_saveError!),
      ],
      actions: [
        if (!_isNew) ...[
          if (_old!.archived)
            TextButton(
              onPressed: _saving ? null : _unarchive,
              child: const Text('Reactivar'),
            )
          else
            TextButton.icon(
              onPressed: _saving ? null : _delete,
              icon: const Icon(Icons.delete_outline_rounded),
              label: const Text('Quitar'),
              style: TextButton.styleFrom(foregroundColor: scheme.error),
            ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: FilledButton(
            onPressed: _saving ? null : () => unawaited(_save()),
            child: Text(_isNew ? 'Guardar cuenta' : 'Guardar cambios'),
          ),
        ),
      ],
    );
  }
}

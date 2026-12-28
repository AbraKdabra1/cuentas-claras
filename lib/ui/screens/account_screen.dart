import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/accounts.dart';
import '../../state/app_state.dart';
import '../sheets/account_editor.dart';
import '../sheets/transfer_sheet.dart';
import '../sheets/txn_editor.dart';
import '../theme.dart';
import '../widgets/account_widgets.dart';
import '../widgets/glass.dart';
import 'lending_screen.dart';

/// Pantalla de una cuenta (§5o): su saldo, transferir, actualizar saldo y su
/// historial con el efecto de cada movimiento en ella.
class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key, required this.accountId});

  final int accountId;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final account = state.accountById(accountId);
    if (account == null) {
      return GlassScaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Esta cuenta ya no existe.')),
      );
    }
    final theme = Theme.of(context);
    final colors = context.appColors;
    final muted = theme.colorScheme.onSurfaceVariant;
    final status = state.accountStatusOf(account);
    final balance = status.balanceCents;
    final today = state.today;

    return GlassScaffold(
      appBar: AppBar(
        title: Text(account.name),
        actions: [
          IconButton(
            tooltip: 'Editar cuenta',
            onPressed: () =>
                unawaited(showAccountEditor(context, account: account)),
            icon: const Icon(Icons.edit_outlined),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    AccountAvatar(type: account.type, size: 32),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        accountSubtitle(status),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: muted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    formatMoneyShort(balance),
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: balance < 0 ? colors.expense : null,
                      fontWeight: FontWeight.w600,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ),
                if (account.archived)
                  Text(
                    'Archivada: no cuenta en lo que tienes.',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (!account.archived &&
                        state.activeAccounts.length >= 2) ...[
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: () => unawaited(
                            showTransferSheet(context, from: account),
                          ),
                          icon: const Icon(Icons.swap_horiz_rounded),
                          label: const Text('Transferir'),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () =>
                            unawaited(_updateBalance(context, account)),
                        icon: const Icon(Icons.edit_note_rounded),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Actualizar saldo'),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
            child: Text(
              'Historial',
              style: theme.textTheme.titleSmall?.copyWith(color: muted),
            ),
          ),
          for (final e in status.history)
            _EntryTile(entry: e, account: account, today: today),
          ListTile(
            leading: const Icon(Icons.flag_outlined),
            title: const Text('Saldo inicial'),
            subtitle: Text(formatDateLong(account.openingDate, today)),
            trailing: Text(
              formatMoneyShort(account.openingCents),
              style: theme.textTheme.titleMedium?.copyWith(
                fontFeatures: kTabularFigures,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// "Actualizar saldo": captura el saldo real y registra la diferencia como
  /// ajuste (o rendimiento, si es de ahorro y subió).
  Future<void> _updateBalance(BuildContext context, Account account) async {
    final state = AppScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    final current = state.accountStatusOf(account).balanceCents;
    final cents = await showDialog<int>(
      context: context,
      builder: (_) => _BalanceDialog(account: account, currentCents: current),
    );
    if (cents == null) return;
    final diff = await state.updateAccountBalance(account, cents);
    final message = diff == 0
        ? 'El saldo ya coincidía'
        : account.type.isSaving && diff > 0
        ? 'Rendimiento de ${formatMoneyShort(diff)} anotado'
        : 'Ajuste de ${formatMoneyShort(diff, signed: true)} anotado';
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

/// Pide el saldo real de una cuenta.
class _BalanceDialog extends StatefulWidget {
  const _BalanceDialog({required this.account, required this.currentCents});

  final Account account;
  final int currentCents;

  @override
  State<_BalanceDialog> createState() => _BalanceDialogState();
}

class _BalanceDialogState extends State<_BalanceDialog> {
  late final _controller = TextEditingController(
    text: formatMoneyInput(widget.currentCents < 0 ? 0 : widget.currentCents),
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final text = _controller.text.trim();
    final value = text.isEmpty ? 0 : parseMoney(text);
    if (value == null) {
      setState(() => _error = 'Monto no válido');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Saldo real de «${widget.account.name}»'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const ValueKey('account-real-balance'),
            controller: _controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
            ],
            decoration: InputDecoration(prefixText: r'$ ', errorText: _error),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 8),
          Text(
            widget.account.type.isSaving
                ? 'Si subió, la diferencia se anota como rendimiento.'
                : 'La diferencia se anota como ajuste: no es gasto ni ingreso.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _save, child: const Text('Guardar')),
      ],
    );
  }
}

/// Una línea del historial con su efecto en la cuenta.
class _EntryTile extends StatelessWidget {
  const _EntryTile({
    required this.entry,
    required this.account,
    required this.today,
  });

  final AccountEntry entry;
  final Account account;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = context.appColors;
    final cents = entry.cents;
    final (String title, String kind) = _describe(state);

    return ListTile(
      leading: Icon(_icon(), color: theme.colorScheme.onSurfaceVariant),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${relativeDayLabel(entry.date, today)} · $kind',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Text(
        formatMoneyShort(cents, signed: true),
        style: theme.textTheme.titleMedium?.copyWith(
          color: cents < 0 ? null : colors.income,
          fontFeatures: kTabularFigures,
        ),
      ),
      onTap: () => unawaited(_open(context, state)),
    );
  }

  IconData _icon() {
    if (entry.txn case final t?) {
      return switch (t.kind) {
        TxnKind.income => Icons.south_west_rounded,
        TxnKind.expense => Icons.north_east_rounded,
        TxnKind.saving || TxnKind.withdrawal => Icons.swap_horiz_rounded,
      };
    }
    if (entry.move case final m?) {
      return switch (m.kind) {
        AccountMoveKind.transfer => Icons.swap_horiz_rounded,
        AccountMoveKind.adjust => Icons.tune_rounded,
        AccountMoveKind.earning => Icons.trending_up_rounded,
      };
    }
    return entry.lendingMove != null
        ? Icons.person_outline_rounded
        : Icons.credit_card_rounded;
  }

  (String, String) _describe(AppState state) {
    if (entry.txn case final t?) {
      final category = state.categoryById(t.categoryId)?.name ?? '';
      final note = t.note?.trim() ?? '';
      if (t.kind.isSavings) {
        final other = state.accountById(
          t.accountId == account.id ? t.toAccountId : t.accountId,
        );
        final towards = t.accountId == account.id ? 'a' : 'de';
        return (
          note.isNotEmpty
              ? note
              : other == null
              ? t.kind.label
              : '${t.kind.label} $towards ${other.name}',
          t.kind.label,
        );
      }
      return (note.isNotEmpty ? note : category, category);
    }
    if (entry.move case final m?) {
      if (m.kind == AccountMoveKind.transfer) {
        final other = state.accountMoves
            .where(
              (x) =>
                  x.id != m.id &&
                  (x.transferId == m.transferId || x.id == m.transferId),
            )
            .firstOrNull;
        final otherName = state.accountById(other?.accountId)?.name;
        final title = otherName == null
            ? 'Transferencia'
            : m.amountCents < 0
            ? 'Transferencia a $otherName'
            : 'Transferencia de $otherName';
        return (m.note ?? title, m.kind.label);
      }
      return (m.note ?? m.kind.label, m.kind.label);
    }
    if (entry.lendingMove case final m?) {
      final name = state.lendingById(m.lendingId)?.lending.name ?? 'alguien';
      return (
        m.kind == LendingMoveKind.lend ? 'Préstamo a $name' : 'Pago de $name',
        'Me deben',
      );
    }
    final d = entry.debtMove!;
    final debt = state.debtById(d.debtId)?.name ?? 'deuda';
    return (
      d.kind == DebtMoveKind.payment
          ? 'Pago de $debt'
          : '${d.kind.label}: $debt',
      d.kind.label,
    );
  }

  Future<void> _open(BuildContext context, AppState state) async {
    if (entry.txn case final t?) {
      await showTxnEditor(context, txn: t);
      return;
    }
    if (entry.lendingMove case final m?) {
      await openLending(context, m.lendingId);
      return;
    }
    final m = entry.move;
    if (m == null) return;
    final isTransfer = m.kind == AccountMoveKind.transfer;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isTransfer
              ? '¿Eliminar esta transferencia?'
              : '¿Eliminar este ajuste?',
        ),
        content: Text(
          isTransfer
              ? 'Se quita de las dos cuentas.'
              : 'El saldo vuelve a como estaba antes.',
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
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok == true) await state.deleteAccountMove(m);
  }
}

import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../sheets/account_editor.dart';
import '../sheets/transfer_sheet.dart';
import '../theme.dart';
import '../widgets/account_widgets.dart';
import '../widgets/collapsible_section.dart';
import '../widgets/glass.dart';
import 'account_screen.dart';
import 'afore_screen.dart';
import 'debts_view.dart';
import 'lending_screen.dart';
import 'savings_screen.dart';

/// Abre la pantalla de una cuenta.
Future<void> openAccount(BuildContext context, Account a) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => AccountScreen(accountId: a.id!)),
    );

/// Pestaña Dinero (CLAUDE.md §5o): lo que tienes menos lo que debes, tus
/// cuentas para gastar, las de ahorro e inversión y tus deudas y tarjetas.
class MoneyScreen extends StatelessWidget {
  const MoneyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final spend = state.spendAccounts;
    final saving = state.savingAccounts;
    final archived = [
      for (final a in state.accounts)
        if (a.archived) a,
    ];
    final unassigned = state.unassignedSavedCents;

    Widget hint(
      String text, {
      required String action,
      required VoidCallback onTap,
    }) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
          const SizedBox(height: 4),
          TextButton.icon(
            onPressed: onTap,
            // Alineado con los demás "Agregar…" de la pantalla.
            style: TextButton.styleFrom(
              padding: const EdgeInsets.only(left: 4, right: 16),
            ),
            icon: const Icon(Icons.add_rounded),
            label: Text(action),
          ),
        ],
      ),
    );

    return Column(
      children: [
        AppBar(
          title: const Text('Dinero'),
          actions: [
            if (state.activeAccounts.length >= 2)
              TextButton.icon(
                key: const ValueKey('money-transfer'),
                onPressed: () => unawaited(showTransferSheet(context)),
                icon: const Icon(Icons.swap_horiz_rounded),
                label: const Text('Transferir'),
              ),
            const SizedBox(width: 8),
          ],
        ),
        Expanded(
          child: ListView(
            // Espacio para que el botón flotante no tape lo último.
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              const _NetCard(),
              CollapsibleSection(
                id: Sections.moneyAccounts,
                title: 'Cuentas',
                padChild: false,
                child: spend.isEmpty
                    ? hint(
                        'Tu cuenta de débito, tu efectivo… Con ellas ves cuánto '
                        'tienes y de dónde sale cada gasto.',
                        action: 'Agregar cuenta',
                        onTap: () => unawaited(
                          showAccountEditor(context, type: AccountType.debit),
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final a in spend)
                            AccountTile(
                              status: state.accountStatusOf(a),
                              onTap: () => unawaited(openAccount(context, a)),
                            ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: () =>
                                    unawaited(showAccountEditor(context)),
                                icon: const Icon(Icons.add_rounded),
                                label: const Text('Agregar cuenta'),
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
              CollapsibleSection(
                id: Sections.moneySavings,
                title: 'Ahorro e inversión',
                padChild: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (saving.isEmpty)
                      hint(
                        'Cajas de ahorro (como Mercado Pago) o inversiones. '
                        'Mover dinero ahí es apartar.',
                        action: 'Agregar cuenta de ahorro',
                        onTap: () => unawaited(
                          showAccountEditor(context, type: AccountType.savings),
                        ),
                      ),
                    for (final a in saving)
                      AccountTile(
                        status: state.accountStatusOf(a),
                        onTap: () => unawaited(openAccount(context, a)),
                      ),
                    if (unassigned > 0)
                      ListTile(
                        leading: const Icon(Icons.savings_outlined),
                        title: const Text('Apartado sin cuenta'),
                        subtitle: Text(
                          saving.isEmpty
                              ? 'Lo que apartaste antes de tener cuentas.'
                              : 'Toca para pasarlo a una cuenta.',
                        ),
                        trailing: Text(
                          formatMoneyShort(unassigned),
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: context.appColors.saving,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                        onTap: saving.isEmpty
                            ? null
                            : () => unawaited(_pickAccountForSaved(context)),
                      ),
                    ListTile(
                      leading: const Icon(Icons.history_rounded),
                      title: const Text('Metas, apartados y retiros'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => unawaited(
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const SavingsScreen(),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const CollapsibleSection(
                id: Sections.debts,
                title: 'Tarjetas y deudas',
                padChild: false,
                child: DebtsBand(),
              ),
              // Aparte: aún no lo tiene, no suma a Tienes (§5af).
              const CollapsibleSection(
                id: Sections.lendings,
                title: 'Me deben',
                padChild: false,
                child: LendingsBand(),
              ),
              // Aparte: no suma a Tienes ni a Ahorro (§5q).
              const CollapsibleSection(
                id: Sections.moneyAfore,
                title: 'AFORE',
                padChild: false,
                child: AforeBand(),
              ),
              if (archived.isNotEmpty)
                CollapsibleSection(
                  id: Sections.moneyArchived,
                  title: 'Cuentas archivadas',
                  padChild: false,
                  child: Column(
                    children: [
                      for (final a in archived)
                        AccountTile(
                          status: state.accountStatusOf(a),
                          onTap: () => unawaited(openAccount(context, a)),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Con varias cuentas de ahorro, pregunta a cuál pasar lo apartado sin
  /// cuenta.
  Future<void> _pickAccountForSaved(BuildContext context) async {
    final state = AppScope.read(context);
    final saving = state.savingAccounts;
    final Account? target = saving.length == 1
        ? saving.single
        : await showDialog<Account>(
            context: context,
            builder: (ctx) => SimpleDialog(
              title: const Text('¿A qué cuenta lo pasas?'),
              children: [
                for (final a in saving)
                  SimpleDialogOption(
                    onPressed: () => Navigator.of(ctx).pop(a),
                    child: Row(
                      children: [
                        AccountAvatar(type: a.type, size: 28),
                        const SizedBox(width: 12),
                        Expanded(child: Text(a.name)),
                      ],
                    ),
                  ),
              ],
            ),
          );
    if (target == null || !context.mounted) return;
    await offerToMoveSaved(context, target);
  }
}

/// Lo que tienes menos lo que debes, en grande.
class _NetCard extends StatelessWidget {
  const _NetCard();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = context.appColors;
    final muted = theme.colorScheme.onSurfaceVariant;
    final has = state.totalInAccounts;
    final owes = state.totalDebts;
    // Sin cuentas solo se sabe lo que debe: un neto en rojo confundiría.
    final onlyDebts = !state.hasAccounts && owes > 0;
    final net = onlyDebts ? owes : has - owes;

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            onlyDebts ? 'Debes en total' : 'Lo que tienes menos lo que debes',
            style: theme.textTheme.labelLarge?.copyWith(color: muted),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              formatMoneyShort(net),
              style: theme.textTheme.displaySmall?.copyWith(
                color: net < 0 ? colors.expense : null,
                fontWeight: FontWeight.w600,
                fontFeatures: kTabularFigures,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            state.hasAccounts
                ? 'Tienes ${formatMoneyShort(has)} · Debes ${formatMoneyShort(owes)}'
                : 'Agrega tus cuentas para ver cuánto tienes.',
            style: theme.textTheme.bodyMedium?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }
}

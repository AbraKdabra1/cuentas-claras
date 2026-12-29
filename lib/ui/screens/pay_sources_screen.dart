import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/plans.dart';
import '../../state/stats.dart';
import '../sheets/account_editor.dart';
import '../widgets/account_widgets.dart';
import '../widgets/common.dart';
import '../widgets/debt_widgets.dart';
import '../widgets/glass.dart';
import '../widgets/payment_source_field.dart';

Future<void> openPaySources(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const PaySourcesScreen()));

/// De dónde sale un gasto fijo (§5ai): las cuentas activas y, si `cards`, las
/// tarjetas de crédito (también `current`, aunque esté archivada o liquidada).
/// Sin cuenta para gastar, primero "Sin cuenta".
List<PaymentOption> paySourceOptions(
  AppState state, {
  bool cards = true,
  int? currentCard,
}) => [
  if (state.mainAccount == null)
    (
      value: kNoAccountOption,
      label: 'Sin cuenta',
      icon: Icons.do_not_disturb_on_outlined,
    ),
  for (final a in state.activeAccounts)
    (value: accountOption(a.id!), label: a.name, icon: accountIcon(a.type)),
  if (cards)
    for (final d in state.creditDebts(stores: false, including: currentCard))
      (value: debtOption(d.id!), label: d.name, icon: debtIcon(d.type)),
];

/// La opción de una cuenta: la que dice o, sin decir, la principal.
String accountSourceValue(AppState state, int? accountId) {
  final id = state.spendFrom(accountId)?.id;
  return id == null ? kNoAccountOption : accountOption(id);
}

/// De dónde sale cada pago (CLAUDE.md §5ai): todos los gastos fijos, abonos y
/// tarjetas con la cuenta con la que se pagan, para marcarlos de una vez.
class PaySourcesScreen extends StatelessWidget {
  const PaySourcesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final fixed = [
      for (final r in state.recurring)
        if (r.kind == TxnKind.expense && nextPayment(r, state.today) != null) r,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final stores = [
      for (final ps in state.planSchedulesAll)
        if (ps.plan.isStore &&
            !ps.finished &&
            !(state.debtById(ps.plan.debtId)?.closed ?? true))
          ps,
    ];
    final cards = state.creditDebts(stores: false);
    final hasCash = state.activeAccounts.any((a) => a.type == AccountType.cash);

    Widget row({
      required Key key,
      required String name,
      required String detail,
      required List<PaymentOption> options,
      required String value,
      required Future<void> Function(({int? account, int? debt}) source) onPick,
    }) => _SourceRow(
      key: key,
      name: name,
      detail: detail,
      options: options,
      value: value,
      onChanged: (v) => unawaited(onPick(parsePaymentOption(v))),
    );

    final accounts = paySourceOptions(state, cards: false);

    return GlassScaffold(
      appBar: AppBar(title: const Text('¿De dónde sale?')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(
            'Marca con qué pagas cada uno. Solo cambia los próximos pagos; lo '
            'ya registrado se queda igual.',
            style: muted,
          ),
          if (fixed.isNotEmpty) ...[
            const SectionLabel('Gastos fijos'),
            for (final r in fixed)
              row(
                key: ValueKey('source-fixed-${r.id}'),
                name: r.name,
                detail:
                    '${formatMoneyShort(r.amountCents)} · '
                    '${r.frequency.label.toLowerCase()}',
                // Lo que abona a un préstamo no se puede cargar a la tarjeta.
                options: r.debtId != null && state.cardOf(r) == null
                    ? accounts
                    : paySourceOptions(state, currentCard: r.debtId),
                value: switch (state.cardOf(r)) {
                  final card? => debtOption(card.id!),
                  null => accountSourceValue(state, r.accountId),
                },
                onPick: (s) => state.setRecurringSource(
                  r,
                  accountId: s.account,
                  cardId: s.debt,
                ),
              ),
          ],
          if (stores.isNotEmpty) ...[
            const SectionLabel('Compras a meses sin tarjeta'),
            for (final ps in stores)
              row(
                key: ValueKey('source-plan-${ps.plan.id}'),
                name: ps.plan.name,
                detail: storeEveryText(ps.nextCents!, ps.plan.frequency!),
                options: accounts,
                value: accountSourceValue(state, ps.plan.accountId),
                onPick: (s) => state.setPlanAccount(ps.plan, s.account),
              ),
          ],
          if (cards.isNotEmpty) ...[
            const SectionLabel('Tarjetas de crédito'),
            for (final d in cards)
              row(
                key: ValueKey('source-card-${d.id}'),
                name: d.name,
                detail: 'La pagas con',
                options: accounts,
                value: accountSourceValue(state, d.accountId),
                onPick: (s) => state.setCardAccount(d, s.account),
              ),
          ],
          if (fixed.isEmpty && stores.isEmpty && cards.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'Aún no tienes pagos fijos. Agrégalos en Movimientos > Fijos.',
                style: theme.textTheme.bodyLarge,
              ),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              if (!hasCash && state.hasAccounts)
                TextButton.icon(
                  onPressed: () => unawaited(
                    showAccountEditor(context, type: AccountType.cash),
                  ),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Agregar mi efectivo'),
                ),
              TextButton.icon(
                onPressed: () => unawaited(
                  showAccountEditor(context, type: AccountType.debit),
                ),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Agregar otra cuenta'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Un pago y, a un lado, con qué se paga.
class _SourceRow extends StatelessWidget {
  const _SourceRow({
    super.key,
    required this.name,
    required this.detail,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final String name;
  final String detail;
  final List<PaymentOption> options;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge,
                ),
                Text(
                  detail,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 5,
            child: options.isEmpty
                ? const SizedBox.shrink()
                : DropdownButton<String>(
                    value: options.any((o) => o.value == value)
                        ? value
                        : options.first.value,
                    isExpanded: true,
                    borderRadius: BorderRadius.circular(16),
                    underline: const SizedBox.shrink(),
                    items: [
                      for (final o in options)
                        DropdownMenuItem(
                          value: o.value,
                          child: Row(
                            children: [
                              Icon(o.icon, size: 20, color: muted),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  o.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null && v != value) onChanged(v);
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

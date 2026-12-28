import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/recurrence.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/debts.dart';
import '../sheets/debt_editor.dart';
import '../sheets/debt_move_sheet.dart';
import '../sheets/plan_sheet.dart';
import '../sheets/recurring_editor.dart';
import '../sheets/txn_editor.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/debt_widgets.dart';
import '../widgets/glass.dart';

/// Detalle de una deuda: lo que falta, su avance, acciones (pagar, comprar
/// con la tarjeta, me prestó más, actualizar saldo) e historial.
class DebtDetailScreen extends StatelessWidget {
  const DebtDetailScreen({super.key, required this.debtId});

  final int debtId;

  Future<void> _toggleClosed(
    BuildContext context,
    AppState state,
    Debt d,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final hadPlan = state.statusOf(d).plan != null;
    // Antes de liquidarla: después ya no se sabe cuánto se le pagaba.
    final freed = d.closed ? 0 : state.freedPerQuincena(d);
    await state.setDebtClosed(d, !d.closed);
    if (freed > 0 && context.mounted) {
      await _offerFreed(context, state, d, freed);
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            d.closed
                ? 'Deuda reabierta'
                : hadPlan
                ? 'Deuda liquidada; su pago fijo quedó en pausa'
                : 'Deuda liquidada',
          ),
        ),
      );
  }

  /// Con el plan de deudas en uso (§5ab): lo que se le pagaba a la que se
  /// terminó puede sumarse a lo que da de más para las que faltan.
  Future<void> _offerFreed(
    BuildContext context,
    AppState state,
    Debt d,
    int cents,
  ) async {
    final amount = formatMoneyShort(cents);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Terminaste «${d.name}»'),
        content: Text(
          'Le pagabas ≈ $amount cada quincena. ¿Lo sumas a tu plan para '
          'terminar antes las que faltan?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('No'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('Sumar $amount'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await state.setDebtExtra((state.debtExtraCents ?? 0) + cents);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final debt = state.debtById(debtId);
    if (debt == null) {
      return GlassScaffold(
        appBar: AppBar(),
        body: const EmptyState(
          icon: Icons.delete_outline_rounded,
          title: 'Esta deuda ya no existe',
        ),
      );
    }
    final s = state.statusOf(debt);
    final today = state.today;

    return GlassScaffold(
      appBar: AppBar(
        title: Text(debt.name),
        actions: [
          IconButton(
            tooltip: 'Editar deuda',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              final deleted = await showDebtEditor(context, debt: debt);
              if (deleted && context.mounted) Navigator.of(context).pop();
            },
          ),
          PopupMenuButton<void>(
            tooltip: 'Más opciones',
            itemBuilder: (_) => [
              PopupMenuItem(
                onTap: () => _toggleClosed(context, state, debt),
                child: Text(debt.closed ? 'Reabrir' : 'Marcar como liquidada'),
              ),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          _Header(status: s, today: today),
          if (debt.closed)
            _Banner(
              text: 'Liquidada. Su historial se conserva.',
              action: 'Reabrir',
              onPressed: () => _toggleClosed(context, state, debt),
            )
          else ...[
            // Una tienda se sigue usando aunque no deba nada (§5p).
            if (s.isPaidOff && debt.type != DebtType.store)
              _Banner(
                text: '¡Ya la cubriste!',
                action: 'Marcar como liquidada',
                onPressed: () => _toggleClosed(context, state, debt),
              ),
            _Actions(debt: debt),
          ],
          if (s.plan != null)
            _PlanTile(plan: s.plan!, next: s.nextPaymentDate, today: today),
          if (debt.type == DebtType.store) _StorePlans(debt: debt),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: SectionLabel('Historial'),
          ),
          for (final e in s.history) _EntryTile(entry: e, debt: debt),
          ListTile(
            leading: const Icon(Icons.flag_outlined),
            title: const Text('Saldo inicial'),
            subtitle: Text(formatDateLong(debt.openingDate, today)),
            trailing: Text(
              formatMoneyShort(debt.openingCents),
              style: const TextStyle(fontFeatures: kTabularFigures),
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.status, required this.today});

  final DebtStatus status;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final s = status;
    final d = s.debt;
    final isCard = d.type == DebtType.card;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final balance = s.balanceCents;
    final limit = d.limitCents;
    final plan = s.plan;
    final next = s.nextPaymentDate;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              DebtAvatar(type: d.type, size: 32),
              const SizedBox(width: 8),
              Flexible(
                child: Text(d.type.label, style: theme.textTheme.titleSmall),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            balance < 0
                ? 'Saldo a tu favor'
                : isCard
                ? 'Saldo de la tarjeta'
                : 'Te falta pagar',
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              formatMoneyShort(balance.abs()),
              style: theme.textTheme.displaySmall?.copyWith(
                color: balance > 0 ? null : colors.income,
                fontWeight: FontWeight.w600,
                fontFeatures: kTabularFigures,
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Un crédito sin usar no tiene avance que mostrar (§5ac).
          if (d.type != DebtType.store || !s.isPaidOff) ...[
            DebtProgressBar(status: s),
            const SizedBox(height: 8),
          ],
          Text(debtProgressText(s), style: theme.textTheme.bodyLarge),
          const SizedBox(height: 4),
          if (!isCard && d.openingCents + s.chargedCents > 0)
            Text(
              'Pagado ${formatMoneyShort(s.paidCents)} de '
              '${formatMoneyShort(d.openingCents + s.chargedCents)}',
              style: muted,
            ),
          // Sin usar, lo disponible ya se dice arriba.
          if (limit != null && (isCard || !s.isPaidOff))
            Text(
              '${isCard ? 'Límite' : 'Línea de crédito'} '
              '${formatMoneyShort(limit)} · disponible '
              '${formatMoneyShort(isCard ? limit - balance : s.availableCents!)}',
              style: muted,
            ),
          if (plan != null && next != null)
            Text(
              'Próximo pago: ${relativeDayLabel(next, today).toLowerCase()} · '
              '${formatMoneyShort(plan.amountCents)}',
              style: muted,
            ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.text,
    required this.action,
    required this.onPressed,
  });

  final String text;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card.filled(
      color: scheme.secondaryContainer,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                style: TextStyle(color: scheme.onSecondaryContainer),
              ),
            ),
            TextButton(onPressed: onPressed, child: Text(action)),
          ],
        ),
      ),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({required this.debt});

  final Debt debt;

  @override
  Widget build(BuildContext context) {
    final type = debt.type;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton.icon(
            onPressed: () => showDebtMoveSheet(
              context,
              debt: debt,
              action: DebtAction.payment,
            ),
            icon: const Icon(Icons.payments_rounded),
            label: Text(
              type == DebtType.card ? 'Pagar la tarjeta' : 'Registrar pago',
            ),
          ),
          if (type == DebtType.card || type == DebtType.store)
            FilledButton.tonalIcon(
              onPressed: () => showTxnEditor(context, initialDebtId: debt.id),
              icon: const Icon(Icons.shopping_cart_rounded),
              label: Text(
                type == DebtType.store ? 'Agregar compra' : 'Registrar compra',
              ),
            ),
          if (type == DebtType.person)
            FilledButton.tonalIcon(
              onPressed: () => showDebtMoveSheet(
                context,
                debt: debt,
                action: DebtAction.charge,
              ),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Me prestó más'),
            ),
          // En una tarjeta configurada lo que debe sale de sus ciclos: el
          // monto real del estado de cuenta reemplaza al ajuste (§5h).
          if (!debt.isConfiguredCard)
            OutlinedButton.icon(
              onPressed: () => showDebtMoveSheet(
                context,
                debt: debt,
                action: DebtAction.adjust,
              ),
              icon: const Icon(Icons.tune_rounded),
              label: const Text('Actualizar saldo'),
            ),
        ],
      ),
    );
  }
}

class _PlanTile extends StatelessWidget {
  const _PlanTile({
    required this.plan,
    required this.next,
    required this.today,
  });

  final Recurring plan;
  final DateTime? next;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final end = plan.endDate;
    return ListTile(
      leading: Icon(Icons.event_repeat_rounded, color: colors.fixed),
      title: Text(plan.name),
      subtitle: Text(
        '${describeFrequency(plan.frequency, plan.day, plan.startDate, short: true)}'
        ' · ${formatMoneyShort(plan.amountCents)}'
        '${end == null ? '' : ' · hasta el ${formatDateLong(end, today)}'}',
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => showRecurringEditor(context, recurring: plan),
    );
  }
}

/// Crédito de tienda o app (§5p): sus compras, las que faltan primero.
class _StorePlans extends StatelessWidget {
  const _StorePlans({required this.debt});

  final Debt debt;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final today = state.today;
    final list = state.schedulesOf(debt.id!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: SectionLabel('Tus compras'),
        ),
        if (list.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Ninguna por ahora. Cuando lo uses, toca "Agregar compra" o '
              'regístrala con "+ Gasto" y "A meses".',
            ),
          ),
        for (final ps in list)
          ListTile(
            leading: const Icon(Icons.shopping_bag_rounded),
            title: Text(
              ps.plan.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              ps.nextDate == null
                  ? '${planEveryText(ps)} · pagada'
                  : '${planEveryText(ps)} · siguiente: '
                        '${relativeDayLabel(ps.nextDate!, today).toLowerCase()}',
            ),
            trailing: Text(
              formatMoneyShort(ps.remainingCents),
              style: const TextStyle(fontFeatures: kTabularFigures),
            ),
            onTap: () => showPlanSheet(context, planId: ps.plan.id!),
          ),
      ],
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.entry, required this.debt});

  final DebtEntry entry;
  final Debt debt;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final colors = context.appColors;
    final day = relativeDayLabel(entry.date, state.today);
    final effect = entry.effectCents;
    final trailing = Text(
      formatMoneyShort(effect, signed: true),
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
        // Bajar la deuda es bueno (verde); subirla, rojo.
        color: effect < 0 ? colors.income : null,
        fontFeatures: kTabularFigures,
      ),
    );
    final isCard = debt.type == DebtType.card;
    return switch (entry) {
      DebtTxnEntry(:final txn) => ListTile(
        leading: Icon(
          isCard ? Icons.shopping_cart_rounded : Icons.payments_rounded,
        ),
        title: Text(
          txn.note?.isNotEmpty == true
              ? txn.note!
              : state.categoryById(txn.categoryId)?.name ?? 'Gasto',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text('$day · ${isCard ? 'compra' : 'abono'}, es gasto'),
        trailing: trailing,
        onTap: () => showTxnEditor(context, txn: txn),
      ),
      DebtPlanEntry(:final schedule) => ListTile(
        leading: const Icon(Icons.shopping_bag_rounded),
        title: Text(
          schedule.plan.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          '$day · compra ${schedule.plan.isMonthly ? 'a meses' : 'a abonos'}, '
          'cuentan sus pagos',
        ),
        trailing: trailing,
        onTap: () => showPlanSheet(context, planId: schedule.plan.id!),
      ),
      DebtMoveEntry(:final move) => ListTile(
        leading: Icon(switch (move.kind) {
          DebtMoveKind.payment => Icons.payments_outlined,
          DebtMoveKind.charge => Icons.add_circle_outline_rounded,
          DebtMoveKind.adjust => Icons.tune_rounded,
        }),
        title: Text(
          move.note?.isNotEmpty == true
              ? move.note!
              : debtMoveLabel(move, debt),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text('$day · no es gasto'),
        trailing: trailing,
        onTap: () => showDebtMoveSheet(context, debt: debt, move: move),
      ),
    };
  }
}

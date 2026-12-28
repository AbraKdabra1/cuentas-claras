import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/app_info.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/periods.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/card_stats.dart';
import '../../state/period_stats.dart';
import '../../state/plans.dart';
import '../../state/stats.dart';
import '../backup_actions.dart';
import '../features.dart';
import '../sheets/payday_sheet.dart';
import '../sheets/plan_sheet.dart';
import '../sheets/txn_editor.dart';
import '../theme.dart';
import '../update_actions.dart';
import '../widgets/charts.dart';
import '../widgets/collapsible_section.dart';
import '../widgets/glass.dart';
import 'card_screen.dart';
import 'features_screen.dart';
import 'savings_screen.dart';
import 'settings_screen.dart';

/// Acceso "Me pagaron" (para las pruebas).
const paydayButtonKey = ValueKey('payday-button');

/// Cuántos pagos próximos se ven en Inicio.
const int kUpcomingOnHome = 3;

/// La pestaña $ (Inicio; CLAUDE.md §5w): cuánto te queda libre, los accesos a
/// lo que más se usa, los próximos pagos y, en una sola tarjeta, lo que
/// tienes, lo que debes y tu ahorro.
class SummaryScreen extends StatelessWidget {
  const SummaryScreen({super.key, required this.goTo});

  /// Va a otra pestaña (lo da `HomeShell`).
  final GoTo goTo;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final today = state.today;
    final summary = state.periodNow;
    final expected = state.nextExpectedPayday;
    final isNewUser = state.txns.isEmpty && state.recurring.isEmpty;

    // El fondo de cristal lo pone HomeShell, detrás de todas las pestañas.
    return Column(
      children: [
        AppBar(
          title: const Text(kAppName),
          actions: [
            // Ajustes ya no va en la barra de abajo (§5m).
            IconButton(
              tooltip: 'Ajustes',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => unawaited(openSettings(context)),
            ),
            const SizedBox(width: 4),
          ],
        ),
        Expanded(
          child: ListView(
            // Espacio para que el botón "+ Gasto" no tape lo último.
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              if (isNewUser) const _FirstSteps(),
              if (state.backupReminderDue)
                _Notice(
                  icon: Icons.warning_amber_rounded,
                  tint: Theme.of(context).colorScheme.error,
                  text:
                      'Respalda tus datos: viven solo en este teléfono. '
                      '${lastBackupText(state.lastBackup, today)}.',
                  action: 'Enviar respaldo',
                  onAction: () => unawaited(sendBackup(context)),
                ),
              if (state.updateNotice case final update?)
                _Notice(
                  icon: Icons.system_update_rounded,
                  tint: Theme.of(context).colorScheme.primary,
                  title: 'Versión ${update.version} disponible.',
                  text: 'Actualiza sin perder tus datos.',
                  action: 'Actualizar',
                  onAction: () => unawaited(startUpdate(context)),
                  onDismiss: () => unawaited(state.dismissUpdateNotice()),
                ),
              if (state.paydayDue && expected != null)
                _Notice(
                  icon: Icons.payments_rounded,
                  tint: Theme.of(context).colorScheme.tertiary,
                  title: '¿Ya te pagaron?',
                  text: expectedPaydayText(expected, today),
                  action: 'Registrar cobro',
                  onAction: () => unawaited(showPaydaySheet(context)),
                ),
              for (final card in state.cardNotices)
                _CardNotice(status: card, today: today),
              if (summary == null)
                const _NoPeriodCard()
              else
                _RemainingCard(summary: summary, today: today),
              _QuickActions(goTo: goTo),
              CollapsibleSection(
                id: Sections.upcoming,
                title: 'Próximos pagos',
                child: _UpcomingList(state: state, today: today),
              ),
              if (!isNewUser || state.hasAccounts)
                _MyMoneyCard(summary: summary, goTo: goTo),
            ],
          ),
        ),
      ],
    );
  }
}

/// Barra con el color de cuánto queda: verde, ámbar con poco, rojo si ya
/// no hay.
Color _remainingColor(AppColors colors, double ratio) => ratio <= 0
    ? colors.expense
    : ratio < 0.2
    ? colors.variable
    : colors.income;

class _Muted extends StatelessWidget {
  const _Muted(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// Aviso de cristal con un toque de color y un botón.
class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.tint,
    required this.text,
    required this.action,
    required this.onAction,
    this.title,
    this.onDismiss,
  });

  final IconData icon;
  final Color tint;
  final String? title;
  final String text;
  final String action;
  final VoidCallback onAction;

  /// Si se da, sale "Ahora no" junto al botón.
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GlassCard(
      tint: tint,
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: tint),
              const SizedBox(width: 12),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      if (title != null)
                        TextSpan(
                          text: '$title ',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      TextSpan(text: text),
                    ],
                  ),
                  style: TextStyle(color: scheme.onSurface),
                ),
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (onDismiss != null)
                TextButton(onPressed: onDismiss, child: const Text('Ahora no')),
              TextButton(onPressed: onAction, child: Text(action)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Un solo aviso de la tarjeta (§5h): "Aparta $X para la tarjeta — límite:
/// 3 nov", con lo que llevas en el ciclo actual en chico. Tocarlo abre
/// Tarjeta.
class _CardNotice extends StatelessWidget {
  const _CardNotice({required this.status, required this.today});

  final CardStatus status;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tint = context.appColors.fixed;
    final st = status.statement!;
    final open = status.open;
    final late = st.lateFrom;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return GlassCard(
      tint: tint,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => CardScreen(debtId: status.card.id!),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.credit_card_rounded, color: tint),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  // La fecha no se parte entre renglones ("2 / dic").
                  'Aparta ${formatMoneyShort(st.pending)} para la tarjeta — '
                  'límite: '
                  '${formatDayMonthShort(st.dueDate, today).replaceAll(' ', '\u00A0')}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                if (open != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Llevas ${formatMoneyShort(open.estimate)} en el ciclo '
                      'actual — corta el '
                      '${formatDayMonthShort(open.cutDate, today)}',
                      style: small,
                    ),
                  ),
                if (late != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      lateCardText(late, today),
                      style: small?.copyWith(color: theme.colorScheme.error),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FirstSteps extends StatelessWidget {
  const _FirstSteps();

  @override
  Widget build(BuildContext context) {
    return const GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Para empezar', style: TextStyle(fontWeight: FontWeight.w600)),
          SizedBox(height: 6),
          Text(
            '1. Cuando te paguen, toca "Me pagaron": empieza tu periodo.\n'
            '2. En "Pagos fijos", agrega renta, teléfono y lo que se repite: '
            'se registran solos.\n'
            '3. Cada gasto, regístralo con "Gasto". Aquí verás cuánto te '
            'queda hasta tu siguiente cobro.\n'
            '¿Buscas algo más? Toca "Todo".',
          ),
        ],
      ),
    );
  }
}

/// Sin periodos todavía: pide registrar el último cobro.
class _NoPeriodCard extends StatelessWidget {
  const _NoPeriodCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Registra tu último cobro para empezar',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          const _Muted(
            'Toca "Me pagaron". Desde ese día y hasta tu siguiente cobro '
            'verás cuánto te queda.',
          ),
        ],
      ),
    );
  }
}

/// Barra general: qué parte de lo que entró en el periodo te queda libre,
/// ya contando los fijos que se cobran antes del próximo cobro.
class _RemainingCard extends StatelessWidget {
  const _RemainingCard({required this.summary, required this.today});

  final PeriodSummary summary;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final s = summary;
    final ratio = s.freeRatio;
    final until = formatDayMonthShort(s.nextPayday, today);

    final Color color;
    if (ratio == null) {
      color = theme.colorScheme.onSurfaceVariant;
    } else if (ratio < 0) {
      color = colors.expense;
    } else {
      color = _remainingColor(colors, ratio);
    }
    final style = theme.textTheme.titleLarge?.copyWith(
      fontWeight: FontWeight.w600,
      color: ratio != null && ratio < 0 ? color : null,
    );

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (ratio == null)
            Text('Aún no entra nada en este periodo', style: style)
          else if (ratio < 0)
            Text('Te pasaste por ${formatMoneyShort(-s.free)}', style: style)
          else
            // El porcentaje sube al mismo ritmo que se llena la barra (§5l).
            CountUp(
              value: ratio,
              builder: (_, v) => Text(
                'Te queda el ${formatPercent(v)} de tus ingresos',
                style: style,
              ),
            ),
          const SizedBox(height: 12),
          RoundedProgress(
            value: ratio == null ? 0 : ratio.clamp(0, 1).toDouble(),
            color: color,
            height: 12,
          ),
          const SizedBox(height: 8),
          _Muted(
            ratio != null && ratio >= 0
                ? 'Libre: ${formatMoneyShort(s.free)} · próximo cobro ≈\u00A0$until'
                : 'Próximo cobro ≈\u00A0$until',
          ),
        ],
      ),
    );
  }
}

/// Los cuatro accesos de Inicio (§5w): lo que más se usa además de anotar un
/// gasto, con su nombre, y "Todo", el índice de la app.
class _QuickActions extends StatelessWidget {
  const _QuickActions({required this.goTo});

  final GoTo goTo;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _QuickAction(
            key: paydayButtonKey,
            icon: Icons.payments_rounded,
            label: 'Me pagaron',
            onTap: () => unawaited(showPaydaySheet(context)),
          ),
          _QuickAction(
            icon: Icons.savings_rounded,
            label: 'Ahorrar',
            onTap: () =>
                unawaited(showTxnEditor(context, initialKind: TxnKind.saving)),
          ),
          _QuickAction(
            icon: Icons.event_repeat_rounded,
            label: 'Pagos fijos',
            onTap: () => goTo(HomePlace.fixed),
          ),
          _QuickAction(
            key: const ValueKey('home-all'),
            icon: Icons.apps_rounded,
            label: 'Todo',
            onTap: () => unawaited(
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => FeaturesScreen(goTo: goTo),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Expanded(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Column(
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: scheme.primary.withValues(alpha: 0.12),
                  foregroundColor: scheme.primary,
                  child: Icon(icon),
                ),
                const SizedBox(height: 8),
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelMedium,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Lo que tienes, lo que debes y tu ahorro, en una sola tarjeta (§5w). Cada
/// renglón abre su pantalla.
class _MyMoneyCard extends StatelessWidget {
  const _MyMoneyCard({required this.summary, required this.goTo});

  final PeriodSummary? summary;
  final GoTo goTo;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final s = summary;
    final goalPercent = state.savingsGoalPercent;
    final goal = s?.savingsGoal(goalPercent) ?? 0;
    final saved = s?.netSaved ?? 0;
    final ratio = goal <= 0 ? null : (saved / goal).clamp(0, 1).toDouble();
    // Lo ahorrado de siempre si se sabe; si no, lo del periodo.
    final total = state.hasAccounts || state.unassignedSavedCents > 0
        ? state.savingsTotal
        : saved;

    return GlassCard(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text('Tu dinero', style: theme.textTheme.titleMedium),
          ),
          _MoneyRow(
            key: const ValueKey('home-has'),
            icon: Icons.account_balance_wallet_outlined,
            label: 'Tienes',
            value: state.hasAccounts
                ? formatMoneyShort(state.totalInAccounts)
                : null,
            note: state.hasAccounts ? null : 'Agrega tus cuentas',
            onTap: () => goTo(HomePlace.money),
          ),
          _MoneyRow(
            key: const ValueKey('home-owes'),
            icon: Icons.credit_card_outlined,
            label: 'Debes',
            value: formatMoneyShort(state.totalDebts),
            onTap: () => goTo(HomePlace.money),
          ),
          _MoneyRow(
            key: const ValueKey('home-saved'),
            icon: Icons.savings_outlined,
            label: 'Ahorro',
            value: formatMoneyShort(total),
            note: ratio == null
                ? goalPercent == 0
                      ? 'Sin meta (se elige en Ajustes)'
                      : 'Tu meta: el $goalPercent % de lo que entre'
                : ratio >= 1
                ? '¡Llegaste a tu meta!'
                : 'Llevas el ${formatPercent(ratio)} de tu meta',
            bar: ratio == null
                ? null
                : RoundedProgress(
                    value: ratio,
                    color: context.appColors.saving,
                    height: 6,
                  ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SavingsScreen()),
            ),
          ),
        ],
      ),
    );
  }
}

/// Un renglón de "Tu dinero": ícono, nombre, monto y, si hace falta, una nota
/// y una barra.
class _MoneyRow extends StatelessWidget {
  const _MoneyRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.value,
    this.note,
    this.bar,
  });

  final IconData icon;
  final String label;
  final String? value;
  final String? note;
  final Widget? bar;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          children: [
            Icon(icon, color: muted),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(label, style: theme.textTheme.bodyLarge),
                      ),
                      if (value case final v?)
                        Text(
                          v,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                    ],
                  ),
                  if (note case final n?)
                    Text(
                      n,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  if (bar case final b?)
                    Padding(padding: const EdgeInsets.only(top: 8), child: b),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, color: muted),
          ],
        ),
      ),
    );
  }
}

/// Los próximos pagos de gastos y apartados fijos. El círculo de la izquierda
/// marca uno como pagado ("Ya lo pagué", §5f).
class _UpcomingList extends StatelessWidget {
  const _UpcomingList({required this.state, required this.today});

  final AppState state;
  final DateTime today;

  Future<void> _payEarly(BuildContext context, UpcomingPayment p) async {
    final messenger = ScaffoldMessenger.of(context);
    final r = p.recurring;
    final saving = r.kind == TxnKind.saving;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          saving ? '¿Ya apartaste «${r.name}»?' : '¿Ya pagaste «${r.name}»?',
        ),
        content: Text(
          'Se registra hoy por ${formatMoney(r.amountCents)} y ya no se '
          'registrará solo el ${formatDateLong(p.date, today)}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(saving ? 'Sí, ya lo aparté' : 'Sí, ya lo pagué'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await state.payEarly(p);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Registrado: ${r.name}')));
  }

  @override
  Widget build(BuildContext context) {
    final from = addDays(today, 1);
    final to = addDays(today, 30);
    // Fijos y, desde la fase 19, mensualidades y abonos de compras (§5p).
    final items =
        <({DateTime date, UpcomingPayment? payment, Installment? plan})>[
          for (final p in upcomingPayments(state.recurring, from, to))
            if (p.recurring.kind == TxnKind.expense ||
                p.recurring.kind == TxnKind.saving)
              (date: p.date, payment: p, plan: null),
          for (final i in state.installmentsBetween(from, to))
            (date: i.date, payment: null, plan: i),
        ];
    // A la misma fecha, los fijos primero; luego por nombre.
    String name(
      ({DateTime date, UpcomingPayment? payment, Installment? plan}) x,
    ) => x.payment?.recurring.name ?? x.plan!.schedule.plan.name;
    items.sort((a, b) {
      final c = a.date.compareTo(b.date);
      if (c != 0) return c;
      final t = (a.payment == null ? 1 : 0) - (b.payment == null ? 1 : 0);
      return t != 0 ? t : name(a).compareTo(name(b));
    });
    final shown = items.take(kUpcomingOnHome).toList();
    if (shown.isEmpty) {
      return const _Muted('Nada por pagar en los próximos 30 días.');
    }
    // "Ya lo pagué" solo en el pago más próximo de cada fijo.
    final seen = <int>{};
    return Column(
      children: [
        for (final item in shown)
          if (item.payment case final p?)
            _fixedRow(context, p, first: seen.add(p.recurring.id!))
          else
            _planRow(context, item.plan!),
      ],
    );
  }

  Widget _planRow(BuildContext context, Installment i) => _PaymentRow(
    icon: Icons.shopping_bag_outlined,
    name: installmentLabel(i),
    when: relativeDayLabel(i.date, today),
    amount: formatMoneyShort(i.cents),
    onTap: () => unawaited(showPlanSheet(context, planId: i.schedule.plan.id!)),
  );

  Widget _fixedRow(
    BuildContext context,
    UpcomingPayment p, {
    required bool first,
  }) => _PaymentRow(
    // Un círculo por marcar, como en una lista de pendientes.
    icon: first ? Icons.radio_button_unchecked_rounded : Icons.event_outlined,
    iconLabel: first ? 'Marcar como pagado' : null,
    name: p.recurring.name,
    when: relativeDayLabel(p.date, today),
    amount: formatMoneyShort(p.recurring.amountCents),
    onTap: first ? () => unawaited(_payEarly(context, p)) : null,
  );
}

/// Un pago por venir: círculo, nombre con su día abajo y monto.
class _PaymentRow extends StatelessWidget {
  const _PaymentRow({
    required this.icon,
    required this.name,
    required this.when,
    required this.amount,
    this.iconLabel,
    this.onTap,
  });

  final IconData icon;
  final String? iconLabel;
  final String name;
  final String when;
  final String amount;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(icon, color: muted, semanticLabel: iconLabel),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: theme.textTheme.bodyLarge,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    when,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              amount,
              style: theme.textTheme.titleMedium?.copyWith(
                fontFeatures: kTabularFigures,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

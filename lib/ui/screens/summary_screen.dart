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
import '../sheets/payday_sheet.dart';
import '../sheets/plan_sheet.dart';
import '../theme.dart';
import '../update_actions.dart';
import 'settings_screen.dart';
import '../widgets/charts.dart';
import '../widgets/collapsible_section.dart';
import '../widgets/glass.dart';
import 'card_screen.dart';
import 'savings_screen.dart';

/// Botón "Me pagaron" de la tarjeta principal (para las pruebas).
const paydayButtonKey = ValueKey('payday-button');

/// Cuántos pagos próximos se ven en Inicio.
const int kUpcomingOnHome = 4;

/// La pestaña $ (Inicio; CLAUDE.md §5g y §5o): pocas cifras y de cristal.
/// Cuánto te queda de lo que entró, cuánto tienes y debes, cómo vas con tu
/// ahorro y, en pequeño, los próximos pagos.
class SummaryScreen extends StatelessWidget {
  const SummaryScreen({super.key, this.onShowMoney});

  /// Abre la pestaña Dinero (desde Tienes y Debes).
  final VoidCallback? onShowMoney;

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
                  action: 'Guardar respaldo',
                  onAction: () => saveBackup(context),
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
              if (!isNewUser || state.hasAccounts)
                _MoneyCards(onTap: onShowMoney),
              if (summary != null)
                _SavingsCard(
                  summary: summary,
                  goalPercent: state.savingsGoalPercent,
                  totalSaved: state.hasAccounts || state.unassignedSavedCents > 0
                      ? state.savingsTotal
                      : null,
                ),
              CollapsibleSection(
                id: Sections.upcoming,
                title: 'Próximos pagos',
                child: _UpcomingList(state: state, today: today),
              ),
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
                  '${formatDayMonthShort(st.dueDate, today).replaceAll(' ', ' ')}',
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
            '2. En Fijos, agrega renta, teléfono y demás pagos que se '
            'repiten: se registran solos.\n'
            '3. Cada gasto, regístralo con "Gasto". Aquí verás cuánto te '
            'queda hasta tu siguiente cobro.',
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
            'Desde ese día y hasta tu siguiente cobro verás cuánto te queda.',
          ),
          const SizedBox(height: 12),
          GlassButton(
            key: paydayButtonKey,
            icon: Icons.payments_rounded,
            label: 'Me pagaron',
            onPressed: () => unawaited(showPaydaySheet(context)),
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
                ? 'Libre: ${formatMoneyShort(s.free)} · próximo cobro ≈ $until'
                : 'Próximo cobro ≈ $until',
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: GlassButton(
              key: paydayButtonKey,
              icon: Icons.payments_rounded,
              label: 'Me pagaron',
              onPressed: () => unawaited(showPaydaySheet(context)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Barra de ahorro: lo apartado en el periodo contra la meta (el % de lo que
/// entró que se eligió en Ajustes). Tocarla abre Ahorros.
class _SavingsCard extends StatelessWidget {
  const _SavingsCard({
    required this.summary,
    required this.goalPercent,
    this.totalSaved,
  });

  final PeriodSummary summary;
  final int goalPercent;

  /// Lo ahorrado en cuentas y sin cuenta (§5o); `null` = no se muestra.
  final int? totalSaved;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final goal = summary.savingsGoal(goalPercent);
    final saved = summary.netSaved;
    final ratio = goal <= 0 ? null : saved / goal;

    return GlassCard(
      onTap: () => Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const SavingsScreen())),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.savings_rounded, color: colors.saving),
              const SizedBox(width: 8),
              Expanded(
                child: ratio == null || ratio >= 1
                    ? Text(
                        ratio == null ? 'Ahorro' : 'Ahorro: ¡llegaste a tu meta!',
                        style: theme.textTheme.titleMedium,
                      )
                    : CountUp(
                        value: ratio.clamp(0, 1).toDouble(),
                        builder: (_, v) => Text(
                          'Ahorro: llevas el ${formatPercent(v)} de tu meta',
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
          const SizedBox(height: 12),
          RoundedProgress(
            value: ratio == null ? 0 : ratio.clamp(0, 1).toDouble(),
            color: colors.saving,
            height: 12,
          ),
          const SizedBox(height: 8),
          _Muted(
            ratio == null
                ? goalPercent == 0
                      ? 'Sin meta de ahorro (se elige en Ajustes).'
                      : 'Tu meta sale de lo que entra en el periodo.'
                : 'Apartaste ${formatMoneyShort(saved < 0 ? 0 : saved)} de '
                      '${formatMoneyShort(goal)} ($goalPercent % de lo que '
                      'entró)',
          ),
          if (totalSaved case final total?)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: _Muted('Tienes ahorrado ${formatMoneyShort(total)}'),
            ),
        ],
      ),
    );
  }
}

/// Tienes (en tus cuentas) y Debes (deudas y tarjetas), lado a lado (§5o).
/// Tocarlas abre Dinero.
class _MoneyCards extends StatelessWidget {
  const _MoneyCards({this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = context.appColors;

    Widget card({
      required Key key,
      required String label,
      required String value,
      required String note,
      Color? color,
      required EdgeInsetsGeometry margin,
    }) => Expanded(
      child: GlassCard(
        key: key,
        margin: margin,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: theme.textTheme.labelLarge),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ),
            _Muted(note),
          ],
        ),
      ),
    );

    final owes = state.totalDebts;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        card(
          key: const ValueKey('home-has'),
          label: 'Tienes',
          value: state.hasAccounts
              ? formatMoneyShort(state.totalInAccounts)
              : '—',
          note: state.hasAccounts ? 'en tus cuentas' : 'Agrega tus cuentas',
          margin: const EdgeInsets.fromLTRB(16, 12, 6, 0),
        ),
        card(
          key: const ValueKey('home-owes'),
          label: 'Debes',
          value: formatMoneyShort(owes),
          note: 'deudas y tarjetas',
          color: owes > 0 ? colors.expense : null,
          margin: const EdgeInsets.fromLTRB(6, 12, 16, 0),
        ),
      ],
    );
  }
}

/// Los próximos pagos de gastos y apartados fijos, en pequeño. Tocar uno
/// pregunta si ya se pagó ("Ya lo pagué").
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
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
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
    String name(({DateTime date, UpcomingPayment? payment, Installment? plan}) x) =>
        x.payment?.recurring.name ?? x.plan!.schedule.plan.name;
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
            _row(context, p, first: seen.add(p.recurring.id!), muted: muted)
          else
            _planRow(context, item.plan!, muted: muted),
      ],
    );
  }

  Widget _planRow(
    BuildContext context,
    Installment i, {
    required TextStyle? muted,
  }) {
    return InkWell(
      onTap: () =>
          unawaited(showPlanSheet(context, planId: i.schedule.plan.id!)),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(Icons.shopping_bag_outlined, size: 18, color: muted?.color),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                installmentLabel(i),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${relativeDayLabel(i.date, today)} · '
              '${formatMoneyShort(i.cents)}',
              style: muted,
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(
    BuildContext context,
    UpcomingPayment p, {
    required bool first,
    required TextStyle? muted,
  }) {
    final r = p.recurring;
    return InkWell(
      onTap: first ? () => unawaited(_payEarly(context, p)) : null,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(
              r.kind == TxnKind.saving
                  ? Icons.savings_outlined
                  : Icons.event_outlined,
              size: 18,
              color: muted?.color,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 8),
            Text(
              '${relativeDayLabel(p.date, today)} · '
              '${formatMoneyShort(r.amountCents)}',
              style: muted,
            ),
          ],
        ),
      ),
    );
  }
}

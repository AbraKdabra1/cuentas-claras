import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/app_info.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/debts.dart';
import '../../state/quincena_plan.dart';
import '../../state/stats.dart';
import '../../state/txn_filter.dart';
import '../backup_actions.dart';
import '../sheets/txn_editor.dart';
import '../theme.dart';
import '../widgets/allowance.dart';
import '../widgets/category_avatar.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/period_switcher.dart';
import '../widgets/txn_tile.dart';

/// "Faltan fijos por $X. Al cerrar el mes quedarían $Y." (mes actual) o
/// "Fijos del mes…" (meses futuros). Los apartados fijos pendientes también
/// restan de lo que quedaría para gastar. `null` si no hay fijos pendientes.
/// Sin "→": no todas las fuentes del teléfono la tienen.
String? projectionText(
  FlowTotals pending,
  int available, {
  required bool futureMonth,
}) {
  if (pending.income == 0 && pending.expense == 0 && pending.saving == 0) {
    return null;
  }
  final left = available + pending.income - pending.expense - pending.saving;
  final head = futureMonth ? 'Fijos del mes' : 'Faltan fijos';
  final parts = [
    if (pending.income > 0) 'entran ${formatMoney(pending.income)}',
    if (pending.expense > 0) 'salen ${formatMoney(pending.expense)}',
    if (pending.saving > 0) 'apartas ${formatMoney(pending.saving)}',
  ];
  final what = pending.income == 0 && pending.saving == 0
      ? '$head por ${formatMoney(pending.expense)}'
      : '$head: ${parts.length == 1 ? parts.single : '${parts.sublist(0, parts.length - 1).join(', ')} y ${parts.last}'}';
  return '$what. Al cerrar el mes quedarían ${formatMoney(left)}.';
}

/// Inicio: resumen del mes seleccionado.
class SummaryScreen extends StatelessWidget {
  const SummaryScreen({
    super.key,
    required this.onShowMovements,
    required this.onShowFixed,
    required this.onShowQuincena,
    required this.onShowDebts,
  });

  final VoidCallback onShowMovements;
  final VoidCallback onShowFixed;

  /// Abre Fijos > Quincena en la quincena actual.
  final VoidCallback onShowQuincena;
  final VoidCallback onShowDebts;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final today = state.today;
    final m = state.month;
    final summary = monthSummary(state.txns, m.year, m.month);
    final isFuture = m.isAfter(today);
    final pending = pendingFixedInMonth(
      state.recurring,
      today,
      m.year,
      m.month,
    );
    final openDebts = [
      for (final d in state.debts)
        if (!d.closed) state.statusOf(d),
    ];
    final upcoming = upcomingPayments(
      state.recurring,
      today,
      addDays(today, 30),
    );
    final recent = txnsInMonth(state.txns, m.year, m.month).take(5).toList();
    final isNewUser = state.txns.isEmpty && state.recurring.isEmpty;
    final isCurrentMonth = m.year == today.year && m.month == today.month;
    final quincena = state.currentQuincena;
    final quincenaPlan = isCurrentMonth ? state.planFor(quincena) : null;
    final allowance = quincenaPlan == null
        ? null
        : state.allowanceFor(quincenaPlan);

    void showCategory(int id) {
      state.setFilter(TxnFilter(categoryId: id));
      onShowMovements();
    }

    return Column(
      children: [
        AppBar(title: const Text(kAppName)),
        const PeriodSwitcher(),
        Expanded(
          child: ListView(
            // Espacio para que el botón + no tape lo último.
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              if (isNewUser) const _FirstSteps(),
              if (state.backupReminderDue)
                _BackupReminder(text: lastBackupText(state.lastBackup, today)),
              _MainCard(
                summary: summary,
                goalPercent: state.savingsGoalPercent,
                projection: projectionText(
                  pending,
                  summary.available,
                  futureMonth: isFuture,
                ),
              ),
              if (quincenaPlan != null &&
                  (quincenaPlan.needed > 0 || allowance != null))
                _QuincenaCard(
                  plan: quincenaPlan,
                  allowance: allowance,
                  title: quincena.title(today),
                  onTap: onShowQuincena,
                ),
              if (state.txns.any((t) => t.kind.isSavings))
                _SavingsCard(
                  balance: state.savedBalance,
                  thisMonth: summary.netSaved,
                  onTap: () {
                    state.setFilter(const TxnFilter(kind: TxnKind.saving));
                    onShowMovements();
                  },
                ),
              if (openDebts.isNotEmpty)
                _DebtsCard(statuses: openDebts, onTap: onShowDebts),
              _Section(
                title: 'Gasto por tipo',
                child: _NatureBreakdown(summary: summary),
              ),
              _Section(
                title: 'Por categoría',
                child: _CategoryList(
                  rows: categorySpending(summary, state.categories),
                  onTap: showCategory,
                ),
              ),
              _Section(
                title: 'Próximos pagos fijos',
                subtitle: '30 días',
                action: TextButton(
                  onPressed: onShowFixed,
                  child: const Text('Ver fijos'),
                ),
                child: _UpcomingList(payments: upcoming, today: today),
              ),
              _Section(
                title: 'Últimos movimientos',
                action: TextButton(
                  onPressed: () {
                    state.setFilter(const TxnFilter());
                    onShowMovements();
                  },
                  child: const Text('Ver todos'),
                ),
                padChild: false,
                child: recent.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16),
                        child: _Muted('Sin movimientos este mes.'),
                      )
                    : Column(
                        children: [
                          for (final t in recent)
                            TxnTile(
                              txn: t,
                              showDate: true,
                              onTap: () => showTxnEditor(context, txn: t),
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
}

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

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.child,
    this.subtitle,
    this.action,
    this.padChild = true,
  });

  final String title;
  final String? subtitle;
  final Widget? action;
  final Widget child;

  /// Los ListTile ya traen su margen; el resto se alinea a 16.
  final bool padChild;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16, 0, action == null ? 16 : 4, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text: title,
                      style: theme.textTheme.titleMedium,
                      children: [
                        if (subtitle != null)
                          TextSpan(
                            text: ' · $subtitle',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                ?action,
              ],
            ),
          ),
          if (padChild)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: child,
            )
          else
            child,
        ],
      ),
    );
  }
}

class _BackupReminder extends StatelessWidget {
  const _BackupReminder({required this.text});

  /// "Nunca has guardado un respaldo" o "Último respaldo: hace 40 días".
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card.filled(
      color: scheme.errorContainer,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: scheme.onErrorContainer,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Respalda tus datos: viven solo en este teléfono. $text.',
                    style: TextStyle(color: scheme.onErrorContainer),
                  ),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => saveBackup(context),
                child: const Text('Guardar respaldo'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FirstSteps extends StatelessWidget {
  const _FirstSteps();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card.filled(
      color: scheme.secondaryContainer,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: scheme.onSecondaryContainer),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Para empezar',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              SizedBox(height: 6),
              Text(
                '1. En Fijos, agrega tu sueldo, renta y demás pagos que se '
                'repiten: se registrarán solos.\n'
                '2. Cada gasto del día, regístralo con el botón +.\n'
                '3. Aquí verás cuánto entró, cuánto salió y cuánto queda.',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MainCard extends StatelessWidget {
  const _MainCard({
    required this.summary,
    required this.goalPercent,
    required this.projection,
  });

  final MonthSummary summary;
  final int goalPercent;
  final String? projection;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final available = summary.available;
    final spent = summary.spentRatio;
    final savings = summary.savingsRate;
    final metGoal = savings != null && savings * 100 >= goalPercent;
    final netSaved = summary.netSaved;

    return Card.filled(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              // Con apartados, lo disponible ya no incluye lo ahorrado.
              netSaved == 0 ? 'Disponible' : 'Disponible para gastar',
              style: theme.textTheme.labelLarge?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                formatMoney(available),
                style: theme.textTheme.displaySmall?.copyWith(
                  color: available < 0 ? colors.expense : scheme.onSurface,
                  fontWeight: FontWeight.w600,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: AmountStat(
                    label: 'Ingresos',
                    cents: summary.income,
                    color: colors.income,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AmountStat(
                    label: 'Gastos',
                    cents: summary.expense,
                    color: colors.expense,
                  ),
                ),
              ],
            ),
            if (netSaved != 0) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(Icons.savings_rounded, size: 20, color: colors.saving),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      netSaved > 0
                          ? 'Apartaste ${formatMoney(netSaved)} para tu ahorro'
                          : 'Retiraste ${formatMoney(-netSaved)} de tu ahorro',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.saving,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            if (spent == null)
              Text('Aún no registras ingresos este mes.', style: muted)
            else ...[
              RoundedProgress(
                value: spent,
                color: spent > 1
                    ? colors.expense
                    : spent >= 0.8
                    ? colors.variable
                    : colors.income,
              ),
              const SizedBox(height: 6),
              Text(
                spent > 1
                    ? 'Has gastado ${formatPercent(spent)} de lo que entró: '
                          'más de lo que entró'
                    : 'Has gastado el ${formatPercent(spent)} de lo que entró',
                style: muted,
              ),
            ],
            if (savings != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    metGoal ? Icons.check_circle_rounded : Icons.flag_outlined,
                    size: 20,
                    color: metGoal ? colors.income : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      netSaved > 0
                          ? 'Ahorro: ${formatPercent(savings)} con lo apartado '
                                '· meta $goalPercent %'
                          : 'Ahorro: ${formatPercent(savings)} · meta '
                                '$goalPercent %',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: savings < 0 ? colors.expense : null,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (projection != null) ...[
              const Divider(height: 24),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.event_repeat_rounded,
                    size: 20,
                    color: colors.fixed,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(projection!, style: theme.textTheme.bodyMedium),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// La quincena actual: "Hoy puedes gastar $X" y "Quincena: apartaste $X de
/// $Y" para sus fijos.
class _QuincenaCard extends StatelessWidget {
  const _QuincenaCard({
    required this.plan,
    required this.allowance,
    required this.title,
    required this.onTap,
  });

  final QuincenaPlan plan;
  final DailyAllowance? allowance;

  /// "Quincena del 15 oct".
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final allowance = this.allowance;
    return Card.outlined(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          if (allowance != null)
            InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: AllowanceBlock(allowance: allowance),
              ),
            ),
          if (allowance != null && plan.needed > 0) const Divider(height: 1),
          if (plan.needed > 0) _setAsideTile(context),
        ],
      ),
    );
  }

  Widget _setAsideTile(BuildContext context) {
    final colors = context.appColors;
    final scheme = Theme.of(context).colorScheme;
    final pending = plan.pendingCount;
    return ListTile(
      onTap: onTap,
      leading: CircleAvatar(
        backgroundColor: colors.fixed.withValues(alpha: 0.15),
        foregroundColor: colors.fixed,
        child: Icon(
          pending == 0 ? Icons.task_alt_rounded : Icons.checklist_rounded,
        ),
      ),
      title: Text.rich(
        TextSpan(
          text: 'Quincena: apartaste ',
          children: [
            TextSpan(
              text: formatMoney(plan.setAside),
              style: TextStyle(
                color: colors.saving,
                fontWeight: FontWeight.w600,
              ),
            ),
            TextSpan(text: ' de ${formatMoney(plan.needed)}'),
          ],
        ),
      ),
      subtitle: Text(
        pending == 0
            ? '$title · ya está todo para tus fijos'
            : '$title · ${pending == 1 ? 'falta 1 fijo' : 'faltan $pending fijos'}',
      ),
      trailing: Icon(
        Icons.chevron_right_rounded,
        color: scheme.onSurfaceVariant,
      ),
    );
  }
}

class _SavingsCard extends StatelessWidget {
  const _SavingsCard({
    required this.balance,
    required this.thisMonth,
    required this.onTap,
  });

  /// Saldo apartado de siempre.
  final int balance;

  /// Apartado neto del mes que se ve.
  final int thisMonth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final scheme = Theme.of(context).colorScheme;
    return Card.outlined(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: colors.saving.withValues(alpha: 0.15),
          foregroundColor: colors.saving,
          child: const Icon(Icons.savings_rounded),
        ),
        title: Text.rich(
          TextSpan(
            text: 'Ahorro apartado: llevas ',
            children: [
              TextSpan(
                text: formatMoney(balance),
                style: TextStyle(
                  color: colors.saving,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        subtitle: Text(
          thisMonth == 0
              ? 'Nada apartado este mes'
              : 'Este mes: ${formatMoney(thisMonth, signed: true)}',
        ),
        trailing: Icon(
          Icons.chevron_right_rounded,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _DebtsCard extends StatelessWidget {
  const _DebtsCard({required this.statuses, required this.onTap});

  final List<DebtStatus> statuses;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final scheme = theme.colorScheme;
    final owed = totalOwed(statuses);
    final count = statuses.length == 1
        ? '1 deuda'
        : '${statuses.length} deudas';
    return Card.outlined(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: scheme.tertiaryContainer,
          foregroundColor: scheme.onTertiaryContainer,
          child: const Icon(Icons.account_balance_wallet_rounded),
        ),
        title: Text.rich(
          TextSpan(
            text: 'Deudas: te faltan ',
            children: [
              TextSpan(
                text: formatMoney(owed),
                style: TextStyle(
                  color: colors.expense,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        subtitle: Text('$count · toca para ver el detalle'),
        trailing: const Icon(Icons.chevron_right_rounded),
      ),
    );
  }
}

class _NatureBreakdown extends StatelessWidget {
  const _NatureBreakdown({required this.summary});

  final MonthSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final total = summary.expense;
    if (total == 0) return const _Muted('Sin gastos este mes.');
    // Orden de lectura: lo fijo, lo del día a día y lo extraordinario.
    const order = [Nature.fixed, Nature.variable, Nature.oneTime];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StackedBar(
          parts: [
            for (final n in order)
              (value: summary.expenseByNature[n]!, color: colors.nature(n)),
          ],
        ),
        const SizedBox(height: 8),
        for (final n in order)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: colors.nature(n),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(n.label)),
                Text(
                  formatMoney(summary.expenseByNature[n]!),
                  style: const TextStyle(fontFeatures: kTabularFigures),
                ),
                SizedBox(
                  width: 52,
                  child: Text(
                    formatPercent(summary.expenseByNature[n]! / total),
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _CategoryList extends StatelessWidget {
  const _CategoryList({required this.rows, required this.onTap});

  final List<CategorySpend> rows;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const _Muted('Sin gastos este mes.');
    final theme = Theme.of(context);
    final colors = context.appColors;
    final muted = theme.colorScheme.onSurfaceVariant;
    return Column(
      children: [
        for (final r in rows)
          InkWell(
            onTap: () => onTap(r.category.id!),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: _categoryRow(r, theme, colors, muted),
            ),
          ),
      ],
    );
  }

  Widget _categoryRow(
    CategorySpend r,
    ThemeData theme,
    AppColors colors,
    Color muted,
  ) {
    final budget = r.category.budgetCents;
    final level = budget == null ? null : budgetLevel(r.spent, budget);
    final barColor = switch (level) {
      BudgetLevel.over => colors.expense,
      BudgetLevel.warning => colors.variable,
      _ => colors.income,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CategoryAvatar(category: r.category, size: 32),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                r.category.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Text.rich(
              TextSpan(
                text: formatMoney(r.spent),
                style: const TextStyle(fontFeatures: kTabularFigures),
                children: [
                  if (budget != null)
                    TextSpan(
                      text: ' de ${formatMoney(budget, withCents: false)}',
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (budget != null) ...[
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 44),
            child: RoundedProgress(
              value: budget == 0 ? 1 : r.spent / budget,
              color: barColor,
              height: 6,
            ),
          ),
          if (level == BudgetLevel.over)
            Padding(
              padding: const EdgeInsets.only(left: 44, top: 4),
              child: Text(
                'Te pasaste por ${formatMoney(r.spent - budget)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.expense,
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _UpcomingList extends StatelessWidget {
  const _UpcomingList({required this.payments, required this.today});

  final List<UpcomingPayment> payments;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    if (payments.isEmpty) {
      return const _Muted('No hay pagos fijos en los próximos 30 días.');
    }
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = context.appColors;
    return Column(
      children: [
        for (final p in payments)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                CategoryAvatar(
                  category: state.categoryById(p.recurring.categoryId),
                  size: 32,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.recurring.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        p.recurring.kind == TxnKind.saving
                            ? '${relativeDayLabel(p.date, today)} · apartado'
                            : relativeDayLabel(p.date, today),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  // Efecto en lo disponible: solo los ingresos suman.
                  formatMoney(
                    p.recurring.kind == TxnKind.income
                        ? p.recurring.amountCents
                        : -p.recurring.amountCents,
                    signed: true,
                  ),
                  style: TextStyle(
                    color: colors.kind(p.recurring.kind),
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

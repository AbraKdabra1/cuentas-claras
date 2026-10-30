import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/app_info.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/periods.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/period_stats.dart';
import '../../state/stats.dart';
import '../../state/txn_filter.dart';
import '../backup_actions.dart';
import '../sheets/payday_sheet.dart';
import '../sheets/txn_editor.dart';
import '../theme.dart';
import '../widgets/category_avatar.dart';
import '../widgets/charts.dart';
import '../widgets/txn_tile.dart';

/// Botón "Me pagaron" de la tarjeta principal (para las pruebas).
const paydayButtonKey = ValueKey('payday-button');

/// Inicio (CLAUDE.md §5f): cuánto queda libre para gastar hasta el próximo
/// cobro, lo que hay que pagar antes y los últimos movimientos.
class SummaryScreen extends StatelessWidget {
  const SummaryScreen({super.key, required this.onShowMovements});

  final VoidCallback onShowMovements;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final today = state.today;
    final summary = state.periodNow;
    final expected = state.nextExpectedPayday;
    final recent = state.txns.take(5).toList();
    final isNewUser = state.txns.isEmpty && state.recurring.isEmpty;

    return Column(
      children: [
        AppBar(title: const Text(kAppName)),
        Expanded(
          child: ListView(
            // Espacio para que el botón "+ Gasto" no tape lo último.
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              if (isNewUser) const _FirstSteps(),
              if (state.backupReminderDue)
                _BackupReminder(text: lastBackupText(state.lastBackup, today)),
              if (state.paydayDue && expected != null)
                _PaydayBanner(text: expectedPaydayText(expected, today)),
              if (summary == null)
                const _NoPeriodCard()
              else ...[
                _FreeCard(summary: summary, today: today),
                _Section(
                  title: 'Por pagar antes del próximo cobro',
                  child: _PendingList(summary: summary, today: today),
                ),
              ],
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
                        child: _Muted('Aún no hay movimientos.'),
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
    this.action,
    this.padChild = true,
  });

  final String title;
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
                  child: Text(title, style: theme.textTheme.titleMedium),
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
    final scheme = Theme.of(context).colorScheme;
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
                '1. Cuando te paguen, toca "Me pagaron": empieza tu periodo.\n'
                '2. En Más, Fijos, agrega renta, teléfono y demás pagos que '
                'se repiten: se registran solos.\n'
                '3. Cada gasto, regístralo con "Gasto". Aquí verás cuánto te '
                'queda libre hasta tu siguiente cobro.',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "¿Ya te pagaron?" desde la fecha habitual hasta que se registra el cobro.
class _PaydayBanner extends StatelessWidget {
  const _PaydayBanner({required this.text});

  /// "Sueles cobrar el 31 oct."
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card.filled(
      color: scheme.tertiaryContainer,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.payments_rounded, color: scheme.onTertiaryContainer),
                const SizedBox(width: 12),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text: '¿Ya te pagaron? ',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                      children: [
                        TextSpan(
                          text: text,
                          style: const TextStyle(fontWeight: FontWeight.normal),
                        ),
                      ],
                    ),
                    style: TextStyle(color: scheme.onTertiaryContainer),
                  ),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => unawaited(showPaydaySheet(context)),
                child: const Text('Registrar cobro'),
              ),
            ),
          ],
        ),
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
    return Card.filled(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Registra tu último cobro para empezar',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              'Desde ese día y hasta tu siguiente cobro verás cuánto tienes '
              'libre para gastar.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: paydayButtonKey,
              onPressed: () => unawaited(showPaydaySheet(context)),
              icon: const Icon(Icons.payments_rounded),
              label: const Text('Me pagaron'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Libre para gastar en el periodo abierto, con el desglose y la barra de lo
/// gastado.
class _FreeCard extends StatelessWidget {
  const _FreeCard({required this.summary, required this.today});

  final PeriodSummary summary;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final s = summary;
    final free = s.free;
    final spent = s.spentRatio;
    final carry = s.carry;
    final rows = [
      ('Entró', s.income, colors.income),
      if (carry > 0) ('Pasó del periodo anterior', carry, colors.income),
      if (carry < 0) ('Faltó del periodo anterior', carry, colors.expense),
      ('Gastado', -s.expense, colors.expense),
      if (s.netSaved > 0) ('Apartado', -s.netSaved, colors.saving),
      if (s.netSaved < 0) ('Retirado de tu ahorro', -s.netSaved, colors.saving),
      if (s.pendingCents > 0) ('Por pagar', -s.pendingCents, colors.fixed),
    ];

    return Card.filled(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Libre para gastar',
              style: theme.textTheme.labelLarge?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                formatMoney(free),
                style: theme.textTheme.displaySmall?.copyWith(
                  color: free < 0 ? colors.expense : scheme.onSurface,
                  fontWeight: FontWeight.w600,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ),
            Text(
              'Desde el ${formatDayMonthShort(s.period.startDate, today)} · '
              'próximo cobro ≈ ${formatDayMonthShort(s.nextPayday, today)}',
              style: muted,
            ),
            const SizedBox(height: 16),
            if (spent == null)
              Text(
                'Aún no hay nada con qué contar en este periodo.',
                style: muted,
              )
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
                    ? 'Llevas gastado más de lo que tienes '
                          '(${formatPercent(spent)})'
                    : 'Llevas gastado el ${formatPercent(spent)} de lo que '
                          'tienes',
                style: muted,
              ),
            ],
            const SizedBox(height: 12),
            for (final (label, cents, color) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(child: Text(label)),
                    Text(
                      formatMoney(cents, signed: true),
                      style: TextStyle(
                        color: color,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
            if (carryText(carry) case final text?) ...[
              const SizedBox(height: 8),
              Text(
                text,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              key: paydayButtonKey,
              onPressed: () => unawaited(showPaydaySheet(context)),
              icon: const Icon(Icons.payments_rounded),
              label: const Text('Me pagaron'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pagos de fijos de mañana al día antes del próximo cobro estimado. El más
/// próximo de cada fijo tiene "Ya lo pagué".
class _PendingList extends StatelessWidget {
  const _PendingList({required this.summary, required this.today});

  final PeriodSummary summary;
  final DateTime today;

  Future<void> _payEarly(BuildContext context, UpcomingPayment p) async {
    final state = AppScope.read(context);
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
    final pending = summary.pending;
    if (pending.isEmpty) {
      return _Muted(
        summary.nextPayday.isAfter(addDays(today, 1))
            ? 'Nada por pagar antes del '
                  '${formatDayMonthShort(summary.nextPayday, today)}.'
            : 'Nada por pagar por ahora.',
      );
    }
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = context.appColors;
    final seen = <int>{};
    return Column(
      children: [
        for (final p in pending)
          _pendingRow(
            context,
            p,
            first: seen.add(p.recurring.id!),
            state: state,
            theme: theme,
            colors: colors,
          ),
      ],
    );
  }

  Widget _pendingRow(
    BuildContext context,
    UpcomingPayment p, {
    required bool first,
    required AppState state,
    required ThemeData theme,
    required AppColors colors,
  }) {
    final r = p.recurring;
    final saving = r.kind == TxnKind.saving;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          CategoryAvatar(category: state.categoryById(r.categoryId), size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(
                  saving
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
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                formatMoney(-r.amountCents, signed: true),
                style: TextStyle(
                  color: colors.kind(r.kind),
                  fontFeatures: kTabularFigures,
                ),
              ),
              if (first)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => unawaited(_payEarly(context, p)),
                  child: Text(saving ? 'Ya lo aparté' : 'Ya lo pagué'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

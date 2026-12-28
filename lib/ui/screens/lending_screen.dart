import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/periods.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/lendings.dart';
import '../sheets/lending_editor.dart';
import '../theme.dart';
import '../widgets/charts.dart';
import '../widgets/glass.dart';

Future<void> openLending(BuildContext context, int lendingId) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LendingScreen(lendingId: lendingId),
      ),
    );

/// La banda "Me deben" de Dinero (CLAUDE.md §5af): quién le debe y cuánto
/// falta.
class LendingsBand extends StatelessWidget {
  const LendingsBand({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final open = state.openLendings;
    final settled = [
      for (final l in state.lendingStatuses)
        if (l.settled) l,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (open.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              settled.isEmpty
                  ? 'Si le prestas a alguien, anótalo aquí: no cuenta como '
                        'gasto y ves cuánto falta que te pague.'
                  : 'Nadie te debe.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        for (final l in open) _LendingTile(status: l),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => unawaited(showLendingEditor(context)),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Anotar un préstamo'),
            ),
          ),
        ),
        if (settled.isNotEmpty)
          ExpansionTile(
            title: Text('Ya te pagaron (${settled.length})'),
            children: [for (final l in settled) _LendingTile(status: l)],
          ),
      ],
    );
  }
}

class _LendingTile extends StatelessWidget {
  const _LendingTile({required this.status});

  final LendingStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = AppScope.of(context).today;
    final due = status.lending.dueDate;
    final late = status.overdueOn(today);
    return ListTile(
      leading: const Icon(Icons.person_outline_rounded),
      title: Text(
        status.lending.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: status.settled || due == null
          ? null
          : Text(
              '${late ? 'Debió pagarte' : 'Quedó de pagarte'} '
              '${due == today ? 'hoy' : 'el ${formatDayMonthShort(due, today)}'}',
              style: late ? TextStyle(color: context.appColors.expense) : null,
            ),
      trailing: Text(
        formatMoneyShort(status.owedCents),
        style: theme.textTheme.titleMedium?.copyWith(
          fontFeatures: kTabularFigures,
        ),
      ),
      onTap: () => unawaited(openLending(context, status.lending.id!)),
    );
  }
}

/// Lo que le debe alguien: cuánto falta, "Me pagó", "Le presté más" y su
/// historial.
class LendingScreen extends StatelessWidget {
  const LendingScreen({super.key, required this.lendingId});

  final int lendingId;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final status = state.lendingById(lendingId);
    if (status == null) {
      return GlassScaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Esto ya no existe.')),
      );
    }
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final today = state.today;
    final l = status.lending;
    final due = l.dueDate;
    final late = status.overdueOn(today);
    final ratio = status.paidRatio;

    void add(LendingMoveKind kind) =>
        unawaited(showLendingMoveSheet(context, status: status, kind: kind));

    return GlassScaffold(
      appBar: AppBar(
        title: Text(l.name),
        actions: [
          IconButton(
            tooltip: 'Editar',
            onPressed: () => unawaited(_edit(context, l)),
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
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  status.settled ? 'Ya no te debe' : 'Te debe',
                  style: theme.textTheme.labelLarge?.copyWith(color: muted),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    formatMoneyShort(status.owedCents),
                    key: const ValueKey('lending-owed'),
                    style: theme.textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ),
                if (due != null && !status.settled)
                  Text(
                    '${late ? 'Debió pagarte' : 'Quedó de pagarte'} '
                    '${due == today ? 'hoy' : 'el ${formatDateLong(due, today)}'}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: late ? context.appColors.expense : muted,
                    ),
                  ),
                if (ratio != null && status.paidCents > 0) ...[
                  const SizedBox(height: 12),
                  RoundedProgress(
                    value: ratio,
                    color: context.appColors.income,
                    height: 12,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Te ha pagado ${formatMoneyShort(status.paidCents)} de '
                    '${formatMoneyShort(status.lentCents)}',
                    style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                  ),
                ],
                if (l.note case final note?)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(note, style: theme.textTheme.bodyMedium),
                  ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    if (!status.settled) ...[
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: () => add(LendingMoveKind.collect),
                          icon: const Icon(Icons.south_west_rounded),
                          label: const Text('Me pagó'),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => add(LendingMoveKind.lend),
                        child: const Text('Le presté más'),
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
          for (final m in status.moves) _MoveTile(move: m, status: status),
          if (l.openingCents > 0)
            ListTile(
              leading: const Icon(Icons.flag_outlined),
              title: const Text('Ya te debía'),
              subtitle: Text(relativeDayLabel(l.openingDate, today)),
              trailing: Text(
                formatMoneyShort(l.openingCents),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontFeatures: kTabularFigures,
                ),
              ),
            ),
          if (!status.settled) ...[
            const SizedBox(height: 16),
            Center(
              child: TextButton(
                onPressed: () => unawaited(_forgive(context, state, status)),
                child: const Text('Ya no me va a pagar'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _edit(BuildContext context, Lending l) async {
    final nav = Navigator.of(context);
    final deleted = await showLendingEditor(context, lending: l);
    if (deleted) nav.pop();
  }

  Future<void> _forgive(
    BuildContext context,
    AppState state,
    LendingStatus status,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Ya no te va a pagar ${status.lending.name}?'),
        content: Text(
          'Los ${formatMoneyShort(status.owedCents)} que faltan dejan de '
          'contar en «Me deben». Nada más cambia: ese dinero ya no estaba en '
          'lo libre para gastar.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Darlo por perdido'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await state.forgiveLending(status);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('${status.lending.name} ya no te debe')),
      );
  }
}

class _MoveTile extends StatelessWidget {
  const _MoveTile({required this.move, required this.status});

  final LendingMove move;
  final LendingStatus status;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final note = move.note?.trim() ?? '';
    final account = state.accountById(move.accountId)?.name;
    return ListTile(
      leading: Icon(switch (move.kind) {
        LendingMoveKind.lend => Icons.north_east_rounded,
        LendingMoveKind.collect => Icons.south_west_rounded,
        LendingMoveKind.forgive => Icons.block_rounded,
      }, color: theme.colorScheme.onSurfaceVariant),
      title: Text(note.isEmpty ? move.kind.label : note),
      subtitle: Text(
        [
          relativeDayLabel(move.date, state.today),
          if (note.isNotEmpty) move.kind.label,
          ?account,
        ].join(' · '),
      ),
      trailing: Text(
        formatMoneyShort(move.amountCents.abs()),
        style: theme.textTheme.titleMedium?.copyWith(
          color: move.kind == LendingMoveKind.collect
              ? context.appColors.income
              : null,
          fontFeatures: kTabularFigures,
        ),
      ),
      onTap: () =>
          unawaited(showLendingMoveSheet(context, status: status, move: move)),
    );
  }
}

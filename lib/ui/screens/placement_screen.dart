import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/periods.dart' show formatDayMonthShort;
import '../../core/quincena.dart';
import '../../data/models.dart';
import '../../state/app_state.dart';
import '../../state/placement.dart';
import '../sheets/account_editor.dart';
import '../sheets/transfer_sheet.dart';
import '../theme.dart';
import '../widgets/account_widgets.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/glass.dart';
import '../widgets/set_aside_tile.dart';
import 'pay_sources_screen.dart';

Future<void> openPlacement(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const PlacementScreen()));

/// Separa tu dinero (CLAUDE.md §5ai): de los pagos de la quincena, cuánto se
/// queda donde le pagan, cuánto pasar a otra cuenta y cuánto en efectivo.
/// Cada pago se palomea, igual que en Fijos.
class PlacementScreen extends StatelessWidget {
  const PlacementScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return GlassScaffold(
      appBar: AppBar(title: const Text('Separa tu dinero')),
      body: state.hasAccounts
          ? _Places(placement: state.placementOf(state.quincena))
          : EmptyState(
              icon: Icons.account_balance_wallet_outlined,
              title: '¿Dónde guardas tu dinero?',
              message:
                  'Agrega la cuenta donde te pagan y luego tu efectivo o tu '
                  'otra cuenta. Después marcas de dónde sale cada pago y aquí '
                  'ves cuánto dejar en cada lugar.',
              action: FilledButton.tonalIcon(
                onPressed: () => unawaited(
                  showAccountEditor(context, type: AccountType.debit),
                ),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Agregar cuenta'),
              ),
            ),
    );
  }
}

class _Places extends StatelessWidget {
  const _Places({required this.placement});

  final Placement placement;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final p = placement;
    final toCard = p.groups.any(
      (g) => g.items.any((i) => i.fixed != null && i.card != null),
    );
    // Todo sale de un solo lugar: quizá aún no lo ha marcado.
    final single = p.groups.where((g) => !g.onlySavings).length < 2;

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        const _QuincenaSwitcher(),
        if (p.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 24, 32, 8),
            child: Text(
              'Nada que separar en esta quincena.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
          )
        else ...[
          _Total(placement: p),
          for (final g in p.groups) _PlaceCard(group: g, quincena: p.quincena),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!p.isEmpty && single)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '¿Algo lo pagas en efectivo o con otra cuenta? Márcalo '
                    'una vez y aquí se reparte solo.',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              FilledButton.tonalIcon(
                key: const ValueKey('open-sources'),
                onPressed: () => unawaited(openPaySources(context)),
                icon: const Icon(Icons.tune_rounded),
                label: const Text('Elegir de dónde sale cada pago'),
              ),
              const SizedBox(height: 16),
              Text(
                [
                  'De cada fijo va su parte de la quincena (de uno mensual, la '
                      'mitad); los estados de cuenta y los abonos, completos '
                      'en la quincena en que se pagan.',
                  if (toCard)
                    'Lo que se carga a tu tarjeta de crédito se guarda en la '
                        'cuenta con la que la pagas.',
                  'Marcar algo no lo registra como gasto.',
                ].join(' '),
                style: muted,
              ),
              if (state.homeAccount == null) ...[
                const SizedBox(height: 8),
                Text(
                  'Agrega en Dinero la cuenta donde te pagan para saber qué se '
                  'queda ahí.',
                  style: muted,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// ‹ Quincena del 31 oct ›, la misma de Fijos.
class _QuincenaSwitcher extends StatelessWidget {
  const _QuincenaSwitcher();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: 'Quincena anterior',
          onPressed: () => state.shiftQuincena(-1),
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Flexible(
          child: Text(
            state.quincena.title(state.today),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        IconButton(
          tooltip: 'Quincena siguiente',
          onPressed: () => state.shiftQuincena(1),
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}

/// Cuánto falta separar.
class _Total extends StatelessWidget {
  const _Total({required this.placement});

  final Placement placement;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final muted = theme.colorScheme.onSurfaceVariant;
    final p = placement;
    final done = p.pending == 0;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            done ? 'Ya separaste todo' : 'Te falta separar',
            style: theme.textTheme.labelLarge?.copyWith(color: muted),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              formatMoneyShort(done ? p.total : p.pending),
              key: const ValueKey('placement-total'),
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w600,
                fontFeatures: kTabularFigures,
              ),
            ),
          ),
          const SizedBox(height: 10),
          RoundedProgress(
            value: p.total == 0 ? 1 : p.separated / p.total,
            color: colors.saving,
          ),
          if (!done && p.separated > 0) ...[
            const SizedBox(height: 6),
            Text(
              'Llevas ${formatMoneyShort(p.separated)} de '
              '${formatMoneyShort(p.total)}',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ],
        ],
      ),
    );
  }
}

/// Un lugar: cuánto va ahí, qué hacer con ese dinero y para qué pagos es.
class _PlaceCard extends StatelessWidget {
  const _PlaceCard({required this.group, required this.quincena});

  final PlaceGroup group;
  final Quincena quincena;

  /// De dónde se toma lo que hay que pasar aquí; `null` si no hay que
  /// moverlo o si pasarlo contaría como ahorro.
  Account? _transferFrom(AppState state) {
    final to = group.account;
    final home = state.homeAccount;
    if (to == null || home == null || group.home) return null;
    return to.type.isSaving || home.type.isSaving ? null : home;
  }

  String _hint(AppState state) {
    final to = group.account;
    final home = state.homeAccount;
    if (group.onlySavings) return 'Se aparta solo en su fecha';
    if (to == null) return 'Elige de dónde sale';
    if (group.home) return 'Déjalo aquí';
    if (home == null) return 'Sepáralo aquí';
    return to.type == AccountType.cash
        ? 'Retíralo de ${home.name}'
        : 'Pásalo de ${home.name}';
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = context.appColors;
    final g = group;
    final account = g.account;
    final name = account?.name ?? (g.onlySavings ? 'Ahorro' : 'Sin cuenta');
    final from = _transferFrom(state);

    void mark() => unawaited(state.markSeparated(g.items, quincena));

    // Registra el retiro o el traspaso y, si se guardó, palomea lo de aquí.
    Future<void> transfer() async {
      final saved = await showTransferSheet(
        context,
        from: from,
        to: account,
        cents: g.pending,
      );
      if (saved) await state.markSeparated(g.items, quincena);
    }

    return GlassCard(
      key: ValueKey('place-${account?.id ?? 'none'}'),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                AccountAvatar(
                  type:
                      account?.type ??
                      (g.onlySavings ? AccountType.savings : AccountType.debit),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: theme.textTheme.titleMedium,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        g.done ? 'Listo' : _hint(state),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  formatMoneyShort(g.total),
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: g.done ? colors.saving : null,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          for (final i in g.items)
            SetAsideTile(
              name: i.name,
              detail: placedDetail(i, state.today),
              cents: i.done ? i.amount : i.pending,
              done: i.done,
              onToggle: i.canMark
                  ? () => unawaited(state.toggleSeparated(i, quincena))
                  : null,
              onLongPress: i.fixed == null
                  ? null
                  : () => unawaited(_editAmount(context, state, i)),
            ),
          if (!g.done)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: from == null ? mark : () => unawaited(transfer()),
                  icon: Icon(
                    from == null
                        ? Icons.done_all_rounded
                        : Icons.swap_horiz_rounded,
                  ),
                  label: Text(
                    from == null
                        ? 'Ya lo separé'
                        : account!.type == AccountType.cash
                        ? 'Ya lo retiré'
                        : 'Ya lo pasé',
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _editAmount(
    BuildContext context,
    AppState state,
    PlacedItem i,
  ) async {
    final item = i.fixed!;
    final cents = await askSetAsideAmount(context, item);
    if (cents == null) return;
    await state.setSetAside(item, quincena, cents > 0, cents: cents);
  }
}

/// Qué es y cuándo se paga: "Se cobra el sáb 31 oct · con BBVA Azul", "Paga
/// antes del 3 nov", "Abono 3 de 52 · vie 14 dic".
String placedDetail(PlacedItem i, DateTime today) {
  if (i.fixed case final item?) {
    return [
      fixedDueText(item.recurring, i.due, today),
      if (i.card case final card?) 'con ${card.name}',
    ].join(' · ');
  }
  if (i.plan case final ps?) {
    final when = relativeDayLabel(i.due, today).toLowerCase();
    final monthly = ps.plan.isMonthly;
    if (i.count > 1) return '${i.count} abonos · el primero: $when';
    return '${monthly ? 'Mensualidad' : 'Abono'} ${ps.paid + 1} de '
        '${ps.total} · $when';
  }
  final day = formatDayMonthShort(i.due, today);
  return [
    i.due.isBefore(today) ? 'Venció el $day' : 'Paga antes del $day',
    if (i.share == 0)
      'ya lo tienes apartado'
    else if (i.already > 0)
      'ya tenías ${formatMoneyShort(i.already)} apartados',
  ].join(' · ');
}

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/recurrence.dart';
import '../../data/models.dart';
import '../../state/stats.dart';
import '../sheets/recurring_editor.dart';
import '../theme.dart';
import '../widgets/category_avatar.dart';
import '../widgets/common.dart';
import 'debts_view.dart';

/// Pestaña Fijos, con dos secciones: Fijos y Deudas. Avisa qué sección se ve
/// para que el botón + cree lo que corresponde.
class RecurringScreen extends StatefulWidget {
  const RecurringScreen({super.key, this.onSectionChanged});

  /// 0 = Fijos, 1 = Deudas.
  final ValueChanged<int>? onSectionChanged;

  @override
  State<RecurringScreen> createState() => RecurringScreenState();
}

class RecurringScreenState extends State<RecurringScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  int _last = 0;

  /// Muestra la sección indicada (0 = Fijos, 1 = Deudas), p. ej. desde Inicio.
  void showSection(int section) => _tabs.index = section;

  @override
  void initState() {
    super.initState();
    _tabs.addListener(() {
      if (_tabs.index != _last) {
        _last = _tabs.index;
        widget.onSectionChanged?.call(_last);
      }
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // TabBar aparte, no en `AppBar.bottom`: fuera de un Scaffold el
        // AppBar no recibe altura acotada y su `bottom` no se puede medir.
        AppBar(title: const Text('Fijos')),
        TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'Fijos'),
            Tab(text: 'Deudas'),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: const [_FixedList(), DebtsView()],
          ),
        ),
      ],
    );
  }
}

/// Fijos: totales mensuales equivalentes y lista de ingresos y gastos fijos
/// con su frecuencia, próximo pago y monto. Los pausados se ven atenuados.
class _FixedList extends StatelessWidget {
  const _FixedList();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final today = state.today;
    final all = state.recurring;

    /// Los que siguen corriendo, por próximo pago; al final pausados y
    /// terminados, por nombre.
    List<({Recurring r, DateTime? next})> sortedOf(TxnKind kind) {
      final list = [
        for (final r in all)
          if (r.kind == kind) (r: r, next: nextPayment(r, today)),
      ];
      list.sort((a, b) {
        final an = a.next;
        final bn = b.next;
        if ((an == null) != (bn == null)) return an == null ? 1 : -1;
        if (an != null && bn != null) {
          final c = an.compareTo(bn);
          if (c != 0) return c;
        }
        return a.r.name.toLowerCase().compareTo(b.r.name.toLowerCase());
      });
      return list;
    }

    final incomes = sortedOf(TxnKind.income);
    final expenses = sortedOf(TxnKind.expense);

    if (all.isEmpty) {
      return EmptyState(
        icon: Icons.event_repeat_rounded,
        title: 'Aún no tienes fijos',
        message:
            'Agrega lo que se repite con el mismo monto: sueldo, renta, '
            'teléfono, suscripciones. La app los registra sola cada vez que '
            'toca, aunque no la abras ese día.',
        action: FilledButton.tonalIcon(
          onPressed: () => showRecurringEditor(context),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Agregar fijo'),
        ),
      );
    }
    return ListView(
      // Espacio para que el botón + no tape el último.
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        _FixedSummary(totals: fixedMonthlyTotals(all, today)),
        if (incomes.isNotEmpty) ...[
          const _GroupHeader('Ingresos fijos'),
          for (final e in incomes) _RecurringTile(recurring: e.r, next: e.next),
        ],
        if (expenses.isNotEmpty) ...[
          const _GroupHeader('Gastos fijos'),
          for (final e in expenses)
            _RecurringTile(recurring: e.r, next: e.next),
        ],
      ],
    );
  }
}

class _FixedSummary extends StatelessWidget {
  const _FixedSummary({required this.totals});

  final KindTotals totals;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final left = totals.income - totals.expense;
    final muted = theme.colorScheme.onSurfaceVariant;
    return Card.filled(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Cada mes (equivalente)',
              style: theme.textTheme.labelLarge?.copyWith(color: muted),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: AmountStat(
                    label: 'Ingresos fijos',
                    cents: totals.income,
                    color: colors.income,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: AmountStat(
                    label: 'Gastos fijos',
                    cents: totals.expense,
                    color: colors.expense,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: AmountStat(
                    label: 'Para variables',
                    cents: left,
                    color: left < 0
                        ? colors.expense
                        : theme.colorScheme.onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              left >= 0
                  ? 'Lo que te queda cada mes para súper, salidas y demás '
                        'gastos variables.'
                  : 'Tus gastos fijos son mayores que tus ingresos fijos.',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _RecurringTile extends StatelessWidget {
  const _RecurringTile({required this.recurring, required this.next});

  final Recurring recurring;

  /// Próximo pago (ver [nextPayment]); `null` si está en pausa o terminó.
  final DateTime? next;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = context.appColors;
    final r = recurring;
    final next = this.next;
    final status = !r.active
        ? 'En pausa'
        : next == null
        ? 'Ya terminó'
        : 'Próximo: ${relativeDayLabel(next, state.today).toLowerCase()}';

    final tile = ListTile(
      onTap: () => showRecurringEditor(context, recurring: r),
      leading: CategoryAvatar(category: state.categoryById(r.categoryId)),
      title: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      // Un renglón cada uno, para que el próximo pago siempre se vea.
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            describeFrequency(r.frequency, r.day, r.startDate, short: true),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(status, maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ),
      isThreeLine: true,
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            formatMoney(r.amountCents),
            style: theme.textTheme.titleMedium?.copyWith(
              color: colors.kind(r.kind),
              fontFeatures: kTabularFigures,
            ),
          ),
          if (r.frequency != Frequency.monthly)
            Text(
              '≈ ${formatMoney(r.monthlyCents, withCents: false)}/mes',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
    return next == null ? Opacity(opacity: 0.5, child: tile) : tile;
  }
}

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
import 'quincena_view.dart';

/// Pestaña Fijos, con tres secciones: Fijos, Quincena y Deudas. Avisa qué
/// sección se ve para que el botón + cree lo que corresponde.
class RecurringScreen extends StatefulWidget {
  const RecurringScreen({super.key, this.onSectionChanged});

  static const fixedSection = 0;
  static const quincenaSection = 1;
  static const debtsSection = 2;

  /// Una de [fixedSection], [quincenaSection] o [debtsSection].
  final ValueChanged<int>? onSectionChanged;

  @override
  State<RecurringScreen> createState() => RecurringScreenState();
}

class RecurringScreenState extends State<RecurringScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);
  int _last = 0;

  /// Muestra la sección indicada (p. ej. desde Inicio).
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
            Tab(text: 'Quincena'),
            Tab(text: 'Deudas'),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: const [_FixedList(), QuincenaView(), DebtsView()],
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
    final savings = sortedOf(TxnKind.saving);

    if (all.isEmpty) {
      return EmptyState(
        icon: Icons.event_repeat_rounded,
        title: 'Aún no tienes fijos',
        message:
            'Agrega lo que se repite con el mismo monto: sueldo, renta, '
            'teléfono, suscripciones o tu ahorro de cada quincena. La app '
            'los registra sola cada vez que toca, aunque no la abras ese día.',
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
        if (savings.isNotEmpty) ...[
          const _GroupHeader('Apartados fijos'),
          for (final e in savings) _RecurringTile(recurring: e.r, next: e.next),
        ],
      ],
    );
  }
}

class _FixedSummary extends StatelessWidget {
  const _FixedSummary({required this.totals});

  final FlowTotals totals;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final left = totals.income - totals.expense - totals.saving;
    final muted = theme.colorScheme.onSurfaceVariant;
    final stats = [
      AmountStat(
        label: 'Ingresos fijos',
        cents: totals.income,
        color: colors.income,
      ),
      AmountStat(
        label: 'Gastos fijos',
        cents: totals.expense,
        color: colors.expense,
      ),
      if (totals.saving > 0)
        AmountStat(
          label: 'Apartados fijos',
          cents: totals.saving,
          color: colors.saving,
        ),
      AmountStat(
        label: 'Para variables',
        cents: left,
        color: left < 0 ? colors.expense : theme.colorScheme.onSurface,
      ),
    ];
    // Tres datos caben en un renglón; con apartados van de dos en dos.
    final rows = stats.length == 4
        ? [stats.sublist(0, 2), stats.sublist(2)]
        : [stats];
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
            for (final row in rows) ...[
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (i, s) in row.indexed) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(child: s),
                  ],
                ],
              ),
            ],
            const SizedBox(height: 8),
            Text(
              left >= 0
                  ? totals.saving > 0
                        ? 'Lo que te queda cada mes, ya con tu ahorro aparte, '
                              'para súper, salidas y demás gastos variables.'
                        : 'Lo que te queda cada mes para súper, salidas y '
                              'demás gastos variables.'
                  : 'Lo fijo (gastos y apartados) es mayor que tus ingresos '
                        'fijos.',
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

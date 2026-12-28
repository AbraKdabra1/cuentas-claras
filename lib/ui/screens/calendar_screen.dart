import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/periods.dart';
import '../../state/calendar.dart';
import '../sheets/payday_sheet.dart';
import '../sheets/plan_sheet.dart';
import '../sheets/recurring_editor.dart';
import '../theme.dart';
import '../widgets/glass.dart';
import '../widgets/payment_row.dart';
import 'card_screen.dart';
import 'lending_screen.dart';

/// Hasta cuántos meses adelante se puede ver.
const int kCalendarMonthsAhead = 12;

Future<void> openCalendar(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const CalendarScreen()));

/// Calendario de pagos (CLAUDE.md §5ae): qué se cobra cada día y cuánto
/// quedaría hasta el siguiente cobro. Tocar un día lo explica abajo.
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  late DateTime _day = AppScope.read(context).today;
  late DateTime _month = DateTime.utc(_day.year, _day.month);

  void _shift(int delta, DateTime today) => setState(() {
    _month = DateTime.utc(_month.year, _month.month + delta);
    // El día elegido es siempre uno del mes que se ve.
    _day = _month.year == today.year && _month.month == today.month
        ? today
        : _month;
  });

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final today = state.today;
    final calendar = state.calendarFor(_month);
    final ahead = monthIndex(_month) - monthIndex(today);
    final out = calendar.outInMonth(_month.year, _month.month);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;

    return GlassScaffold(
      appBar: AppBar(title: const Text('Calendario de pagos')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          _Outlook(calendar: calendar),
          GlassCard(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Mes anterior',
                      onPressed: ahead > 0 ? () => _shift(-1, today) : null,
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    Expanded(
                      child: Text(
                        formatMonthYear(_month.year, _month.month),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Mes siguiente',
                      onPressed: ahead < kCalendarMonthsAhead
                          ? () => _shift(1, today)
                          : null,
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                ),
                Text(
                  out == 0
                      ? 'Nada por pagar este mes'
                      : 'Por pagar: ${formatMoneyShort(out)}',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
                const SizedBox(height: 8),
                _MonthGrid(
                  month: _month,
                  selected: _day,
                  calendar: calendar,
                  onSelected: (d) => setState(() => _day = d),
                ),
              ],
            ),
          ),
          _DayDetail(day: _day, calendar: calendar),
        ],
      ),
    );
  }
}

/// La respuesta: con cuánto llega al próximo cobro.
class _Outlook extends StatelessWidget {
  const _Outlook({required this.calendar});

  final PaymentCalendar calendar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final cents = calendar.atPayday;
    final next = calendar.nextPayday;
    if (cents == null || next == null) {
      return GlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Registra tu último cobro',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text('Así verás cuánto te quedaría cada día.', style: muted),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => unawaited(showPaydaySheet(context)),
                child: const Text('Me pagaron'),
              ),
            ),
          ],
        ),
      );
    }
    final red = context.appColors.expense;
    final short = cents < 0;
    final dip = short ? null : calendar.firstShortDay;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            short
                ? 'Antes de tu próximo cobro te faltarían'
                : 'Llegas a tu próximo cobro con',
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              formatMoneyShort(cents.abs()),
              key: const ValueKey('calendar-at-payday'),
              style: theme.textTheme.displaySmall?.copyWith(
                color: short ? red : null,
                fontWeight: FontWeight.w600,
                fontFeatures: kTabularFigures,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Si no gastas en nada más · próximo cobro ≈\u00A0'
            '${formatDayMonthShort(next, calendar.today)}',
            style: muted,
          ),
          if (dip != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Ojo: el ${formatDayMonthShort(dip, calendar.today)} te '
                'faltarían ${formatMoneyShort(-calendar.leftOn(dip)!)}.',
                style: muted?.copyWith(color: red),
              ),
            ),
        ],
      ),
    );
  }
}

/// La cuadrícula del mes. Empieza el mismo día de la semana que el selector de
/// fecha (domingo en México). Las semanas que ya pasaron no salen.
class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.month,
    required this.selected,
    required this.calendar,
    required this.onSelected,
  });

  final DateTime month;
  final DateTime selected;
  final PaymentCalendar calendar;
  final ValueChanged<DateTime> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = MaterialLocalizations.of(context);
    final firstWeekday = l10n.firstDayOfWeekIndex;
    final days = daysInMonth(month.year, month.month);
    // `weekday % 7`: 0 = domingo, como `narrowWeekdays`.
    final blanks = (month.weekday % 7 - firstWeekday + 7) % 7;
    final weeks = (blanks + days + 6) ~/ 7;
    final today = calendar.today;
    final current = month.year == today.year && month.month == today.month;
    final firstWeek = current ? (blanks + today.day - 1) ~/ 7 : 0;
    return Column(
      children: [
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: ExcludeSemantics(
                  child: Text(
                    l10n.narrowWeekdays[(firstWeekday + i) % 7],
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var w = firstWeek; w < weeks; w++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: switch (w * 7 + i - blanks + 1) {
                      final n when n < 1 || n > days => const SizedBox(),
                      final n => _DayCell(
                        day: DateTime.utc(month.year, month.month, n),
                        calendar: calendar,
                        selected: selected.day == n,
                        onTap: onSelected,
                      ),
                    },
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.calendar,
    required this.selected,
    required this.onTap,
  });

  final DateTime day;
  final PaymentCalendar calendar;
  final bool selected;
  final ValueChanged<DateTime> onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = context.appColors;
    final today = calendar.today;
    final past = day.isBefore(today);
    final items = calendar.itemsOn(day);
    final out = calendar.outOn(day);
    final left = calendar.leftOn(day);
    final short = left != null && left < 0;
    final payday = items.any((i) => i.kind == CalendarKind.payday);
    final income = items.any((i) => i.kind == CalendarKind.income);
    final lent = items.any((i) => i.kind == CalendarKind.lendingDue);
    final card = items.any(
      (i) => i.kind == CalendarKind.cardDue || i.kind == CalendarKind.cardCut,
    );

    final label = [
      formatDateLong(day, today),
      if (payday) 'próximo cobro',
      if (out > 0) 'se paga ${formatMoneyShort(out)}',
      if (card) 'tarjeta',
      if (lent) 'quedaron de pagarte',
      if (left != null)
        short
            ? 'te faltarían ${formatMoneyShort(-left)}'
            : 'te quedarían ${formatMoneyShort(left)}',
    ].join(', ');

    return Padding(
      padding: const EdgeInsets.all(2),
      child: Semantics(
        button: !past,
        selected: selected,
        label: label,
        excludeSemantics: true,
        child: Material(
          key: ValueKey('day-${toYmd(day)}'),
          color: payday
              ? colors.income.withValues(alpha: 0.18)
              : selected
              ? scheme.primary.withValues(alpha: 0.12)
              : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: selected
                ? BorderSide(color: scheme.primary, width: 1.5)
                : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: past ? null : () => onTap(day),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
              child: Column(
                children: [
                  Text(
                    '${day.day}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: past
                          ? scheme.onSurfaceVariant.withValues(alpha: 0.45)
                          : short
                          ? colors.expense
                          : day == today
                          ? scheme.primary
                          : null,
                      fontWeight: day == today ? FontWeight.w700 : null,
                    ),
                  ),
                  // Alto fijo (con la letra del teléfono) para que las
                  // semanas queden parejas.
                  SizedBox(
                    height: MediaQuery.textScalerOf(context).scale(14),
                    child: out == 0
                        ? null
                        : FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              formatMoneyCompact(out),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: short
                                    ? colors.expense
                                    : scheme.onSurfaceVariant,
                                letterSpacing: 0,
                              ),
                            ),
                          ),
                  ),
                  SizedBox(
                    height: 8,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (income || lent) _Dot(colors.income),
                        if (card) _Dot(colors.fixed),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color);

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 6,
    height: 6,
    margin: const EdgeInsets.symmetric(horizontal: 1),
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// El día elegido: cuánto quedaría y qué pasa.
class _DayDetail extends StatelessWidget {
  const _DayDetail({required this.day, required this.calendar});

  final DateTime day;
  final PaymentCalendar calendar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final left = calendar.leftOn(day);
    final items = calendar.itemsOn(day);
    final isToday = day == calendar.today;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            relativeDayLabel(day, calendar.today),
            style: theme.textTheme.titleMedium,
          ),
          if (left != null)
            Text(
              left < 0
                  ? 'Te ${isToday ? 'faltan' : 'faltarían'} '
                        '${formatMoneyShort(-left)}'
                  : 'Te ${isToday ? 'quedan' : 'quedarían'} '
                        '${formatMoneyShort(left)}',
              key: const ValueKey('calendar-left'),
              style: theme.textTheme.bodyLarge?.copyWith(
                color: left < 0 ? context.appColors.expense : null,
              ),
            ),
          const SizedBox(height: 8),
          if (items.isEmpty)
            Text(
              isToday
                  ? 'Lo de hoy ya se registró.'
                  : 'Nada por pagar este día.',
              style: theme.textTheme.bodyMedium?.copyWith(color: muted),
            ),
          for (final i in items) _row(context, i),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, CalendarItem i) {
    final colors = context.appColors;
    final cents = i.cents;
    final amount = cents == null ? null : formatMoneyShort(cents);
    final payment = i.payment;
    void openCard() => unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => CardScreen(debtId: i.cardId!)),
      ),
    );
    return switch (i.kind) {
      CalendarKind.fixed => PaymentRow(
        icon: i.first
            ? Icons.radio_button_unchecked_rounded
            : Icons.event_outlined,
        iconLabel: i.first ? 'Marcar como pagado' : null,
        name: i.name,
        when: i.first ? 'Toca si ya lo pagaste' : 'Se registra solo',
        amount: amount,
        onTap: () => unawaited(
          i.first
              ? confirmPayEarly(context, payment!)
              : showRecurringEditor(context, recurring: payment!.recurring),
        ),
      ),
      CalendarKind.installment => PaymentRow(
        icon: Icons.shopping_bag_outlined,
        name: i.name,
        when: 'Se registra solo',
        amount: amount,
        onTap: () => unawaited(
          showPlanSheet(context, planId: i.installment!.schedule.plan.id!),
        ),
      ),
      CalendarKind.income => PaymentRow(
        icon: Icons.south_west_rounded,
        name: i.name,
        when: 'Entra solo',
        amount: amount,
        color: colors.income,
        onTap: () => unawaited(
          showRecurringEditor(context, recurring: payment!.recurring),
        ),
      ),
      CalendarKind.payday => PaymentRow(
        icon: Icons.payments_rounded,
        name: i.name,
        when: payment == null
            ? 'Fecha estimada; monto del último'
            : 'Tu día habitual de cobro',
        amount: amount,
        color: colors.income,
      ),
      CalendarKind.cardDue => PaymentRow(
        icon: Icons.credit_card_rounded,
        name: i.dueDate == null
            ? 'Límite para pagar ${i.name}'
            : '${i.name}: venció el '
                  '${formatDayMonthShort(i.dueDate!, calendar.today)}',
        when: 'Esas compras ya se contaron',
        amount: amount,
        onTap: openCard,
      ),
      CalendarKind.cardCut => PaymentRow(
        icon: Icons.content_cut_rounded,
        name: 'Corta ${i.name}',
        when: 'Lo que compres después entra al siguiente corte',
        onTap: openCard,
      ),
      CalendarKind.lendingDue => PaymentRow(
        icon: Icons.person_outline_rounded,
        name: '${i.name} quedó de pagarte',
        when: 'No se suma hasta que te pague',
        amount: amount,
        onTap: () => unawaited(openLending(context, i.lendingId!)),
      ),
    };
  }
}

/// Avisos de quincena y de pagos (CLAUDE.md §5e). Funciones puras: qué
/// avisar, cuándo y con qué texto. Programarlos le toca a `ReminderScheduler`.
library;

import '../core/dates.dart';
import '../core/money.dart';
import '../core/quincena.dart';
import '../core/recurrence.dart';
import '../data/models.dart';
import 'quincena_plan.dart';
import 'stats.dart';

/// Hora del aviso del día de quincena.
const int kQuincenaReminderHour = 9;

/// Hora del aviso del día antes de un cobro.
const int kPaymentReminderHour = 19;

/// Se programan los avisos de estos días en adelante.
const int kReminderHorizonDays = 35;

/// Lo que abre la app al tocar el aviso.
const String kQuincenaPayload = 'quincena';

class Reminder {
  const Reminder({
    required this.id,
    required this.when,
    required this.title,
    required this.body,
    this.payload = kQuincenaPayload,
  });

  final int id;

  /// Fecha y hora locales.
  final DateTime when;
  final String title;
  final String body;
  final String payload;

  @override
  bool operator ==(Object other) =>
      other is Reminder &&
      other.id == id &&
      other.when == when &&
      other.title == title &&
      other.body == body &&
      other.payload == payload;

  @override
  int get hashCode => Object.hash(id, when, title, body, payload);

  @override
  String toString() => 'Reminder($id, $when, $title | $body)';
}

/// "Renta", "Renta y Canva", "Renta, Canva y 3 más".
String _names(List<String> names) => switch (names.length) {
  0 => '',
  1 => names[0],
  2 => '${names[0]} y ${names[1]}',
  _ => '${names[0]}, ${names[1]} y ${names.length - 2} más',
};

/// "Renta $8,500 y Canva $150" (todos).
String _joinAll(List<String> parts) => parts.length == 1
    ? parts[0]
    : '${parts.sublist(0, parts.length - 1).join(', ')} y ${parts.last}';

/// Avisos a programar desde `now` (hora local) hasta [kReminderHorizonDays]
/// días después. Los que ya pasaron no se incluyen.
List<Reminder> buildReminders({
  required DateTime now,
  required Iterable<Recurring> recurring,
  required QuincenaPlan Function(Quincena q) planFor,
  required int payDay,
  bool quincena = true,
  bool payments = true,
}) {
  final today = dateOnly(now);
  final until = addDays(today, kReminderHorizonDays);
  final out = <Reminder>[];
  var id = 1;

  DateTime at(DateTime day, int hour) =>
      DateTime(day.year, day.month, day.day, hour);

  if (quincena) {
    for (
      var q = Quincena.of(today, payDay: payDay);
      !q.start.isAfter(until);
      q = q.next
    ) {
      final when = at(q.start, kQuincenaReminderHour);
      if (!when.isAfter(now)) continue;
      final plan = planFor(q);
      final pending = [
        for (final i in plan.items)
          if (!i.done) i,
      ];
      if (pending.isEmpty) continue;
      final cents = pending.fold(0, (sum, i) => sum + i.share);
      final variables = plan.income > 0 && plan.forVariables > 0
          ? ' Para variables te quedan ${formatMoneyShort(plan.forVariables)}.'
          : '';
      out.add(
        Reminder(
          id: id++,
          when: when,
          title: 'Llegó tu quincena',
          body:
              'Aparta ${formatMoneyShort(cents)} para tus fijos: '
              '${_names([for (final i in pending) i.recurring.name])}.'
              '$variables',
        ),
      );
    }
  }

  if (payments) {
    final byDate = <DateTime, List<Recurring>>{};
    for (final p in upcomingPayments(recurring, addDays(today, 1), until)) {
      final r = p.recurring;
      if (r.kind != TxnKind.expense || r.frequency == Frequency.weekly) {
        continue;
      }
      (byDate[p.date] ??= []).add(r);
    }
    for (final MapEntry(key: date, value: list) in byDate.entries) {
      final when = at(addDays(date, -1), kPaymentReminderHour);
      if (!when.isAfter(now)) continue;
      final plan = planFor(Quincena.of(date, payDay: payDay));
      PaymentProgress? progressOf(Recurring r) {
        for (final i in plan.items) {
          final p = i.progress;
          if (i.recurring.id == r.id && p != null && p.due == date) return p;
        }
        return null;
      }

      final progress = [for (final r in list) progressOf(r)];
      final tracked = progress.whereType<PaymentProgress>();
      final missing = tracked.fold(
        0,
        (sum, p) => sum + (p.target > p.saved ? p.target - p.saved : 0),
      );
      final String title;
      final String body;
      if (list.length == 1) {
        final r = list.single;
        final p = progress.single;
        title = 'Mañana se cobra ${r.name}: ${formatMoneyShort(r.amountCents)}';
        body = p == null
            ? 'Se registrará solo en la app.'
            : p.saved >= p.target
            ? 'Ya juntaste lo de este pago.'
            : p.saved == 0
            ? 'Aún no apartas nada para este pago.'
            : 'Llevas ${formatMoneyShort(p.saved)} apartados; te faltan '
                  '${formatMoneyShort(missing)}.';
      } else {
        final total = list.fold(0, (sum, r) => sum + r.amountCents);
        title =
            'Mañana se cobran ${list.length} pagos: '
            '${formatMoneyShort(total)}';
        final all = _joinAll([
          for (final r in list) '${r.name} ${formatMoneyShort(r.amountCents)}',
        ]);
        body = missing > 0
            ? '$all. Te faltan ${formatMoneyShort(missing)} por juntar.'
            : tracked.isEmpty
            ? '$all.'
            : '$all. Ya juntaste todo.';
      }
      out.add(Reminder(id: id++, when: when, title: title, body: body));
    }
  }

  out.sort((a, b) => a.when.compareTo(b.when));
  return out;
}

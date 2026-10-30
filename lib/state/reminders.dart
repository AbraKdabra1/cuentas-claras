/// Avisos de cobro y de pagos (CLAUDE.md §5e y §5f). Funciones puras: qué
/// avisar, cuándo y con qué texto. Programarlos le toca a `ReminderScheduler`.
library;

import '../core/dates.dart';
import '../core/money.dart';
import '../core/recurrence.dart';
import '../data/models.dart';
import 'stats.dart';

/// Hora del aviso "¿Ya te pagaron?".
const int kPaydayReminderHour = 9;

/// Hora del aviso del día antes de un cobro.
const int kPaymentReminderHour = 19;

/// Se programan los avisos de estos días en adelante.
const int kReminderHorizonDays = 35;

/// Lo que abre la app al tocar el aviso: Inicio.
const String kHomePayload = 'inicio';

class Reminder {
  const Reminder({
    required this.id,
    required this.when,
    required this.title,
    required this.body,
    this.payload = kHomePayload,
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

/// "Renta $8,500 y Canva $150" (todos).
String _joinAll(List<String> parts) => parts.length == 1
    ? parts[0]
    : '${parts.sublist(0, parts.length - 1).join(', ')} y ${parts.last}';

/// Avisos a programar desde `now` (hora local) hasta [kReminderHorizonDays]
/// días después. Los que ya pasaron no se incluyen. `payday` es la fecha
/// habitual del próximo cobro (`null` = sin aviso de cobro).
List<Reminder> buildReminders({
  required DateTime now,
  required Iterable<Recurring> recurring,
  DateTime? payday,
  bool payments = true,
}) {
  final today = dateOnly(now);
  final until = addDays(today, kReminderHorizonDays);
  final out = <Reminder>[];
  var id = 1;

  DateTime at(DateTime day, int hour) =>
      DateTime(day.year, day.month, day.day, hour);

  if (payday != null && !payday.isAfter(until)) {
    final when = at(payday, kPaydayReminderHour);
    if (when.isAfter(now)) {
      out.add(
        Reminder(
          id: id++,
          when: when,
          title: '¿Ya te pagaron?',
          body:
              'Registra tu cobro en la app con "Me pagaron" para ver cuánto '
              'tienes libre hasta el siguiente.',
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
      final String title;
      final String body;
      if (list.length == 1) {
        final r = list.single;
        title = 'Mañana se cobra ${r.name}: ${formatMoneyShort(r.amountCents)}';
        body = 'Se registrará solo en la app.';
      } else {
        final total = list.fold(0, (sum, r) => sum + r.amountCents);
        title =
            'Mañana se cobran ${list.length} pagos: '
            '${formatMoneyShort(total)}';
        body =
            '${_joinAll([for (final r in list) '${r.name} ${formatMoneyShort(r.amountCents)}'])}.';
      }
      out.add(Reminder(id: id++, when: when, title: title, body: body));
    }
  }

  out.sort((a, b) => a.when.compareTo(b.when));
  return out;
}

/// Avisos de cobro, de pagos y de la tarjeta (CLAUDE.md §5e, §5f y §5h).
/// Funciones puras: qué
/// avisar, cuándo y con qué texto. Programarlos le toca a `ReminderScheduler`.
library;

import '../core/dates.dart';
import '../core/money.dart';
import '../core/recurrence.dart';
import '../data/models.dart';
import 'card_stats.dart';
import 'plans.dart';
import 'stats.dart';

/// Hora del aviso "¿Ya te pagaron?".
const int kPaydayReminderHour = 9;

/// Hora del aviso del día antes de un cobro.
const int kPaymentReminderHour = 19;

/// Se programan los avisos de estos días en adelante.
const int kReminderHorizonDays = 35;

/// Lo que abre la app al tocar el aviso: Inicio.
const String kHomePayload = 'inicio';

/// Hora de los avisos de la tarjeta (§5h).
const int kCardReminderHour = 9;

/// Días antes de la fecha límite del aviso "Paga $X de tu tarjeta".
const int kCardDueReminderDays = 3;

/// Los avisos de una tarjeta abren su pantalla.
String cardPayload(int debtId) => 'tarjeta:$debtId';

/// La tarjeta que abre un aviso, o `null` si no es de tarjeta.
int? cardIdFromPayload(String payload) => payload.startsWith('tarjeta:')
    ? int.tryParse(payload.substring('tarjeta:'.length))
    : null;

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
/// habitual del próximo cobro (`null` = sin aviso de cobro); `cards`, las
/// tarjetas configuradas con avisos (vacío = sin avisos de tarjeta).
List<Reminder> buildReminders({
  required DateTime now,
  required Iterable<Recurring> recurring,
  DateTime? payday,
  bool payments = true,
  Iterable<CardStatus> cards = const [],
  Iterable<Installment> installments = const [],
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
    final byDate = <DateTime, List<({String name, int cents})>>{};
    for (final p in upcomingPayments(recurring, addDays(today, 1), until)) {
      final r = p.recurring;
      if (r.kind != TxnKind.expense || r.frequency == Frequency.weekly) {
        continue;
      }
      (byDate[p.date] ??= []).add((name: r.name, cents: r.amountCents));
    }
    // Abonos de tienda (§5p); las mensualidades se pagan con la tarjeta.
    for (final i in installments) {
      if (!i.schedule.plan.isStore) continue;
      if (i.date.isBefore(addDays(today, 1)) || i.date.isAfter(until)) {
        continue;
      }
      (byDate[i.date] ??= []).add((
        name: 'abono de ${i.schedule.plan.name}',
        cents: i.cents,
      ));
    }
    final dates = byDate.keys.toList()..sort();
    for (final date in dates) {
      final list = byDate[date]!;
      final when = at(addDays(date, -1), kPaymentReminderHour);
      if (!when.isAfter(now)) continue;
      final String title;
      final String body;
      if (list.length == 1) {
        final r = list.single;
        title = 'Mañana se cobra ${r.name}: ${formatMoneyShort(r.cents)}';
        body = 'Se registrará solo en la app.';
      } else {
        final total = list.fold(0, (sum, r) => sum + r.cents);
        title =
            'Mañana se cobran ${list.length} pagos: '
            '${formatMoneyShort(total)}';
        body =
            '${_joinAll([for (final r in list) '${r.name} ${formatMoneyShort(r.cents)}'])}.';
      }
      out.add(Reminder(id: id++, when: when, title: title, body: body));
    }
  }

  for (final card in cards) {
    final name = card.card.name;
    final payload = cardPayload(card.card.id!);
    void add(DateTime day, String title, String body) {
      final when = at(day, kCardReminderHour);
      if (!when.isAfter(now) || day.isAfter(until)) return;
      out.add(
        Reminder(
          id: id++,
          when: when,
          title: title,
          body: body,
          payload: payload,
        ),
      );
    }

    final open = card.open;
    if (open != null) {
      add(
        open.cutDate,
        'Hoy corta tu tarjeta $name',
        'Revisa tu estado de cuenta y captura el pago para no generar '
            'intereses.',
      );
    }
    final st = card.statement;
    // Solo si sigue pendiente: un ciclo pagado (o en $0.00) no avisa.
    if (st != null && card.paymentDue) {
      final amount = formatMoneyShort(st.pending);
      final due = '${st.dueDate.day} ${_monthShort(st.dueDate)}';
      add(
        addDays(st.dueDate, -kCardDueReminderDays),
        'Paga $amount de tu tarjeta antes del $due',
        '$name · si ya pagaste, regístralo en la app.',
      );
      add(
        st.dueDate,
        'Hoy es el límite de tu tarjeta: $amount',
        '$name · paga hoy para no generar intereses.',
      );
    }
  }

  out.sort((a, b) => a.when.compareTo(b.when));
  return out;
}

String _monthShort(DateTime d) => kMonthShort[d.month - 1];

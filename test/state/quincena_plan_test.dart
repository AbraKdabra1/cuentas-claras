import 'package:cuentas_claras/core/quincena.dart';
import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/quincena_plan.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int day) => DateTime.utc(y, m, day);

final today = d(2026, 10, 19);

Recurring rec(
  int id,
  String name,
  int cents,
  Frequency f,
  DateTime start, {
  TxnKind kind = TxnKind.expense,
  bool active = true,
}) => Recurring(
  id: id,
  name: name,
  kind: kind,
  categoryId: 1,
  amountCents: cents,
  frequency: f,
  day: start.day,
  startDate: start,
  active: active,
  generatedUntil: today,
);

final sueldo = rec(
  1,
  'Sueldo',
  1500000,
  Frequency.biweekly,
  d(2026, 1, 15),
  kind: TxnKind.income,
);
final renta = rec(2, 'Renta', 850000, Frequency.monthly, d(2026, 1, 1));
final canva = rec(3, 'Canva', 15000, Frequency.monthly, d(2026, 1, 3));
final seguro = rec(4, 'Seguro', 600000, Frequency.annual, d(2026, 3, 5));
final ahorro = rec(
  5,
  'Ahorro',
  200000,
  Frequency.biweekly,
  d(2026, 10, 15),
  kind: TxnKind.saving,
);
final futuro = rec(6, 'Gimnasio', 50000, Frequency.monthly, d(2026, 12, 1));
final pausado = rec(
  7,
  'Pausado',
  10000,
  Frequency.monthly,
  d(2026, 1, 10),
  active: false,
);
final all = [sueldo, renta, canva, seguro, ahorro, futuro, pausado];

SetAside mark(Recurring r, String key, [int? cents]) => SetAside(
  recurringId: r.id!,
  quincena: key,
  amountCents: cents ?? perQuincena(r.amountCents, r.frequency),
  createdAt: DateTime(2026),
);

Txn txn(DateTime date, int cents, TxnKind kind, {int? recurringId}) => Txn(
  date: date,
  kind: kind,
  nature: recurringId == null ? Nature.variable : Nature.fixed,
  categoryId: 1,
  amountCents: cents,
  recurringId: recurringId,
  createdAt: DateTime(2026),
);

QuincenaPlan plan(
  Quincena q, {
  List<SetAside> marks = const [],
  List<Txn> txns = const [],
}) =>
    quincenaPlan(q, recurring: all, txns: txns, setAsides: marks, today: today);

QuincenaItem item(QuincenaPlan p, Recurring r) =>
    p.items.firstWhere((i) => i.recurring.id == r.id);

void main() {
  test('las quincenas salen del sueldo quincenal de mayor monto', () {
    expect(quincenaPayDay(all), (payDay: 15, source: sueldo));
    final chico = rec(
      8,
      'Comisiones',
      100000,
      Frequency.biweekly,
      d(2026, 1, 4),
      kind: TxnKind.income,
    );
    expect(quincenaPayDay([chico]).payDay, 4);
    expect(quincenaPayDay([chico, sueldo]).payDay, 15);
    expect(quincenaPayDay([renta]), (payDay: 15, source: null));
  });

  test('qué fijos entran y cuánto toca de cada uno', () {
    final p = plan(Quincena.of(today));
    expect(p.items.map((i) => (i.recurring.name, i.share, i.due)), [
      ('Renta', 425000, d(2026, 11, 1)),
      ('Canva', 7500, d(2026, 11, 3)),
      ('Seguro', 25000, d(2027, 3, 5)),
      ('Ahorro', 200000, d(2026, 10, 15)), // apartados al final
    ]);
    expect(p.needed, 657500);
    expect(p.pendingCount, 4);

    // Gimnasio empieza el 1 dic: entra en las dos quincenas antes del pago.
    final next = plan(Quincena.of(today).next);
    expect(item(next, futuro).due, d(2026, 12, 1));
    expect(item(plan(next.quincena.next), futuro).share, 25000);
  });

  test('lo que llevas para el pago de un mensual', () {
    final q = Quincena.of(today);
    // Palomeó Canva el 15 oct: en la del 31 lleva la mitad.
    final marks = [mark(canva, q.key)];
    final now = item(plan(q, marks: marks), canva);
    expect(now.done, isTrue);
    expect(now.progress!.saved, 7500);

    final next = item(plan(q.next, marks: marks), canva);
    expect(next.done, isFalse);
    expect(next.progress, (
      due: d(2026, 11, 3),
      saved: 7500,
      target: 15000,
      catchUp: null,
      quincenasLeft: 1,
    ));

    // Lo apartado para el pago del 3 oct no cuenta para el del 3 nov.
    final old = [mark(canva, '2026-09-2'), ...marks];
    expect(item(plan(q.next, marks: old), canva).progress!.saved, 7500);
    expect(
      item(plan(q.previous, marks: old), canva).progress!.due,
      d(2026, 10, 3),
    );
  });

  test('si empezó tarde, sugiere cuánto apartar para llegar', () {
    // Seguro de $6,000 el 5 mar sin nada apartado: 10 quincenas.
    final p = item(plan(Quincena.of(today)), seguro).progress!;
    expect(p.saved, 0);
    expect(p.quincenasLeft, 10);
    expect(p.catchUp, 60000);

    // Renta del 1 nov sin la primera mitad: en la del 31 toca completa.
    final q = Quincena.of(today).next;
    expect(item(plan(q), renta).progress!.catchUp, 850000);

    // Con la primera mitad palomeada, alcanza con la parte normal.
    final ok = plan(q, marks: [mark(renta, Quincena.of(today).key)]);
    expect(item(ok, renta).progress!.catchUp, isNull);

    // Un pago que ya pasó no pide nada.
    expect(
      item(plan(Quincena.of(today).previous), renta).progress!.catchUp,
      isNull,
    );
  });

  test('los quincenales y semanales no llevan avance', () {
    expect(item(plan(Quincena.of(today)), ahorro).progress, isNull);
  });

  test('entra, para variables y lo gastado fuera de los fijos', () {
    final q = Quincena.of(today);
    final txns = [
      txn(d(2026, 10, 15), 1500000, TxnKind.income, recurringId: 1),
      txn(d(2026, 10, 17), 45000, TxnKind.expense),
      txn(d(2026, 10, 18), 15000, TxnKind.expense, recurringId: 3),
      txn(d(2026, 10, 31), 99999, TxnKind.expense), // otra quincena
    ];
    final p = plan(q, txns: txns, marks: [mark(renta, q.key)]);
    expect(p.income, 1500000);
    expect(p.setAside, 425000);
    expect(p.forVariables, 1500000 - 657500);
    expect(p.spentOutsideFixed, 45000);
    expect(p.left, 1500000 - 657500 - 45000);

    // Quincena futura: cuenta el sueldo que falta registrar.
    expect(plan(q.next).income, 1500000);
  });
}

import 'dart:convert';

import 'package:cuentas_claras/core/recurrence.dart';
import 'package:cuentas_claras/data/backup.dart';
import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/state/subscriptions.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

final _today = d(2026, 10, 19);

Recurring _sub(
  String name,
  int cents, {
  int? id,
  Frequency frequency = Frequency.monthly,
  DateTime? start,
  DateTime? end,
  bool active = true,
  bool subscription = true,
  int category = 1,
}) {
  final from = start ?? d(2026, 10, 25);
  return Recurring(
    id: id,
    name: name,
    kind: TxnKind.expense,
    categoryId: category,
    amountCents: cents,
    frequency: frequency,
    day: from.day,
    startDate: from,
    endDate: end,
    active: active,
    subscription: subscription,
  );
}

Txn _charge(int recurringId, DateTime date, int cents) => Txn(
  date: date,
  kind: TxnKind.expense,
  nature: Nature.fixed,
  categoryId: 1,
  amountCents: cents,
  recurringId: recurringId,
  createdAt: date,
);

/// Fase 38 (CLAUDE.md §5ah). Hoy es lunes 19 de octubre de 2026.
void main() {
  test('suman al mes y al año según su frecuencia; las pausadas y terminadas, '
      'aparte', () {
    final s = subscriptionSummary(
      [
        _sub('Netflix', 24900, id: 1),
        _sub('Dominio', 90000, id: 2, frequency: Frequency.annual),
        _sub('Gimnasio', 40000, id: 3),
        _sub('Renta', 800000, id: 4, subscription: false),
        _sub('Spotify', 13900, id: 5, active: false),
        _sub(
          'HBO',
          14900,
          id: 6,
          start: d(2026, 1, 5),
          end: d(2026, 9, 5),
        ).copyWith(generatedUntil: () => _today),
      ],
      const [],
      _today,
    );
    expect(s.active.map((r) => r.name), ['Gimnasio', 'Netflix', 'Dominio']);
    expect(s.stopped.map((r) => r.name), ['HBO', 'Spotify']);
    expect(s.monthlyCents, 24900 + 7500 + 40000);
    expect(s.yearlyCents, 24900 * 12 + 90000 + 40000 * 12);
    expect(s.raisedCents, 0);
  });

  test('subió: desde qué cobro, y si aún no se cobra con el precio nuevo', () {
    final r = _sub('Netflix', 24900, id: 1);
    final old = [
      _charge(1, d(2026, 7, 25), 21900),
      _charge(1, d(2026, 8, 25), 21900),
    ];
    final next = priceChange(r, old, _today)!;
    expect(next, (beforeCents: 21900, diffCents: 3000, since: null));
    expect(
      priceChangeText(next, _today),
      r'Sube $30 en el próximo cobro (antes $219)',
    );
    final now = priceChange(r, [
      ...old,
      _charge(1, d(2026, 9, 25), 24900),
      _charge(1, d(2026, 10, 1), 24900),
      _charge(2, d(2026, 10, 2), 100),
    ], _today)!;
    expect(now.since, d(2026, 9, 25));
    expect(
      priceChangeText(now, _today),
      r'Subió $30 en septiembre (antes $219)',
    );
    expect(
      priceChangeText((
        beforeCents: 30000,
        diffCents: -5100,
        since: d(2025, 12, 25),
      ), _today),
      r'Bajó $51 en diciembre 2025 (antes $300)',
    );
  });

  test('sin cambio: mismo precio, centavos o cobros muy viejos', () {
    final r = _sub('Netflix', 24900, id: 1);
    expect(priceChange(r, const [], _today), isNull);
    expect(priceChange(r, [_charge(1, d(2026, 9, 25), 24870)], _today), isNull);
    expect(priceChange(r, [_charge(1, d(2025, 8, 25), 10000)], _today), isNull);
    // El cobro pasado de una anual sí se alcanza.
    expect(
      priceChange(r, [_charge(1, d(2025, 10, 10), 10000)], _today)!.diffCents,
      14900,
    );
  });

  test('cuánto subieron en el último año, al mes', () {
    final s = subscriptionSummary(
      [
        _sub('Netflix', 24900, id: 1),
        _sub('Dominio', 120000, id: 2, frequency: Frequency.annual),
      ],
      [
        _charge(1, d(2026, 1, 25), 19900),
        _charge(1, d(2026, 5, 25), 21900),
        _charge(2, d(2025, 11, 1), 90000),
      ],
      _today,
    );
    expect(s.raisedCents, 5000 + 2500);
  });

  test('cuánto es al año', () {
    expect(yearlyEquivalent(100, Frequency.weekly), 5200);
    expect(yearlyEquivalent(100, Frequency.biweekly), 2400);
    expect(yearlyEquivalent(100, Frequency.bimonthly), 600);
    expect(yearlyEquivalent(100, Frequency.quarterly), 400);
    expect(yearlyEquivalent(100, Frequency.semiannual), 200);
    expect(
      priceEditedText(_sub('Netflix', 21900), _sub('Netflix', 24900)),
      r'Netflix subió $30: $360 más al año',
    );
    expect(
      priceEditedText(_sub('Netflix', 24900), _sub('Netflix', 21900)),
      r'Netflix bajó $30: $360 menos al año',
    );
  });

  group('con sus datos', () {
    late AppState s;
    setUp(() async => s = await openTestState());
    tearDown(() => s.repo.close());

    Future<Recurring> netflix() async {
      await s.saveRecurring(
        _sub(
          'Netflix',
          21900,
          start: d(2026, 8, 21),
          category: categoryId(s, 'Streaming'),
        ),
      );
      return s.recurring.single;
    }

    test('el aviso de un día antes dice cuánto subió, solo en su primer '
        'cobro con el precio nuevo', () async {
      final r = await netflix();
      String bodies() => s.pendingReminders
          .where((x) => x.title.contains('Netflix'))
          .map((x) => x.body)
          .join('|');
      expect(bodies(), isNot(contains('Subió')));
      await s.saveRecurring(r.copyWith(amountCents: 24900));
      expect(
        bodies(),
        startsWith(r'Subió $30 desde el último cobro. Se registrará solo'),
      );
      expect('Subió'.allMatches(bodies()), hasLength(1));
      // Otro pago el mismo día: van en un solo aviso.
      await s.saveRecurring(
        _sub('Luz', 50000, start: d(2026, 10, 21), subscription: false),
      );
      expect(
        s.pendingReminders.map((x) => x.body),
        contains(r'Luz $500 y Netflix $249 (subió $30).'),
      );
    });

    test(
      'pregunta por el precio solo en su último cobro y si cambió',
      () async {
        final r = await netflix();
        final charges = [...s.txns]..sort((a, b) => a.date.compareTo(b.date));
        expect(charges, hasLength(2));
        expect(s.priceToConfirm(charges.last, 24900)!.id, r.id);
        expect(s.priceToConfirm(charges.last, 21900), isNull);
        expect(s.priceToConfirm(charges.first, 24900), isNull);
        await s.saveRecurring(r.copyWith(subscription: false));
        expect(s.priceToConfirm(charges.last, 24900), isNull);
      },
    );

    test('un fijo creado desde la captura se marca por su categoría', () async {
      for (final (name, marked) in [('Streaming', true), ('Renta', false)]) {
        await s.createRecurringFromTxn(
          Txn(
            date: _today,
            kind: TxnKind.expense,
            nature: Nature.fixed,
            categoryId: categoryId(s, name),
            amountCents: 10000,
            createdAt: _today,
          ),
          frequency: Frequency.monthly,
          name: name,
        );
        expect(
          s.recurring.firstWhere((r) => r.name == name).subscription,
          marked,
        );
      }
    });

    test('respaldo: ida y vuelta, y uno de la v15 se marca solo', () async {
      final r = await netflix();
      await s.saveRecurring(r.copyWith(subscription: false));
      final bytes = await Backup.toJsonBytes(s.repo);
      final other = await openTestState();
      await other.restoreBackup(bytes);
      expect(other.recurring.single.subscription, isFalse);

      final old = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
      old['db_version'] = 15;
      ((old['recurring']! as List).single as Map).remove('subscription');
      await other.restoreBackup(utf8.encode(jsonEncode(old)));
      expect(other.recurring.single.subscription, isTrue);
      await other.repo.close();
    });
  });
}

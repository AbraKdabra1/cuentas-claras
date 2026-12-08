import 'package:cuentas_claras/data/repository.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/state/home_widget_data.dart';
import 'package:cuentas_claras/state/reminders.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_platform.dart';
import '../support/test_state.dart';

void main() {
  test('sin periodo y sin cifras', () {
    final today = d(2026, 10, 19);
    expect(
      homeWidgetData(null, today),
      const HomeWidgetData(
        title: 'Registra tu último cobro',
        subtitle: 'Abre la app y toca "Me pagaron"',
      ),
    );
    final hidden = homeWidgetData(null, today, showAmounts: false);
    expect(hidden.title, 'Cuentas Claras');
    expect(hidden.percent, isNull);
    expect(hidden.toMap(), {
      'title': 'Cuentas Claras',
      'subtitle': 'Toca + Gasto para registrar uno',
      'percent': -1,
      'level': 'none',
    });
  });

  group('con la app', () {
    late FakeHomeWidget widget;
    late AppState s;

    setUp(() async {
      widget = FakeHomeWidget();
      s = await openTestState(homeWidget: widget);
    });
    tearDown(() => s.repo.close());

    Future<void> spend(int cents) => s.saveTxn(
      txn(s, date: d(2026, 10, 19), cents: cents, category: 'Restaurantes'),
    );

    test(r'lo de $: cuánto queda, libre y el próximo cobro', () async {
      expect(widget.shown?.title, 'Registra tu último cobro');

      await s.registerPayday(cents: 1000000, date: d(2026, 10, 15));
      await spend(250000);
      expect(
        widget.shown,
        const HomeWidgetData(
          title: 'Te queda el 75 %',
          subtitle: r'Libre: $7,500 · cobro ≈ 30 oct',
          percent: 75,
          level: WidgetLevel.ok,
        ),
      );

      await spend(600000);
      expect(widget.shown!.title, 'Te queda el 15 %');
      expect(widget.shown!.level, WidgetLevel.low);

      await spend(200000);
      expect(
        widget.shown,
        const HomeWidgetData(
          title: r'Te pasaste por $500',
          subtitle: 'Próximo cobro ≈ 30 oct',
          percent: 0,
          level: WidgetLevel.over,
        ),
      );
    });

    test('solo se actualiza si cambió lo que muestra', () async {
      final before = widget.updates.length;
      await s.reload();
      await s.setSavingsGoal(30);
      expect(widget.updates, hasLength(before));
    });

    test('sin cifras, aunque haya periodo', () async {
      await s.registerPayday(cents: 1000000, date: d(2026, 10, 15));
      await s.setWidgetShowAmounts(false);
      expect(s.settings[SettingKeys.widgetAmounts], '0');
      expect(widget.shown!.title, 'Cuentas Claras');
      expect(widget.shown!.percent, isNull);
      await s.setWidgetShowAmounts(true);
      expect(widget.shown!.title, startsWith('Te queda'));
    });

    test('"+ Gasto" del widget abre la captura', () {
      s.openFromReminder(kCapturePayload);
      expect(s.captureJump.value, isTrue);
    });
  });
}

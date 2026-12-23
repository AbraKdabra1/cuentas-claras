import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/ui/sheets/txn_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_platform.dart';
import '../support/harness.dart';

void main() {
  testWidgets('Ajustes: cifras en el widget', (tester) async {
    final widget = FakeHomeWidget();
    final state = await pumpApp(tester, homeWidget: widget);
    await openSettingsPage(tester, 'Seguridad y widget');
    final sw = find.byKey(const ValueKey('widget-amounts'));
    expect(find.text('Mostrar cifras en el widget'), findsOneWidget);

    await tapAndSettle(tester, sw);
    expect(state.widgetShowAmounts, isFalse);
    expect(widget.shown!.title, 'Cuentas Claras');
  });

  testWidgets('"+ Gasto" del widget con la app abierta abre la captura', (
    tester,
  ) async {
    final widget = FakeHomeWidget();
    final state = await pumpApp(tester, homeWidget: widget);
    // Lo que hace main.dart con el canal del widget.
    widget.onAction(state.openFromReminder);
    widget.handler!('gasto');
    await tester.pumpAndSettle();
    expect(find.byType(TxnEditorSheet), findsOneWidget);
    expect(captureKind(tester), TxnKind.expense);
  });
}

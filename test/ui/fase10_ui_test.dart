import 'package:cuentas_claras/ui/screens/settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';

Finder inSettings(String text) => textIn(SettingsScreen, text);

void main() {
  testWidgets('Ajustes: avisos y respaldo automático', (tester) async {
    final state = await pumpApp(tester);
    await openTab(tester, 'Ajustes');
    // Arriba están el recordatorio diario y su hora (§5r).
    await scrollDown(tester, inSettings('¿Ya te pagaron?'), 100);
    await tester.pumpAndSettle();
    expect(inSettings('¿Ya te pagaron?'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SettingsScreen),
        matching: find.text('Un día antes de cada pago', skipOffstage: false),
      ),
      findsOneWidget,
    );

    await tapAndSettle(tester, inSettings('¿Ya te pagaron?'));
    expect(state.remindPayday, isFalse);
    // Al encenderlo pide el permiso; sin permiso, explica qué hacer.
    await tapAndSettle(tester, inSettings('¿Ya te pagaron?'));
    expect(state.remindPayday, isTrue);
    expect(
      find.text(
        'Activa las notificaciones de Cuentas Claras en los ajustes del '
        'teléfono.',
      ),
      findsOneWidget,
    );

    await scrollDown(tester, inSettings('Respaldo automático semanal'), 300);
    expect(
      inSettings(
        'En Descargas/Cuentas Claras (se queda en el teléfono). Aún no se '
        'guarda ninguno.',
      ),
      findsOneWidget,
    );
    await tapAndSettle(tester, inSettings('Respaldo automático semanal'));
    expect(state.autoBackupEnabled, isFalse);
    expect(inSettings('Apagado.'), findsOneWidget);
  });
}

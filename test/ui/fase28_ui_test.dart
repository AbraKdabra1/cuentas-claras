import 'package:cuentas_claras/ui/screens/settings_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_files.dart';
import '../support/harness.dart';
import '../support/test_state.dart';

/// Fase 28 (CLAUDE.md §5y): respaldo fuera del teléfono.
void main() {
  testWidgets('Enviar respaldo comparte el archivo completo y se puede '
      'restaurar', (tester) async {
    final share = useFakeShare();
    final files = useFakeFiles();
    final state = await pumpApp(
      tester,
      seed: (s) => s.saveTxn(
        txn(
          s,
          date: s.today,
          cents: 4500,
          category: 'Mascotas',
          note: 'Croquetas',
        ),
      ),
    );
    await openSettingsPage(tester, 'Respaldo');
    await tapAndSettle(
      tester,
      textIn(SettingsScreen, 'Enviar respaldo fuera del teléfono'),
    );
    final sent = share.sent.single;
    expect(sent.fileName, 'CuentasClaras-respaldo-2026-10-19.json');
    expect(sent.mimeType, 'application/json');
    await tapAndSettle(tester, find.text('Sí, ya quedó'));
    expect(find.text('Respaldo anotado: hoy'), findsOneWidget);
    expect(textIn(SettingsScreen, 'Último respaldo: hoy'), findsOneWidget);

    // Lo enviado es un respaldo de verdad.
    await tester.runAsync(() => state.deleteTxn(state.txns.single));
    await tester.pumpAndSettle();
    files.toOpen = sent.bytes;
    await tapAndSettle(tester, textIn(SettingsScreen, 'Restaurar respaldo'));
    await tapAndSettle(tester, find.text('Elegir respaldo'));
    expect(state.txns.single.note, 'Croquetas');
  });

  testWidgets('si "Compartir" falla lo dice y no anota nada', (tester) async {
    useFakeShare().error = PlatformException(code: 'share', message: 'sin app');
    final state = await pumpApp(tester);
    await openSettingsPage(tester, 'Respaldo');
    await tapAndSettle(
      tester,
      textIn(SettingsScreen, 'Enviar respaldo fuera del teléfono'),
    );
    expect(
      find.textContaining('No se pudo enviar el respaldo'),
      findsOneWidget,
    );
    expect(find.text('¿Ya quedó fuera del teléfono?'), findsNothing);
    expect(state.lastBackup, isNull);
  });
}

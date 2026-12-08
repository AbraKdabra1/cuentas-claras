import 'dart:async';
import 'dart:math';

import 'package:cuentas_claras/data/pc_server.dart';
import 'package:cuentas_claras/ui/screens/pc_screen.dart';
import 'package:cuentas_claras/ui/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/harness.dart';

/// Servidor que no abre ningún puerto.
class FakePcServer extends PcServer {
  FakePcServer()
    : super(
        dashboard: (_) => '',
        download: (_, _) async => null,
        random: Random(3),
      );

  bool stopped = false;

  @override
  int? get port => stopped ? null : kPcPort;

  @override
  Future<void> stop() async => stopped = true;
}

void main() {
  testWidgets('Ver en la PC: dirección, código, cambiar código y terminar', (
    tester,
  ) async {
    final server = FakePcServer();
    await pumpApp(tester);
    await openTab(tester, 'Ajustes');

    final nav = Navigator.of(tester.element(find.byType(SettingsScreen)));
    unawaited(
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => PcScreen(
            start: (_) async => (
              server: server,
              addresses: const ['192.168.1.20', '10.0.0.5'],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('http://192.168.1.20:8765'), findsOneWidget);
    expect(find.text('o http://10.0.0.5:8765'), findsOneWidget);
    final code = server.code;
    expect(
      find.text('${code.substring(0, 3)} ${code.substring(3)}'),
      findsOneWidget,
    );
    expect(find.text('Esperando a tu PC…'), findsOneWidget);

    await tapAndSettle(tester, find.byKey(const ValueKey('pc-new-code')));
    expect(server.code, isNot(code));
    expect(
      find.text('${server.code.substring(0, 3)} ${server.code.substring(3)}'),
      findsOneWidget,
    );

    await tapAndSettle(tester, find.text('Terminar'));
    expect(find.byType(PcScreen), findsNothing);
    expect(server.stopped, isTrue);
  });

  testWidgets('sin Wi-Fi lo dice', (tester) async {
    await pumpApp(tester);
    await openTab(tester, 'Ajustes');
    final nav = Navigator.of(tester.element(find.byType(SettingsScreen)));
    unawaited(
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => PcScreen(
            start: (_) async => (server: FakePcServer(), addresses: const <String>[]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Conecta tu teléfono a una red Wi-Fi: la misma que usa tu PC.',
      ),
      findsOneWidget,
    );
  });
}

import 'package:cuentas_claras/ui/screens/summary_screen.dart';
import 'package:cuentas_claras/ui/widgets/charts.dart';
import 'package:cuentas_claras/ui/widgets/glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../state/fase14_state_test.dart' show seedTwoMonths;
import '../support/harness.dart';

/// Un widget suelto en una pantalla; `reduceMotion` simula "reducir
/// animaciones" del teléfono.
Widget host(Widget child, {bool reduceMotion = false}) => MaterialApp(
  builder: (context, app) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
    child: app!,
  ),
  home: Scaffold(
    body: Padding(padding: const EdgeInsets.all(16), child: child),
  ),
);

/// Qué fracción del ancho de la barra ocupa el relleno.
double fillRatio(WidgetTester tester) {
  final track = tester.getSize(find.byType(RoundedProgress)).width;
  final fill = tester.getSize(
    find
        .descendant(
          of: find.byKey(const ValueKey('progress-fill')),
          matching: find.byType(DecoratedBox),
        )
        .first,
  );
  return fill.width / track;
}

void main() {
  group('barras animadas (§5l)', () {
    testWidgets('se llenan desde 0 con una curva suave', (tester) async {
      await tester.pumpWidget(
        host(const RoundedProgress(value: 0.5, color: Colors.teal)),
      );
      expect(fillRatio(tester), 0);
      await tester.pump(kFillDuration ~/ 3);
      final mid = fillRatio(tester);
      expect(mid, greaterThan(0.1));
      expect(mid, lessThan(0.5));
      await tester.pumpAndSettle();
      expect(fillRatio(tester), closeTo(0.5, 0.001));
    });

    testWidgets('al cambiar el valor se deslizan del actual al nuevo', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(const RoundedProgress(value: 0.5, color: Colors.teal)),
      );
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        host(const RoundedProgress(value: 0.8, color: Colors.teal)),
      );
      await tester.pump(kFillDuration ~/ 3);
      final mid = fillRatio(tester);
      expect(mid, greaterThan(0.5));
      expect(mid, lessThan(0.8));
      await tester.pumpAndSettle();
      expect(fillRatio(tester), closeTo(0.8, 0.001));
    });

    testWidgets('fuera de rango se recorta', (tester) async {
      await tester.pumpWidget(
        host(const RoundedProgress(value: 1.7, color: Colors.teal)),
      );
      await tester.pumpAndSettle();
      expect(fillRatio(tester), closeTo(1, 0.001));
      await tester.pumpWidget(
        host(const RoundedProgress(value: -0.3, color: Colors.teal)),
      );
      await tester.pumpAndSettle();
      expect(fillRatio(tester), 0);
    });

    testWidgets('con "reducir animaciones" se llenan de golpe', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          const RoundedProgress(value: 0.5, color: Colors.teal),
          reduceMotion: true,
        ),
      );
      await tester.pump();
      expect(fillRatio(tester), closeTo(0.5, 0.001));
    });

    testWidgets('el porcentaje sube junto con la barra', (tester) async {
      await tester.pumpWidget(
        host(
          CountUp(
            value: 0.62,
            builder: (_, v) => Text('Te queda el ${(v * 100).round()} %'),
          ),
        ),
      );
      expect(find.text('Te queda el 0 %'), findsOneWidget);
      await tester.pump(kFillDuration ~/ 3);
      expect(find.text('Te queda el 0 %'), findsNothing);
      expect(find.text('Te queda el 62 %'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('Te queda el 62 %'), findsOneWidget);
    });

    testWidgets('la barra apilada crece con sus partes en proporción', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          const StackedBar(
            parts: [
              (value: 300, color: Colors.blue),
              (value: 100, color: Colors.amber),
            ],
          ),
        ),
      );
      final parts = find.descendant(
        of: find.byType(StackedBar),
        matching: find.byType(ColoredBox),
      );
      expect(parts, findsNWidgets(2));
      double widthOf(int i) => tester.getSize(parts.at(i)).width;
      final full = tester.getSize(find.byType(StackedBar)).width;
      await tester.pump(kFillDuration ~/ 3);
      expect(widthOf(0) + widthOf(1), lessThan(full));
      await tester.pumpAndSettle();
      expect(widthOf(0) + widthOf(1), closeTo(full, 0.5));
      expect(widthOf(0) / widthOf(1), closeTo(3, 0.05));
    });
  });

  group('Inicio ligero (§5l)', () {
    testWidgets('sin desenfoque real y con el fondo en su propia capa', (
      tester,
    ) async {
      await pumpApp(tester, seed: seedTwoMonths);
      expect(
        find.descendant(
          of: find.byType(SummaryScreen),
          matching: find.byType(GlassCard),
        ),
        findsWidgets,
      );
      expect(find.byType(BackdropFilter), findsNothing);
      expect(
        find.descendant(
          of: find.byType(GlassBackground),
          matching: find.byType(RepaintBoundary),
        ),
        findsWidgets,
      );
      // El porcentaje y las barras terminan en su valor.
      expect(
        textIn(SummaryScreen, 'Te queda el 100 % de tus ingresos'),
        findsOneWidget,
      );
      expect(find.byType(RoundedProgress), findsWidgets);
    });
  });
}

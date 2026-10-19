// Genera los PNG del ícono de la app en assets/icon/:
//
//   flutter test tool/generate_icon_test.dart --update-goldens
//   dart run flutter_launcher_icons
//
// Diseño: una moneda blanca con una palomita ("cuentas claras") sobre el
// verde azulado de la app (#0F766E).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _teal = Color(0xFF0F766E);
const _size = 1024.0;

enum _Variant {
  /// Ícono clásico: fondo verde azulado y moneda al centro.
  full,

  /// Capa frontal del ícono adaptable: moneda sobre transparente, dentro de
  /// la zona segura (el sistema recorta círculos, gotas, etc.).
  foreground,

  /// Android 13+ (íconos temáticos): solo la silueta; la palomita es hueco.
  monochrome,
}

class _IconPainter extends CustomPainter {
  const _IconPainter(this.variant);

  final _Variant variant;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    if (variant == _Variant.full) {
      canvas.drawRect(Offset.zero & size, Paint()..color = _teal);
    }
    // La zona segura del ícono adaptable es el 61 % central; la moneda ocupa
    // el 52 % para que respire en cualquier forma.
    final d = s * 0.52;
    final center = Offset(s / 2, s / 2);
    final coin = Rect.fromCenter(center: center, width: d, height: d);
    final check = Path()
      ..moveTo(coin.left + d * 0.27, coin.top + d * 0.52)
      ..lineTo(coin.left + d * 0.44, coin.top + d * 0.68)
      ..lineTo(coin.left + d * 0.74, coin.top + d * 0.36);
    final checkPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = d * 0.12
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.drawOval(coin, Paint()..color = Colors.white);
    if (variant == _Variant.monochrome) {
      canvas.drawPath(check, checkPaint..blendMode = BlendMode.clear);
    } else {
      canvas.drawPath(check, checkPaint..color = _teal);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_IconPainter old) => old.variant != variant;
}

void main() {
  for (final (variant, file) in [
    (_Variant.full, 'icon.png'),
    (_Variant.foreground, 'icon_foreground.png'),
    (_Variant.monochrome, 'icon_monochrome.png'),
  ]) {
    testWidgets('ícono $file', (tester) async {
      tester.view.physicalSize = const Size(_size, _size);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        RepaintBoundary(
          child: CustomPaint(
            size: const Size(_size, _size),
            painter: _IconPainter(variant),
          ),
        ),
      );
      await expectLater(
        find.byType(RepaintBoundary).first,
        matchesGoldenFile('../assets/icon/$file'),
      );
    });
  }
}

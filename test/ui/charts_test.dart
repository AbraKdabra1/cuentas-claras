import 'package:cuentas_claras/ui/widgets/charts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pasos redondos para el eje Y', () {
    expect(niceStep(15000), 5000);
    expect(niceStep(12315.3), 5000);
    expect(niceStep(800), 200);
    expect(niceStep(37), 10);
    expect(niceStep(0), 1);
    expect(niceStep(-5), 1);
  });

  test('tope del eje: múltiplo del paso por encima del máximo', () {
    expect(niceAxis(15000), (max: 15000.0, step: 5000.0));
    expect(niceAxis(12315.3), (max: 15000.0, step: 5000.0));
    expect(niceAxis(0), (max: 1.0, step: 1.0));
  });
}

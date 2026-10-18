import 'package:cuentas_claras/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('el esqueleto arranca', (tester) async {
    await tester.pumpWidget(const CuentasClarasApp());
    expect(find.text('Cuentas Claras'), findsOneWidget);
  });
}

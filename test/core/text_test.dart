import 'package:cuentas_claras/core/text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('foldForSearch quita acentos y mayúsculas', () {
    expect(foldForSearch('Café de OLLA'), 'cafe de olla');
    expect(foldForSearch('Señor Pingüino Ávila'), 'senor pinguino avila');
    expect(foldForSearch('Ñoño'), 'nono');
  });

  test('foldForSearch quita marcas sueltas (texto descompuesto)', () {
    expect(foldForSearch('Café'), 'cafe');
  });

  test('searchTerms separa palabras y descarta espacios', () {
    expect(searchTerms('  Café   Olla '), ['cafe', 'olla']);
    expect(searchTerms('   '), isEmpty);
  });
}

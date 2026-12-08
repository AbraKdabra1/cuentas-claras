import 'package:cuentas_claras/core/currency.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pesos de un monto en otra moneda, redondeado al centavo', () {
    // 20.00 USD a 17.85 = $357.00.
    expect(pesosFromForeign(2000, 178500), 35700);
    // 12.34 USD a 17.8512 = 220.283808 → $220.28.
    expect(pesosFromForeign(1234, 178512), 22028);
    // La mitad sube: 0.01 a 0.5 = 0.005 → $0.01.
    expect(pesosFromForeign(1, 5000), 1);
    expect(pesosFromForeign(-2000, 178500), -35700);
    // 1,500 JPY a 0.1234 = $185.10.
    expect(pesosFromForeign(150000, 1234), 18510);
  });

  test('leer el tipo de cambio', () {
    expect(parseRate('17.85'), 178500);
    expect(parseRate('17,85'), 178500);
    expect(parseRate(r' $17.8512 '), 178512);
    expect(parseRate('18'), 180000);
    expect(parseRate('0.1234'), 1234);
    expect(parseRate('1,234.5'), 12345000);
    expect(parseRate('17.85123'), isNull, reason: 'más de 4 decimales');
    expect(parseRate('0'), isNull);
    expect(parseRate(''), isNull);
    expect(parseRate('abc'), isNull);
    expect(parseRate('100000'), isNull);
  });

  test('escribir el tipo de cambio y montos en otra moneda', () {
    expect(formatRate(178500), '17.85');
    expect(formatRate(178512), '17.8512');
    expect(formatRate(180000), '18.00');
    expect(formatRate(1234), '0.1234');
    expect(formatForeign(2000, 'USD'), '20.00 USD');
    expect(formatForeign(123456789, 'EUR'), '1,234,567.89 EUR');
    expect(formatForeign(150000, 'JPY'), '1,500 JPY');
    expect(rateLabel('USD', 178500), r'1 USD = $17.85');
  });

  test('las monedas de la lista', () {
    expect(kCurrencies.first.code, 'USD');
    expect(currencyByCode('JPY')?.decimals, 0);
    expect(currencyByCode('MXN'), isNull);
    expect(currencyByCode(null), isNull);
  });
}

import 'package:cuentas_claras/core/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatMoney', () {
    test('miles y centavos', () {
      expect(formatMoney(123456789), r'$1,234,567.89');
      expect(formatMoney(100000), r'$1,000.00');
      expect(formatMoney(99999), r'$999.99');
      expect(formatMoney(5), r'$0.05');
    });

    test('negativos', () {
      expect(formatMoney(-123450), r'-$1,234.50');
      expect(formatMoney(-1), r'-$0.01');
    });

    test('cero', () {
      expect(formatMoney(0), r'$0.00');
      expect(formatMoney(0, signed: true), r'$0.00');
      expect(formatMoney(0, withCents: false), r'$0');
    });

    test('con signo y sin centavos', () {
      expect(formatMoney(150000, signed: true), r'+$1,500.00');
      expect(formatMoney(123450, withCents: false), r'$1,235');
      expect(formatMoney(-123449, withCents: false), r'-$1,234');
    });

    test('compacto para gráficas', () {
      expect(formatMoneyCompact(95000), r'$950');
      expect(formatMoneyCompact(1250000), r'$12.5k');
      expect(formatMoneyCompact(120000000), r'$1.2M');
      expect(formatMoneyCompact(-300000), r'-$3k');
    });

    test('texto para editar', () {
      expect(formatMoneyInput(123450), '1234.50');
      expect(formatMoneyInput(120000), '1200');
      expect(formatMoneyInput(5), '0.05');
    });
  });

  group('parseMoney', () {
    test('punto decimal', () {
      expect(parseMoney('1234.5'), 123450);
      expect(parseMoney('1234.56'), 123456);
      expect(parseMoney('.5'), 50);
      expect(parseMoney('10.'), 1000);
    });

    test('comas de miles', () {
      expect(parseMoney('1,234.50'), 123450);
      expect(parseMoney('1,234'), 123400);
      expect(parseMoney('1,234,567.89'), 123456789);
    });

    test('coma decimal', () {
      expect(parseMoney('12,5'), 1250);
      expect(parseMoney('12,50'), 1250);
      expect(parseMoney('1.234,50'), 123450);
    });

    test('enteros, espacios y signo de pesos', () {
      expect(parseMoney('250'), 25000);
      expect(parseMoney(r' $ 1,500 '), 150000);
      expect(parseMoney('0'), 0);
    });

    test('inválidos', () {
      for (final s in [
        '',
        '   ',
        'abc',
        '-50',
        '1.2.3',
        '12,3456',
        '1,23,4',
        '1.234',
        '12.345',
        '1,2,3',
        '1,234.5.6',
        '1e5',
      ]) {
        expect(parseMoney(s), isNull, reason: '"$s" no debería ser válido');
      }
    });

    test('ida y vuelta con el texto de edición', () {
      for (final c in [0, 5, 50, 123450, 120000, 99999999]) {
        expect(parseMoney(formatMoneyInput(c)), c);
      }
    });
  });

  test('formatPercent', () {
    expect(formatPercent(0.234), '23 %');
    expect(formatPercent(0.234, decimals: 1), '23.4 %');
    expect(formatPercent(double.nan), '— %');
  });
}

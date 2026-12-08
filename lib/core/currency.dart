/// Gastos en otra moneda (CLAUDE.md §5t): monedas, tipo de cambio y la
/// conversión a pesos. Funciones puras.
library;

import 'money.dart';

/// Una moneda extranjera que se puede capturar.
class Currency {
  const Currency(this.code, this.name, {this.decimals = 2});

  /// Código ISO 4217: "USD".
  final String code;

  /// "Dólar estadounidense".
  final String name;

  /// Decimales con que se muestra (el yen no usa).
  final int decimals;
}

/// Las monedas que ofrece la captura, en este orden.
const List<Currency> kCurrencies = [
  Currency('USD', 'Dólar estadounidense'),
  Currency('EUR', 'Euro'),
  Currency('CAD', 'Dólar canadiense'),
  Currency('GBP', 'Libra esterlina'),
  Currency('JPY', 'Yen japonés', decimals: 0),
  Currency('CNY', 'Yuan chino'),
];

/// La moneda de ese código, o `null` si no está en la lista.
Currency? currencyByCode(String? code) {
  for (final c in kCurrencies) {
    if (c.code == code) return c;
  }
  return null;
}

/// El tipo de cambio se guarda en diezmilésimos de peso por unidad: 17.85
/// pesos por dólar = 178500.
const int kRateScale = 10000;

/// Pesos (en centavos) de un monto en otra moneda (en centésimas) a ese tipo
/// de cambio, redondeado al centavo (la mitad hacia arriba).
int pesosFromForeign(int foreignCents, int rateE4) {
  final product = foreignCents * rateE4;
  final sign = product < 0 ? -1 : 1;
  return sign * ((product.abs() + kRateScale ~/ 2) ~/ kRateScale);
}

/// Lee un tipo de cambio: "17.85", "17,8512" o "$17.85". Hasta 4 decimales;
/// `null` si no es un número mayor que 0 (o es absurdo: 100,000 o más).
int? parseFxRate(String text) {
  var s = text.trim().replaceAll(r'$', '').replaceAll(' ', '');
  if (s.isEmpty) return null;
  // Coma decimal si no hay punto ("17,85"); si hay punto, las comas son de
  // miles.
  s = s.contains('.') ? s.replaceAll(',', '') : s.replaceAll(',', '.');
  final m = RegExp(r'^(\d+)(?:\.(\d{0,4}))?$').firstMatch(s);
  if (m == null) return null;
  final whole = int.parse(m.group(1)!);
  final frac = (m.group(2) ?? '').padRight(4, '0');
  final value = whole * kRateScale + int.parse(frac);
  if (value <= 0 || whole >= 100000) return null;
  return value;
}

/// "17.85" (al menos 2 decimales, hasta 4).
String formatFxRate(int rateE4) {
  final whole = rateE4 ~/ kRateScale;
  var frac = (rateE4 % kRateScale).toString().padLeft(4, '0');
  while (frac.length > 2 && frac.endsWith('0')) {
    frac = frac.substring(0, frac.length - 1);
  }
  return '$whole.$frac';
}

/// "20.00 USD", "1,500 JPY" (con separador de miles).
String formatForeign(int foreignCents, String code) {
  final decimals = currencyByCode(code)?.decimals ?? 2;
  final money = formatMoney(foreignCents).replaceAll(r'$', '');
  if (decimals == 0) {
    final dot = money.lastIndexOf('.');
    return '${dot < 0 ? money : money.substring(0, dot)} $code';
  }
  return '$money $code';
}

/// "1 USD = $17.85".
String fxRateLabel(String code, int rateE4) => '1 $code = \$${formatFxRate(rateE4)}';

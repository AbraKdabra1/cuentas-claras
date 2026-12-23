/// Montos en centavos (`int`) y su formato en pesos mexicanos, hecho a mano
/// para no depender de `intl` ni de datos de locale.
library;

String _groupThousands(String digits) {
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write(',');
    buf.write(digits[i]);
  }
  return buf.toString();
}

/// `$1,234,567.89`, `-$1,234.50`, `$0.00`.
///
/// Con `withCents: false` redondea a pesos (`$1,235`), útil en gráficas.
/// Con `signed: true` antepone `+` a los positivos.
String formatMoney(int cents, {bool withCents = true, bool signed = false}) {
  final negative = cents < 0;
  var abs = cents.abs();
  String text;
  if (withCents) {
    final pesos = abs ~/ 100;
    final cts = abs % 100;
    text =
        '\$${_groupThousands(pesos.toString())}.${cts.toString().padLeft(2, '0')}';
  } else {
    abs = (abs + 50) ~/ 100;
    text = '\$${_groupThousands(abs.toString())}';
  }
  if (negative && abs != 0) return '-$text';
  if (signed && abs != 0) return '+$text';
  return text;
}

/// Sin `.00` cuando son pesos cerrados (`$75`, `$4,250`, `$109.50`): así se
/// ven los montos en todas las pantallas (CLAUDE.md §5w).
String formatMoneyShort(int cents, {bool signed = false}) =>
    formatMoney(cents, withCents: cents % 100 != 0, signed: signed);

/// Formato corto para ejes de gráficas: `$950`, `$12.5k`, `$1.2M`.
String formatMoneyCompact(int cents) {
  final pesos = cents / 100;
  final abs = pesos.abs();
  final sign = pesos < 0 ? '-' : '';
  String fmt(double v) {
    final s = v.toStringAsFixed(1);
    return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
  }

  if (abs >= 1000000) return '$sign\$${fmt(abs / 1000000)}M';
  if (abs >= 1000) return '$sign\$${fmt(abs / 1000)}k';
  return '$sign\$${abs.round()}';
}

/// Texto para precargar un campo de monto al editar: `1234.5` → `"1234.50"`,
/// `1200.00` → `"1200"`.
String formatMoneyInput(int cents) {
  final pesos = cents ~/ 100;
  final cts = cents % 100;
  return cts == 0 ? '$pesos' : '$pesos.${cts.toString().padLeft(2, '0')}';
}

final RegExp _groups3 = RegExp(r'^\d{1,3}(,\d{3})+$');
final RegExp _groups3Dot = RegExp(r'^\d{1,3}(\.\d{3})+$');

/// Lee lo que el usuario escribe y devuelve centavos, o `null` si no es un
/// monto válido. Acepta `1234.5`, `1,234.50`, `12,5`, `$ 1,234`, `1.234,50`.
///
/// Reglas:
/// - Si hay coma y punto, el que aparece al final es el separador decimal.
/// - Solo comas: `1,234` / `1,234,567` son miles; `12,5` / `12,50` es decimal.
/// - Solo puntos: un punto es decimal; varios (`1.234.567`) son miles.
/// - Máximo dos decimales. No se aceptan negativos.
int? parseMoney(String input) {
  final s = input.replaceAll(RegExp(r'[\s$]'), '');
  if (s.isEmpty) return null;

  String intPart;
  String decPart = '';

  final lastComma = s.lastIndexOf(',');
  final lastDot = s.lastIndexOf('.');

  if (lastComma >= 0 && lastDot >= 0) {
    final decSep = lastComma > lastDot ? ',' : '.';
    final thouSep = decSep == ',' ? '.' : ',';
    final idx = s.lastIndexOf(decSep);
    intPart = s.substring(0, idx);
    decPart = s.substring(idx + 1);
    if (intPart.contains(decSep)) return null;
    if (intPart.contains(thouSep)) {
      final ok = thouSep == ','
          ? _groups3.hasMatch(intPart)
          : _groups3Dot.hasMatch(intPart);
      if (!ok) return null;
      intPart = intPart.replaceAll(thouSep, '');
    }
  } else if (lastComma >= 0) {
    if (_groups3.hasMatch(s)) {
      intPart = s.replaceAll(',', '');
    } else if (s.indexOf(',') == lastComma) {
      intPart = s.substring(0, lastComma);
      decPart = s.substring(lastComma + 1);
    } else {
      return null;
    }
  } else if (lastDot >= 0) {
    if (s.indexOf('.') == lastDot) {
      intPart = s.substring(0, lastDot);
      decPart = s.substring(lastDot + 1);
    } else if (_groups3Dot.hasMatch(s)) {
      intPart = s.replaceAll('.', '');
    } else {
      return null;
    }
  } else {
    intPart = s;
  }

  if (intPart.isEmpty) intPart = '0';
  if (!RegExp(r'^\d+$').hasMatch(intPart)) return null;
  if (decPart.isNotEmpty && !RegExp(r'^\d{1,2}$').hasMatch(decPart)) {
    return null;
  }
  // Evita desbordes absurdos: tope de 999 mil millones de pesos.
  if (intPart.replaceFirst(RegExp(r'^0+'), '').length > 12) return null;

  final pesos = int.parse(intPart);
  final cts = decPart.isEmpty ? 0 : int.parse(decPart.padRight(2, '0'));
  return pesos * 100 + cts;
}

/// `0.234` → `"23 %"`; con `decimals: 1` → `"23.4 %"`.
String formatPercent(double ratio, {int decimals = 0}) {
  final v = ratio * 100;
  if (v.isNaN || v.isInfinite) return '— %';
  return '${v.toStringAsFixed(decimals)} %';
}

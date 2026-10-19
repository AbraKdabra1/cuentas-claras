/// Utilidades de texto. Funciones puras.
library;

const String _accented = 'áàäâãéèëêíìïîóòöôõúùüûñç';
const String _plain = 'aaaaaeeeeiiiiooooouuuunc';

/// Minúsculas y sin acentos, para buscar: `"Café OLLA"` → `"cafe olla"`.
String foldForSearch(String s) {
  final buf = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    // Marcas diacríticas sueltas (texto descompuesto, p. ej. "e" + "´").
    if (r >= 0x300 && r <= 0x36F) continue;
    final ch = String.fromCharCode(r);
    final i = _accented.indexOf(ch);
    buf.write(i >= 0 ? _plain[i] : ch);
  }
  return buf.toString();
}

/// Palabras de una búsqueda ya normalizadas con [foldForSearch].
List<String> searchTerms(String query) =>
    foldForSearch(query)
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();

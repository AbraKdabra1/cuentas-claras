/// Escritor mínimo de libros de Excel (.xlsx) sin dependencias (CLAUDE.md
/// §5s): un .zip con el XML de Office Open XML. Celdas de texto, número,
/// fecha, moneda y porcentaje; encabezado en negritas y fijo, filtro y
/// anchos de columna.
library;

import 'dart:convert';
import 'dart:io' show ZLibEncoder;
import 'dart:typed_data';

/// Monto en centavos: en Excel sale como número con formato de pesos.
final class Cents {
  const Cents(this.cents);
  final int cents;

  @override
  bool operator ==(Object other) => other is Cents && other.cents == cents;

  @override
  int get hashCode => cents.hashCode;

  @override
  String toString() => 'Cents($cents)';
}

/// Número con decimales fijos sin formato de pesos (un monto en otra
/// moneda, un tipo de cambio): `Decimal(2000, 2)` = 20.00.
final class Decimal {
  const Decimal(this.scaled, this.places);
  final int scaled;
  final int places;

  /// "20.00", "-17.8500".
  String get text {
    final sign = scaled < 0 ? '-' : '';
    final abs = scaled.abs();
    if (places == 0) return '$sign$abs';
    var unit = 1;
    for (var i = 0; i < places; i++) {
      unit *= 10;
    }
    return '$sign${abs ~/ unit}.${(abs % unit).toString().padLeft(places, '0')}';
  }

  @override
  bool operator ==(Object other) =>
      other is Decimal && other.scaled == scaled && other.places == places;

  @override
  int get hashCode => Object.hash(scaled, places);

  @override
  String toString() => 'Decimal($text)';
}

/// Proporción (0.25 = 25 %): en Excel sale con formato de porcentaje.
final class Percent {
  const Percent(this.value);
  final double value;

  @override
  bool operator ==(Object other) => other is Percent && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

/// Una hoja. La fila 0 es el encabezado (negritas, fija al desplazar y con
/// filtro). Las celdas pueden ser `String`, `int`, `double`, `DateTime`
/// (solo la fecha), [Cents], [Decimal], [Percent] o `null` (vacía).
class XlsxSheet {
  XlsxSheet(
    this.name, {
    required this.rows,
    this.widths = const [],
    this.boldRows = const {},
    this.filter = true,
  });

  /// Nombre de la pestaña (se recorta a 31 caracteres y sin `[]:*?/\`).
  final String name;
  final List<List<Object?>> rows;

  /// Ancho de cada columna en caracteres (las que falten, el de Excel).
  final List<double> widths;

  /// Filas en negritas además del encabezado (p. ej. la de totales).
  final Set<int> boldRows;

  /// Filtro en el encabezado.
  final bool filter;
}

/// "A", "B", …, "Z", "AA"… para la columna `index` (desde 0).
String xlsxColumn(int index) {
  var n = index + 1;
  final out = StringBuffer();
  final letters = <String>[];
  while (n > 0) {
    final r = (n - 1) % 26;
    letters.add(String.fromCharCode(65 + r));
    n = (n - 1) ~/ 26;
  }
  for (final l in letters.reversed) {
    out.write(l);
  }
  return out.toString();
}

/// Número de serie de Excel para una fecha (días desde el 30-dic-1899).
int xlsxDateSerial(DateTime d) => DateTime.utc(
  d.year,
  d.month,
  d.day,
).difference(DateTime.utc(1899, 12, 30)).inDays;

String _sheetName(String name, Set<String> used) {
  var n = name.replaceAll(RegExp(r'[\[\]:*?/\\]'), ' ').trim();
  if (n.isEmpty) n = 'Hoja';
  if (n.length > 31) n = n.substring(0, 31);
  var candidate = n;
  var i = 2;
  while (used.contains(candidate.toLowerCase())) {
    final suffix = ' ($i)';
    candidate =
        '${n.substring(0, n.length.clamp(0, 31 - suffix.length))}$suffix';
    i++;
  }
  used.add(candidate.toLowerCase());
  return candidate;
}

String _esc(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    switch (r) {
      case 0x26:
        b.write('&amp;');
      case 0x3C:
        b.write('&lt;');
      case 0x3E:
        b.write('&gt;');
      case 0x22:
        b.write('&quot;');
      // Caracteres de control que XML no admite (salvo tab y saltos).
      case < 0x20 when r != 0x09 && r != 0x0A && r != 0x0D:
        break;
      default:
        b.writeCharCode(r);
    }
  }
  return b.toString();
}

/// "-1234.50" para -123450 centavos.
String _decimal(int cents) {
  final sign = cents < 0 ? '-' : '';
  final abs = cents.abs();
  return '$sign${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
}

// Estilos (índices de cellXfs en styles.xml).
const _sHeader = 1;
const _sDate = 2;
const _sMoney = 3;
const _sPercent = 4;
const _sBold = 5;
const _sBoldMoney = 6;
const _sBoldPercent = 7;

String _sheetXml(XlsxSheet sheet) {
  final rows = sheet.rows;
  final columns = rows.fold(0, (m, r) => r.length > m ? r.length : m);
  final b = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write(
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/'
      '2006/main">',
    );
  if (rows.length > 1) {
    b.write(
      '<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" '
      'topLeftCell="A2" activePane="bottomLeft" state="frozen"/>'
      '</sheetView></sheetViews>',
    );
  }
  b.write('<sheetFormatPr defaultRowHeight="15"/>');
  if (sheet.widths.isNotEmpty) {
    b.write('<cols>');
    for (var i = 0; i < sheet.widths.length; i++) {
      b.write(
        '<col min="${i + 1}" max="${i + 1}" width="${sheet.widths[i]}" '
        'customWidth="1"/>',
      );
    }
    b.write('</cols>');
  }
  b.write('<sheetData>');
  for (var r = 0; r < rows.length; r++) {
    final bold = r == 0 || sheet.boldRows.contains(r);
    b.write('<row r="${r + 1}">');
    final row = rows[r];
    for (var c = 0; c < row.length; c++) {
      final v = row[c];
      if (v == null) continue;
      final ref = '${xlsxColumn(c)}${r + 1}';
      switch (v) {
        case final String s:
          if (s.isEmpty) continue;
          final style = r == 0 ? _sHeader : (bold ? _sBold : 0);
          final space = s.trim() != s ? ' xml:space="preserve"' : '';
          b.write(
            '<c r="$ref" t="inlineStr"${style == 0 ? '' : ' s="$style"'}>'
            '<is><t$space>${_esc(s)}</t></is></c>',
          );
        case final int n:
          b.write('<c r="$ref"${bold ? ' s="$_sBold"' : ''}><v>$n</v></c>');
        case final double n:
          b.write(
            '<c r="$ref"${bold ? ' s="$_sBold"' : ''}>'
            '<v>${n.isFinite ? n : 0}</v></c>',
          );
        case final DateTime d:
          b.write('<c r="$ref" s="$_sDate"><v>${xlsxDateSerial(d)}</v></c>');
        case final Cents m:
          b.write(
            '<c r="$ref" s="${bold ? _sBoldMoney : _sMoney}">'
            '<v>${_decimal(m.cents)}</v></c>',
          );
        case final Decimal n:
          b.write(
            '<c r="$ref"${bold ? ' s="$_sBold"' : ''}><v>${n.text}</v></c>',
          );
        case final Percent p:
          final value = p.value.isFinite ? p.value : 0;
          b.write(
            '<c r="$ref" s="${bold ? _sBoldPercent : _sPercent}">'
            '<v>$value</v></c>',
          );
        default:
          b.write(
            '<c r="$ref" t="inlineStr"><is><t>${_esc('$v')}</t></is></c>',
          );
      }
    }
    b.write('</row>');
  }
  b.write('</sheetData>');
  if (sheet.filter && rows.length > 1 && columns > 0) {
    b.write('<autoFilter ref="A1:${xlsxColumn(columns - 1)}${rows.length}"/>');
  }
  b.write(
    '<pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" '
    'header="0.3" footer="0.3"/></worksheet>',
  );
  return b.toString();
}

const _stylesXml =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/'
    '2006/main">'
    '<numFmts count="3">'
    '<numFmt numFmtId="164" formatCode="dd/mm/yyyy"/>'
    '<numFmt numFmtId="165" formatCode="&quot;\$&quot;#,##0.00;'
    '-&quot;\$&quot;#,##0.00"/>'
    '<numFmt numFmtId="166" formatCode="0.0%"/>'
    '</numFmts>'
    '<fonts count="2">'
    '<font><sz val="11"/><name val="Calibri"/><family val="2"/></font>'
    '<font><b/><sz val="11"/><name val="Calibri"/><family val="2"/></font>'
    '</fonts>'
    '<fills count="3">'
    '<fill><patternFill patternType="none"/></fill>'
    '<fill><patternFill patternType="gray125"/></fill>'
    '<fill><patternFill patternType="solid"><fgColor rgb="FFDDEFEC"/>'
    '<bgColor indexed="64"/></patternFill></fill>'
    '</fills>'
    '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/>'
    '</border></borders>'
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" '
    'borderId="0"/></cellStyleXfs>'
    '<cellXfs count="8">'
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
    '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" '
    'applyFont="1" applyFill="1"/>'
    '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" '
    'applyNumberFormat="1"/>'
    '<xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" '
    'applyNumberFormat="1"/>'
    '<xf numFmtId="166" fontId="0" fillId="0" borderId="0" xfId="0" '
    'applyNumberFormat="1"/>'
    '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" '
    'applyFont="1"/>'
    '<xf numFmtId="165" fontId="1" fillId="0" borderId="0" xfId="0" '
    'applyNumberFormat="1" applyFont="1"/>'
    '<xf numFmtId="166" fontId="1" fillId="0" borderId="0" xfId="0" '
    'applyNumberFormat="1" applyFont="1"/>'
    '</cellXfs>'
    '<cellStyles count="1"><cellStyle name="Normal" xfId="0" '
    'builtinId="0"/></cellStyles>'
    '</styleSheet>';

/// El libro completo como bytes de un .xlsx.
Uint8List buildXlsx(List<XlsxSheet> sheets) {
  assert(sheets.isNotEmpty, 'Un libro necesita al menos una hoja');
  final used = <String>{};
  final names = [for (final s in sheets) _sheetName(s.name, used)];
  final files = <String, String>{};

  final types = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write(
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/'
      'content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-'
      'package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/'
      'vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/styles.xml" ContentType="application/'
      'vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>',
    );
  for (var i = 0; i < sheets.length; i++) {
    types.write(
      '<Override PartName="/xl/worksheets/sheet${i + 1}.xml" '
      'ContentType="application/vnd.openxmlformats-officedocument.'
      'spreadsheetml.worksheet+xml"/>',
    );
  }
  types.write('</Types>');
  files['[Content_Types].xml'] = types.toString();

  files['_rels/.rels'] =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/'
      'relationships"><Relationship Id="rId1" Type="http://schemas.'
      'openxmlformats.org/officeDocument/2006/relationships/officeDocument" '
      'Target="xl/workbook.xml"/></Relationships>';

  final workbook = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write(
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/'
      '2006/main" xmlns:r="http://schemas.openxmlformats.org/'
      'officeDocument/2006/relationships"><sheets>',
    );
  for (var i = 0; i < sheets.length; i++) {
    workbook.write(
      '<sheet name="${_esc(names[i])}" sheetId="${i + 1}" r:id="rId${i + 1}"/>',
    );
  }
  workbook.write('</sheets>');
  // Excel guarda el rango de cada filtro como nombre oculto.
  final filters = StringBuffer();
  for (var i = 0; i < sheets.length; i++) {
    final s = sheets[i];
    final cols = s.rows.fold(0, (m, r) => r.length > m ? r.length : m);
    if (!s.filter || s.rows.length < 2 || cols == 0) continue;
    final quoted = "'${names[i].replaceAll("'", "''")}'";
    filters.write(
      '<definedName name="_xlnm._FilterDatabase" localSheetId="$i" '
      'hidden="1">${_esc(quoted)}!\$A\$1:\$${xlsxColumn(cols - 1)}'
      '\$${s.rows.length}</definedName>',
    );
  }
  if (filters.isNotEmpty) {
    workbook.write('<definedNames>$filters</definedNames>');
  }
  workbook.write('</workbook>');
  files['xl/workbook.xml'] = workbook.toString();

  final rels = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write(
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/'
      '2006/relationships">',
    );
  for (var i = 0; i < sheets.length; i++) {
    rels.write(
      '<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.'
      'org/officeDocument/2006/relationships/worksheet" '
      'Target="worksheets/sheet${i + 1}.xml"/>',
    );
  }
  rels.write(
    '<Relationship Id="rId${sheets.length + 1}" Type="http://schemas.'
    'openxmlformats.org/officeDocument/2006/relationships/styles" '
    'Target="styles.xml"/></Relationships>',
  );
  files['xl/_rels/workbook.xml.rels'] = rels.toString();
  files['xl/styles.xml'] = _stylesXml;
  for (var i = 0; i < sheets.length; i++) {
    files['xl/worksheets/sheet${i + 1}.xml'] = _sheetXml(sheets[i]);
  }

  return zipFiles({
    for (final e in files.entries) e.key: utf8.encode(e.value),
  });
}

// ------------------------------------------------------------------- zip

final List<int> _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

/// CRC-32 (el del formato zip).
int crc32(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return c ^ 0xFFFFFFFF;
}

/// Un .zip con esos archivos (nombre con su ruta y contenido), comprimidos
/// con deflate.
Uint8List zipFiles(Map<String, List<int>> files) {
  final out = BytesBuilder(copy: false);
  final central = BytesBuilder(copy: false);
  var offset = 0;

  void u16(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF]);
  void u32(BytesBuilder b, int v) => b.add([
    v & 0xFF,
    (v >> 8) & 0xFF,
    (v >> 16) & 0xFF,
    (v >> 24) & 0xFF,
  ]);

  // 1-ene-1980, 00:00 (fecha y hora de MS-DOS).
  const dosTime = 0;
  const dosDate = (0 << 9) | (1 << 5) | 1;

  for (final e in files.entries) {
    final name = utf8.encode(e.key);
    final data = e.value;
    final crc = crc32(data);
    final packed = ZLibEncoder(raw: true, level: 6).convert(data);
    final local = BytesBuilder(copy: false);
    u32(local, 0x04034b50);
    u16(local, 20); // versión necesaria
    u16(local, 0x0800); // nombres en UTF-8
    u16(local, 8); // deflate
    u16(local, dosTime);
    u16(local, dosDate);
    u32(local, crc);
    u32(local, packed.length);
    u32(local, data.length);
    u16(local, name.length);
    u16(local, 0);
    local
      ..add(name)
      ..add(packed);
    final bytes = local.takeBytes();

    u32(central, 0x02014b50);
    u16(central, 20); // hecho con
    u16(central, 20); // versión necesaria
    u16(central, 0x0800);
    u16(central, 8);
    u16(central, dosTime);
    u16(central, dosDate);
    u32(central, crc);
    u32(central, packed.length);
    u32(central, data.length);
    u16(central, name.length);
    u16(central, 0); // extra
    u16(central, 0); // comentario
    u16(central, 0); // disco
    u16(central, 0); // atributos internos
    u32(central, 0); // atributos externos
    u32(central, offset);
    central.add(name);

    out.add(bytes);
    offset += bytes.length;
  }

  final dir = central.takeBytes();
  out.add(dir);
  final end = BytesBuilder(copy: false);
  u32(end, 0x06054b50);
  u16(end, 0);
  u16(end, 0);
  u16(end, files.length);
  u16(end, files.length);
  u32(end, dir.length);
  u32(end, offset);
  u16(end, 0);
  out.add(end.takeBytes());
  return out.takeBytes();
}

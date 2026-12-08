import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:typed_data';

import 'package:cuentas_claras/data/xlsx.dart';

/// Lee un .zip (como lo escribe `zipFiles`): nombre y texto de cada archivo.
/// Revisa firmas, el directorio central y el CRC de cada uno.
Map<String, String> unzipText(Uint8List zip) {
  final data = ByteData.sublistView(zip);
  int u16(int at) => data.getUint16(at, Endian.little);
  int u32(int at) => data.getUint32(at, Endian.little);

  // Fin del directorio central: los últimos 22 bytes (sin comentario).
  final end = zip.length - 22;
  if (u32(end) != 0x06054b50) throw const FormatException('sin fin de zip');
  final count = u16(end + 10);
  var at = u32(end + 16);
  final out = <String, String>{};
  for (var i = 0; i < count; i++) {
    if (u32(at) != 0x02014b50) throw const FormatException('directorio');
    final method = u16(at + 10);
    final crc = u32(at + 16);
    final packedSize = u32(at + 20);
    final size = u32(at + 24);
    final nameLen = u16(at + 28);
    final extraLen = u16(at + 30);
    final commentLen = u16(at + 32);
    final local = u32(at + 42);
    final name = utf8.decode(zip.sublist(at + 46, at + 46 + nameLen));
    at += 46 + nameLen + extraLen + commentLen;

    if (u32(local) != 0x04034b50) throw FormatException('local $name');
    final start = local + 30 + u16(local + 26) + u16(local + 28);
    final packed = zip.sublist(start, start + packedSize);
    final bytes = method == 8
        ? ZLibDecoder(raw: true).convert(packed)
        : packed.toList();
    if (bytes.length != size) throw FormatException('tamaño $name');
    if (crc32(bytes) != crc) throw FormatException('crc $name');
    out[name] = utf8.decode(bytes);
  }
  return out;
}

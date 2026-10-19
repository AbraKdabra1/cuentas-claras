import 'dart:typed_data';

import 'package:cuentas_claras/data/file_gateway.dart';
import 'package:flutter_test/flutter_test.dart';

/// Reemplaza el selector de archivos: guarda en memoria lo que la app
/// "escribe" y entrega [toOpen] cuando la app "abre" un archivo.
class FakeFiles implements FileGateway {
  final saved = <({String fileName, Uint8List bytes, String mimeType})>[];
  Uint8List? toOpen;

  @override
  Future<bool> save({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    saved.add((fileName: fileName, bytes: bytes, mimeType: mimeType));
    return true;
  }

  @override
  Future<Uint8List?> open() async => toOpen;
}

/// Instala un [FakeFiles] durante la prueba actual.
FakeFiles useFakeFiles() {
  final files = FakeFiles();
  FileGateway.instance = files;
  addTearDown(() => FileGateway.instance = const FilePickerGateway());
  return files;
}

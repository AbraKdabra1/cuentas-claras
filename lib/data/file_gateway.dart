import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// Guardar y abrir archivos con el selector del sistema (en Android, el
/// Storage Access Framework: no necesita GMS ni permisos de almacenamiento).
/// Las pruebas lo reemplazan con [FileGateway.instance].
abstract class FileGateway {
  static FileGateway instance = const FilePickerGateway();

  /// Pide al usuario dónde guardar y escribe `bytes`. `false` si canceló.
  Future<bool> save({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  });

  /// Pide un archivo y devuelve su contenido, o `null` si canceló.
  Future<Uint8List?> open();
}

class FilePickerGateway implements FileGateway {
  const FilePickerGateway();

  @override
  Future<bool> save({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    final uri = await FilePicker.saveFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: mimeType,
    );
    return uri != null;
  }

  @override
  Future<Uint8List?> open() async {
    // Cualquier tipo: muchos administradores de archivos no etiquetan bien
    // los .json; el contenido se valida al restaurar.
    final file = await FilePicker.pickFile(type: FileType.any);
    return file?.readAsBytes();
  }
}

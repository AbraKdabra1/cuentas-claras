import 'package:flutter/services.dart';

/// Guarda los respaldos automáticos en Descargas/Cuentas Claras (CLAUDE.md
/// §5e). Las pruebas usan un doble; la app usa [MediaStoreAutoBackup].
abstract class AutoBackupGateway {
  /// Guarda `bytes` como `fileName` y deja solo los `keep` más recientes que
  /// creó la app. Devuelve dónde quedó (para mostrarlo).
  Future<String> save(String fileName, Uint8List bytes, {int keep = 8});
}

/// Carpeta visible en el administrador de archivos.
const String kAutoBackupFolder = 'Descargas/Cuentas Claras';

/// Canal propio en `MainActivity.kt`: escribe con MediaStore (Android 10+),
/// sin permisos, y el archivo sobrevive a desinstalar la app.
class MediaStoreAutoBackup implements AutoBackupGateway {
  const MediaStoreAutoBackup();

  static const _channel = MethodChannel('cuentas_claras/backups');

  @override
  Future<String> save(String fileName, Uint8List bytes, {int keep = 8}) async {
    final where = await _channel.invokeMethod<String>('save', {
      'name': fileName,
      'bytes': bytes,
      'keep': keep,
    });
    return where ?? kAutoBackupFolder;
  }
}

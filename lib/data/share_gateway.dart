import 'package:flutter/services.dart';

/// Manda un archivo a otra app con la hoja "Compartir" de Android (CLAUDE.md
/// §5y): Huawei Drive, el correo, WhatsApp… Las pruebas la reemplazan con
/// [ShareGateway.instance].
abstract class ShareGateway {
  static ShareGateway instance = const AndroidShareGateway();

  /// Abre "Compartir" con el archivo. Termina al abrirla: Android no avisa si
  /// de verdad se mandó.
  Future<void> shareFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    required String title,
  });
}

/// Canal propio en `MainActivity.kt`: copia el archivo a una carpeta privada
/// de la app y lo presta con un FileProvider. Sin permisos ni GMS.
class AndroidShareGateway implements ShareGateway {
  const AndroidShareGateway();

  static const _channel = MethodChannel('cuentas_claras/share');

  @override
  Future<void> shareFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    required String title,
  }) => _channel.invokeMethod<void>('share', {
    'name': fileName,
    'bytes': bytes,
    'mimeType': mimeType,
    'title': title,
  });
}

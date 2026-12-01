import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../core/updates.dart';

/// Busca, descarga e instala versiones nuevas (CLAUDE.md §5i). Las pruebas
/// usan un doble; la app usa [GitHubUpdateGateway].
abstract class UpdateGateway {
  /// La última versión publicada con su APK, o `null` si no hay ninguna.
  /// Lanza [UpdateException] si no se pudo revisar.
  Future<ReleaseInfo?> latest();

  /// Descarga el APK y devuelve su ruta. `onProgress` recibe de 0 a 1, o
  /// `null` si no se sabe el tamaño.
  Future<String> download(
    ReleaseInfo release, {
    void Function(double? progress)? onProgress,
  });

  /// ¿Android ya deja que la app instale actualizaciones?
  Future<bool> canInstall();

  /// Abre el ajuste "Instalar apps desconocidas" de la app.
  Future<void> openInstallSettings();

  /// Abre el instalador de Android con el APK descargado.
  Future<void> install(String path);

  /// Borra los APK descargados antes (ya instalados o abandonados). Nunca
  /// lanza.
  Future<void> cleanUp();
}

class UpdateException implements Exception {
  UpdateException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Descarga de GitHub con `dart:io` (sin paquetes extra) e instala con el
/// canal propio de `MainActivity.kt` (FileProvider + instalador de Android).
class GitHubUpdateGateway implements UpdateGateway {
  const GitHubUpdateGateway();

  static const _channel = MethodChannel('cuentas_claras/updates');
  static const _timeout = Duration(seconds: 20);

  /// Sin datos durante este tiempo, la descarga se da por perdida.
  static const _stallTimeout = Duration(seconds: 60);

  HttpClient _client() => HttpClient()
    ..connectionTimeout = _timeout
    ..userAgent = 'CuentasClaras';

  Future<T> _guard<T>(Future<T> Function() body) async {
    try {
      return await body();
    } on UpdateException {
      rethrow;
    } on SocketException {
      throw UpdateException('Sin conexión a internet.');
    } on TimeoutException {
      throw UpdateException('GitHub tardó demasiado en responder.');
    } on HandshakeException {
      throw UpdateException('No se pudo abrir una conexión segura con GitHub.');
    } on HttpException catch (e) {
      throw UpdateException('Falló la conexión con GitHub (${e.message}).');
    } on FileSystemException {
      throw UpdateException('No se pudo guardar la descarga en el teléfono.');
    }
  }

  @override
  Future<ReleaseInfo?> latest() => _guard(() async {
    final client = _client();
    try {
      final request = await client
          .getUrl(Uri.parse(kLatestReleaseUrl))
          .timeout(_timeout);
      request.headers.set(
        HttpHeaders.acceptHeader,
        'application/vnd.github+json',
      );
      final response = await request.close().timeout(_timeout);
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_timeout);
      if (response.statusCode == 404) {
        throw UpdateException(
          'No hay versiones publicadas o el repositorio no es público.',
        );
      }
      if (response.statusCode != 200) {
        throw UpdateException('GitHub respondió ${response.statusCode}.');
      }
      final json = jsonDecode(body);
      if (json is! Map<String, Object?>) {
        throw UpdateException('GitHub mandó una respuesta inesperada.');
      }
      return releaseFromGitHubJson(json);
    } on FormatException {
      throw UpdateException('GitHub mandó una respuesta inesperada.');
    } finally {
      client.close(force: true);
    }
  });

  Future<Directory> _dir() async {
    final path = await _channel.invokeMethod<String>('updatesDir');
    if (path == null) {
      throw UpdateException('No se pudo preparar la descarga.');
    }
    return Directory(path);
  }

  @override
  Future<String> download(
    ReleaseInfo release, {
    void Function(double? progress)? onProgress,
  }) => _guard(() async {
    final dir = await _dir();
    final file = File('${dir.path}/${release.apkName}');
    final part = File('${file.path}.part');
    final client = _client();
    try {
      final request = await client
          .getUrl(Uri.parse(release.apkUrl))
          .timeout(_timeout);
      final response = await request.close().timeout(_timeout);
      if (response.statusCode != 200) {
        throw UpdateException('La descarga falló (${response.statusCode}).');
      }
      final total = response.contentLength > 0
          ? response.contentLength
          : release.sizeBytes;
      var received = 0;
      final sink = part.openWrite();
      try {
        await for (final chunk in response.timeout(_stallTimeout)) {
          sink.add(chunk);
          received += chunk.length;
          final ratio = total > 0 ? received / total : null;
          onProgress?.call(ratio == null || ratio <= 1 ? ratio : 1.0);
        }
      } finally {
        await sink.close();
      }
      if (release.sizeBytes > 0 && received != release.sizeBytes) {
        throw UpdateException('La descarga quedó incompleta. Intenta de nuevo.');
      }
      if (file.existsSync()) file.deleteSync();
      await part.rename(file.path);
      return file.path;
    } finally {
      client.close(force: true);
      if (part.existsSync()) {
        try {
          part.deleteSync();
        } catch (_) {}
      }
    }
  });

  @override
  Future<bool> canInstall() async =>
      await _channel.invokeMethod<bool>('canInstall') ?? false;

  @override
  Future<void> openInstallSettings() async {
    await _channel.invokeMethod<void>('openInstallSettings');
  }

  @override
  Future<void> install(String path) async {
    try {
      await _channel.invokeMethod<void>('install', {'path': path});
    } on PlatformException catch (e) {
      throw UpdateException(
        'No se pudo abrir el instalador de Android (${e.message}).',
      );
    }
  }

  @override
  Future<void> cleanUp() async {
    try {
      final dir = await _dir();
      if (!dir.existsSync()) return;
      for (final f in dir.listSync()) {
        if (f is File) f.deleteSync();
      }
    } catch (_) {}
  }
}

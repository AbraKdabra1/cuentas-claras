import 'dart:convert';
import 'dart:typed_data';

import '../core/app_info.dart';
import 'repository.dart';

/// Respaldo completo en JSON (UTF-8). La exportación CSV llega en la fase 6.
abstract final class Backup {
  static Future<Uint8List> toJsonBytes(Repository repo) async {
    final snap = await repo.exportSnapshot();
    final json = const JsonEncoder.withIndent(' ').convert(snap);
    return Uint8List.fromList(utf8.encode(json));
  }

  static Future<void> restoreFromJsonBytes(
    Repository repo,
    List<int> bytes,
  ) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw BackupException('El archivo no es un respaldo válido (JSON).');
    }
    if (decoded is! Map<String, Object?>) {
      throw BackupException('El archivo no es un respaldo de la app.');
    }
    await repo.restoreSnapshot(decoded);
  }

  /// `CuentasClaras-respaldo-2026-10-18.json` (sin espacios en el nombre).
  static String suggestedFileName(DateTime now) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${kAppName.replaceAll(' ', '')}-respaldo-${now.year}-${two(now.month)}-${two(now.day)}.json';
  }
}

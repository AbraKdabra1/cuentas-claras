/// Actualizaciones desde GitHub Releases (CLAUDE.md §5i). Funciones puras:
/// leer versiones, compararlas y sacar el APK de la respuesta de GitHub.
library;

/// Repositorio público de donde salen las versiones.
const String kUpdateRepo = 'AbraKdabra1/cuentas-claras';

/// API con la última versión publicada (sin borradores ni versiones previas).
const String kLatestReleaseUrl =
    'https://api.github.com/repos/$kUpdateRepo/releases/latest';

/// Nombre del APK que publica GitHub Actions: `CuentasClaras-1.4.0.apk`.
final RegExp _apkName = RegExp(r'^CuentasClaras-(\d+\.\d+\.\d+)\.apk$');

/// Una versión publicada con su APK.
class ReleaseInfo {
  const ReleaseInfo({
    required this.version,
    required this.apkName,
    required this.apkUrl,
    required this.sizeBytes,
  });

  /// "1.4.0" (sin la "v" de la etiqueta).
  final String version;
  final String apkName;
  final String apkUrl;

  /// Tamaño del APK según GitHub; 0 si no lo dice.
  final int sizeBytes;

  @override
  bool operator ==(Object other) =>
      other is ReleaseInfo &&
      other.version == version &&
      other.apkName == apkName &&
      other.apkUrl == apkUrl &&
      other.sizeBytes == sizeBytes;

  @override
  int get hashCode => Object.hash(version, apkName, apkUrl, sizeBytes);

  @override
  String toString() => 'ReleaseInfo($version, $apkName, $sizeBytes)';
}

/// "1.4.0" o "v1.4.0" como `[1, 4, 0]`; `null` si no es `x.y.z`.
List<int>? parseVersion(String text) {
  final m = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)$').firstMatch(text.trim());
  if (m == null) return null;
  return [for (var i = 1; i <= 3; i++) int.parse(m.group(i)!)];
}

/// Positivo si `a` es más nueva que `b`, negativo si es más vieja y 0 si son
/// iguales. Una versión que no se puede leer cuenta como la más vieja.
int compareVersions(String a, String b) {
  final va = parseVersion(a);
  final vb = parseVersion(b);
  if (va == null || vb == null) {
    return (va == null ? 0 : 1) - (vb == null ? 0 : 1);
  }
  for (var i = 0; i < 3; i++) {
    final diff = va[i] - vb[i];
    if (diff != 0) return diff;
  }
  return 0;
}

/// ¿`candidate` es más nueva que `current`?
bool isNewerVersion(String candidate, String current) =>
    parseVersion(candidate) != null && compareVersions(candidate, current) > 0;

/// La versión y su APK a partir de la respuesta de
/// `GET /repos/{repo}/releases/latest`. `null` si es un borrador, una versión
/// previa, si la etiqueta no es `vX.Y.Z` o si no trae el APK de esa versión.
ReleaseInfo? releaseFromGitHubJson(Map<String, Object?> json) {
  if (json['draft'] == true || json['prerelease'] == true) return null;
  final tag = json['tag_name'];
  if (tag is! String || parseVersion(tag) == null) return null;
  final version = tag.trim().replaceFirst(RegExp('^v'), '');
  final assets = json['assets'];
  if (assets is! List<Object?>) return null;
  for (final a in assets) {
    if (a is! Map<String, Object?>) continue;
    final name = a['name'];
    final url = a['browser_download_url'];
    if (name is! String || url is! String) continue;
    final m = _apkName.firstMatch(name);
    if (m == null || m.group(1) != version) continue;
    if (!url.startsWith('https://')) continue;
    final size = a['size'];
    return ReleaseInfo(
      version: version,
      apkName: name,
      apkUrl: url,
      sizeBytes: size is int && size > 0 ? size : 0,
    );
  }
  return null;
}

/// "23.4 MB", "850 KB"; 0 (tamaño desconocido) da "".
String formatBytes(int bytes) {
  if (bytes <= 0) return '';
  const mb = 1024 * 1024;
  if (bytes >= mb) return '${(bytes / mb).toStringAsFixed(1)} MB';
  return '${(bytes / 1024).ceil()} KB';
}

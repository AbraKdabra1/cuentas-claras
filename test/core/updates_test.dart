import 'package:cuentas_claras/core/updates.dart';
import 'package:flutter_test/flutter_test.dart';

const _apkUrl =
    'https://github.com/AbraKdabra1/cuentas-claras/releases/download/v1.5.0/'
    'CuentasClaras-1.5.0.apk';

Map<String, Object?> releaseJson({
  Object? tag = 'v1.5.0',
  bool draft = false,
  bool prerelease = false,
  Object? assets,
}) => {
  'tag_name': tag,
  'draft': draft,
  'prerelease': prerelease,
  'assets':
      assets ??
      [
        {
          'name': 'notas.txt',
          'browser_download_url': 'https://example.com/notas.txt',
          'size': 10,
        },
        {
          'name': 'CuentasClaras-1.5.0.apk',
          'browser_download_url': _apkUrl,
          'size': 26214400,
        },
      ],
};

void main() {
  group('versiones', () {
    test('lee x.y.z con o sin "v"', () {
      expect(parseVersion('1.4.0'), [1, 4, 0]);
      expect(parseVersion('v10.0.12'), [10, 0, 12]);
      expect(parseVersion(' 1.4.0 '), [1, 4, 0]);
      expect(parseVersion('1.4'), isNull);
      expect(parseVersion('1.4.0-prueba'), isNull);
      expect(parseVersion(''), isNull);
    });

    test('compara número por número, no como texto', () {
      expect(compareVersions('1.10.0', '1.9.9'), greaterThan(0));
      expect(compareVersions('1.4.0', 'v1.4.0'), 0);
      expect(compareVersions('1.3.9', '1.4.0'), lessThan(0));
      expect(compareVersions('2.0.0', '1.99.99'), greaterThan(0));
      expect(compareVersions('basura', '1.0.0'), lessThan(0));
    });

    test('solo es nueva si es mayor y se puede leer', () {
      expect(isNewerVersion('1.4.1', '1.4.0'), isTrue);
      expect(isNewerVersion('v1.5.0', '1.4.0'), isTrue);
      expect(isNewerVersion('1.4.0', '1.4.0'), isFalse);
      expect(isNewerVersion('1.3.0', '1.4.0'), isFalse);
      expect(isNewerVersion('basura', '1.4.0'), isFalse);
    });
  });

  group('respuesta de GitHub', () {
    test('toma el APK de esa versión y su tamaño', () {
      expect(
        releaseFromGitHubJson(releaseJson()),
        const ReleaseInfo(
          version: '1.5.0',
          apkName: 'CuentasClaras-1.5.0.apk',
          apkUrl: _apkUrl,
          sizeBytes: 26214400,
        ),
      );
    });

    test('sin el APK de esa versión o con un enlace sin https: nada', () {
      expect(releaseFromGitHubJson(releaseJson(assets: const [])), isNull);
      expect(
        releaseFromGitHubJson(
          releaseJson(
            assets: [
              {
                'name': 'CuentasClaras-1.4.0.apk',
                'browser_download_url': _apkUrl,
                'size': 1,
              },
            ],
          ),
        ),
        isNull,
      );
      expect(
        releaseFromGitHubJson(
          releaseJson(
            assets: [
              {
                'name': 'CuentasClaras-1.5.0.apk',
                'browser_download_url': 'http://example.com/a.apk',
                'size': 1,
              },
            ],
          ),
        ),
        isNull,
      );
    });

    test('sin tamaño, el APK sigue sirviendo (tamaño 0)', () {
      final r = releaseFromGitHubJson(
        releaseJson(
          assets: [
            {
              'name': 'CuentasClaras-1.5.0.apk',
              'browser_download_url': _apkUrl,
            },
          ],
        ),
      );
      expect(r?.sizeBytes, 0);
    });

    test('borradores, versiones previas y etiquetas raras no cuentan', () {
      expect(releaseFromGitHubJson(releaseJson(draft: true)), isNull);
      expect(releaseFromGitHubJson(releaseJson(prerelease: true)), isNull);
      expect(releaseFromGitHubJson(releaseJson(tag: 'nightly')), isNull);
      expect(releaseFromGitHubJson(releaseJson(tag: null)), isNull);
      expect(releaseFromGitHubJson(releaseJson(assets: 'nada')), isNull);
    });
  });

  test('tamaño legible', () {
    expect(formatBytes(26214400), '25.0 MB');
    expect(formatBytes(870400), '850 KB');
    expect(formatBytes(0), '');
  });
}

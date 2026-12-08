import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cuentas_claras/data/pc_server.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late PcServer server;
  late int port;
  late HttpClient client;
  final asked = <(String, int?)>[];

  setUp(() async {
    asked.clear();
    server = PcServer(
      dashboard: (month) => '<p>panel ${month?.month ?? 'actual'}</p>',
      download: (what, year) async {
        asked.add((what, year));
        if (what != 'excel') return null;
        return (
          name: 'CuentasClaras-${year ?? 'todo'}.xlsx',
          mimeType: 'application/octet-stream',
          bytes: utf8.encode('PK-libro'),
        );
      },
      random: Random(7),
    );
    port = await server.start(address: InternetAddress.loopbackIPv4, port: 0);
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.stop();
  });

  Future<HttpClientResponse> get(String path, {String? cookie}) async {
    final req = await client.get('127.0.0.1', port, path);
    req.followRedirects = false;
    if (cookie != null) req.headers.set(HttpHeaders.cookieHeader, cookie);
    return req.close();
  }

  Future<HttpClientResponse> login(String code) async {
    final req = await client.post('127.0.0.1', port, '/entrar');
    req.followRedirects = false;
    req.headers.contentType = ContentType(
      'application',
      'x-www-form-urlencoded',
      charset: 'utf-8',
    );
    req.write('codigo=${Uri.encodeQueryComponent(code)}');
    return req.close();
  }

  Future<String> text(HttpClientResponse r) => utf8.decodeStream(r);

  /// Entra con el código y devuelve la cookie de la sesión.
  Future<String> enter() async {
    final r = await login(server.code);
    await r.drain<void>();
    expect(r.statusCode, HttpStatus.seeOther);
    final cookie = r.cookies.singleWhere((c) => c.name == 'cc');
    expect(cookie.httpOnly, isTrue);
    return 'cc=${cookie.value}';
  }

  test('código de 6 dígitos y sin sesión solo se ve la entrada', () async {
    expect(server.running, isTrue);
    expect(server.code, matches(RegExp(r'^\d{6}$')));
    final r = await get('/');
    expect(r.statusCode, HttpStatus.ok);
    expect(r.headers.value('content-security-policy'), contains("'none'"));
    expect(r.headers.value(HttpHeaders.cacheControlHeader), 'no-store');
    expect(await text(r), contains('Escribe el código'));

    final file = await get('/descargar?que=excel&anio=2026');
    await file.drain<void>();
    expect(file.statusCode, HttpStatus.seeOther);
    expect(asked, isEmpty, reason: 'sin código no descarga nada');
  });

  test('con el código entra y ve el panel y las descargas', () async {
    final wrong = await login('000000' == server.code ? '111111' : '000000');
    expect(wrong.statusCode, HttpStatus.unauthorized);
    expect(await text(wrong), contains('Código incorrecto'));

    final cookie = await enter();
    expect(server.sessions, 1);

    final page = await get('/?mes=2026-03', cookie: cookie);
    expect(await text(page), '<p>panel 3</p>');
    expect(await text(await get('/', cookie: cookie)), '<p>panel actual</p>');

    final file = await get('/descargar?que=excel&anio=2026', cookie: cookie);
    expect(
      file.headers.value('content-disposition'),
      'attachment; filename="CuentasClaras-2026.xlsx"',
    );
    expect(await text(file), 'PK-libro');
    final all = await get('/descargar?que=excel&anio=todo', cookie: cookie);
    await all.drain<void>();
    expect(asked, [('excel', 2026), ('excel', null)]);

    final missing = await get('/descargar?que=otra', cookie: cookie);
    await missing.drain<void>();
    expect(missing.statusCode, HttpStatus.notFound);
    final unknown = await get('/nada', cookie: cookie);
    await unknown.drain<void>();
    expect(unknown.statusCode, HttpStatus.notFound);
  });

  test('el código acepta espacios: "123 456"', () async {
    final code = server.code;
    final r = await login('${code.substring(0, 3)} ${code.substring(3)}');
    await r.drain<void>();
    expect(r.statusCode, HttpStatus.seeOther);
  });

  test('5 intentos equivocados cambian el código', () async {
    final before = server.code;
    final bad = before == '000000' ? '111111' : '000000';
    for (var i = 0; i < kPcMaxFails - 1; i++) {
      await (await login(bad)).drain<void>();
    }
    expect(server.code, before);
    final last = await login(bad);
    expect(await text(last), contains('Demasiados intentos'));
    expect(server.code, isNot(before));
  });

  test('cambiar el código o salir saca a la PC', () async {
    var cookie = await enter();
    server.newCode();
    expect(server.sessions, 0);
    expect(await text(await get('/', cookie: cookie)), contains('Escribe'));

    cookie = await enter();
    final out = await get('/salir', cookie: cookie);
    await out.drain<void>();
    expect(out.statusCode, HttpStatus.seeOther);
    expect(server.sessions, 0);
  });

  test('al terminar deja de escuchar', () async {
    await server.stop();
    expect(server.running, isFalse);
    await expectLater(
      client.get('127.0.0.1', port, '/'),
      throwsA(isA<SocketException>()),
    );
  });
}

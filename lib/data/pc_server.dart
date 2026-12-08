import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../state/pc_page.dart';

/// Un archivo para descargar desde la PC.
typedef PcFile = ({String name, String mimeType, List<int> bytes});

/// Puerto de "Ver en la PC" (si está ocupado se prueban los siguientes).
const int kPcPort = 8765;

/// Intentos de código equivocados antes de cambiarlo.
const int kPcMaxFails = 5;

/// "Ver en la PC" por Wi-Fi (CLAUDE.md §5v): un servidor HTTP en el teléfono
/// mientras esa pantalla está abierta. Para entrar se escribe el código de 6
/// dígitos que muestra la app; luego el navegador guarda una sesión en una
/// cookie. Solo lee: no cambia nada de la app.
class PcServer extends ChangeNotifier {
  PcServer({required this.dashboard, required this.download, Random? random})
    : _random = random ?? Random.secure() {
    _code = _newCode();
  }

  /// El panel del mes (`null` = el actual).
  final String Function(DateTime? month) dashboard;

  /// Un archivo: `excel`, `csv` (con su año o `null` = todo) o `respaldo`.
  final Future<PcFile?> Function(String what, int? year) download;

  final Random _random;
  HttpServer? _server;
  late String _code;
  final Set<String> _sessions = {};
  int _fails = 0;

  /// El código que se escribe en la PC (6 dígitos).
  String get code => _code;

  /// Navegadores que ya entraron.
  int get sessions => _sessions.length;

  bool get running => _server != null;

  /// Puerto en que escucha (o `null` si no está prendido).
  int? get port => _server?.port;

  String _newCode() =>
      List.generate(6, (_) => _random.nextInt(10)).join();

  String _newToken() => [
    for (var i = 0; i < 32; i++) _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();

  /// Empieza a escuchar en todas las redes del teléfono (o en `address`).
  /// Devuelve el puerto (con `port: 0`, el que elija el sistema).
  Future<int> start({InternetAddress? address, int port = kPcPort}) async {
    if (_server != null) return _server!.port;
    SocketException? last;
    for (var p = port; p < port + (port == 0 ? 1 : 10); p++) {
      try {
        final server = await HttpServer.bind(
          address ?? InternetAddress.anyIPv4,
          p,
        );
        server.autoCompress = true;
        _server = server;
        server.listen((r) => unawaited(_handle(r)));
        notifyListeners();
        return server.port;
      } on SocketException catch (e) {
        last = e;
      }
    }
    throw last ?? const SocketException('No se pudo abrir el puerto');
  }

  /// Apaga el servidor y olvida las sesiones.
  Future<void> stop() async {
    final server = _server;
    _server = null;
    _sessions.clear();
    await server?.close(force: true);
    notifyListeners();
  }

  /// Otro código; los navegadores que ya entraron tienen que volver a
  /// escribirlo.
  void newCode() {
    _code = _newCode();
    _sessions.clear();
    _fails = 0;
    notifyListeners();
  }

  bool _authorized(HttpRequest req) {
    for (final c in req.cookies) {
      if (c.name == 'cc' && _sessions.contains(c.value)) return true;
    }
    return false;
  }

  void _html(HttpResponse res, String html, {int status = HttpStatus.ok}) {
    res
      ..statusCode = status
      ..headers.contentType = ContentType.html
      ..write(html);
  }

  void _redirect(HttpResponse res, String to) {
    res
      ..statusCode = HttpStatus.seeOther
      ..headers.set(HttpHeaders.locationHeader, to);
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    res.headers
      ..set(HttpHeaders.cacheControlHeader, 'no-store')
      ..set('X-Frame-Options', 'DENY')
      ..set('X-Content-Type-Options', 'nosniff')
      ..set('Referrer-Policy', 'no-referrer')
      ..set(
        'Content-Security-Policy',
        "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; "
            "base-uri 'none'; frame-ancestors 'none'",
      );
    try {
      final path = req.uri.path;
      if (req.method == 'POST' && path == '/entrar') {
        await _login(req);
        return;
      }
      if (path == '/salir') {
        for (final c in req.cookies) {
          if (c.name == 'cc') _sessions.remove(c.value);
        }
        res.headers.set(
          HttpHeaders.setCookieHeader,
          'cc=; Path=/; Max-Age=0; HttpOnly; SameSite=Strict',
        );
        _redirect(res, '/');
        notifyListeners();
        return;
      }
      if (!_authorized(req)) {
        if (req.method == 'GET' && path == '/') {
          _html(res, pcLoginHtml());
        } else {
          _redirect(res, '/');
        }
        return;
      }
      switch (path) {
        case '/':
          _html(
            res,
            dashboard(parseYearMonth(req.uri.queryParameters['mes'])),
          );
        case '/descargar':
          final what = req.uri.queryParameters['que'] ?? '';
          final year = int.tryParse(req.uri.queryParameters['anio'] ?? '');
          final file = await download(what, year);
          if (file == null) {
            res.statusCode = HttpStatus.notFound;
            return;
          }
          res.headers
            ..set(HttpHeaders.contentTypeHeader, file.mimeType)
            ..set(
              'Content-Disposition',
              'attachment; filename="${file.name}"',
            );
          res.add(file.bytes);
        default:
          res.statusCode = HttpStatus.notFound;
      }
    } catch (_) {
      res.statusCode = HttpStatus.internalServerError;
    } finally {
      await res.close();
    }
  }

  Future<void> _login(HttpRequest req) async {
    final res = req.response;
    // El formulario es corto: no se lee más de 2 KB.
    final bytes = <int>[];
    await for (final chunk in req) {
      bytes.addAll(chunk);
      if (bytes.length > 2048) break;
    }
    final Map<String, String> form;
    try {
      form = Uri.splitQueryString(utf8.decode(bytes, allowMalformed: true));
    } on FormatException {
      _html(res, pcLoginHtml(error: 'Código incorrecto.'), status: 400);
      return;
    }
    final typed = (form['codigo'] ?? '').replaceAll(RegExp(r'\D'), '');
    if (typed == _code) {
      final token = _newToken();
      _sessions.add(token);
      _fails = 0;
      res.headers.set(
        HttpHeaders.setCookieHeader,
        'cc=$token; Path=/; HttpOnly; SameSite=Strict',
      );
      _redirect(res, '/');
      notifyListeners();
      return;
    }
    _fails++;
    var error = 'Código incorrecto. Revisa el que muestra tu teléfono.';
    if (_fails >= kPcMaxFails) {
      _code = _newCode();
      _fails = 0;
      error =
          'Demasiados intentos: tu teléfono ya muestra un código nuevo.';
      notifyListeners();
    }
    _html(res, pcLoginHtml(error: error), status: HttpStatus.unauthorized);
  }
}

/// Direcciones IPv4 privadas del teléfono (la del Wi-Fi primero), para
/// escribir en el navegador de la PC.
Future<List<String>> localNetworkAddresses() async {
  final List<NetworkInterface> list;
  try {
    list = await NetworkInterface.list(type: InternetAddressType.IPv4);
  } catch (_) {
    return const [];
  }
  bool private(String ip) {
    final p = ip.split('.').map(int.tryParse).toList();
    if (p.length != 4 || p.contains(null)) return false;
    return p[0] == 10 ||
        (p[0] == 192 && p[1] == 168) ||
        (p[0] == 172 && p[1]! >= 16 && p[1]! <= 31);
  }

  final wifi = <String>[];
  final other = <String>[];
  for (final i in list) {
    final isWifi = i.name.startsWith('wlan') || i.name.startsWith('wifi');
    for (final a in i.addresses) {
      if (!private(a.address)) continue;
      (isWifi ? wifi : other).add(a.address);
    }
  }
  return [...wifi, ...other];
}

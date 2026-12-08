import 'package:flutter/services.dart';

import '../state/home_widget_data.dart';

/// El widget de la pantalla de inicio (CLAUDE.md §5u). Las pruebas usan un
/// doble; la app usa [AndroidHomeWidget].
abstract class HomeWidgetGateway {
  /// Cambia lo que muestra el widget (si está puesto).
  Future<void> update(HomeWidgetData data);

  /// La acción con que el widget abrió la app ("gasto"), o `null`. Se borra
  /// al leerla.
  Future<String?> takeLaunchAction();

  /// Lo que pide el widget con la app ya abierta.
  void onAction(void Function(String action) handler);
}

/// Canal `cuentas_claras/widget` de `MainActivity.kt`; el widget es
/// `LibreWidget.kt`.
class AndroidHomeWidget implements HomeWidgetGateway {
  AndroidHomeWidget();

  static const _channel = MethodChannel('cuentas_claras/widget');

  @override
  Future<void> update(HomeWidgetData data) =>
      _channel.invokeMethod<void>('update', data.toMap());

  @override
  Future<String?> takeLaunchAction() =>
      _channel.invokeMethod<String>('takeLaunchAction');

  @override
  void onAction(void Function(String action) handler) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'action' && call.arguments is String) {
        handler(call.arguments as String);
      }
    });
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/app_info.dart';
import 'state/app_state.dart';
import 'ui/home_shell.dart';
import 'ui/theme.dart';
import 'ui/widgets/lock_gate.dart';

const Locale kLocale = Locale('es', 'MX');

class CuentasClarasApp extends StatelessWidget {
  const CuentasClarasApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    // AppScope va por encima de MaterialApp para que las hojas y diálogos
    // (que viven en el Navigator) también lo vean.
    return AppScope(
      state: state,
      child: MaterialApp(
        title: kAppName,
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        locale: kLocale,
        supportedLocales: const [kLocale],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: const HomeShell(),
        // El bloqueo tapa todo, también hojas y diálogos (§5r).
        builder: (context, child) => LockGate(child: child!),
      ),
    );
  }
}

/// Da acceso a [AppState] en todo el árbol.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);

  /// Lee el estado y reconstruye el widget cuando cambia.
  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// Lee el estado sin suscribirse (para callbacks e `initState`).
  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

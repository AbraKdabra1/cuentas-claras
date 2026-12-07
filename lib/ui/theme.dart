import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;

import '../data/models.dart';

const Color kSeedColor = Color(0xFF0F766E);

/// Radio de las tarjetas de cristal.
const double kGlassRadius = 24;

/// Relleno translúcido de los paneles de cristal (CLAUDE.md §5k): blanco
/// lechoso en claro, un velo apenas claro en oscuro.
Color glassFill(Brightness b) => Colors.white.withValues(
  alpha: b == Brightness.dark ? 0.08 : 0.55,
);

/// Borde fino y claro de los paneles de cristal.
Color glassBorder(Brightness b) => Colors.white.withValues(
  alpha: b == Brightness.dark ? 0.14 : 0.80,
);

/// Tema de la app. El cristal tipo iOS (§5k) sale de aquí y de
/// `widgets/glass.dart`: barras y fondos transparentes sobre
/// `GlassBackground`, tarjetas translúcidas con borde claro, diálogos casi
/// opacos (para leerse bien) y hojas con desenfoque (`showGlassSheet`).
ThemeData buildTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(
    seedColor: kSeedColor,
    brightness: brightness,
  );
  final dark = brightness == Brightness.dark;
  final border = BorderSide(color: glassBorder(brightness));
  return ThemeData(
    colorScheme: scheme,
    extensions: [dark ? AppColors.dark : AppColors.light],
    // Barras transparentes sobre el fondo de cristal; que no cambien de color
    // al desplazarse la lista. Íconos de la barra de estado según el tema
    // (con fondo transparente Flutter los pondría blancos en claro).
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarBrightness: brightness,
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      ),
    ),
    cardTheme: CardThemeData(
      color: glassFill(brightness),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(kGlassRadius),
        side: border,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surfaceContainerHigh.withValues(alpha: 0.94),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: border,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surface.withValues(alpha: dark ? 0.55 : 0.50),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      indicatorColor: scheme.primary.withValues(alpha: dark ? 0.28 : 0.16),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    // Cambios de pantalla como en iPhone (§5m): la nueva entra deslizándose
    // desde la derecha y se regresa arrastrando desde el borde izquierdo. Es
    // más ligero que el zoom con desvanecido de Android.
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
}

/// Colores fijos por significado (ingreso verde, gasto rojo, fijo azul,
/// variable ámbar, único morado, ahorro apartado verde azulado), ajustados
/// para claro y oscuro.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.income,
    required this.expense,
    required this.fixed,
    required this.variable,
    required this.oneTime,
    required this.saving,
  });

  final Color income;
  final Color expense;
  final Color fixed;
  final Color variable;
  final Color oneTime;

  /// Apartados y retiros de ahorro.
  final Color saving;

  static const light = AppColors(
    income: Color(0xFF15803D),
    expense: Color(0xFFB91C1C),
    fixed: Color(0xFF1D4ED8),
    variable: Color(0xFFB45309),
    oneTime: Color(0xFF7E22CE),
    saving: Color(0xFF0F766E),
  );

  static const dark = AppColors(
    income: Color(0xFF4ADE80),
    expense: Color(0xFFF87171),
    fixed: Color(0xFF60A5FA),
    variable: Color(0xFFFBBF24),
    oneTime: Color(0xFFC084FC),
    saving: Color(0xFF2DD4BF),
  );

  Color kind(TxnKind k) => switch (k) {
    TxnKind.income => income,
    TxnKind.expense => expense,
    TxnKind.saving || TxnKind.withdrawal => saving,
  };

  Color nature(Nature n) => switch (n) {
    Nature.fixed => fixed,
    Nature.variable => variable,
    Nature.oneTime => oneTime,
  };

  @override
  AppColors copyWith({
    Color? income,
    Color? expense,
    Color? fixed,
    Color? variable,
    Color? oneTime,
    Color? saving,
  }) => AppColors(
    income: income ?? this.income,
    expense: expense ?? this.expense,
    fixed: fixed ?? this.fixed,
    variable: variable ?? this.variable,
    oneTime: oneTime ?? this.oneTime,
    saving: saving ?? this.saving,
  );

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    return AppColors(
      income: Color.lerp(income, other.income, t)!,
      expense: Color.lerp(expense, other.expense, t)!,
      fixed: Color.lerp(fixed, other.fixed, t)!,
      variable: Color.lerp(variable, other.variable, t)!,
      oneTime: Color.lerp(oneTime, other.oneTime, t)!,
      saving: Color.lerp(saving, other.saving, t)!,
    );
  }
}

extension AppColorsContext on BuildContext {
  AppColors get appColors => Theme.of(this).extension<AppColors>()!;
}

/// Cifras alineadas en columnas (todos los dígitos del mismo ancho).
const List<FontFeature> kTabularFigures = [FontFeature.tabularFigures()];

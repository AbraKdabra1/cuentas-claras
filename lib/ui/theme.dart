import 'package:flutter/material.dart';

import '../data/models.dart';

const Color kSeedColor = Color(0xFF0F766E);

ThemeData buildTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(
    seedColor: kSeedColor,
    brightness: brightness,
  );
  return ThemeData(
    colorScheme: scheme,
    extensions: [
      brightness == Brightness.light ? AppColors.light : AppColors.dark,
    ],
    // Cada pestaña tiene su propia barra; que no cambie de color al
    // desplazarse otra lista.
    appBarTheme: const AppBarTheme(scrolledUnderElevation: 0),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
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

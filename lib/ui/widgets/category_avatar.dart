import 'package:flutter/material.dart';

import '../../data/models.dart';

/// Íconos de categoría. Es un mapa fijo a constantes `Icons.*_rounded`:
/// construir `IconData` dinámicamente rompe el tree-shaking del build release.
/// La clave es lo que se guarda en la BD; no cambies las existentes.
const Map<String, IconData> kCategoryIcons = {
  'home': Icons.home_rounded,
  'bolt': Icons.bolt_rounded,
  'cart': Icons.shopping_cart_rounded,
  'restaurant': Icons.restaurant_rounded,
  'coffee': Icons.local_cafe_rounded,
  'bus': Icons.directions_bus_rounded,
  'car': Icons.directions_car_rounded,
  'gas': Icons.local_gas_station_rounded,
  'flight': Icons.flight_rounded,
  'health': Icons.local_hospital_rounded,
  'medication': Icons.medication_rounded,
  'fitness': Icons.fitness_center_rounded,
  'spa': Icons.spa_rounded,
  'school': Icons.school_rounded,
  'child': Icons.child_care_rounded,
  'subscriptions': Icons.subscriptions_rounded,
  'phone': Icons.phone_android_rounded,
  'wifi': Icons.wifi_rounded,
  'water': Icons.water_drop_rounded,
  'checkroom': Icons.checkroom_rounded,
  'laundry': Icons.local_laundry_service_rounded,
  'shopping': Icons.shopping_bag_rounded,
  'movie': Icons.movie_rounded,
  'games': Icons.sports_esports_rounded,
  'party': Icons.celebration_rounded,
  'pets': Icons.pets_rounded,
  'gift': Icons.card_giftcard_rounded,
  'charity': Icons.volunteer_activism_rounded,
  'tools': Icons.build_rounded,
  'credit_card': Icons.credit_card_rounded,
  'bank': Icons.account_balance_rounded,
  'savings': Icons.savings_rounded,
  'work': Icons.work_rounded,
  'laptop': Icons.laptop_rounded,
  'star': Icons.star_rounded,
  'store': Icons.store_rounded,
  'trending_up': Icons.trending_up_rounded,
  'replay': Icons.replay_rounded,
  'payments': Icons.payments_rounded,
  'money': Icons.attach_money_rounded,
  'more': Icons.more_horiz_rounded,
  // Subcategorías de la v7 (§5n).
  'fire': Icons.local_fire_department_rounded,
  'cleaning': Icons.cleaning_services_rounded,
  'delivery': Icons.delivery_dining_rounded,
  'taxi': Icons.local_taxi_rounded,
  'parking': Icons.local_parking_rounded,
  'shield': Icons.shield_rounded,
  'document': Icons.description_rounded,
  'insurance': Icons.health_and_safety_rounded,
  'book': Icons.menu_book_rounded,
  'course': Icons.cast_for_education_rounded,
  'tv': Icons.live_tv_rounded,
  'apps': Icons.apps_rounded,
  'membership': Icons.card_membership_rounded,
  'person': Icons.person_rounded,
};

IconData categoryIcon(String key) => kCategoryIcons[key] ?? Icons.label_rounded;

/// "Gastos", "Ingresos" o "Ahorro" (pestañas y encabezados de categorías).
String categoryKindTitle(TxnKind kind) => switch (kind.categoryKind) {
  TxnKind.expense => 'Gastos',
  TxnKind.income => 'Ingresos',
  _ => 'Ahorro',
};

/// Color de la categoría, aclarado en tema oscuro para que se lea.
Color categoryColor(BuildContext context, Category? c) {
  final base = c == null ? Colors.grey : Color(c.color);
  return Theme.of(context).brightness == Brightness.dark
      ? Color.lerp(base, Colors.white, 0.35)!
      : base;
}

/// Círculo con el ícono de la categoría.
class CategoryAvatar extends StatelessWidget {
  const CategoryAvatar({super.key, required this.category, this.size = 40});

  final Category? category;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = categoryColor(context, category);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        shape: BoxShape.circle,
      ),
      child: Icon(
        category == null
            ? Icons.help_outline_rounded
            : categoryIcon(category!.icon),
        color: color,
        size: size * 0.55,
      ),
    );
  }
}

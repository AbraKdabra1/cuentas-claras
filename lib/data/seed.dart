import 'models.dart';

/// Categorías con las que arranca la app (se siembran en `onCreate`).
/// Sin presupuestos precargados y sin "Ahorro": lo que no se gasta es el ahorro.
const List<({String name, String icon, int color})> kSeedExpenseCategories = [
  (name: 'Vivienda', icon: 'home', color: 0xFF5C6BC0),
  (
    name: 'Servicios (luz, agua, gas, internet)',
    icon: 'bolt',
    color: 0xFFF9A825,
  ),
  (name: 'Súper y despensa', icon: 'cart', color: 0xFF43A047),
  (name: 'Comida fuera', icon: 'restaurant', color: 0xFFEF6C00),
  (name: 'Transporte', icon: 'bus', color: 0xFF039BE5),
  (name: 'Vehículo (moto/auto)', icon: 'car', color: 0xFF546E7A),
  (name: 'Salud', icon: 'health', color: 0xFFE53935),
  (name: 'Escuela', icon: 'school', color: 0xFF8E24AA),
  (name: 'Suscripciones', icon: 'subscriptions', color: 0xFFD81B60),
  (name: 'Ropa y cuidado personal', icon: 'checkroom', color: 0xFFAD1457),
  (name: 'Entretenimiento', icon: 'movie', color: 0xFF7E57C2),
  (name: 'Mascotas', icon: 'pets', color: 0xFF8D6E63),
  (name: 'Regalos', icon: 'gift', color: 0xFFEC407A),
  (name: 'Deudas y tarjetas', icon: 'credit_card', color: 0xFF6D4C41),
  (name: 'Otros', icon: 'more', color: 0xFF757575),
];

const List<({String name, String icon, int color})> kSeedIncomeCategories = [
  (name: 'Sueldo', icon: 'work', color: 0xFF2E7D32),
  (name: 'Honorarios / freelance', icon: 'laptop', color: 0xFF00897B),
  (name: 'Bonos y aguinaldo', icon: 'star', color: 0xFFF9A825),
  (name: 'Ventas', icon: 'store', color: 0xFF1E88E5),
  (name: 'Rendimientos', icon: 'trending_up', color: 0xFF00ACC1),
  (name: 'Regalos recibidos', icon: 'gift', color: 0xFFEC407A),
  (name: 'Reembolsos', icon: 'replay', color: 0xFF7CB342),
  (name: 'Otros ingresos', icon: 'payments', color: 0xFF757575),
];

List<Category> seedCategories() => [
  for (final (i, c) in kSeedExpenseCategories.indexed)
    Category(
      name: c.name,
      kind: TxnKind.expense,
      icon: c.icon,
      color: c.color,
      sort: i,
    ),
  for (final (i, c) in kSeedIncomeCategories.indexed)
    Category(
      name: c.name,
      kind: TxnKind.income,
      icon: c.icon,
      color: c.color,
      sort: i,
    ),
];

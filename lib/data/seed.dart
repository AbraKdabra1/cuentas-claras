import 'models.dart';

/// Categorías de la v1 (se siembran en `onCreate` y luego las migraciones
/// las ponen al día: la v3 agrega "Ahorro" y la v7 las agrupa con
/// [kCategoryGroupsV7]). No las cambies: la v7 reconoce las viejas por nombre.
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

/// Subcategoría de [kCategoryGroupsV7]. `from`: categoría de la v1 que se
/// convierte en ella (se renombra y conserva sus movimientos).
typedef SeedSubcategory = ({String name, String icon, String? from});

/// Grupo de la v7 (§5n). `replaces`: categorías generales de la v1 que se
/// reparten en sus subcategorías; si tienen movimientos, fijos o presupuesto
/// se quedan como una subcategoría más (ver `keptSubcategoryName`), y si no,
/// se borran.
typedef SeedGroup = ({
  String name,
  String icon,
  int color,
  List<SeedSubcategory> subs,
  List<String> replaces,
});

/// La categoría cuyos gastos fijos son suscripciones (§5ah).
const String kSubscriptionsCategory = 'Suscripciones';

/// Categorías de gastos con subcategorías (pedido el 7-dic-2026, §5n).
/// Mascotas, Regalos, Deudas y tarjetas y Otros siguen sin subcategorías.
const List<SeedGroup> kCategoryGroupsV7 = [
  (
    name: 'Hogar',
    icon: 'home',
    color: 0xFF5C6BC0,
    subs: [
      (name: 'Renta', icon: 'home', from: 'Vivienda'),
      (name: 'Despensa', icon: 'cart', from: 'Súper y despensa'),
      (name: 'Luz', icon: 'bolt', from: null),
      (name: 'Agua', icon: 'water', from: null),
      (name: 'Gas', icon: 'fire', from: null),
      (name: 'Internet y teléfono', icon: 'wifi', from: null),
      (name: 'Limpieza y mantenimiento', icon: 'cleaning', from: null),
    ],
    replaces: ['Servicios (luz, agua, gas, internet)'],
  ),
  (
    name: 'Comida',
    icon: 'restaurant',
    color: 0xFFEF6C00,
    subs: [
      (name: 'Restaurantes', icon: 'restaurant', from: 'Comida fuera'),
      (name: 'Antojos y café', icon: 'coffee', from: null),
      (name: 'A domicilio', icon: 'delivery', from: null),
    ],
    replaces: [],
  ),
  (
    name: 'Transporte',
    icon: 'bus',
    color: 0xFF039BE5,
    subs: [
      (name: 'Transporte público', icon: 'bus', from: null),
      (name: 'Gasolina', icon: 'gas', from: null),
      (name: 'Taxi y apps', icon: 'taxi', from: null),
      (name: 'Casetas y estacionamiento', icon: 'parking', from: null),
    ],
    replaces: ['Transporte'],
  ),
  (
    name: 'Vehículo',
    icon: 'car',
    color: 0xFF546E7A,
    subs: [
      (name: 'Mantenimiento y refacciones', icon: 'tools', from: null),
      (name: 'Seguro', icon: 'shield', from: null),
      (name: 'Trámites', icon: 'document', from: null),
    ],
    replaces: ['Vehículo (moto/auto)'],
  ),
  (
    name: 'Salud',
    icon: 'health',
    color: 0xFFE53935,
    subs: [
      (name: 'Consultas', icon: 'health', from: null),
      (name: 'Medicinas', icon: 'medication', from: null),
      (name: 'Seguro médico', icon: 'insurance', from: null),
    ],
    replaces: ['Salud'],
  ),
  (
    name: 'Educación',
    icon: 'school',
    color: 0xFF8E24AA,
    subs: [
      (name: 'Colegiatura', icon: 'school', from: null),
      (name: 'Libros y material', icon: 'book', from: null),
      (name: 'Cursos', icon: 'course', from: null),
    ],
    replaces: ['Escuela'],
  ),
  (
    name: 'Suscripciones',
    icon: 'subscriptions',
    color: 0xFFD81B60,
    subs: [
      (name: 'Streaming', icon: 'tv', from: null),
      (name: 'Apps y software', icon: 'apps', from: null),
      (name: 'Membresías', icon: 'membership', from: null),
    ],
    replaces: ['Suscripciones'],
  ),
  (
    name: 'Personal',
    icon: 'person',
    color: 0xFFAD1457,
    subs: [
      (name: 'Ropa', icon: 'checkroom', from: null),
      (name: 'Cuidado personal', icon: 'spa', from: null),
      (name: 'Gimnasio', icon: 'fitness', from: null),
    ],
    replaces: ['Ropa y cuidado personal'],
  ),
  (
    name: 'Ocio',
    icon: 'movie',
    color: 0xFF7E57C2,
    subs: [
      (name: 'Salidas', icon: 'party', from: null),
      (name: 'Viajes', icon: 'flight', from: null),
      (name: 'Hobbies', icon: 'games', from: null),
    ],
    replaces: ['Entretenimiento'],
  ),
];

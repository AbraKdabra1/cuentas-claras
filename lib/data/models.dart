import '../core/dates.dart';
import '../core/recurrence.dart';

enum TxnKind {
  expense('expense', 'Gasto'),
  income('income', 'Ingreso');

  const TxnKind(this.code, this.label);
  final String code;
  final String label;

  static TxnKind fromCode(String code) => TxnKind.values.firstWhere(
    (k) => k.code == code,
    orElse: () => throw FormatException('Tipo desconocido', code),
  );
}

/// Naturaleza del movimiento: Fijo / Variable / Único.
enum Nature {
  fixed('fixed', 'Fijo'),
  variable('variable', 'Variable'),
  oneTime('one_time', 'Único');

  const Nature(this.code, this.label);
  final String code;
  final String label;

  static Nature fromCode(String code) => Nature.values.firstWhere(
    (n) => n.code == code,
    orElse: () => throw FormatException('Naturaleza desconocida', code),
  );
}

int _int(Object? v) => (v as num).toInt();
int? _intOrNull(Object? v) => v == null ? null : (v as num).toInt();

class Category {
  const Category({
    this.id,
    required this.name,
    required this.kind,
    required this.icon,
    required this.color,
    this.budgetCents,
    this.sort = 0,
    this.archived = false,
  });

  final int? id;
  final String name;
  final TxnKind kind;

  /// Clave del mapa de íconos de la UI.
  final String icon;

  /// ARGB.
  final int color;

  /// Presupuesto mensual (solo gastos), opcional.
  final int? budgetCents;
  final int sort;
  final bool archived;

  Category copyWith({
    int? id,
    String? name,
    TxnKind? kind,
    String? icon,
    int? color,
    int? Function()? budgetCents,
    int? sort,
    bool? archived,
  }) => Category(
    id: id ?? this.id,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    icon: icon ?? this.icon,
    color: color ?? this.color,
    budgetCents: budgetCents != null ? budgetCents() : this.budgetCents,
    sort: sort ?? this.sort,
    archived: archived ?? this.archived,
  );

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'name': name,
    'kind': kind.code,
    'icon': icon,
    'color': color,
    'budget_cents': budgetCents,
    'sort': sort,
    'archived': archived ? 1 : 0,
  };

  factory Category.fromMap(Map<String, Object?> m) => Category(
    id: _intOrNull(m['id']),
    name: m['name'] as String,
    kind: TxnKind.fromCode(m['kind'] as String),
    icon: m['icon'] as String,
    color: _int(m['color']),
    budgetCents: _intOrNull(m['budget_cents']),
    sort: _intOrNull(m['sort']) ?? 0,
    archived: (_intOrNull(m['archived']) ?? 0) != 0,
  );
}

/// Un "Fijo": movimiento que se repite y se registra solo.
class Recurring {
  const Recurring({
    this.id,
    required this.name,
    required this.kind,
    required this.categoryId,
    required this.amountCents,
    required this.frequency,
    required this.day,
    required this.startDate,
    this.endDate,
    this.active = true,
    this.generatedUntil,
    this.note,
  });

  final int? id;
  final String name;
  final TxnKind kind;
  final int categoryId;
  final int amountCents;
  final Frequency frequency;

  /// Día de cobro; sale de [startDate].
  final int day;

  /// Primer pago.
  final DateTime startDate;

  /// Último día posible (inclusivo), opcional.
  final DateTime? endDate;
  final bool active;

  /// Último día ya procesado por la generación automática.
  final DateTime? generatedUntil;
  final String? note;

  int get monthlyCents => monthlyEquivalent(amountCents, frequency);

  String get frequencyText => describeFrequency(frequency, day, startDate);

  /// Próximo pago a partir de `from` (inclusivo), o `null` si ya terminó.
  DateTime? nextFrom(DateTime from) =>
      nextOccurrence(frequency, day, startDate, endDate, from);

  Recurring copyWith({
    int? id,
    String? name,
    TxnKind? kind,
    int? categoryId,
    int? amountCents,
    Frequency? frequency,
    int? day,
    DateTime? startDate,
    DateTime? Function()? endDate,
    bool? active,
    DateTime? Function()? generatedUntil,
    String? Function()? note,
  }) => Recurring(
    id: id ?? this.id,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    categoryId: categoryId ?? this.categoryId,
    amountCents: amountCents ?? this.amountCents,
    frequency: frequency ?? this.frequency,
    day: day ?? this.day,
    startDate: startDate ?? this.startDate,
    endDate: endDate != null ? endDate() : this.endDate,
    active: active ?? this.active,
    generatedUntil: generatedUntil != null
        ? generatedUntil()
        : this.generatedUntil,
    note: note != null ? note() : this.note,
  );

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'name': name,
    'kind': kind.code,
    'category_id': categoryId,
    'amount_cents': amountCents,
    'frequency': frequency.code,
    'day': day,
    'start_date': toYmd(startDate),
    'end_date': endDate == null ? null : toYmd(endDate!),
    'active': active ? 1 : 0,
    'generated_until': generatedUntil == null ? null : toYmd(generatedUntil!),
    'note': note,
  };

  factory Recurring.fromMap(Map<String, Object?> m) => Recurring(
    id: _intOrNull(m['id']),
    name: m['name'] as String,
    kind: TxnKind.fromCode(m['kind'] as String),
    categoryId: _int(m['category_id']),
    amountCents: _int(m['amount_cents']),
    frequency: Frequency.fromCode(m['frequency'] as String),
    day: _int(m['day']),
    startDate: parseYmd(m['start_date'] as String),
    endDate: tryParseYmd(m['end_date'] as String?),
    active: (_intOrNull(m['active']) ?? 1) != 0,
    generatedUntil: tryParseYmd(m['generated_until'] as String?),
    note: m['note'] as String?,
  );
}

/// Un movimiento (gasto o ingreso).
class Txn {
  const Txn({
    this.id,
    required this.date,
    required this.kind,
    required this.nature,
    required this.categoryId,
    required this.amountCents,
    this.note,
    this.recurringId,
    required this.createdAt,
  });

  final int? id;
  final DateTime date;
  final TxnKind kind;
  final Nature nature;
  final int categoryId;

  /// Siempre positivo; el signo lo da [kind].
  final int amountCents;
  final String? note;

  /// Si lo generó un fijo.
  final int? recurringId;
  final DateTime createdAt;

  bool get isExpense => kind == TxnKind.expense;

  /// Monto con signo: negativo si es gasto.
  int get signedCents => isExpense ? -amountCents : amountCents;

  Txn copyWith({
    int? Function()? id,
    DateTime? date,
    TxnKind? kind,
    Nature? nature,
    int? categoryId,
    int? amountCents,
    String? Function()? note,
    int? Function()? recurringId,
    DateTime? createdAt,
  }) => Txn(
    id: id != null ? id() : this.id,
    date: date ?? this.date,
    kind: kind ?? this.kind,
    nature: nature ?? this.nature,
    categoryId: categoryId ?? this.categoryId,
    amountCents: amountCents ?? this.amountCents,
    note: note != null ? note() : this.note,
    recurringId: recurringId != null ? recurringId() : this.recurringId,
    createdAt: createdAt ?? this.createdAt,
  );

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'date': toYmd(date),
    'kind': kind.code,
    'nature': nature.code,
    'category_id': categoryId,
    'amount_cents': amountCents,
    'note': note,
    'recurring_id': recurringId,
    'created_at': createdAt.toIso8601String(),
  };

  factory Txn.fromMap(Map<String, Object?> m) => Txn(
    id: _intOrNull(m['id']),
    date: parseYmd(m['date'] as String),
    kind: TxnKind.fromCode(m['kind'] as String),
    nature: Nature.fromCode(m['nature'] as String),
    categoryId: _int(m['category_id']),
    amountCents: _int(m['amount_cents']),
    note: m['note'] as String?,
    recurringId: _intOrNull(m['recurring_id']),
    createdAt: DateTime.parse(m['created_at'] as String),
  );
}

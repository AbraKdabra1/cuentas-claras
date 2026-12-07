import '../core/dates.dart';
import '../core/periods.dart';
import '../core/recurrence.dart';

enum TxnKind {
  expense('expense', 'Gasto'),
  income('income', 'Ingreso'),

  /// Apartado de ahorro: no es gasto; baja lo disponible para gastar.
  saving('saving', 'Apartado'),

  /// Retiro de lo apartado: no es ingreso; vuelve a lo disponible.
  withdrawal('withdrawal', 'Retiro de ahorro');

  const TxnKind(this.code, this.label);
  final String code;
  final String label;

  /// Tipos que tienen categorías propias (los retiros usan las de ahorro).
  static const categoryKinds = [expense, income, saving];

  /// Tipo de categoría que usa este movimiento.
  TxnKind get categoryKind => this == withdrawal ? saving : this;

  /// Apartado o retiro: mueve dinero entre lo disponible y lo apartado.
  bool get isSavings => this == saving || this == withdrawal;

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
    this.parentId,
  });

  final int? id;
  final String name;
  final TxnKind kind;

  /// Categoría principal de una subcategoría (§5n); `null` = principal. Solo
  /// hay dos niveles, y una categoría con subcategorías no tiene movimientos
  /// propios: todo movimiento va a una subcategoría o a una principal sin
  /// subcategorías.
  final int? parentId;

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
    int? Function()? parentId,
  }) => Category(
    id: id ?? this.id,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    icon: icon ?? this.icon,
    color: color ?? this.color,
    budgetCents: budgetCents != null ? budgetCents() : this.budgetCents,
    sort: sort ?? this.sort,
    archived: archived ?? this.archived,
    parentId: parentId != null ? parentId() : this.parentId,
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
    'parent_id': parentId,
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
    parentId: _intOrNull(m['parent_id']),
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
    this.debtId,
    this.manual = false,
  });

  final int? id;
  final String name;
  final TxnKind kind;
  final int categoryId;
  final int amountCents;
  final Frequency frequency;

  /// Deuda a la que abonan (o con la que se pagan) sus movimientos generados.
  final int? debtId;

  /// Cobro manual (§5f): no se registra solo; cada cobro se registra con
  /// "Me pagaron" y su calendario solo marca la fecha habitual.
  final bool manual;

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
    int? Function()? debtId,
    bool? manual,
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
    debtId: debtId != null ? debtId() : this.debtId,
    manual: manual ?? this.manual,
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
    'debt_id': debtId,
    'manual': manual ? 1 : 0,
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
    debtId: _intOrNull(m['debt_id']),
    // Los respaldos de antes de la v5 no lo traen.
    manual: (_intOrNull(m['manual']) ?? 0) != 0,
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
    this.debtId,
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

  /// Deuda ligada (solo gastos): abono o, si es tarjeta, compra con ella.
  final int? debtId;

  bool get isExpense => kind == TxnKind.expense;

  /// Efecto en lo disponible para gastar: ingreso y retiro de ahorro suman;
  /// gasto y apartado restan.
  int get signedCents => switch (kind) {
    TxnKind.income || TxnKind.withdrawal => amountCents,
    TxnKind.expense || TxnKind.saving => -amountCents,
  };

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
    int? Function()? debtId,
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
    debtId: debtId != null ? debtId() : this.debtId,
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
    'debt_id': debtId,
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
    debtId: _intOrNull(m['debt_id']),
  );
}

enum DebtType {
  loan('loan', 'Préstamo'),
  msi('msi', 'Meses sin intereses'),
  card('card', 'Tarjeta de crédito'),
  person('person', 'Deuda con persona');

  const DebtType(this.code, this.label);
  final String code;
  final String label;

  /// En tarjetas, un gasto ligado es una compra y **sube** el saldo; en las
  /// demás es un abono y lo baja.
  bool get expenseIncreasesBalance => this == DebtType.card;

  /// Préstamos y MSI se pagan en un número de pagos con un fijo ligado.
  bool get hasPaymentPlan => this == DebtType.loan || this == DebtType.msi;

  static DebtType fromCode(String code) => DebtType.values.firstWhere(
    (t) => t.code == code,
    orElse: () => throw FormatException('Tipo de deuda desconocido', code),
  );
}

/// Una deuda: préstamo, compra a meses, tarjeta de crédito o con una persona.
class Debt {
  const Debt({
    this.id,
    required this.name,
    required this.type,
    required this.openingCents,
    required this.openingDate,
    this.installments,
    this.limitCents,
    this.closed = false,
    this.note,
    this.cutDay,
    this.dueDays = kDefaultDueDays,
  });

  /// Días del corte a la fecha límite si no se dice otra cosa (§5h).
  static const int kDefaultDueDays = 20;

  final int? id;
  final String name;
  final DebtType type;

  /// Tarjeta: día de corte (1–31); `null` = sin configurar (§5h).
  final int? cutDay;

  /// Tarjeta: días del corte a la fecha límite sugerida.
  final int dueDays;

  /// Tarjeta con día de corte: tiene ciclos (§5h).
  bool get isConfiguredCard => type == DebtType.card && cutDay != null;

  /// Saldo al empezar a seguirla (con intereses si aplica).
  final int openingCents;

  /// Desde esta fecha cuentan sus movimientos; lo anterior ya está en el
  /// saldo inicial.
  final DateTime openingDate;

  /// Préstamo/MSI: número de pagos desde [openingDate], opcional.
  final int? installments;

  /// Tarjeta: límite de crédito, opcional.
  final int? limitCents;

  /// Liquidada (se archiva; su historial se conserva).
  final bool closed;
  final String? note;

  Debt copyWith({
    int? id,
    String? name,
    DebtType? type,
    int? openingCents,
    DateTime? openingDate,
    int? Function()? installments,
    int? Function()? limitCents,
    bool? closed,
    String? Function()? note,
    int? Function()? cutDay,
    int? dueDays,
  }) => Debt(
    id: id ?? this.id,
    name: name ?? this.name,
    type: type ?? this.type,
    openingCents: openingCents ?? this.openingCents,
    openingDate: openingDate ?? this.openingDate,
    installments: installments != null ? installments() : this.installments,
    limitCents: limitCents != null ? limitCents() : this.limitCents,
    closed: closed ?? this.closed,
    note: note != null ? note() : this.note,
    cutDay: cutDay != null ? cutDay() : this.cutDay,
    dueDays: dueDays ?? this.dueDays,
  );

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'name': name,
    'type': type.code,
    'opening_cents': openingCents,
    'opening_date': toYmd(openingDate),
    'installments': installments,
    'limit_cents': limitCents,
    'closed': closed ? 1 : 0,
    'note': note,
    'cut_day': cutDay,
    'due_days': dueDays,
  };

  factory Debt.fromMap(Map<String, Object?> m) => Debt(
    id: _intOrNull(m['id']),
    name: m['name'] as String,
    type: DebtType.fromCode(m['type'] as String),
    openingCents: _int(m['opening_cents']),
    openingDate: parseYmd(m['opening_date'] as String),
    installments: _intOrNull(m['installments']),
    limitCents: _intOrNull(m['limit_cents']),
    closed: (_intOrNull(m['closed']) ?? 0) != 0,
    note: m['note'] as String?,
    // Los respaldos de antes de la v6 no los traen.
    cutDay: _intOrNull(m['cut_day']),
    dueDays: _intOrNull(m['due_days']) ?? kDefaultDueDays,
  );
}

/// Un ciclo (estado de cuenta) de una tarjeta de crédito (CLAUDE.md §5h): va
/// del día siguiente al corte anterior a su [cutDate]. Su estado y sus montos
/// se calculan (ver `card_stats.dart`).
class CardCycle {
  const CardCycle({
    this.id,
    required this.debtId,
    required this.cutDate,
    required this.dueDate,
    this.dueManual = false,
    this.realCents,
  });

  final int? id;
  final int debtId;
  final DateTime cutDate;

  /// Fecha límite de pago.
  final DateTime dueDate;

  /// La fecha límite se editó a mano: ya no se recalcula.
  final bool dueManual;

  /// "Pago para no generar intereses" del estado de cuenta; `null` = solo
  /// estimado.
  final int? realCents;

  CardCycle copyWith({
    DateTime? dueDate,
    bool? dueManual,
    int? Function()? realCents,
  }) => CardCycle(
    id: id,
    debtId: debtId,
    cutDate: cutDate,
    dueDate: dueDate ?? this.dueDate,
    dueManual: dueManual ?? this.dueManual,
    realCents: realCents != null ? realCents() : this.realCents,
  );

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'debt_id': debtId,
    'cut_date': toYmd(cutDate),
    'due_date': toYmd(dueDate),
    'due_manual': dueManual ? 1 : 0,
    'real_cents': realCents,
  };

  factory CardCycle.fromMap(Map<String, Object?> m) => CardCycle(
    id: _intOrNull(m['id']),
    debtId: _int(m['debt_id']),
    cutDate: parseYmd(m['cut_date'] as String),
    dueDate: parseYmd(m['due_date'] as String),
    dueManual: (_intOrNull(m['due_manual']) ?? 0) != 0,
    realCents: _intOrNull(m['real_cents']),
  );
}

enum DebtMoveKind {
  /// Pago que baja el saldo pero no cuenta como gasto (p. ej. pagar la
  /// tarjeta, cuyas compras ya se contaron).
  payment('payment', 'Pago'),

  /// Sube el saldo sin ser ingreso (p. ej. "me prestó más").
  charge('charge', 'Préstamo adicional'),

  /// Corrección para que el saldo coincida con el estado de cuenta.
  adjust('adjust', 'Ajuste de saldo');

  const DebtMoveKind(this.code, this.label);
  final String code;
  final String label;

  static DebtMoveKind fromCode(String code) => DebtMoveKind.values.firstWhere(
    (k) => k.code == code,
    orElse: () =>
        throw FormatException('Movimiento de deuda desconocido', code),
  );
}

/// Cambio en el saldo de una deuda que **no** es gasto ni ingreso.
class DebtMove {
  const DebtMove({
    this.id,
    required this.debtId,
    required this.date,
    required this.kind,
    required this.amountCents,
    this.note,
    required this.createdAt,
  });

  final int? id;
  final int debtId;
  final DateTime date;
  final DebtMoveKind kind;

  /// Con signo: positivo sube la deuda, negativo la baja.
  final int amountCents;
  final String? note;
  final DateTime createdAt;

  DebtMove copyWith({
    DateTime? date,
    int? amountCents,
    String? Function()? note,
  }) => DebtMove(
    id: id,
    debtId: debtId,
    date: date ?? this.date,
    kind: kind,
    amountCents: amountCents ?? this.amountCents,
    note: note != null ? note() : this.note,
    createdAt: createdAt,
  );

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'debt_id': debtId,
    'date': toYmd(date),
    'kind': kind.code,
    'amount_cents': amountCents,
    'note': note,
    'created_at': createdAt.toIso8601String(),
  };

  factory DebtMove.fromMap(Map<String, Object?> m) => DebtMove(
    id: _intOrNull(m['id']),
    debtId: _int(m['debt_id']),
    date: parseYmd(m['date'] as String),
    kind: DebtMoveKind.fromCode(m['kind'] as String),
    amountCents: _int(m['amount_cents']),
    note: m['note'] as String?,
    createdAt: DateTime.parse(m['created_at'] as String),
  );
}

/// Qué se hizo con el sobrante de un periodo al cerrarlo (§5f).
enum Leftover {
  /// Pasó al periodo siguiente.
  carry('carry'),

  /// Se mandó a ahorro con un apartado.
  saving('saving');

  const Leftover(this.code);
  final String code;

  static Leftover? fromCode(String? code) => code == null
      ? null
      : Leftover.values.firstWhere(
          (l) => l.code == code,
          orElse: () => throw FormatException('Sobrante desconocido', code),
        );
}

/// Un periodo de cobro a cobro (CLAUDE.md §5f): del día del cobro que lo
/// abrió al día antes del siguiente. Sus límites y lo que pasó del anterior
/// los recalcula el repositorio.
class Period {
  const Period({
    this.id,
    required this.startDate,
    this.endDate,
    required this.incomeTxnId,
    this.carryCents = 0,
    this.leftover,
  });

  final int? id;
  final DateTime startDate;

  /// Último día (inclusivo); `null` = abierto.
  final DateTime? endDate;

  /// El ingreso registrado con "Me pagaron".
  final int incomeTxnId;

  /// Lo que pasó del periodo anterior (negativo = faltó).
  final int carryCents;

  /// Qué se hizo con su sobrante al cerrarlo; `null` = se pasó.
  final Leftover? leftover;

  bool get isOpen => endDate == null;

  bool contains(DateTime d) =>
      !d.isBefore(startDate) && (endDate == null || !d.isAfter(endDate!));

  PeriodBounds get bounds => (start: startDate, end: endDate);

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'start_date': toYmd(startDate),
    'end_date': endDate == null ? null : toYmd(endDate!),
    'income_txn_id': incomeTxnId,
    'carry_cents': carryCents,
    'leftover': leftover?.code,
  };

  factory Period.fromMap(Map<String, Object?> m) => Period(
    id: _intOrNull(m['id']),
    startDate: parseYmd(m['start_date'] as String),
    endDate: tryParseYmd(m['end_date'] as String?),
    incomeTxnId: _int(m['income_txn_id']),
    carryCents: _intOrNull(m['carry_cents']) ?? 0,
    leftover: Leftover.fromCode(m['leftover'] as String?),
  );
}

/// Palomita de la quincena: "ya aparté mi parte de este fijo en esta
/// quincena" (CLAUDE.md §5d; retirada en la fase 11 y de vuelta en la 12).
/// Solo es un registro: no es un movimiento.
class SetAside {
  const SetAside({
    this.id,
    required this.recurringId,
    required this.quincena,
    required this.amountCents,
    required this.createdAt,
  });

  final int? id;
  final int recurringId;

  /// Clave de la quincena: `yyyy-MM-1` o `yyyy-MM-2`.
  final String quincena;

  /// La parte que tocaba al palomear.
  final int amountCents;
  final DateTime createdAt;

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'recurring_id': recurringId,
    'quincena': quincena,
    'amount_cents': amountCents,
    'created_at': createdAt.toIso8601String(),
  };

  factory SetAside.fromMap(Map<String, Object?> m) => SetAside(
    id: _intOrNull(m['id']),
    recurringId: _int(m['recurring_id']),
    quincena: m['quincena'] as String,
    amountCents: _int(m['amount_cents']),
    createdAt: DateTime.parse(m['created_at'] as String),
  );
}

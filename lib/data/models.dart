import '../core/card_cycles.dart';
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
    this.accountId,
    this.toAccountId,
    this.goalId,
    this.subscription = false,
  });

  final int? id;
  final String name;
  final TxnKind kind;
  final int categoryId;
  final int amountCents;
  final Frequency frequency;

  /// Gasto fijo que es una suscripción (§5ah): se suma con las demás y se
  /// avisa si sube.
  final bool subscription;

  /// Cuenta de sus movimientos (§5o): a dónde entra un ingreso, de dónde sale
  /// un gasto o un apartado. `null` = la principal al generarse.
  final int? accountId;

  /// Apartado: cuenta de ahorro a la que va. `null` = la primera de ahorro.
  final int? toAccountId;

  /// Apartado: la meta para la que es (§5aa).
  final int? goalId;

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
    int? Function()? accountId,
    int? Function()? toAccountId,
    int? Function()? goalId,
    bool? subscription,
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
    accountId: accountId != null ? accountId() : this.accountId,
    toAccountId: toAccountId != null ? toAccountId() : this.toAccountId,
    goalId: goalId != null ? goalId() : this.goalId,
    subscription: subscription ?? this.subscription,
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
    'account_id': accountId,
    'to_account_id': toAccountId,
    'goal_id': goalId,
    'subscription': subscription ? 1 : 0,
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
    // Los de antes de la v8 no las traen.
    accountId: _intOrNull(m['account_id']),
    toAccountId: _intOrNull(m['to_account_id']),
    goalId: _intOrNull(m['goal_id']),
    // Los de antes de la v16 no lo traen: se marcan al restaurar.
    subscription: (_intOrNull(m['subscription']) ?? 0) != 0,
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
    this.accountId,
    this.toAccountId,
    this.planId,
    this.currency,
    this.foreignCents,
    this.rateE4,
    this.goalId,
    this.splitId,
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

  /// Cuenta (§5o): a la que entra un ingreso, de la que sale un gasto, o de
  /// la que sale un apartado o un retiro. `null` = sin cuenta.
  final int? accountId;

  /// Apartado o retiro: cuenta a la que llega.
  final int? toAccountId;

  /// Mensualidad o abono que registró una compra a meses o a abonos (§5p).
  final int? planId;

  /// Capturado en otra moneda (§5t): su código ("USD"), el monto en esa
  /// moneda (centésimas) y el tipo de cambio (diezmilésimos de peso por
  /// unidad). [amountCents] ya está en pesos. `null` = en pesos.
  final String? currency;
  final int? foreignCents;
  final int? rateE4;

  /// Apartado o retiro: la meta para la que se apartó o de la que se tomó
  /// (§5aa).
  final int? goalId;

  /// Parte de un ticket dividido en varias categorías (§5ag): el id de su
  /// primera parte, que se queda con el resto. `null` = no se dividió.
  final int? splitId;

  bool get isForeign =>
      currency != null && foreignCents != null && rateE4 != null;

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
    int? Function()? accountId,
    int? Function()? toAccountId,
    int? Function()? planId,
    String? Function()? currency,
    int? Function()? foreignCents,
    int? Function()? rateE4,
    int? Function()? goalId,
    int? Function()? splitId,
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
    accountId: accountId != null ? accountId() : this.accountId,
    toAccountId: toAccountId != null ? toAccountId() : this.toAccountId,
    planId: planId != null ? planId() : this.planId,
    currency: currency != null ? currency() : this.currency,
    foreignCents: foreignCents != null ? foreignCents() : this.foreignCents,
    rateE4: rateE4 != null ? rateE4() : this.rateE4,
    goalId: goalId != null ? goalId() : this.goalId,
    splitId: splitId != null ? splitId() : this.splitId,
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
    'account_id': accountId,
    'to_account_id': toAccountId,
    'plan_id': planId,
    'currency': currency,
    'foreign_cents': foreignCents,
    'rate_e4': rateE4,
    'goal_id': goalId,
    'split_id': splitId,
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
    accountId: _intOrNull(m['account_id']),
    toAccountId: _intOrNull(m['to_account_id']),
    planId: _intOrNull(m['plan_id']),
    currency: m['currency'] as String?,
    foreignCents: _intOrNull(m['foreign_cents']),
    rateE4: _intOrNull(m['rate_e4']),
    goalId: _intOrNull(m['goal_id']),
    splitId: _intOrNull(m['split_id']),
  );
}

/// Algo para lo que se ahorra: "Viaje", $20,000, para junio (§5aa). Lo que
/// lleva sale de los apartados y retiros con su `goalId`.
class Goal {
  const Goal({
    this.id,
    required this.name,
    required this.targetCents,
    this.targetDate,
    this.openingCents = 0,
    this.closed = false,
    required this.createdAt,
  });

  final int? id;
  final String name;
  final int targetCents;

  /// Para cuándo, opcional.
  final DateTime? targetDate;

  /// Lo que ya se tenía ahorrado para esto al crearla. No mueve ningún saldo.
  final int openingCents;

  /// Terminada: ya no se le aparta.
  final bool closed;
  final DateTime createdAt;

  Goal copyWith({
    int? id,
    String? name,
    int? targetCents,
    DateTime? Function()? targetDate,
    int? openingCents,
    bool? closed,
  }) => Goal(
    id: id ?? this.id,
    name: name ?? this.name,
    targetCents: targetCents ?? this.targetCents,
    targetDate: targetDate != null ? targetDate() : this.targetDate,
    openingCents: openingCents ?? this.openingCents,
    closed: closed ?? this.closed,
    createdAt: createdAt,
  );

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'name': name,
    'target_cents': targetCents,
    'target_date': targetDate == null ? null : toYmd(targetDate!),
    'opening_cents': openingCents,
    'closed': closed ? 1 : 0,
    'created_at': createdAt.toIso8601String(),
  };

  factory Goal.fromMap(Map<String, Object?> m) => Goal(
    id: _intOrNull(m['id']),
    name: m['name'] as String,
    targetCents: _int(m['target_cents']),
    targetDate: tryParseYmd(m['target_date'] as String?),
    openingCents: _intOrNull(m['opening_cents']) ?? 0,
    closed: (_intOrNull(m['closed']) ?? 0) != 0,
    createdAt: DateTime.parse(m['created_at'] as String),
  );
}

/// Alguien que le debe dinero (§5af): lo contrario de una deuda con una
/// persona.
class Lending {
  const Lending({
    this.id,
    required this.name,
    this.openingCents = 0,
    required this.openingDate,
    this.dueDate,
    this.note,
  });

  final int? id;
  final String name;

  /// Lo que ya le debía al anotarlo. No mueve nada.
  final int openingCents;
  final DateTime openingDate;

  /// Cuándo quedó de pagar, opcional.
  final DateTime? dueDate;
  final String? note;

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'name': name,
    'opening_cents': openingCents,
    'opening_date': toYmd(openingDate),
    'due_date': dueDate == null ? null : toYmd(dueDate!),
    'note': note,
  };

  factory Lending.fromMap(Map<String, Object?> m) => Lending(
    id: _intOrNull(m['id']),
    name: m['name'] as String,
    openingCents: _intOrNull(m['opening_cents']) ?? 0,
    openingDate: parseYmd(m['opening_date'] as String),
    dueDate: tryParseYmd(m['due_date'] as String?),
    note: m['note'] as String?,
  );
}

enum LendingMoveKind {
  lend('lend', 'Le prestaste'),
  collect('collect', 'Te pagó'),

  /// Ya no se lo va a pagar: baja lo que debe sin que entre dinero.
  forgive('forgive', 'Lo diste por perdido');

  const LendingMoveKind(this.code, this.label);
  final String code;
  final String label;

  static LendingMoveKind fromCode(String code) =>
      LendingMoveKind.values.firstWhere(
        (k) => k.code == code,
        orElse: () =>
            throw FormatException('Movimiento de préstamo desconocido', code),
      );
}

/// Un préstamo que hizo, un pago que recibió o lo que dio por perdido. No es
/// gasto ni ingreso (§5af).
class LendingMove {
  const LendingMove({
    this.id,
    required this.lendingId,
    required this.date,
    required this.kind,
    required this.amountCents,
    this.accountId,
    this.note,
    required this.createdAt,
  });

  final int? id;
  final int lendingId;
  final DateTime date;
  final LendingMoveKind kind;

  /// Con signo: prestar sube lo que le deben; lo demás lo baja.
  final int amountCents;

  /// Cuenta de la que salió o a la que entró.
  final int? accountId;
  final String? note;
  final DateTime createdAt;

  /// Lo que entra (+) o sale (−) de la cuenta.
  int get cashCents => kind == LendingMoveKind.forgive ? 0 : -amountCents;

  LendingMove copyWith({
    DateTime? date,
    int? amountCents,
    int? Function()? accountId,
    String? Function()? note,
  }) => LendingMove(
    id: id,
    lendingId: lendingId,
    date: date ?? this.date,
    kind: kind,
    amountCents: amountCents ?? this.amountCents,
    accountId: accountId != null ? accountId() : this.accountId,
    note: note != null ? note() : this.note,
    createdAt: createdAt,
  );

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'lending_id': lendingId,
    'date': toYmd(date),
    'kind': kind.code,
    'amount_cents': amountCents,
    'account_id': accountId,
    'note': note,
    'created_at': createdAt.toIso8601String(),
  };

  factory LendingMove.fromMap(Map<String, Object?> m) => LendingMove(
    id: _intOrNull(m['id']),
    lendingId: _int(m['lending_id']),
    date: parseYmd(m['date'] as String),
    kind: LendingMoveKind.fromCode(m['kind'] as String),
    amountCents: _int(m['amount_cents']),
    accountId: _intOrNull(m['account_id']),
    note: m['note'] as String?,
    createdAt: DateTime.parse(m['created_at'] as String),
  );
}

enum DebtType {
  loan('loan', 'Préstamo'),
  msi('msi', 'Meses sin intereses'),
  card('card', 'Tarjeta de crédito'),
  person('person', 'Deuda con persona'),

  /// Línea de crédito de Mercado Libre, Coppel y parecidas: cada compra se
  /// paga a meses o en abonos, y sin compras no se debe nada (§5p, §5ac).
  store('store', 'Crédito de tienda o app');

  const DebtType(this.code, this.label);
  final String code;
  final String label;

  /// En tarjetas, un gasto ligado es una compra y **sube** el saldo; en las
  /// demás es un abono y lo baja.
  bool get expenseIncreasesBalance => this == DebtType.card;

  /// Préstamos y MSI se pagan en un número de pagos con un fijo ligado.
  bool get hasPaymentPlan => this == DebtType.loan || this == DebtType.msi;

  /// Se compra con ella: tarjeta o crédito de tienda (salen en "Pagado con").
  bool get isCredit => this == DebtType.card || this == DebtType.store;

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
    this.rateBp,
    this.catBp,
    this.payCents,
    this.accountId,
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

  /// Tarjeta o préstamo: tasa de interés anual en centésimas de punto (52 %
  /// = 5200), para estimar intereses (§5p, §5ab).
  final int? rateBp;

  /// Tarjeta: CAT sin IVA en centésimas de punto; solo informativo.
  final int? catBp;

  /// Lo que se le paga al mes a mano, para el plan de deudas (§5ab). `null`
  /// = no se ha dicho; 0 = tarjeta que se paga completa cada mes.
  final int? payCents;

  /// Tarjeta: la cuenta con la que se paga (§5ai); ahí se queda el dinero de
  /// lo que se le carga. `null` = la principal.
  final int? accountId;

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
    int? Function()? rateBp,
    int? Function()? catBp,
    int? Function()? payCents,
    int? Function()? accountId,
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
    rateBp: rateBp != null ? rateBp() : this.rateBp,
    catBp: catBp != null ? catBp() : this.catBp,
    payCents: payCents != null ? payCents() : this.payCents,
    accountId: accountId != null ? accountId() : this.accountId,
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
    'rate_bp': rateBp,
    'cat_bp': catBp,
    'pay_cents': payCents,
    'account_id': accountId,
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
    // Los respaldos de antes de la v9 no los traen.
    rateBp: _intOrNull(m['rate_bp']),
    catBp: _intOrNull(m['cat_bp']),
    // Los respaldos de antes de la v12 no lo traen.
    payCents: _intOrNull(m['pay_cents']),
    // Los de antes de la v17 no la traen.
    accountId: _intOrNull(m['account_id']),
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
    this.minCents,
    this.interestTxnId,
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

  /// Pago mínimo del estado de cuenta, si se capturó (§5p).
  final int? minCents;

  /// Gasto de intereses y comisiones de este corte, si se capturó (§5p).
  final int? interestTxnId;

  CardCycle copyWith({
    DateTime? dueDate,
    bool? dueManual,
    int? Function()? realCents,
    int? Function()? minCents,
    int? Function()? interestTxnId,
  }) => CardCycle(
    id: id,
    debtId: debtId,
    cutDate: cutDate,
    dueDate: dueDate ?? this.dueDate,
    dueManual: dueManual ?? this.dueManual,
    realCents: realCents != null ? realCents() : this.realCents,
    minCents: minCents != null ? minCents() : this.minCents,
    interestTxnId: interestTxnId != null ? interestTxnId() : this.interestTxnId,
  );

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'debt_id': debtId,
    'cut_date': toYmd(cutDate),
    'due_date': toYmd(dueDate),
    'due_manual': dueManual ? 1 : 0,
    'real_cents': realCents,
    'min_cents': minCents,
    'interest_txn_id': interestTxnId,
  };

  factory CardCycle.fromMap(Map<String, Object?> m) => CardCycle(
    id: _intOrNull(m['id']),
    debtId: _int(m['debt_id']),
    cutDate: parseYmd(m['cut_date'] as String),
    dueDate: parseYmd(m['due_date'] as String),
    dueManual: (_intOrNull(m['due_manual']) ?? 0) != 0,
    realCents: _intOrNull(m['real_cents']),
    minCents: _intOrNull(m['min_cents']),
    interestTxnId: _intOrNull(m['interest_txn_id']),
  );
}

/// Una compra a meses con tarjeta o a abonos en una tienda (CLAUDE.md §5p).
/// Sus mensualidades o abonos se registran solos como gastos.
class Plan {
  const Plan({
    this.id,
    required this.debtId,
    required this.name,
    required this.categoryId,
    required this.purchaseDate,
    required this.totalCents,
    required this.installments,
    this.frequency,
    this.firstDate,
    this.accountId,
    this.generated = 0,
    this.prior = 0,
    this.note,
    required this.createdAt,
  });

  final int? id;

  /// La tarjeta o el crédito de tienda.
  final int debtId;
  final String name;

  /// Categoría de sus mensualidades o abonos.
  final int categoryId;
  final DateTime purchaseDate;

  /// Lo que se paga en total.
  final int totalCents;

  /// Número de mensualidades o abonos.
  final int installments;

  /// Tienda: cada cuánto se abona; tarjeta: `null` (una por corte).
  final Frequency? frequency;

  /// Tienda: el primer abono; tarjeta: `null`.
  final DateTime? firstDate;

  /// Tienda: de qué cuenta salen los abonos (`null` = la principal).
  final int? accountId;

  /// Cuántas mensualidades o abonos ya se registraron.
  final int generated;

  /// De esas, cuántas ya se habían pagado antes de anotar la compra: no
  /// tienen gasto (§5ac).
  final int prior;
  final String? note;
  final DateTime createdAt;

  /// Es de un crédito de tienda o app (tiene fechas propias, no cortes).
  bool get isStore => frequency != null;

  /// Se paga cada mes: sus pagos se llaman mensualidades, no abonos.
  bool get isMonthly => frequency == null || frequency == Frequency.monthly;

  /// Lo que ya se había pagado antes de anotarla.
  int get priorCents {
    var sum = 0;
    for (var k = 0; k < prior && k < installments; k++) {
      sum += installmentCents(k);
    }
    return sum;
  }

  /// Monto de la mensualidad o abono `index` (desde 0): total ÷ número,
  /// redondeado hacia arriba al centavo; el último es lo que falta.
  int installmentCents(int index) {
    final each = (totalCents + installments - 1) ~/ installments;
    return index < installments - 1
        ? each
        : totalCents - each * (installments - 1);
  }

  /// Lo que falta por registrar (de la mensualidad `generated` en adelante).
  int get remainingCents {
    var sum = 0;
    for (var k = generated; k < installments; k++) {
      sum += installmentCents(k);
    }
    return sum;
  }

  /// La misma compra con sus primeros `count` pagos ya hechos: no se anotan
  /// como gasto (§5ac).
  Plan withPrior(int count) => Plan(
    id: id,
    debtId: debtId,
    name: name,
    categoryId: categoryId,
    purchaseDate: purchaseDate,
    totalCents: totalCents,
    installments: installments,
    frequency: frequency,
    firstDate: firstDate,
    accountId: accountId,
    generated: count,
    prior: count,
    note: note,
    createdAt: createdAt,
  );

  Plan copyWith({
    String? name,
    int? generated,
    int? Function()? accountId,
    String? Function()? note,
  }) => Plan(
    id: id,
    debtId: debtId,
    name: name ?? this.name,
    categoryId: categoryId,
    purchaseDate: purchaseDate,
    totalCents: totalCents,
    installments: installments,
    frequency: frequency,
    firstDate: firstDate,
    accountId: accountId != null ? accountId() : this.accountId,
    generated: generated ?? this.generated,
    prior: prior,
    note: note != null ? note() : this.note,
    createdAt: createdAt,
  );

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'debt_id': debtId,
    'name': name,
    'category_id': categoryId,
    'purchase_date': toYmd(purchaseDate),
    'total_cents': totalCents,
    'installments': installments,
    'frequency': frequency?.code,
    'first_date': firstDate == null ? null : toYmd(firstDate!),
    'account_id': accountId,
    'generated': generated,
    'prior': prior,
    'note': note,
    'created_at': createdAt.toIso8601String(),
  };

  factory Plan.fromMap(Map<String, Object?> m) {
    final installments = _int(m['installments']);
    final total = _int(m['total_cents']);
    if (installments < 1 || total < 1) {
      throw const FormatException('Compra a meses sin pagos');
    }
    final freq = m['frequency'] as String?;
    final first = m['first_date'] as String?;
    return Plan(
      id: _intOrNull(m['id']),
      debtId: _int(m['debt_id']),
      name: m['name'] as String,
      categoryId: _int(m['category_id']),
      purchaseDate: parseYmd(m['purchase_date'] as String),
      totalCents: total,
      installments: installments,
      frequency: freq == null ? null : Frequency.fromCode(freq),
      firstDate: first == null ? null : parseYmd(first),
      accountId: _intOrNull(m['account_id']),
      generated: _intOrNull(m['generated']) ?? 0,
      // Los respaldos de antes de la v13 no lo traen.
      prior: _intOrNull(m['prior']) ?? 0,
      note: m['note'] as String?,
      createdAt: DateTime.parse(m['created_at'] as String),
    );
  }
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
    this.accountId,
  });

  final int? id;
  final int debtId;
  final DateTime date;
  final DebtMoveKind kind;

  /// Cuenta de la que salió el pago (o a la que entró lo prestado), §5o.
  final int? accountId;

  /// Con signo: positivo sube la deuda, negativo la baja.
  final int amountCents;
  final String? note;
  final DateTime createdAt;

  DebtMove copyWith({
    DateTime? date,
    int? amountCents,
    String? Function()? note,
    int? Function()? accountId,
  }) => DebtMove(
    id: id,
    debtId: debtId,
    date: date ?? this.date,
    kind: kind,
    amountCents: amountCents ?? this.amountCents,
    note: note != null ? note() : this.note,
    createdAt: createdAt,
    accountId: accountId != null ? accountId() : this.accountId,
  );

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'debt_id': debtId,
    'date': toYmd(date),
    'kind': kind.code,
    'amount_cents': amountCents,
    'note': note,
    'created_at': createdAt.toIso8601String(),
    'account_id': accountId,
  };

  factory DebtMove.fromMap(Map<String, Object?> m) => DebtMove(
    id: _intOrNull(m['id']),
    debtId: _int(m['debt_id']),
    date: parseYmd(m['date'] as String),
    kind: DebtMoveKind.fromCode(m['kind'] as String),
    amountCents: _int(m['amount_cents']),
    note: m['note'] as String?,
    createdAt: DateTime.parse(m['created_at'] as String),
    accountId: _intOrNull(m['account_id']),
  );
}

/// Tipo de cuenta (§5o). Débito y efectivo son para gastar; ahorro e
/// inversión, de ahorro.
enum AccountType {
  debit('debit', 'Débito'),
  cash('cash', 'Efectivo'),
  savings('savings', 'Ahorro'),
  investment('investment', 'Inversión');

  const AccountType(this.code, this.label);
  final String code;
  final String label;

  /// Caja de ahorro o inversión: mover dinero a ella es apartar.
  bool get isSaving => this == savings || this == investment;

  static AccountType fromCode(String code) => AccountType.values.firstWhere(
    (t) => t.code == code,
    orElse: () => throw FormatException('Tipo de cuenta desconocido', code),
  );
}

/// Una cuenta que agrega Abraham: débito, efectivo, caja de ahorro o
/// inversión (§5o). Su saldo se calcula (ver `accounts.dart`).
class Account {
  const Account({
    this.id,
    required this.name,
    required this.type,
    required this.openingCents,
    required this.openingDate,
    this.gatBp,
    this.main = false,
    this.sort = 0,
    this.archived = false,
    this.note,
  });

  final int? id;
  final String name;
  final AccountType type;

  /// Saldo el día que se agregó; lo anterior no cuenta.
  final int openingCents;
  final DateTime openingDate;

  /// Ahorro o inversión: GAT anual en centésimas de punto (10.5 % = 1050).
  final int? gatBp;

  /// La principal: viene elegida en la captura (solo débito o efectivo).
  final bool main;
  final int sort;
  final bool archived;
  final String? note;

  Account copyWith({
    int? id,
    String? name,
    AccountType? type,
    int? openingCents,
    DateTime? openingDate,
    int? Function()? gatBp,
    bool? main,
    int? sort,
    bool? archived,
    String? Function()? note,
  }) => Account(
    id: id ?? this.id,
    name: name ?? this.name,
    type: type ?? this.type,
    openingCents: openingCents ?? this.openingCents,
    openingDate: openingDate ?? this.openingDate,
    gatBp: gatBp != null ? gatBp() : this.gatBp,
    main: main ?? this.main,
    sort: sort ?? this.sort,
    archived: archived ?? this.archived,
    note: note != null ? note() : this.note,
  );

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'name': name,
    'type': type.code,
    'opening_cents': openingCents,
    'opening_date': toYmd(openingDate),
    'gat_bp': gatBp,
    'main': main ? 1 : 0,
    'sort': sort,
    'archived': archived ? 1 : 0,
    'note': note,
  };

  factory Account.fromMap(Map<String, Object?> m) => Account(
    id: _intOrNull(m['id']),
    name: m['name'] as String,
    type: AccountType.fromCode(m['type'] as String),
    openingCents: _int(m['opening_cents']),
    openingDate: parseYmd(m['opening_date'] as String),
    gatBp: _intOrNull(m['gat_bp']),
    main: (_intOrNull(m['main']) ?? 0) != 0,
    sort: _intOrNull(m['sort']) ?? 0,
    archived: (_intOrNull(m['archived']) ?? 0) != 0,
    note: m['note'] as String?,
  );
}

enum AccountMoveKind {
  /// Mitad de una transferencia entre dos cuentas del mismo tipo.
  transfer('transfer', 'Transferencia'),

  /// Corrección para que el saldo coincida con el real.
  adjust('adjust', 'Ajuste de saldo'),

  /// Lo que ganó una cuenta de ahorro o inversión.
  earning('yield', 'Rendimiento');

  const AccountMoveKind(this.code, this.label);
  final String code;
  final String label;

  static AccountMoveKind fromCode(String code) =>
      AccountMoveKind.values.firstWhere(
        (k) => k.code == code,
        orElse: () =>
            throw FormatException('Movimiento de cuenta desconocido', code),
      );
}

/// Cambio en el saldo de una cuenta que no es gasto, ingreso ni apartado
/// (§5o).
class AccountMove {
  const AccountMove({
    this.id,
    required this.accountId,
    required this.date,
    required this.kind,
    required this.amountCents,
    this.transferId,
    this.note,
    required this.createdAt,
  });

  final int? id;
  final int accountId;
  final DateTime date;
  final AccountMoveKind kind;

  /// Con signo: positivo sube el saldo.
  final int amountCents;

  /// Transferencia: el id de su primera mitad (las dos lo comparten).
  final int? transferId;
  final String? note;
  final DateTime createdAt;

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'account_id': accountId,
    'date': toYmd(date),
    'kind': kind.code,
    'amount_cents': amountCents,
    'transfer_id': transferId,
    'note': note,
    'created_at': createdAt.toIso8601String(),
  };

  factory AccountMove.fromMap(Map<String, Object?> m) => AccountMove(
    id: _intOrNull(m['id']),
    accountId: _int(m['account_id']),
    date: parseYmd(m['date'] as String),
    kind: AccountMoveKind.fromCode(m['kind'] as String),
    amountCents: _int(m['amount_cents']),
    transferId: _intOrNull(m['transfer_id']),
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

/// Fechas de las mensualidades o abonos de una compra (§5p): a meses con
/// tarjeta, una en cada corte desde el del ciclo de la compra (`card` con su
/// día de corte y sus ciclos guardados); en tienda, desde el primer abono con
/// su frecuencia. Una tarjeta sin día de corte no tiene fechas.
List<DateTime> planDates(
  Plan p, {
  Debt? card,
  Iterable<CardCycle> cycles = const [],
}) {
  final freq = p.frequency;
  if (freq != null) {
    return firstOccurrences(
      freq,
      p.firstDate ?? p.purchaseDate,
      p.installments,
    );
  }
  final cutDay = card?.cutDay;
  if (card == null || cutDay == null) return const [];
  return installmentCuts(
    purchase: p.purchaseDate,
    cutDay: cutDay,
    cuts: [
      for (final c in cycles)
        if (c.debtId == card.id) c.cutDate,
    ]..sort(),
    n: p.installments,
  );
}

/// Un pago que no es fijo y que también se separa (§5ai).
enum PaymentMarkKind {
  /// El estado de cuenta de una tarjeta (`ref_id` = su ciclo).
  card('card'),

  /// Los abonos de una compra con crédito de tienda (`ref_id` = la compra).
  plan('plan');

  const PaymentMarkKind(this.code);
  final String code;

  static PaymentMarkKind fromCode(String code) =>
      values.firstWhere((k) => k.code == code);
}

/// "Ya separé esto" de un estado de cuenta o de unos abonos (§5ai). Como las
/// de los fijos ([SetAside]), es solo una palomita: no mueve dinero.
class PaymentMark {
  const PaymentMark({
    this.id,
    required this.kind,
    required this.refId,
    this.quincena = '',
    required this.amountCents,
    required this.createdAt,
  });

  final int? id;
  final PaymentMarkKind kind;
  final int refId;

  /// Abonos: la clave de su quincena. Un estado de cuenta se paga una sola
  /// vez: va vacía.
  final String quincena;

  /// Lo que se separó: si después sube lo que hay que pagar, falta la
  /// diferencia.
  final int amountCents;
  final DateTime createdAt;

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'kind': kind.code,
    'ref_id': refId,
    'quincena': quincena,
    'amount_cents': amountCents,
    'created_at': createdAt.toIso8601String(),
  };

  factory PaymentMark.fromMap(Map<String, Object?> m) => PaymentMark(
    id: _intOrNull(m['id']),
    kind: PaymentMarkKind.fromCode(m['kind'] as String),
    refId: _int(m['ref_id']),
    quincena: m['quincena'] as String,
    amountCents: _int(m['amount_cents']),
    createdAt: DateTime.parse(m['created_at'] as String),
  );
}

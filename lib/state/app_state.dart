import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show ChangeNotifier, ValueNotifier, listEquals;

import '../core/afore.dart';
import '../core/app_info.dart';
import '../core/card_cycles.dart';
import '../core/currency.dart';
import '../core/dates.dart';
import '../core/periods.dart' show kEarlyPaydayDays;
import '../core/quincena.dart';
import '../core/recurrence.dart';
import '../core/updates.dart';
import '../data/auto_backup_gateway.dart';
import '../data/backup.dart';
import '../data/home_widget_gateway.dart';
import '../data/lock_gateway.dart';
import '../data/pc_server.dart' show PcFile;
import '../data/models.dart';
import '../data/reminder_scheduler.dart';
import '../data/repository.dart';
import '../data/seed.dart' show kSubscriptionsCategory;
import '../data/update_gateway.dart';
import '../data/xlsx_report.dart';
import 'accounts.dart';
import 'calendar.dart';
import 'card_stats.dart';
import 'debts.dart';
import 'frequent.dart';
import 'home_widget_data.dart';
import 'pc_page.dart';
import 'period_stats.dart';
import 'goals.dart';
import 'lendings.dart';
import 'payoff.dart';
import 'plans.dart';
import 'placement.dart';
import 'quincena_plan.dart';
import 'reminders.dart';
import 'stats.dart';
import 'subscriptions.dart';
import 'txn_filter.dart';

export '../data/lock_gateway.dart' show LockResult;

/// Segundos fuera de la app que vuelven a pedir el desbloqueo si no se
/// eligió otra cosa (§5r).
const int kDefaultLockAfterSeconds = 60;

/// Opciones de Ajustes: al salir, 1 minuto, 5 minutos.
const List<int> kLockAfterOptions = [0, 60, 300];

/// Estado global. Tiene en memoria categorías, fijos y **todos** los
/// movimientos (aun con años de uso son pocos miles) y recarga de la BD
/// después de cada cambio.
class AppState extends ChangeNotifier {
  AppState(
    this.repo, {
    DateTime Function()? clock,
    this.reminders,
    this.autoBackup,
    this.updates,
    this.lock,
    this.homeWidget,
    this.currentVersion = kAppVersion,
  }) : clock = clock ?? DateTime.now {
    final t = today;
    _month = DateTime.utc(t.year, t.month);
  }

  final Repository repo;

  /// Reloj inyectable para probar fechas.
  final DateTime Function() clock;

  /// Avisos del teléfono; `null` = sin avisos (pruebas que no los usan).
  final ReminderScheduler? reminders;

  /// Respaldo automático; `null` = sin respaldo automático.
  final AutoBackupGateway? autoBackup;

  /// Actualizaciones desde GitHub; `null` = sin actualizaciones (pruebas).
  final UpdateGateway? updates;

  /// Huella o bloqueo del teléfono (§5r); `null` = sin bloqueo (pruebas).
  final LockGateway? lock;

  /// Widget de la pantalla de inicio (§5u); `null` = sin widget (pruebas).
  final HomeWidgetGateway? homeWidget;

  /// Versión instalada (la de `app_info.dart`; las pruebas la cambian).
  final String currentVersion;

  List<Category> _categories = const [];
  Map<int, Category> _categoryById = const {};
  List<Recurring> _recurring = const [];
  List<Txn> _txns = const [];
  List<Debt> _debts = const [];
  List<DebtMove> _debtMoves = const [];
  List<Period> _periods = const [];
  List<SetAside> _setAsides = const [];
  List<PaymentMark> _paymentMarks = const [];
  List<CardCycle> _cardCycles = const [];
  List<Account> _accounts = const [];
  List<AccountMove> _accountMoves = const [];
  List<Plan> _plans = const [];
  List<Goal> _goals = const [];
  List<Lending> _lendings = const [];
  List<LendingMove> _lendingMoves = const [];
  Map<String, String> _settings = const {};
  late DateTime _month;
  TxnFilter _filter = const TxnFilter();

  /// Quincena que se ve en Fijos (su clave); `null` = [payQuincena].
  String? _quincenaKey;

  DateTime get today => dateOnly(clock());

  List<Category> get categories => _categories;
  List<Recurring> get recurring => _recurring;

  /// Todos los movimientos, del más reciente al más antiguo.
  List<Txn> get txns => _txns;
  Map<String, String> get settings => _settings;

  /// Meta de ahorro en % (20 por defecto; se edita en Ajustes).
  int get savingsGoalPercent =>
      int.tryParse(_settings[SettingKeys.savingsGoal] ?? '') ?? 20;

  /// Primer día del mes que se ve en Movimientos y en Análisis > Mes.
  DateTime get month => _month;

  /// Filtro de tipo y categoría de la pantalla Movimientos.
  TxnFilter get filter => _filter;

  Category? categoryById(int id) => _categoryById[id];

  Recurring? recurringById(int id) {
    for (final r in _recurring) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// Categorías para elegir en la captura: las no archivadas del tipo
  /// indicado, más la categoría `including` aunque esté archivada (al editar
  /// un movimiento viejo). Los retiros usan las categorías de ahorro.
  List<Category> categoriesFor(TxnKind kind, {int? including}) => [
    for (final c in _categories)
      if (c.kind == kind.categoryKind &&
          (!c.archived || c.id == including || c.id == _parentIdOf(including)))
        c,
  ];

  int? _parentIdOf(int? id) => id == null ? null : _categoryById[id]?.parentId;

  // ------------------------------------------------------ subcategorías (§5n)

  /// Subcategorías de una categoría, en orden (las archivadas solo si
  /// `withArchived`).
  List<Category> subcategoriesOf(int id, {bool withArchived = false}) => [
    for (final c in _categories)
      if (c.parentId == id && (withArchived || !c.archived)) c,
  ];

  /// ¿Es una principal con subcategorías activas? Esas no reciben
  /// movimientos: se elige una de sus subcategorías.
  bool hasSubcategories(int id) =>
      _categories.any((c) => c.parentId == id && !c.archived);

  /// La principal de una subcategoría (o `null`).
  Category? parentOf(Category c) {
    final p = c.parentId;
    return p == null ? null : _categoryById[p];
  }

  /// "Hogar › Despensa" para una subcategoría; el nombre para una principal.
  String categoryLabel(int id) {
    final c = _categoryById[id];
    if (c == null) return '';
    final p = parentOf(c);
    return p == null ? c.name : '${p.name} › ${c.name}';
  }

  /// Las subcategorías usadas más recientemente de ese tipo (para elegirlas
  /// en un toque al capturar). Solo subcategorías activas: las principales sin
  /// subcategorías ya están a un toque.
  List<int> recentSubcategoryIds(TxnKind kind, {int limit = 6}) {
    final out = <int>[];
    for (final t in _txns) {
      if (t.kind.categoryKind != kind.categoryKind) continue;
      final c = _categoryById[t.categoryId];
      if (c == null || c.parentId == null || c.archived) continue;
      if (out.contains(c.id)) continue;
      out.add(c.id!);
      if (out.length == limit) break;
    }
    return out;
  }

  /// Filtro de Movimientos por categoría; una principal incluye a sus
  /// subcategorías.
  TxnFilter categoryFilter(int? id, {TxnKind? kind}) => TxnFilter(
    kind: kind,
    categoryId: id,
    includeIds: id == null
        ? const {}
        : {for (final c in subcategoriesOf(id, withArchived: true)) c.id!},
  );

  // ----------------------------------------- búsqueda y frecuentes (§5x)

  /// El texto donde se busca cada movimiento (por id): "Hogar › Despensa"
  /// deja encontrar "hogar", y con la cuenta o la tarjeta, "bbva".
  Map<int, String> get searchTexts => _cached('searchTexts', () {
    final labels = <int, String>{};
    final accounts = {for (final a in _accounts) a.id: a.name};
    final debts = {for (final d in _debts) d.id: d.name};
    final goals = {for (final g in _goals) g.id: g.name};
    return {
      for (final t in _txns)
        t.id!: searchText(
          t,
          categoryName: labels[t.categoryId] ??= categoryLabel(t.categoryId),
          paidWith: [
            ?accounts[t.accountId],
            ?accounts[t.toAccountId],
            ?debts[t.debtId],
            ?goals[t.goalId],
          ].join(' '),
        ),
    };
  });

  /// Los gastos que se repiten, para registrarlos con un toque.
  List<FrequentExpense> get frequent => _cached(
    'frequent',
    () => frequentExpenses(
      _txns,
      today,
      usable: (t) {
        final c = _categoryById[t.categoryId];
        if (c == null || c.archived || hasSubcategories(c.id!)) return false;
        // Pagado con tarjeta, sí; el abono de una deuda, no.
        final d = t.debtId == null ? null : debtById(t.debtId!);
        return t.debtId == null ||
            (d != null && d.type == DebtType.card && !d.closed);
      },
    ),
  );

  /// Con qué se paga un frecuente: lo mismo que la última vez o, si esa
  /// cuenta ya no está, la principal.
  int? frequentAccount(FrequentExpense f) {
    if (f.last.debtId != null) return null;
    final id = f.last.accountId;
    return activeAccounts.any((a) => a.id == id)
        ? id
        : defaultAccountsFor(TxnKind.expense).from;
  }

  /// Registra un frecuente con la fecha `date` y lo devuelve (para
  /// "Deshacer").
  Future<Txn> registerFrequent(FrequentExpense f, DateTime date) async {
    final last = f.last;
    final t = Txn(
      date: date,
      kind: TxnKind.expense,
      nature: last.nature,
      categoryId: last.categoryId,
      amountCents: last.amountCents,
      note: last.note,
      createdAt: clock(),
      debtId: last.debtId,
      accountId: frequentAccount(f),
    );
    final id = await repo.insertTxn(t);
    await reload();
    return t.copyWith(id: () => id);
  }

  /// Pasa los movimientos y fijos de una categoría a otra.
  Future<int> moveCategoryUsage(int fromId, int toId) async {
    final n = await repo.moveCategoryUsage(fromId, toId);
    await reload();
    return n;
  }

  /// Saldo apartado de siempre: apartados menos retiros.
  int get savedBalance => netSaved(_txns);

  // ------------------------------------------------------------------- carga

  /// Pone al día los fijos y carga todo. Se llama al abrir la app.
  Future<void> init() async {
    await repo.generateDue(today);
    await reload();
    // Al abrir la app, con el bloqueo encendido, se pide primero (§5r).
    if (lockEnabled) locked.value = true;
  }

  /// Carga todo de la BD. Antes recalcula los periodos (cualquier cambio en
  /// un cobro o en un movimiento de un periodo cerrado los mueve, §5f) y
  /// agrega los ciclos de tarjeta que falten (§5h).
  // ------------------------------------------------- cálculos guardados (§5l)

  /// Cálculos que Inicio pide varias veces por cuadro (el periodo, el aviso
  /// de la tarjeta). Se guardan hasta el siguiente cambio de datos (cada
  /// cambio avisa con [notifyListeners], que los borra) o de día.
  final Map<String, (DateTime, Object?)> _memo = {};

  T _cached<T>(String key, T Function() compute) {
    final day = today;
    final hit = _memo[key];
    if (hit != null && hit.$1 == day) return hit.$2 as T;
    final value = compute();
    _memo[key] = (day, value);
    return value;
  }

  @override
  void notifyListeners() {
    _memo.clear();
    super.notifyListeners();
  }

  Future<void> reload() async {
    await repo.recalcPeriods();
    await repo.ensureCardCycles(today);
    final (
      cats,
      recs,
      txns,
      debts,
      moves,
      periods,
      setAsides,
      cycles,
      settings,
    ) = await (
      repo.getCategories(),
      repo.getRecurring(),
      repo.getAllTxns(),
      repo.getDebts(),
      repo.getDebtMoves(),
      repo.getPeriods(),
      repo.getSetAsides(),
      repo.getCardCycles(),
      repo.getAllSettings(),
    ).wait;
    // `.wait` de un registro llega hasta 9 elementos.
    final (
      accounts,
      accountMoves,
      plans,
      goals,
      lendings,
      lendingMoves,
      paymentMarks,
    ) = await (
      repo.getAccounts(),
      repo.getAccountMoves(),
      repo.getPlans(),
      repo.getGoals(),
      repo.getLendings(),
      repo.getLendingMoves(),
      repo.getPaymentMarks(),
    ).wait;
    _categories = cats;
    _categoryById = {for (final c in cats) c.id!: c};
    _recurring = recs;
    _txns = txns;
    _debts = debts;
    _debtMoves = moves;
    _periods = periods;
    _setAsides = setAsides;
    _paymentMarks = paymentMarks;
    _cardCycles = cycles;
    _accounts = accounts;
    _accountMoves = accountMoves;
    _plans = plans;
    _goals = goals;
    _lendings = lendings;
    _lendingMoves = lendingMoves;
    _settings = settings;
    notifyListeners();
    unawaited(_syncReminders());
    unawaited(_syncHomeWidget());
  }

  // ------------------------------------------------------------ navegación

  void setMonth(DateTime month) {
    final m = DateTime.utc(month.year, month.month);
    if (m == _month) return;
    _month = m;
    notifyListeners();
  }

  void shiftMonth(int delta) =>
      setMonth(DateTime.utc(_month.year, _month.month + delta));

  void setFilter(TxnFilter filter) {
    if (filter == _filter) return;
    _filter = filter;
    notifyListeners();
  }

  // ------------------------------------------------------------ movimientos

  /// Guarda un movimiento nuevo (`id == null`) o editado.
  Future<void> saveTxn(Txn t) async {
    if (t.id == null) {
      await repo.insertTxn(t);
    } else {
      await repo.updateTxn(t);
    }
    await reload();
  }

  /// Periodos de cobros borrados, para "Deshacer".
  final Map<int, Period> _deletedPeriods = {};

  /// Las partes de cada ticket dividido (§5ag): primero la que se queda con el
  /// resto.
  Map<int, List<Txn>> get _tickets => _cached('tickets', () {
    final out = <int, List<Txn>>{};
    for (final t in _txns) {
      if (t.splitId case final id?) (out[id] ??= []).add(t);
    }
    for (final MapEntry(key: main, value: parts) in out.entries) {
      parts.sort(
        (a, b) => a.id == main
            ? -1
            : b.id == main
            ? 1
            : a.id!.compareTo(b.id!),
      );
    }
    return out;
  });

  /// El ticket completo de una parte; si no se dividió, solo el movimiento.
  List<Txn> ticketOf(Txn t) => _tickets[t.splitId] ?? [t];

  /// Lo que costó todo el ticket, o `null` si no se dividió.
  int? ticketTotalOf(Txn t) {
    final parts = ticketOf(t);
    return parts.length < 2
        ? null
        : parts.fold<int>(0, (sum, p) => sum + p.amountCents);
  }

  /// Guarda un ticket dividido, o el que deja de estarlo (una sola parte).
  /// `replacing`: las partes que tenía.
  Future<void> saveSplit(
    List<Txn> parts, {
    Iterable<Txn> replacing = const [],
  }) async {
    await repo.saveSplit(parts, replacing: [for (final t in replacing) t.id!]);
    await reload();
  }

  /// Quita el movimiento (con todo su ticket, si se dividió) de la lista en
  /// memoria **antes** de borrarlo en la BD, para que desaparezca al
  /// instante. Si era un cobro, su periodo desaparece al recargar (§5f).
  Future<void> deleteTxn(Txn t) async {
    final period = periodOpenedBy(t.id!);
    if (period != null) _deletedPeriods[t.id!] = period;
    final ids = {for (final p in ticketOf(t)) p.id!};
    _txns = [
      for (final x in _txns)
        if (!ids.contains(x.id)) x,
    ];
    notifyListeners();
    await repo.deleteTxns(ids);
    await reload();
  }

  /// Deshace un borrado: vuelve a insertar el movimiento con su mismo id (y,
  /// si era un cobro, su periodo).
  Future<void> restoreTxn(Txn t) => restoreTxns([t]);

  /// Lo mismo con todas las partes de un ticket.
  Future<void> restoreTxns(List<Txn> txns) async {
    await repo.insertTxns(txns);
    for (final t in txns) {
      final period = _deletedPeriods.remove(t.id);
      if (period != null) await repo.insertPeriod(period);
    }
    await reload();
  }

  // ---------------------------------------------------- ajustes y respaldo

  Future<void> setSavingsGoal(int percent) async {
    await repo.setSetting(SettingKeys.savingsGoal, '$percent');
    await reload();
  }

  /// Fecha del último respaldo guardado (o del respaldo restaurado).
  DateTime? get lastBackup => tryParseYmd(_settings[SettingKeys.lastBackup]);

  /// Hay que recordar respaldar: ya hay datos que perder (≥ 15 movimientos)
  /// y nunca se ha respaldado o hace 30 días o más.
  bool get backupReminderDue =>
      isBackupReminderDue(_txns.length, lastBackup, today);

  Future<void> markBackedUp() async {
    await repo.setSetting(SettingKeys.lastBackup, toYmd(today));
    await reload();
  }

  /// Reemplaza todo con el respaldo y pone al día los fijos (el respaldo pudo
  /// ser de hace días). Lanza [BackupException] si el archivo no sirve.
  Future<void> restoreBackup(List<int> bytes) async {
    await Backup.restoreFromJsonBytes(repo, bytes);
    await init();
  }

  // ------------------------------------------------------------- categorías

  /// Guarda una categoría nueva (al final de su grupo) o editada. Si es una
  /// subcategoría de una principal que tenía movimientos propios, se los
  /// lleva (§5n); si se reactiva y su principal estaba archivada, también la
  /// reactiva.
  Future<void> saveCategory(Category c) async {
    var cat = c;
    var id = cat.id;
    final oldParent = id == null ? null : _categoryById[id]?.parentId;
    if (id == null || oldParent != cat.parentId) {
      final last = _categories
          .where((x) => x.kind == cat.kind && x.parentId == cat.parentId)
          .fold(-1, (m, x) => x.sort > m ? x.sort : m);
      cat = cat.copyWith(sort: last + 1);
    }
    if (id == null) {
      id = await repo.insertCategory(cat);
    } else {
      await repo.updateCategory(cat);
    }
    final parentId = cat.parentId;
    if (parentId != null) {
      await repo.moveParentUsageTo(parentId, id);
      final parent = _categoryById[parentId];
      if (!cat.archived && parent != null && parent.archived) {
        await repo.updateCategory(parent.copyWith(archived: false));
      }
    }
    await reload();
  }

  /// Borra la categoría o, si tiene movimientos o fijos, la archiva (deja de
  /// aparecer para registrar, pero su historial se conserva). Devuelve `true`
  /// si se archivó.
  Future<bool> deleteOrArchiveCategory(Category c) async {
    final archived = await repo.deleteOrArchiveCategory(c.id!);
    await reload();
    return archived;
  }

  // ------------------------------------------------------------------ fijos

  /// Al volver a primer plano: pudo cambiar el día, así que registra lo que
  /// haya vencido mientras la app estaba en segundo plano.
  Future<void> onResumed() async {
    _checkLockOnResume();
    await repo.generateDue(today);
    await reload();
    await runAutoBackupIfDue();
    unawaited(checkForUpdateIfDue());
  }

  /// Movimientos ya registrados por un fijo.
  int txnCountFor(int recurringId) =>
      _txns.where((t) => t.recurringId == recurringId).length;

  /// Guarda un fijo nuevo o editado y registra de una vez lo que ya venció
  /// (si el primer pago es una fecha pasada, todos los pagos desde entonces).
  /// Editar solo afecta pagos futuros. Pausar/reactivar sigue las reglas de
  /// [Repository.setRecurringActive]; un cobro manual que vuelve a
  /// registrarse solo empieza desde hoy. Devuelve cuántos movimientos registró.
  Future<int> saveRecurring(Recurring r) async {
    final old = r.id == null ? null : recurringById(r.id!);
    if (old == null) {
      await repo.insertRecurring(r);
    } else {
      await repo.updateRecurring(r);
      if (old.active != r.active) {
        await repo.setRecurringActive(r.id!, r.active, today);
      } else if (old.manual && !r.manual) {
        await repo.resumeRecurring(r.id!, today);
      }
    }
    // Los demás fijos ya están al día (se generan al abrir y al volver), así
    // que lo que se crea aquí es de este fijo.
    final created = await repo.generateDue(today);
    await reload();
    return created;
  }

  // --------------------------------------------------- suscripciones (§5ah)

  /// Las suscripciones y lo que suman.
  SubscriptionSummary get subscriptions => _cached(
    'subscriptions',
    () => subscriptionSummary(_recurring, _txns, today),
  );

  Map<int, PriceChange?> get _priceChanges => _cached(
    'price-changes',
    () => {
      for (final r in _recurring)
        if (r.subscription) r.id!: priceChange(r, _txns, today),
    },
  );

  /// Si cambió de precio (§5ah).
  PriceChange? priceChangeOf(Recurring r) => _priceChanges[r.id];

  /// La principal de las suscripciones, si no la ha renombrado o borrado.
  Category? get subscriptionsCategory => _categories
      .where(
        (c) =>
            c.kind == TxnKind.expense &&
            c.parentId == null &&
            c.name == kSubscriptionsCategory,
      )
      .firstOrNull;

  /// Los fijos de esta categoría suelen ser suscripciones.
  bool isSubscriptionCategory(int? id) {
    final group = subscriptionsCategory;
    final c = _categoryById[id];
    return group != null &&
        c != null &&
        (c.id == group.id || c.parentId == group.id);
  }

  /// La suscripción de este cobro si, tras corregir su monto a `cents`, hay
  /// que preguntar si ese es su precio nuevo: es su último cobro y el fijo
  /// aún cuesta otra cosa.
  Recurring? priceToConfirm(Txn charge, int cents) {
    final r = charge.recurringId == null
        ? null
        : recurringById(charge.recurringId!);
    if (r == null || !r.subscription || !r.active) return null;
    if ((r.amountCents - cents).abs() < kPriceNoiseCents) return null;
    final newer = _txns.any(
      (t) => t.recurringId == r.id && t.date.isAfter(charge.date),
    );
    return newer ? null : r;
  }

  /// Borra un fijo; sus movimientos se conservan salvo que `deleteTxns`.
  Future<void> deleteRecurring(Recurring r, {bool deleteTxns = false}) async {
    await repo.deleteRecurring(r.id!, deleteTxns: deleteTxns);
    await reload();
  }

  /// Crea un fijo desde la hoja de captura (empieza en `t.date`). Devuelve
  /// cuántos pagos registró de una vez.
  Future<int> createRecurringFromTxn(
    Txn t, {
    required Frequency frequency,
    required String name,
  }) => saveRecurring(
    Recurring(
      name: name,
      kind: t.kind,
      categoryId: t.categoryId,
      amountCents: t.amountCents,
      frequency: frequency,
      day: t.date.day,
      startDate: t.date,
      subscription: t.isExpense && isSubscriptionCategory(t.categoryId),
      debtId: t.debtId,
      accountId: t.accountId,
      toAccountId: t.toAccountId,
      goalId: t.goalId,
    ),
  );

  // ------------------------------------------------------- metas (§5aa)

  /// Todas las metas: las abiertas por fecha y, al final, las terminadas.
  List<Goal> get goals => _goals;

  List<Goal> get openGoals => [
    for (final g in _goals)
      if (!g.closed) g,
  ];

  /// Para elegir en la captura: las abiertas y, al editar algo de una
  /// terminada, esa también.
  List<Goal> goalsToPick([int? including]) => [
    for (final g in _goals)
      if (!g.closed || g.id == including) g,
  ];

  Goal? goalById(int? id) {
    for (final g in _goals) {
      if (g.id == id) return g;
    }
    return null;
  }

  /// Cómo va una meta (también una que aún no se guarda).
  GoalStatus goalStatusOf(Goal g) => goalStatus(
    g,
    txns: _txns,
    recurring: _recurring,
    today: today,
    payDay: payDayInfo.payDay,
  );

  /// Guarda una meta nueva (`id == null`) o editada y devuelve su id.
  Future<int> saveGoal(Goal g) async {
    final int id;
    if (g.id == null) {
      id = await repo.insertGoal(g);
    } else {
      id = g.id!;
      await repo.updateGoal(g);
    }
    await reload();
    return id;
  }

  Future<void> setGoalClosed(Goal g, bool closed) async {
    await repo.setGoalClosed(g.id!, closed);
    await reload();
  }

  Future<void> deleteGoal(Goal g) async {
    await repo.deleteGoal(g.id!);
    await reload();
  }

  /// Los apartados fijos de una meta.
  List<Recurring> recurringForGoal(int goalId) => [
    for (final r in _recurring)
      if (r.goalId == goalId) r,
  ];

  /// Un apartado fijo quincenal por capturar para la meta: lo que le falta
  /// entre los pagos que caben desde la siguiente quincena hasta su fecha.
  Recurring goalFixedDraft(Goal g) {
    final start = nextQuincenaStart(today, payDayInfo.payDay);
    final date = g.targetDate;
    final end = date != null && date.isBefore(start) ? null : date;
    var cents = 0;
    if (end != null) {
      final n = occurrencesBetween(
        Frequency.biweekly,
        start.day,
        start,
        end,
        start,
        end,
      ).length;
      final status = goalStatusOf(g);
      final missing = status.remainingCents - status.fixedCents;
      if (missing > 0) cents = roundUpToPeso((missing + n - 1) ~/ n);
    }
    return Recurring(
      name: g.name,
      kind: TxnKind.saving,
      categoryId: categoriesFor(TxnKind.saving).first.id!,
      amountCents: cents,
      frequency: Frequency.biweekly,
      day: start.day,
      startDate: start,
      endDate: end,
      goalId: g.id,
    );
  }

  // ------------------------------------------- palomitas de quincena (§5d)

  List<SetAside> get setAsides => _setAsides;

  /// Día de pago de las quincenas y el fijo de donde sale (si hay).
  ({int payDay, Recurring? source}) get payDayInfo =>
      quincenaPayDay(_recurring);

  Quincena get currentQuincena => Quincena.of(today, payDay: payDayInfo.payDay);

  /// La quincena para la que toca separar dinero: la actual o, si ya le
  /// pagaron la siguiente (hasta 5 días antes, §5f), esa.
  Quincena get payQuincena {
    final q = currentQuincena;
    final open = openPeriod;
    if (open == null) return q;
    final early = daysBetween(open.startDate, q.next.start);
    return early > 0 && early <= kEarlyPaydayDays ? q.next : q;
  }

  /// La quincena que se ve en Fijos.
  Quincena get quincena {
    final key = _quincenaKey;
    final q = key == null
        ? null
        : Quincena.fromKey(key, payDay: payDayInfo.payDay);
    return q ?? payQuincena;
  }

  void setQuincena(Quincena q) {
    final key = q == payQuincena ? null : q.key;
    if (key == _quincenaKey) return;
    _quincenaKey = key;
    notifyListeners();
  }

  void shiftQuincena(int delta) {
    var q = quincena;
    for (var i = 0; i < delta.abs(); i++) {
      q = delta > 0 ? q.next : q.previous;
    }
    setQuincena(q);
  }

  QuincenaPlan planFor(Quincena q) => quincenaPlan(
    q,
    recurring: _recurring,
    txns: _txns,
    setAsides: _setAsides,
    today: today,
  );

  /// Palomea (o despalomea) la parte de un fijo en una quincena; `cents`
  /// anota otro monto en lugar de la parte normal (p. ej. para ponerse al
  /// corriente). Solo es un registro: no crea movimientos.
  Future<void> setSetAside(
    QuincenaItem item,
    Quincena q,
    bool done, {
    int? cents,
  }) async {
    final id = item.recurring.id!;
    if (done) {
      await repo.markSetAside(
        SetAside(
          recurringId: id,
          quincena: q.key,
          amountCents: cents ?? item.share,
          createdAt: clock(),
        ),
      );
    } else {
      await repo.unmarkSetAside(id, q.key);
    }
    await reload();
  }

  // --------------------------------------------- separar el dinero (§5ai)

  /// La cuenta de donde sale un gasto: la que dice o, si no dice o ya no
  /// está, la principal.
  Account? spendFrom(int? id) {
    final a = accountById(id);
    return a == null || a.archived ? mainAccount : a;
  }

  Account? _saveTo(int? id) {
    final a = accountById(id);
    return a == null || a.archived ? savingAccounts.firstOrNull : a;
  }

  /// La tarjeta a la que se carga un gasto fijo, si se paga con una.
  Debt? cardOf(Recurring r) {
    final d = r.debtId == null ? null : debtById(r.debtId!);
    return d?.type == DebtType.card ? d : null;
  }

  /// La cuenta donde le pagan: de ahí se reparte el dinero.
  Account? get homeAccount => accountById(paydayAccountId);

  /// Cuánto dejar en cada lugar en esa quincena.
  Placement placementOf(Quincena q) => _cached(
    'placement-${q.key}',
    () => placementFor(
      plan: planFor(q),
      today: today,
      fromNow: q == payQuincena,
      home: homeAccount,
      accounts: activeAccounts,
      spendFrom: spendFrom,
      saveTo: _saveTo,
      cards: {
        for (final d in _debts)
          if (d.type == DebtType.card) d.id!: d,
      },
      statements: [for (final c in configuredCards) cardStatusOf(c)],
      already: (card, c) => alreadySetAside(
        card,
        c,
        txns: _txns,
        recurring: _recurring,
        setAsides: _setAsides,
        payDay: q.payDay,
      ),
      stores: [
        for (final ps in planSchedulesAll)
          if (ps.plan.isStore && !_closedDebtIds.contains(ps.plan.debtId)) ps,
      ],
      marks: _paymentMarks,
    ),
  );

  PaymentMark _markFor(PlacedItem i, Quincena q) => PaymentMark(
    kind: i.plan == null ? PaymentMarkKind.card : PaymentMarkKind.plan,
    refId: i.plan?.plan.id ?? i.statement!.cycle.id!,
    quincena: i.plan == null ? '' : q.key,
    amountCents: i.share,
    createdAt: clock(),
  );

  /// Palomea lo que falta de estos pagos: ya separó su dinero. Solo es un
  /// registro: no crea movimientos.
  Future<void> markSeparated(Iterable<PlacedItem> items, Quincena q) async {
    final left = [
      for (final i in items)
        if (!i.done) i,
    ];
    await repo.markAll(
      fixed: [
        for (final i in left)
          if (i.fixed case final item?)
            SetAside(
              recurringId: item.recurring.id!,
              quincena: q.key,
              amountCents: item.share,
              createdAt: clock(),
            ),
      ],
      others: [
        for (final i in left)
          if (i.fixed == null) _markFor(i, q),
      ],
    );
    await reload();
  }

  /// Palomea o despalomea un pago.
  Future<void> toggleSeparated(PlacedItem i, Quincena q) async {
    if (!i.done) return markSeparated([i], q);
    if (i.fixed case final item?) return setSetAside(item, q, false);
    await repo.unmarkPayment(_markFor(i, q));
    await reload();
  }

  /// De dónde sale un gasto fijo: una cuenta o una tarjeta. Solo cambia sus
  /// próximos pagos; si abona a una deuda, la sigue abonando.
  Future<void> setRecurringSource(
    Recurring r, {
    int? accountId,
    int? cardId,
  }) async {
    final debtId = cardId ?? (cardOf(r) == null ? r.debtId : null);
    await repo.updateRecurring(
      r.copyWith(
        accountId: () => cardId == null ? accountId : null,
        debtId: () => debtId,
      ),
    );
    await reload();
  }

  /// De qué cuenta salen los abonos de una compra con crédito de tienda.
  Future<void> setPlanAccount(Plan p, int? accountId) async {
    await repo.updatePlan(p.copyWith(accountId: () => accountId));
    await reload();
  }

  /// Con qué cuenta se paga una tarjeta.
  Future<void> setCardAccount(Debt card, int? accountId) async {
    await repo.updateDebt(card.copyWith(accountId: () => accountId));
    await reload();
  }

  // ------------------------------------------------ bandas plegables (§5g)

  /// Bandas plegadas (claves de [SettingKeys.collapsed]).
  Set<String> get collapsedSections {
    final raw = _settings[SettingKeys.collapsed];
    if (raw == null) return kCollapsedByDefault;
    return {
      for (final k in raw.split(','))
        if (k.isNotEmpty) k,
    };
  }

  bool isCollapsed(String section) => collapsedSections.contains(section);

  /// Pliega o despliega una banda y lo recuerda.
  Future<void> setCollapsed(String section, bool collapsed) async {
    final set = {...collapsedSections};
    if (collapsed ? !set.add(section) : !set.remove(section)) return;
    await repo.setSetting(
      SettingKeys.collapsed,
      (set.toList()..sort()).join(','),
    );
    await reload();
  }

  // ------------------------------------------------- periodos y cobros (§5f)

  /// Del más antiguo al abierto.
  List<Period> get periods => _periods;

  /// El periodo abierto (el último), o `null` si aún no hay cobros.
  Period? get openPeriod => _periods.isEmpty ? null : _periods.last;

  /// El periodo que abrió este ingreso, si fue un cobro.
  Period? periodOpenedBy(int txnId) {
    for (final p in _periods) {
      if (p.incomeTxnId == txnId) return p;
    }
    return null;
  }

  /// `true` si ya hay un cobro ese día (sin contar el movimiento
  /// `exceptTxnId`): no puede haber dos.
  bool hasPaydayOn(DateTime date, {int? exceptTxnId}) {
    for (final p in _periods) {
      if (p.incomeTxnId != exceptTxnId && p.startDate == dateOnly(date)) {
        return true;
      }
    }
    return false;
  }

  /// "Libre para gastar" del periodo abierto; `null` sin periodos.
  PeriodSummary? get periodNow => _cached('periodNow', () {
    final open = openPeriod;
    if (open == null) return null;
    return periodSummary(
      open: open,
      periods: _periods,
      txns: _txns,
      recurring: _recurring,
      today: today,
      plans: planSchedulesAll,
      closedDebts: _closedDebtIds,
      lendingMoves: _lendingMoves,
      savingAccounts: {
        for (final a in _accounts)
          if (a.type.isSaving) a.id!,
      },
    );
  });

  /// El fijo de cobro manual que marca la fecha habitual (si hay).
  Recurring? get paydaySource => paydaySourceOf(_recurring);

  /// Fecha habitual del próximo cobro; `null` sin periodos.
  DateTime? get nextExpectedPayday {
    final summary = periodNow;
    if (summary == null) return null;
    return expectedPayday(
      open: summary.period,
      estimated: summary.nextPayday,
      source: paydaySource,
    );
  }

  /// Toca preguntar "¿Ya te pagaron?" en Inicio: ya llegó la fecha habitual
  /// y aún no se registra el cobro.
  bool get paydayDue {
    final d = nextExpectedPayday;
    return d != null && !today.isBefore(d);
  }

  Txn? _txnById(int id) {
    for (final t in _txns) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// El ingreso del último cobro registrado.
  Txn? get _lastPaydayTxn {
    final open = openPeriod;
    return open == null ? null : _txnById(open.incomeTxnId);
  }

  /// Monto que sugiere "Me pagaron": el del último cobro o, si no hay, el del
  /// fijo de cobro manual.
  int? get suggestedPaydayCents =>
      _lastPaydayTxn?.amountCents ?? paydaySource?.amountCents;

  /// Categoría de los cobros: la del fijo de cobro manual, la del último
  /// cobro o "Sueldo".
  int get _paydayCategoryId {
    final fromSource = paydaySource?.categoryId;
    if (fromSource != null) return fromSource;
    final fromLast = _lastPaydayTxn?.categoryId;
    if (fromLast != null) return fromLast;
    final income = categoriesFor(TxnKind.income);
    for (final c in income) {
      if (c.name == 'Sueldo') return c.id!;
    }
    return (income.isNotEmpty
            ? income.first
            : _categories.firstWhere((c) => c.kind == TxnKind.income))
        .id!;
  }

  /// "Me pagaron": registra el cobro, cierra el periodo que contenía esa
  /// fecha el día anterior y abre uno nuevo. Devuelve el periodo nuevo y el
  /// que se cerró (si había); lo que pasó del cerrado es `opened.carryCents`.
  Future<({Period opened, Period? closed})> registerPayday({
    required int cents,
    required DateTime date,
    int? accountId,
  }) async {
    final source = paydaySource;
    final id = await repo.registerPayday(
      Txn(
        date: dateOnly(date),
        kind: TxnKind.income,
        nature: Nature.fixed,
        categoryId: _paydayCategoryId,
        amountCents: cents,
        note: source?.name,
        recurringId: source?.id,
        createdAt: clock(),
        accountId: accountId ?? paydayAccountId,
      ),
    );
    // Fijos y Separa tu dinero vuelven a la quincena que toca.
    _quincenaKey = null;
    await reload();
    final i = _periods.indexWhere((p) => p.id == id);
    return (opened: _periods[i], closed: i > 0 ? _periods[i - 1] : null);
  }

  /// Manda el sobrante del periodo cerrado a ahorro: un apartado fechado su
  /// último día, así no pasa al siguiente.
  Future<void> sendLeftoverToSavings(
    Period closed, {
    required int cents,
    required int categoryId,
    int? toAccountId,
  }) async {
    final accounts = defaultAccountsFor(TxnKind.saving);
    await repo.setLeftover(
      closed.id!,
      Leftover.saving,
      saving: Txn(
        date: closed.endDate!,
        kind: TxnKind.saving,
        nature: Nature.oneTime,
        categoryId: categoryId,
        amountCents: cents,
        note: 'Sobrante del periodo',
        createdAt: clock(),
        accountId: accounts.from,
        toAccountId: toAccountId ?? accounts.to,
      ),
    );
    await reload();
  }

  /// Deja que el sobrante pase al periodo siguiente.
  Future<void> carryLeftover(Period closed) async {
    await repo.setLeftover(closed.id!, Leftover.carry);
    await reload();
  }

  /// Los pagos de cada día y lo que quedaría (§5ae), al menos hasta el fin de
  /// `month`.
  PaymentCalendar calendarFor(DateTime month) {
    final summary = periodNow;
    final end = DateTime.utc(month.year, month.month + 1, 0);
    final to = summary == null ? end : maxDate(end, summary.nextPayday);
    return _cached(
      'calendar-${toYmd(to)}',
      () => paymentCalendar(
        today: today,
        to: to,
        recurring: _recurring,
        installments: installmentsBetween(addDays(today, 1), to),
        summary: summary,
        cards: [for (final c in configuredCards) cardStatusOf(c)],
        lendings: lendingStatuses,
        paydayCents: suggestedPaydayCents,
      ),
    );
  }

  /// "Ya lo pagué": registra hoy un pago pendiente de un fijo y lo da por
  /// hecho para que no se vuelva a registrar en su fecha.
  Future<void> payEarly(UpcomingPayment p) async {
    await repo.payEarly(p.recurring, p.date, today);
    await reload();
  }

  // ------------------------------------------- avisos y respaldo automático

  bool _flag(String key) => _settings[key] != '0';

  Future<void> _setFlag(String key, bool on) async {
    await repo.setSetting(key, on ? '1' : '0');
    await reload();
  }

  /// Aviso "¿Ya te pagaron?" el día habitual de cobro (CLAUDE.md §5f).
  bool get remindPayday => _flag(SettingKeys.remindersQuincena);

  /// Aviso un día antes de cada cobro.
  bool get remindPayments => _flag(SettingKeys.remindersPayments);

  Future<void> setRemindPayday(bool on) =>
      _setFlag(SettingKeys.remindersQuincena, on);

  Future<void> setRemindPayments(bool on) =>
      _setFlag(SettingKeys.remindersPayments, on);

  /// Avisos de la tarjeta de crédito (§5h).
  bool get remindCard => _flag(SettingKeys.remindersCard);

  Future<void> setRemindCard(bool on) =>
      _setFlag(SettingKeys.remindersCard, on);

  /// Se pide al tocar un aviso: la barra vuelve a Inicio.
  final ValueNotifier<bool> homeJump = ValueNotifier(false);

  void requestShowHome() => homeJump.value = true;

  /// Se pide al tocar un aviso de tarjeta: abre la pantalla Tarjeta de esa
  /// deuda.
  final ValueNotifier<int?> cardJump = ValueNotifier(null);

  /// Se pide al tocar el aviso de que alguien quedó de pagarle: abre su
  /// pantalla.
  final ValueNotifier<int?> lendingJump = ValueNotifier(null);

  /// Se pide al tocar el recordatorio diario (y, desde la fase 24, el botón
  /// del widget): Inicio y, encima, la captura de un gasto.
  final ValueNotifier<bool> captureJump = ValueNotifier(false);

  /// Lo que pide un aviso según su `payload` (ver [cardPayload] y
  /// [kCapturePayload]).
  void openFromReminder(String payload) {
    if (payload == kCapturePayload) {
      captureJump.value = true;
      return;
    }
    if (cardIdFromPayload(payload) case final id?) {
      cardJump.value = id;
    } else if (lendingIdFromPayload(payload) case final id?) {
      lendingJump.value = id;
    } else {
      requestShowHome();
    }
  }

  /// Recordatorio diario para registrar los gastos (§5r).
  bool get remindDaily => _flag(SettingKeys.remindersDaily);

  Future<void> setRemindDaily(bool on) =>
      _setFlag(SettingKeys.remindersDaily, on);

  /// Hora del recordatorio diario, en minutos desde la medianoche.
  int get dailyReminderMinutes =>
      parseHm(_settings[SettingKeys.dailyReminderTime]) ??
      kDailyReminderDefaultMinutes;

  Future<void> setDailyReminderMinutes(int minutes) async {
    await repo.setSetting(SettingKeys.dailyReminderTime, formatHm(minutes));
    await reload();
  }

  /// ¿Hoy ya se registró algo a mano? (no cuenta lo que registró solo un fijo
  /// o una compra a meses o a abonos).
  bool get loggedToday {
    final day = today;
    return _txns.any(
      (t) =>
          t.recurringId == null &&
          t.planId == null &&
          dateOnly(t.createdAt) == day,
    );
  }

  /// Los avisos que tocan ahora (ver [buildReminders]).
  List<Reminder> get pendingReminders => buildReminders(
    now: clock(),
    recurring: _recurring,
    payday: remindPayday ? nextExpectedPayday : null,
    payments: remindPayments,
    cards: remindCard ? [for (final c in configuredCards) cardStatusOf(c)] : [],
    installments: installmentsBetween(
      addDays(today, 1),
      addDays(today, kReminderHorizonDays),
    ),
    lendings: lendingStatuses,
    dailyAt: remindDaily ? dailyReminderMinutes : null,
    loggedToday: loggedToday,
    raises: {
      for (final r in subscriptions.active)
        if (priceChangeOf(r)
            case (beforeCents: _, :final diffCents, since: null)
            when diffCents > 0)
          r.id!: diffCents,
    },
  );

  List<Reminder>? _scheduled;

  /// Reprograma los avisos solo si cambió algo.
  Future<void> _syncReminders() async {
    final scheduler = reminders;
    if (scheduler == null) return;
    final list = pendingReminders;
    if (_scheduled != null && listEquals(_scheduled, list)) return;
    _scheduled = list;
    try {
      await scheduler.replaceAll(list);
    } catch (_) {
      _scheduled = null; // Se intenta de nuevo en la siguiente recarga.
    }
  }

  /// Pide el permiso de notificaciones una sola vez (al abrir la app).
  Future<void> askNotificationPermissionOnce() async {
    final scheduler = reminders;
    if (scheduler == null ||
        _settings[SettingKeys.notifPermissionAsked] == '1' ||
        !(remindPayday || remindPayments || remindCard || remindDaily)) {
      return;
    }
    await repo.setSetting(SettingKeys.notifPermissionAsked, '1');
    await reload();
    try {
      await whileExternal(scheduler.requestPermission);
    } catch (_) {}
  }

  /// Pide el permiso (al encender un aviso). `true` si se tiene.
  Future<bool> requestNotificationPermission() async {
    try {
      return await whileExternal(
        () async => await reminders?.requestPermission() ?? false,
      );
    } catch (_) {
      return false;
    }
  }

  // ------------------------------------------------ otras monedas (§5t)

  /// El último tipo de cambio que se usó para esa moneda, o `null`.
  int? lastRate(String code) =>
      int.tryParse(_settings[SettingKeys.fxRate(code)] ?? '');

  /// Lo recuerda para la siguiente vez (sin recargar: lo hace quien guarda
  /// el movimiento).
  Future<void> rememberRate(String code, int rateE4) =>
      _putSetting(SettingKeys.fxRate(code), '$rateE4');

  // ----------------------------------------------- widget de inicio (§5u)

  /// Cifras en el widget (encendido por defecto); apagado solo muestra el
  /// botón "+ Gasto".
  bool get widgetShowAmounts => _flag(SettingKeys.widgetAmounts);

  Future<void> setWidgetShowAmounts(bool on) =>
      _setFlag(SettingKeys.widgetAmounts, on);

  /// Lo que debe mostrar el widget ahora.
  HomeWidgetData get homeWidgetNow =>
      homeWidgetData(periodNow, today, showAmounts: widgetShowAmounts);

  HomeWidgetData? _widgetShown;

  /// Actualiza el widget solo si cambió lo que muestra.
  Future<void> _syncHomeWidget() async {
    final gateway = homeWidget;
    if (gateway == null) return;
    final data = homeWidgetNow;
    if (data == _widgetShown) return;
    _widgetShown = data;
    try {
      await gateway.update(data);
    } catch (_) {
      _widgetShown = null; // Se intenta de nuevo en la siguiente recarga.
    }
  }

  // ------------------------------------------------ ver en la PC (§5v)

  /// Lo que muestra el panel de la PC para ese mes (`null` = el actual).
  PcDashboard pcDashboard({DateTime? month}) {
    final m = month ?? DateTime.utc(today.year, today.month);
    final free = homeWidgetData(periodNow, today);
    final summary = monthSummary(_txns, m.year, m.month);
    final year = yearSummary(_txns, m.year);
    return PcDashboard(
      now: clock(),
      freeTitle: free.title,
      freeLine: free.subtitle,
      hasAccounts: hasAccounts,
      have: totalInAccounts,
      owe: totalDebts,
      lent: totalLentCents,
      month: m,
      income: summary.income,
      expense: summary.expense,
      netSaved: summary.netSaved,
      categories: [
        for (final g in categoryGroupSpending(summary, _categories))
          (
            name: g.category.name,
            spent: g.spent,
            budget: g.budget,
            budgetedSpent: g.budgetedSpent,
          ),
      ],
      movements: [
        for (final t in _txns)
          if (t.date.year == m.year && t.date.month == m.month)
            PcMovement(
              date: t.date,
              concept: (t.note?.trim().isNotEmpty ?? false)
                  ? t.note!.trim()
                  : (categoryById(t.categoryId)?.name ?? ''),
              category: categoryLabel(t.categoryId),
              kind: t.kind.label,
              signedCents: t.signedCents,
              foreign: t.isForeign
                  ? formatForeign(t.foreignCents!, t.currency!)
                  : null,
            ),
      ],
      yearRows: [
        for (var i = 0; i < 12; i++)
          (
            label: kMonthNames[i],
            income: year.months[i].income,
            expense: year.months[i].expense,
          ),
      ],
    );
  }

  /// Un archivo para descargar desde la PC: `excel` o `csv` (de `year`, o
  /// todo si es `null`) o el `respaldo`.
  Future<PcFile?> pcDownload(String what, int? year) async {
    final now = clock();
    switch (what) {
      case 'excel':
        return (
          name: XlsxExport.suggestedFileName(now, year: year),
          mimeType: XlsxExport.mimeType,
          bytes: xlsxBytes(year: year),
        );
      case 'csv':
        return (
          name: CsvExport.suggestedFileName(now, year: year),
          mimeType: 'text/csv; charset=utf-8',
          bytes: CsvExport.bytes(
            txns: _txns,
            debtMoves: _debtMoves,
            categories: _categories,
            recurring: _recurring,
            debts: _debts,
            accounts: _accounts,
            accountMoves: _accountMoves,
            lendings: _lendings,
            lendingMoves: _lendingMoves,
            year: year,
          ),
        );
      case 'respaldo':
        final bytes = await Backup.toJsonBytes(repo);
        // Quedó en la PC: ya es un respaldo fuera del teléfono (§5y).
        await markBackedUp();
        return (
          name: Backup.suggestedFileName(now),
          mimeType: 'application/json',
          bytes: bytes,
        );
    }
    return null;
  }

  // --------------------------------------------------- libro de Excel (§5s)

  /// El libro de Excel con lo de `year` o, sin él, todo: movimientos, cada
  /// mes, por categoría y los saldos de hoy de cuentas y deudas.
  Uint8List xlsxBytes({int? year}) => XlsxExport.bytes(
    txns: _txns,
    debtMoves: _debtMoves,
    categories: _categories,
    recurring: _recurring,
    debts: _debts,
    accounts: _accounts,
    accountMoves: _accountMoves,
    accountBalances: {
      for (final a in activeAccounts) a.id!: accountStatusOf(a).balanceCents,
    },
    debtBalances: {
      for (final d in _debts)
        if (!d.closed) d.id!: statusOf(d).balanceCents,
    },
    lendings: _lendings,
    lendingMoves: _lendingMoves,
    lendingBalances: {for (final l in openLendings) l.lending.id!: l.owedCents},
    today: today,
    year: year,
  );

  // -------------------------------------------------------- bloqueo (§5r)

  /// La app está bloqueada: la pantalla de bloqueo tapa todo.
  final ValueNotifier<bool> locked = ValueNotifier(false);

  /// Hay con qué bloquear (en las pruebas sin doble, no).
  bool get canLock => lock != null;

  /// Bloqueo encendido en Ajustes (apagado por defecto).
  bool get lockEnabled => lock != null && _settings[SettingKeys.appLock] == '1';

  /// Tiempo fuera de la app que vuelve a pedir el desbloqueo (1 minuto si no
  /// se eligió otro; 0 = al salir).
  Duration get lockAfter => Duration(
    seconds:
        int.tryParse(_settings[SettingKeys.appLockAfter] ?? '') ??
        kDefaultLockAfterSeconds,
  );

  DateTime? _hiddenAt;
  bool _authenticating = false;
  int _external = 0;

  /// La app dejó de verse (otra app, la pantalla de inicio o el teléfono
  /// apagado). No cuenta mientras se pide la huella o se usa un selector de
  /// archivos, el instalador o un permiso de la propia app.
  void onHidden() {
    if (_authenticating || _external > 0 || locked.value) return;
    _hiddenAt ??= clock();
  }

  void _checkLockOnResume() {
    final at = _hiddenAt;
    _hiddenAt = null;
    if (at == null || !lockEnabled) return;
    if (clock().difference(at) >= lockAfter) locked.value = true;
  }

  /// Corre algo que abre otra pantalla de Android (selector de archivos,
  /// instalador, permisos) sin que al volver se pida el desbloqueo.
  Future<T> whileExternal<T>(Future<T> Function() action) async {
    _external++;
    try {
      return await action();
    } finally {
      _external--;
    }
  }

  Future<LockResult> _authenticate(String reason) async {
    final gateway = lock;
    if (gateway == null) return LockResult.notAvailable;
    if (_authenticating) return LockResult.canceled;
    _authenticating = true;
    try {
      return await gateway.authenticate(reason);
    } finally {
      _authenticating = false;
    }
  }

  /// Pide la huella o el bloqueo del teléfono y, si sale bien, desbloquea.
  Future<LockResult> unlock() async {
    final r = await _authenticate('Desbloquea Cuentas Claras');
    if (r == LockResult.success) {
      _hiddenAt = null;
      locked.value = false;
    }
    return r;
  }

  /// Enciende el bloqueo después de confirmar con la huella (así se sabe que
  /// funciona en este teléfono) o lo apaga.
  Future<LockResult> setLockEnabled(bool on) async {
    if (on) {
      final gateway = lock;
      if (gateway == null || !await gateway.isSupported()) {
        return LockResult.notAvailable;
      }
      final r = await _authenticate('Confirma para activar el bloqueo');
      if (r != LockResult.success) return r;
    }
    await repo.setSetting(SettingKeys.appLock, on ? '1' : '0');
    await reload();
    return LockResult.success;
  }

  /// Entra sin desbloquear y apaga el bloqueo: solo cuando el teléfono ya no
  /// tiene huella ni bloqueo de pantalla (cualquiera entra al teléfono).
  Future<void> disableLockWithoutPhoneLock() async {
    await repo.setSetting(SettingKeys.appLock, '0');
    await reload();
    locked.value = false;
  }

  Future<void> setLockAfterSeconds(int seconds) async {
    await repo.setSetting(SettingKeys.appLockAfter, '$seconds');
    await reload();
  }

  bool get autoBackupEnabled => _flag(SettingKeys.autoBackup);

  Future<void> setAutoBackup(bool on) async {
    await _setFlag(SettingKeys.autoBackup, on);
    if (on) await runAutoBackupIfDue();
  }

  /// Día del último respaldo automático.
  DateTime? get lastAutoBackup =>
      tryParseYmd(_settings[SettingKeys.lastAutoBackup]);

  /// Por qué falló el último intento de respaldo automático (solo en esta
  /// sesión), o `null`.
  String? get autoBackupError => _autoBackupError;
  String? _autoBackupError;
  bool _autoBackupRunning = false;

  /// Guarda el respaldo automático si toca: encendido, con movimientos y 7
  /// días o más desde el último. Devuelve dónde quedó, o `null` si no tocaba
  /// o falló (ver [autoBackupError]).
  Future<String?> runAutoBackupIfDue() async {
    final gateway = autoBackup;
    if (gateway == null || !autoBackupEnabled || _autoBackupRunning) {
      return null;
    }
    if (!isAutoBackupDue(_txns.length, lastAutoBackup, today)) return null;
    _autoBackupRunning = true;
    try {
      final bytes = await Backup.toJsonBytes(repo);
      final where = await gateway.save(
        'cuentas-claras-auto-${toYmd(today)}.json',
        bytes,
      );
      _autoBackupError = null;
      // Solo cambia ese ajuste: sin recargar toda la BD (§5l).
      await _putSetting(SettingKeys.lastAutoBackup, toYmd(today));
      notifyListeners();
      return where;
    } catch (e) {
      _autoBackupError = '$e';
      notifyListeners();
      return null;
    } finally {
      _autoBackupRunning = false;
    }
  }

  // ------------------------------------------------- actualizaciones (§5i)

  ReleaseInfo? _update;
  bool _checkingUpdate = false;
  bool _downloadingUpdate = false;

  /// Avance de la descarga (0 a 1, `null` si no se sabe o no hay descarga).
  /// Va aparte para no reconstruir toda la app en cada pedazo.
  final ValueNotifier<double?> updateProgress = ValueNotifier(null);

  /// Hay de dónde actualizar (en las pruebas sin doble, no).
  bool get canUpdate => updates != null;

  /// Versión más nueva que la instalada, si la última revisión encontró una.
  ReleaseInfo? get availableUpdate => _update;

  bool get checkingUpdate => _checkingUpdate;
  bool get downloadingUpdate => _downloadingUpdate;

  /// Buscar actualizaciones al abrir la app (encendido por defecto).
  bool get autoUpdateCheck => _flag(SettingKeys.autoUpdateCheck);

  Future<void> setAutoUpdateCheck(bool on) =>
      _setFlag(SettingKeys.autoUpdateCheck, on);

  /// Día de la última revisión que sí llegó a GitHub.
  DateTime? get lastUpdateCheck =>
      tryParseYmd(_settings[SettingKeys.lastUpdateCheck]);

  /// La versión nueva para el aviso de Inicio, salvo que se haya cerrado ese
  /// aviso para esa versión.
  ReleaseInfo? get updateNotice {
    final u = _update;
    if (u == null || _settings[SettingKeys.updateDismissed] == u.version) {
      return null;
    }
    return u;
  }

  /// Guarda un ajuste sin recargar todo de la BD (solo cambia ese valor).
  Future<void> _putSetting(String key, String value) async {
    await repo.setSetting(key, value);
    _settings = {..._settings, key: value};
  }

  /// Revisa GitHub. Devuelve la versión nueva, o `null` si ya está al día.
  /// Lanza [UpdateException] (u otro error) si no pudo revisar. `silent`
  /// (revisión automática): no reconstruye la app al empezar y, al terminar,
  /// solo si encontró algo distinto; nunca recarga la BD (§5l).
  Future<ReleaseInfo?> checkForUpdate({bool silent = false}) async {
    final gateway = updates;
    if (gateway == null || _checkingUpdate) return _update;
    final before = _update;
    _checkingUpdate = true;
    if (!silent) notifyListeners();
    try {
      final latest = await gateway.latest();
      _update = latest != null && isNewerVersion(latest.version, currentVersion)
          ? latest
          : null;
      await _putSetting(SettingKeys.lastUpdateCheck, toYmd(today));
    } finally {
      _checkingUpdate = false;
      if (!silent || _update != before) notifyListeners();
    }
    return _update;
  }

  /// Revisión automática, sin avisar si falla (sin internet se intenta
  /// después): siempre al abrir la app y, al volver a ella, una vez al día.
  Future<void> checkForUpdateIfDue({bool onStart = false}) async {
    if (updates == null || !autoUpdateCheck) return;
    final last = lastUpdateCheck;
    if (!onStart && last != null && !last.isBefore(today)) return;
    try {
      await checkForUpdate(silent: true);
    } catch (_) {}
  }

  /// Cierra el aviso de Inicio para esta versión (sigue en Ajustes).
  Future<void> dismissUpdateNotice() async {
    final u = _update;
    if (u == null) return;
    await _putSetting(SettingKeys.updateDismissed, u.version);
    notifyListeners();
  }

  /// ¿Android ya deja que la app instale actualizaciones?
  Future<bool> canInstallUpdates() async {
    try {
      return await updates?.canInstall() ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Abre el ajuste del teléfono para permitirlo.
  Future<void> openInstallSettings() async {
    await whileExternal(() async {
      await updates?.openInstallSettings();
    });
  }

  /// Descarga la versión nueva y abre el instalador de Android, que pide
  /// confirmar. Lanza si falla la descarga o el instalador.
  Future<void> downloadAndInstallUpdate() async {
    final gateway = updates;
    final release = _update;
    if (gateway == null || release == null || _downloadingUpdate) return;
    _downloadingUpdate = true;
    updateProgress.value = 0;
    notifyListeners();
    try {
      final path = await gateway.download(
        release,
        onProgress: (p) => updateProgress.value = p,
      );
      await whileExternal(() => gateway.install(path));
    } finally {
      _downloadingUpdate = false;
      updateProgress.value = null;
      notifyListeners();
    }
  }

  // --------------------------------------------------- borrar datos (§5j)

  /// Lo que se borraría de un mes: movimientos, cuántos de ellos son cobros
  /// (abrieron un periodo) y pagos o cambios de deudas.
  ({int txns, int paydays, int debtMoves, int accountMoves, int lendingMoves})
  countInMonth(DateTime month) {
    bool inMonth(DateTime d) => d.year == month.year && d.month == month.month;
    final txns = [
      for (final t in _txns)
        if (inMonth(t.date)) t,
    ];
    return (
      txns: txns.length,
      paydays: txns.where((t) => periodOpenedBy(t.id!) != null).length,
      debtMoves: _debtMoves.where((m) => inMonth(m.date)).length,
      accountMoves: _accountMoves.where((m) => inMonth(m.date)).length,
      lendingMoves: _lendingMoves.where((m) => inMonth(m.date)).length,
    );
  }

  /// Respaldo de seguridad en Descargas/Cuentas Claras antes de borrar
  /// (fuera de la rotación de los automáticos). Devuelve dónde quedó, o
  /// `null` si no hay dónde guardarlo (pruebas). Lanza si falla.
  Future<String?> saveSafetyBackup() async {
    final gateway = autoBackup;
    if (gateway == null) return null;
    final now = clock();
    final time =
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}';
    final bytes = await Backup.toJsonBytes(repo);
    return gateway.save(
      'cuentas-claras-antes-de-borrar-${toYmd(now)}-$time.json',
      bytes,
    );
  }

  /// Borra los movimientos y los pagos de deudas del mes. Devuelve cuántos
  /// registros borró.
  Future<int> deleteMonth(DateTime month) async {
    final r = await repo.deleteBetween(
      DateTime.utc(month.year, month.month),
      DateTime.utc(month.year, month.month + 1, 0),
    );
    _deletedPeriods.clear();
    await reload();
    return r.txns + r.debtMoves + r.accountMoves + r.lendingMoves;
  }

  /// Borra todos los datos (ver [Repository.resetAll]).
  Future<void> resetAll() async {
    await repo.resetAll();
    _deletedPeriods.clear();
    _quincenaKey = null;
    _filter = const TxnFilter();
    await reload();
  }

  // ----------------------------------------------------------------- deudas

  /// Abiertas primero, luego liquidadas; por nombre.
  List<Debt> get debts => _debts;
  List<DebtMove> get debtMoves => _debtMoves;

  Debt? debtById(int id) {
    for (final d in _debts) {
      if (d.id == id) return d;
    }
    return null;
  }

  /// Estado de una deuda. Una tarjeta configurada debe lo que dicen sus
  /// ciclos (§5h).
  DebtStatus statusOf(Debt d) {
    final status = debtStatus(
      d,
      txns: _txns,
      moves: _debtMoves,
      recurring: _recurring,
      today: today,
      plans: planSchedulesAll,
    );
    return d.isConfiguredCard
        ? status.withBalance(cardStatusOf(d).owedTotal)
        : status;
  }

  // ----------------------------------------------- plan de deudas (§5ab)

  /// Lo que da de más a sus deudas cada quincena; `null` si aún no usa el
  /// plan.
  int? get debtExtraCents =>
      int.tryParse(_settings[SettingKeys.debtExtra] ?? '');

  Future<void> setDebtExtra(int cents) async {
    await _putSetting(SettingKeys.debtExtra, '$cents');
    notifyListeners();
  }

  PayoffOrder get debtOrder =>
      PayoffOrder.fromCode(_settings[SettingKeys.debtOrder]);

  Future<void> setDebtOrder(PayoffOrder order) async {
    await _putSetting(SettingKeys.debtOrder, order.code);
    notifyListeners();
  }

  /// Guarda cuánto se le paga al mes a una deuda (0 = tarjeta que se paga
  /// completa).
  Future<void> setDebtPay(Debt d, int cents) async {
    await repo.updateDebt(d.copyWith(payCents: () => cents));
    await reload();
  }

  /// Lo que hace falta de cada deuda abierta y lo que ya se dio a mano en
  /// esta quincena en las que quedaron en cero.
  ({List<PayoffDebt> debts, int settled}) get _payoffInput =>
      _cached('payoffInput', () {
        final q = currentQuincena;
        final out = <PayoffDebt>[];
        var settled = 0;
        for (final d in _debts) {
          final status = statusOf(d);
          final p = payoffDebt(
            status,
            card: d.isConfiguredCard ? cardStatusOf(d) : null,
            schedules: planSchedulesAll,
            today: today,
            quincena: q,
          );
          if (p != null) {
            out.add(p);
          } else if (d.type != DebtType.card) {
            settled += handPaidIn(status, q.start, today);
          }
        }
        return (debts: out, settled: settled);
      });

  /// El plan con el orden elegido (o con `order`, para comparar).
  PayoffPlan payoff([PayoffOrder? order]) {
    final o = order ?? debtOrder;
    return _cached('payoff-${o.code}', () {
      final input = _payoffInput;
      return payoffPlan(
        input.debts,
        today: today,
        quincena: currentQuincena,
        extraCents: debtExtraCents ?? 0,
        order: o,
        settledCents: input.settled,
      );
    });
  }

  /// Lo que se libera cada quincena al liquidar una deuda, en pesos cerrados.
  /// 0 si no usa el plan, si no hay otras que pagar o si no se sabe cuánto le
  /// pagaba.
  int freedPerQuincena(Debt d) {
    if (debtExtraCents == null || d.closed) return 0;
    if (!payoff().debts.any((p) => p.id != d.id)) return 0;
    final status = statusOf(d);
    if (d.type == DebtType.card) return (d.payCents ?? 0) ~/ 200 * 100;
    final monthly = status.plan?.monthlyCents ?? d.payCents ?? 0;
    return monthly ~/ 200 * 100;
  }

  /// Cuánto le ha sobrado en promedio en sus últimos periodos.
  ({int cents, int periods})? get usualLeftover =>
      _cached('leftover', () => averageLeftover(_periods, _txns));

  // ------------------------------------ compras a meses y a abonos (§5p)

  List<Plan> get plans => _plans;

  Plan? planById(int id) {
    for (final p in _plans) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Todas las compras con sus fechas (una vez por cambio de datos o día).
  List<PlanSchedule> get planSchedulesAll => _cached(
    'plans',
    () => planSchedules(plans: _plans, debts: _debts, cycles: _cardCycles),
  );

  /// Las compras de una tarjeta o tienda, las que faltan primero.
  List<PlanSchedule> schedulesOf(int debtId) {
    final list = [
      for (final ps in planSchedulesAll)
        if (ps.plan.debtId == debtId) ps,
    ];
    list.sort((a, b) {
      if (a.finished != b.finished) return a.finished ? 1 : -1;
      return b.plan.purchaseDate.compareTo(a.plan.purchaseDate);
    });
    return list;
  }

  PlanSchedule? scheduleOf(int planId) {
    for (final ps in planSchedulesAll) {
      if (ps.plan.id == planId) return ps;
    }
    return null;
  }

  Set<int> get _closedDebtIds => {
    for (final d in _debts)
      if (d.closed) d.id!,
  };

  /// Mensualidades y abonos aún sin registrar entre dos fechas (Próximos
  /// pagos, avisos).
  List<Installment> installmentsBetween(DateTime from, DateTime to) =>
      upcomingInstallments(
        planSchedulesAll,
        from,
        to,
        skipDebts: _closedDebtIds,
      );

  /// Registra una compra a meses o a abonos y, si ya vencieron, sus
  /// primeras mensualidades. Devuelve cuántas registró de una vez.
  Future<int> addPlan(Plan p, {Txn? replacing}) async {
    await repo.insertPlan(p, replacingTxn: replacing?.id);
    final created = await repo.generateDue(today);
    await reload();
    return created;
  }

  Future<void> renamePlan(Plan p, String name) async {
    await repo.updatePlan(p.copyWith(name: name));
    await reload();
  }

  /// Borra una compra; sus mensualidades registradas se conservan salvo que
  /// `deleteTxns`.
  Future<void> deletePlan(Plan p, {bool deleteTxns = false}) async {
    await repo.deletePlan(p.id!, deleteTxns: deleteTxns);
    await reload();
  }

  /// Mensualidades o abonos ya registrados de una compra.
  int txnCountForPlan(int planId) =>
      _txns.where((t) => t.planId == planId).length;

  /// Lo que sale en "Pagado con" (§5p): tarjetas abiertas y, si `stores`,
  /// créditos de tienda abiertos (más `including`, ya ligada al editar).
  List<Debt> creditDebts({bool stores = true, int? including}) => [
    for (final d in _debts)
      if ((d.type == DebtType.card || (stores && d.type == DebtType.store)) &&
          (!d.closed || d.id == including))
        d,
  ];

  /// Las fechas que tendría una compra que aún no se guarda (§5ac).
  PlanSchedule previewPlan(Plan p) =>
      planSchedules(plans: [p], debts: _debts, cycles: _cardCycles).single;

  /// Con qué se suele comprar a meses (§5ac): lo de la última compra o, si no
  /// hay, la primera tarjeta o crédito; `null` si no hay ninguno.
  Debt? get usualCredit {
    final credits = creditDebts();
    Plan? last;
    for (final p in _plans) {
      if (!credits.any((d) => d.id == p.debtId)) continue;
      if (last == null || p.createdAt.isAfter(last.createdAt)) last = p;
    }
    return last == null ? credits.firstOrNull : debtById(last.debtId);
  }

  /// Cada cuándo se paga lo que se compra con un crédito: como la última vez;
  /// si no se ha usado, cada mes.
  Frequency storeFrequencyOf(int debtId) {
    Plan? last;
    for (final p in _plans) {
      if (p.debtId != debtId || p.frequency == null) continue;
      if (last == null || p.createdAt.isAfter(last.createdAt)) last = p;
    }
    return last?.frequency ?? Frequency.monthly;
  }

  // ------------------------------------------------ tarjeta de crédito (§5h)

  List<CardCycle> get cardCycles => _cardCycles;

  /// Tarjetas con día de corte que no están liquidadas.
  List<Debt> get configuredCards => [
    for (final d in _debts)
      if (d.isConfiguredCard && !d.closed) d,
  ];

  CardStatus cardStatusOf(Debt card) => cardStatus(
    card: card,
    cycles: _cardCycles,
    txns: _txns,
    moves: _debtMoves,
    today: today,
    plans: planSchedulesAll,
  );

  /// Corte al que entra una compra con la tarjeta en esa fecha.
  DateTime cardCutOn(Debt card, DateTime date) =>
      cardCutFor(card, _cardCycles, date);

  /// Fecha límite del corte `cut`: la del ciclo guardado o la sugerida.
  DateTime cardDueOn(Debt card, DateTime cut) {
    for (final c in _cardCycles) {
      if (c.debtId == card.id && c.cutDate == cut) return c.dueDate;
    }
    return suggestedDueDate(cut, card.dueDays);
  }

  /// La tarjeta del aviso de Inicio: su estado de cuenta está pendiente y
  /// la fecha límite cae a más tardar 16 días después del inicio del periodo
  /// abierto (o ya pasó). `null` si no toca.
  CardStatus? get cardNotice => cardNotices.firstOrNull;

  /// Un aviso por cada tarjeta con estado de cuenta pendiente que toca
  /// (regla de [cardNotice], §5p), por fecha límite.
  List<CardStatus> get cardNotices => _cached('cardNotices', () {
    final open = openPeriod;
    if (open == null) return const <CardStatus>[];
    final limit = addDays(open.startDate, kCardNoticeDays);
    final out = <CardStatus>[
      for (final card in configuredCards)
        if (cardStatusOf(card) case final s
            when s.paymentDue && !s.statement!.dueDate.isAfter(limit))
          s,
    ];
    out.sort((a, b) => a.statement!.dueDate.compareTo(b.statement!.dueDate));
    return out;
  });

  /// Guarda la fecha límite, el monto real y el mínimo de un ciclo. Con
  /// `setInterest`, también sus intereses y comisiones (§5p): un gasto ligado
  /// a la tarjeta fechado el día del corte; `null` o 0 lo borra.
  Future<void> saveCardCycle(
    CardCycle c, {
    bool setInterest = false,
    int? interestCents,
  }) async {
    var cycle = c;
    if (setInterest) {
      final id = c.interestTxnId;
      final existing = id == null ? null : _txnById(id);
      if (interestCents == null || interestCents <= 0) {
        if (existing != null) await repo.deleteTxn(existing.id!);
        cycle = cycle.copyWith(interestTxnId: () => null);
      } else if (existing != null) {
        await repo.updateTxn(existing.copyWith(amountCents: interestCents));
      } else {
        final newId = await repo.insertTxn(
          Txn(
            date: c.cutDate,
            kind: TxnKind.expense,
            nature: Nature.oneTime,
            categoryId: debtCategoryId,
            amountCents: interestCents,
            note: interestNote(c.cutDate),
            createdAt: clock(),
            debtId: c.debtId,
          ),
        );
        cycle = cycle.copyWith(interestTxnId: () => newId);
      }
    }
    await repo.updateCardCycle(cycle);
    await reload();
  }

  /// "Intereses y comisiones · corte 12 nov".
  static String interestNote(DateTime cut) =>
      'Intereses y comisiones · corte ${cut.day} ${kMonthShort[cut.month - 1]}';

  /// Intereses y comisiones capturados de un ciclo (el gasto), o `null`.
  Txn? interestOf(CardCycle c) {
    final id = c.interestTxnId;
    return id == null ? null : _txnById(id);
  }

  /// Categoría para los pagos de deudas: "Deudas y tarjetas" o, si la
  /// renombraron, la parecida.
  int get debtCategoryId {
    final expense = categoriesFor(TxnKind.expense);
    for (final test in <bool Function(Category)>[
      (c) => c.name == 'Deudas y tarjetas',
      (c) => c.icon == 'credit_card',
      (c) => c.name == 'Otros',
    ]) {
      for (final c in expense) {
        if (test(c)) return c.id!;
      }
    }
    return (expense.isNotEmpty
            ? expense.first
            : _categories.firstWhere((c) => c.kind == TxnKind.expense))
        .id!;
  }

  /// Guarda una deuda nueva o editada. Con `plan` (préstamo o MSI nuevos)
  /// crea su fijo ligado, que termina en el último pago. En una tarjeta con
  /// día de corte crea sus ciclos (o rehace los que no han cortado si cambió
  /// el día o los días) y, con `lastStatement`, anota el último estado de
  /// cuenta en su primer ciclo (§5h). Devuelve el id.
  Future<int> saveDebt(
    Debt d, {
    DebtPlan? plan,
    CardStatement? lastStatement,
  }) async {
    final old = d.id == null ? null : debtById(d.id!);
    final id = d.id ?? await repo.insertDebt(d);
    if (d.id != null) await repo.updateDebt(d);
    if (d.type == DebtType.card && d.cutDay != null) {
      final saved = d.copyWith(id: id);
      if (old != null &&
          old.cutDay != null &&
          (old.cutDay != d.cutDay || old.dueDays != d.dueDays)) {
        await repo.reconfigureCard(
          saved,
          cutDayChanged: old.cutDay != d.cutDay,
          today: today,
        );
      }
      await repo.ensureCardCycles(today);
      if (lastStatement != null) {
        final first = (await repo.getCardCycles())
            .where((c) => c.debtId == id)
            .first;
        await repo.updateCardCycle(
          first.copyWith(
            dueDate: lastStatement.due,
            dueManual:
                lastStatement.due != suggestedDueDate(first.cutDate, d.dueDays),
            realCents: () => lastStatement.realCents,
          ),
        );
      }
    }
    if (plan != null) {
      final first = plan.firstPayment;
      await repo.insertRecurring(
        Recurring(
          name: 'Pago de ${d.name}',
          kind: TxnKind.expense,
          categoryId: debtCategoryId,
          amountCents: plan.amountCents,
          frequency: plan.frequency,
          day: first.day,
          startDate: first,
          endDate: nthOccurrence(
            plan.frequency,
            first.day,
            first,
            null,
            first,
            plan.payments,
          ),
          debtId: id,
        ),
      );
      await repo.generateDue(today);
    }
    await reload();
    return id;
  }

  /// Liquida (o reabre) una deuda. Liquidarla pausa su fijo ligado.
  Future<void> setDebtClosed(Debt d, bool closed) async {
    await repo.setDebtClosed(d.id!, closed);
    await reload();
  }

  /// Borra la deuda y sus pagos sin gasto y ajustes; sus gastos y fijos se
  /// conservan, solo se desligan.
  Future<void> deleteDebt(Debt d) async {
    await repo.deleteDebt(d.id!);
    await reload();
  }

  /// Registra un pago. Si cuenta como gasto (no aplica a tarjetas) es un
  /// gasto ligado en la categoría de deudas; si no, solo baja el saldo.
  Future<void> addDebtPayment(
    Debt d, {
    required int cents,
    required DateTime date,
    String? note,
    required bool countsAsExpense,
    int? accountId,
  }) async {
    if (countsAsExpense && !d.type.expenseIncreasesBalance) {
      await repo.insertTxn(
        Txn(
          date: date,
          kind: TxnKind.expense,
          nature: Nature.variable,
          categoryId: debtCategoryId,
          amountCents: cents,
          note: note ?? 'Pago de ${d.name}',
          createdAt: clock(),
          debtId: d.id,
          accountId: accountId,
        ),
      );
    } else {
      await repo.insertDebtMove(
        DebtMove(
          debtId: d.id!,
          date: date,
          kind: DebtMoveKind.payment,
          amountCents: -cents,
          note: note,
          createdAt: clock(),
          accountId: accountId,
        ),
      );
    }
    await reload();
  }

  /// "Me prestó más": sube el saldo sin ser ingreso (y, con cuenta, entra
  /// a ella).
  Future<void> addDebtCharge(
    Debt d, {
    required int cents,
    required DateTime date,
    String? note,
    int? accountId,
  }) async {
    await repo.insertDebtMove(
      DebtMove(
        debtId: d.id!,
        date: date,
        kind: DebtMoveKind.charge,
        amountCents: cents,
        note: note,
        createdAt: clock(),
        accountId: accountId,
      ),
    );
    await reload();
  }

  /// Deja el saldo en `newBalanceCents` (p. ej. el del estado de cuenta) con
  /// un ajuste por la diferencia. Devuelve el ajuste (0 si no hacía falta).
  Future<int> adjustDebtBalance(
    Debt d,
    int newBalanceCents, {
    required DateTime date,
  }) async {
    final diff = newBalanceCents - statusOf(d).balanceCents;
    if (diff == 0) return 0;
    await repo.insertDebtMove(
      DebtMove(
        debtId: d.id!,
        // Antes del saldo inicial no contaría.
        date: maxDate(date, d.openingDate),
        kind: DebtMoveKind.adjust,
        amountCents: diff,
        createdAt: clock(),
      ),
    );
    await reload();
    return diff;
  }

  Future<void> updateDebtMove(DebtMove m) async {
    await repo.updateDebtMove(m);
    await reload();
  }

  Future<void> deleteDebtMove(DebtMove m) async {
    await repo.deleteDebtMove(m.id!);
    await reload();
  }

  // -------------------------------------------------------- me deben (§5af)

  List<Lending> get lendings => _lendings;
  List<LendingMove> get lendingMoves => _lendingMoves;

  /// Cómo va cada quien, por nombre.
  List<LendingStatus> get lendingStatuses => _cached(
    'lendings',
    () => [for (final l in _lendings) lendingStatus(l, _lendingMoves)],
  );

  /// Los que aún deben: primero el que quedó de pagar antes.
  List<LendingStatus> get openLendings => [
    for (final l in lendingStatuses)
      if (!l.settled) l,
  ]..sort(compareLendings);

  LendingStatus? lendingById(int id) {
    for (final l in lendingStatuses) {
      if (l.lending.id == id) return l;
    }
    return null;
  }

  /// Todo lo que le deben. No suma a Tienes ni al neto.
  int get totalLentCents =>
      lendingStatuses.fold(0, (sum, l) => sum + l.owedCents);

  /// Anota a alguien nuevo: con `first`, el préstamo de ahora; sin él, ya le
  /// debía. Devuelve su id.
  Future<int> addLending(Lending l, {LendingMove? first}) async {
    final id = await repo.insertLending(l, first: first);
    await reload();
    return id;
  }

  Future<void> updateLending(Lending l) async {
    await repo.updateLending(l);
    await reload();
  }

  Future<void> deleteLending(Lending l) async {
    await repo.deleteLending(l.id!);
    await reload();
  }

  /// Guarda un movimiento nuevo (`id == null`) o editado.
  Future<void> saveLendingMove(LendingMove m) async {
    if (m.id == null) {
      await repo.insertLendingMove(m);
    } else {
      await repo.updateLendingMove(m);
    }
    await reload();
  }

  Future<void> deleteLendingMove(LendingMove m) async {
    await repo.deleteLendingMove(m.id!);
    await reload();
  }

  /// "Ya no me va a pagar": lo que falta queda en $0 sin que entre dinero.
  Future<void> forgiveLending(LendingStatus l) => saveLendingMove(
    LendingMove(
      lendingId: l.lending.id!,
      date: today,
      kind: LendingMoveKind.forgive,
      amountCents: -l.owedCents,
      createdAt: clock(),
    ),
  );

  // --------------------------------------------------------- cuentas (§5o)

  /// Todas, las archivadas al final.
  List<Account> get accounts => _accounts;
  List<AccountMove> get accountMoves => _accountMoves;

  /// Activas: primero las para gastar y luego las de ahorro.
  List<Account> get activeAccounts => [
    for (final a in _accounts)
      if (!a.archived && !a.type.isSaving) a,
    for (final a in _accounts)
      if (!a.archived && a.type.isSaving) a,
  ];

  List<Account> get spendAccounts => [
    for (final a in activeAccounts)
      if (!a.type.isSaving) a,
  ];

  List<Account> get savingAccounts => [
    for (final a in activeAccounts)
      if (a.type.isSaving) a,
  ];

  bool get hasAccounts => activeAccounts.isNotEmpty;

  Account? accountById(int? id) {
    if (id == null) return null;
    for (final a in _accounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// La principal (débito o efectivo, activa).
  Account? get mainAccount {
    for (final a in spendAccounts) {
      if (a.main) return a;
    }
    return spendAccounts.firstOrNull;
  }

  /// Saldos de todas las cuentas (se calculan una vez por cambio, §5l).
  Map<int, AccountStatus> get _accountStatuses => _cached(
    'accounts',
    () => {
      for (final a in _accounts)
        a.id!: accountStatus(
          a,
          txns: _txns,
          moves: _accountMoves,
          debtMoves: _debtMoves,
          lendingMoves: _lendingMoves,
        ),
    },
  );

  AccountStatus accountStatusOf(Account a) =>
      _accountStatuses[a.id] ??
      accountStatus(
        a,
        txns: _txns,
        moves: _accountMoves,
        debtMoves: _debtMoves,
        lendingMoves: _lendingMoves,
      );

  int _sumBalances(Iterable<Account> list) =>
      list.fold(0, (sum, a) => sum + accountStatusOf(a).balanceCents);

  /// Tienes: la suma de las cuentas activas.
  int get totalInAccounts => _sumBalances(activeAccounts);

  /// Debes: lo que falta de las deudas abiertas.
  int get totalDebts =>
      _cached('debts', () => totalOwed([for (final d in _debts) statusOf(d)]));

  /// Lo apartado que ya se dio por pasado a una cuenta.
  int get savingsAbsorbedCents =>
      int.tryParse(_settings[SettingKeys.savingsAbsorbed] ?? '') ?? 0;

  /// Lo apartado que no está en ninguna cuenta.
  int get unassignedSavedCents =>
      unassignedSaved(_txns, absorbedCents: savingsAbsorbedCents);

  /// Ahorro: cuentas de ahorro e inversión más lo apartado sin cuenta.
  int get savingsTotal => _sumBalances(savingAccounts) + unassignedSavedCents;

  // ------------------------------------------------------------ AFORE (§5q)

  /// Datos de la calculadora, o `null` si falta el sueldo o la fecha de
  /// nacimiento. No suman a Tienes, Debes, neto ni Ahorro.
  AforeInput? get afore {
    final salary = int.tryParse(_settings[SettingKeys.aforeSalary] ?? '');
    final birth = DateTime.tryParse(_settings[SettingKeys.aforeBirth] ?? '');
    if (salary == null || birth == null) return null;
    final balanceDate = DateTime.tryParse(
      _settings[SettingKeys.aforeBalanceDate] ?? '',
    );
    return AforeInput(
      balanceCents:
          int.tryParse(_settings[SettingKeys.aforeBalance] ?? '') ?? 0,
      balanceDate: balanceDate == null ? today : dateOnly(balanceDate),
      monthlySalaryCents: salary,
      birth: dateOnly(birth),
      retireAge:
          int.tryParse(_settings[SettingKeys.aforeRetireAge] ?? '') ??
          kDefaultRetireAge,
      returnBp:
          int.tryParse(_settings[SettingKeys.aforeReturnBp] ?? '') ??
          kDefaultAforeReturnBp,
      voluntaryCents:
          int.tryParse(_settings[SettingKeys.aforeVoluntary] ?? '') ?? 0,
    );
  }

  /// Proyección al retiro (una vez por cambio de datos o de día), o `null`.
  AforeProjection? get aforeProjection => _cached('afore', () {
    final input = afore;
    return input == null ? null : projectAfore(input, today);
  });

  /// Guarda los datos de la calculadora.
  Future<void> saveAfore(AforeInput a) async {
    for (final (key, value) in [
      (SettingKeys.aforeBalance, '${a.balanceCents}'),
      (SettingKeys.aforeBalanceDate, toYmd(a.balanceDate)),
      (SettingKeys.aforeSalary, '${a.monthlySalaryCents}'),
      (SettingKeys.aforeBirth, toYmd(a.birth)),
      (SettingKeys.aforeRetireAge, '${a.retireAge}'),
      (SettingKeys.aforeReturnBp, '${a.returnBp}'),
      (SettingKeys.aforeVoluntary, '${a.voluntaryCents}'),
    ]) {
      await repo.setSetting(key, value);
    }
    await reload();
  }

  /// Cuentas que usa un movimiento nuevo de ese tipo si no se elige otra
  /// (§5o): la principal y la primera de ahorro. Un gasto con tarjeta no
  /// lleva cuenta.
  ({int? from, int? to}) defaultAccountsFor(TxnKind kind, {int? debtId}) =>
      Repository.resolveAccounts(
        kind: kind,
        accountId: null,
        toAccountId: null,
        debtId: debtId,
        defaults: (
          main: mainAccount?.id,
          saving: savingAccounts.firstOrNull?.id,
          archived: {
            for (final a in _accounts)
              if (a.archived) a.id!,
          },
          cardDebts: {
            for (final d in _debts)
              if (d.type == DebtType.card) d.id!,
          },
        ),
      );

  /// Cuenta a la que entra "Me pagaron": la del fijo de cobro manual o la
  /// principal.
  int? get paydayAccountId {
    final fromSource = accountById(paydaySource?.accountId);
    if (fromSource != null && !fromSource.archived) return fromSource.id;
    return mainAccount?.id;
  }

  /// Agrega o edita una cuenta. Devuelve su id.
  Future<int> saveAccount(Account a) async {
    var account = a;
    if (a.id == null) {
      final last = _accounts.fold(-1, (m, x) => x.sort > m ? x.sort : m);
      account = a.copyWith(sort: last + 1);
    }
    final id = await repo.saveAccount(account);
    await reload();
    return id;
  }

  /// Borra la cuenta o, si tiene movimientos, la archiva. Devuelve `true` si
  /// se archivó.
  Future<bool> deleteOrArchiveAccount(Account a) async {
    final archived = await repo.deleteOrArchiveAccount(a.id!);
    await reload();
    return archived;
  }

  /// Mueve dinero entre dos cuentas (§5o): de una para gastar a una de
  /// ahorro es un apartado; al revés, un retiro; entre dos del mismo tipo,
  /// una transferencia que no cambia lo libre.
  Future<TransferKind> transfer({
    required Account from,
    required Account to,
    required int cents,
    required DateTime date,
    String? note,
    int? savingCategoryId,
    int? goalId,
  }) async {
    final kind = transferKind(from, to);
    switch (kind) {
      case TransferKind.neutral:
        await repo.insertTransfer(
          fromId: from.id!,
          toId: to.id!,
          cents: cents,
          date: dateOnly(date),
          note: note,
        );
      case TransferKind.saving || TransferKind.withdrawal:
        await repo.insertTxn(
          Txn(
            date: dateOnly(date),
            kind: kind == TransferKind.saving
                ? TxnKind.saving
                : TxnKind.withdrawal,
            nature: Nature.variable,
            categoryId:
                savingCategoryId ?? categoriesFor(TxnKind.saving).first.id!,
            amountCents: cents,
            note: note,
            createdAt: clock(),
            accountId: from.id,
            toAccountId: to.id,
            goalId: goalId,
          ),
        );
    }
    await reload();
    return kind;
  }

  /// Deja el saldo de la cuenta en `realCents` con un movimiento por la
  /// diferencia: en una de ahorro o inversión, lo que subió es rendimiento;
  /// lo demás, ajuste. Devuelve la diferencia (0 si no hacía falta).
  Future<int> updateAccountBalance(Account a, int realCents) async {
    final diff = realCents - accountStatusOf(a).balanceCents;
    if (diff == 0) return 0;
    await repo.insertAccountMove(
      AccountMove(
        accountId: a.id!,
        // Antes del saldo inicial no contaría.
        date: maxDate(today, a.openingDate),
        kind: a.type.isSaving && diff > 0
            ? AccountMoveKind.earning
            : AccountMoveKind.adjust,
        amountCents: diff,
        createdAt: clock(),
      ),
    );
    await reload();
    return diff;
  }

  Future<void> deleteAccountMove(AccountMove m) async {
    await repo.deleteAccountMove(m);
    await reload();
  }

  /// Da por pasado lo apartado sin cuenta a la cuenta `a` (§5o). Con
  /// `addToBalance` también lo suma a su saldo (si aún no estaba ahí).
  Future<void> absorbSavedInto(Account a, {required bool addToBalance}) async {
    final cents = unassignedSavedCents;
    if (cents <= 0) return;
    if (addToBalance) {
      await repo.insertAccountMove(
        AccountMove(
          accountId: a.id!,
          date: maxDate(today, a.openingDate),
          kind: AccountMoveKind.adjust,
          amountCents: cents,
          note: 'Lo apartado antes de tener cuentas',
          createdAt: clock(),
        ),
      );
    }
    await repo.setSetting(
      SettingKeys.savingsAbsorbed,
      '${savingsAbsorbedCents + cents}',
    );
    await reload();
  }
}

/// Claves de las bandas plegables (CLAUDE.md §5g).
abstract final class Sections {
  static const upcoming = 'inicio_pagos';
  static const quincena = 'fijos_quincena';
  static const fixedExpenses = 'fijos_gastos';
  static const fixedIncome = 'fijos_ingresos';
  static const fixedSavings = 'fijos_apartados';
  static const fixedMonthly = 'fijos_mes';
  static const debts = 'fijos_deudas';
  static const lendings = 'dinero_me_deben';
  static const moneyAccounts = 'dinero_cuentas';
  static const moneySavings = 'dinero_ahorro';
  static const moneyArchived = 'dinero_archivadas';
  static const moneyAfore = 'dinero_afore';
  static const aforeMonthly = 'afore_mes';
  static const aforeWhatIf = 'afore_mas';
  static const aforeData = 'afore_datos';
  static const monthCompare = 'mes_comparado';
  static const monthByNature = 'mes_tipo';
  static const monthByCategory = 'mes_categorias';
  static const cardPurchases = 'tarjeta_compras';
  static const cardPlans = 'tarjeta_meses';
}

/// Plegadas mientras no se toquen: los totales del mes de Fijos (son puros
/// números).
const Set<String> kCollapsedByDefault = {
  Sections.fixedMonthly,
  Sections.moneyArchived,
};

/// Respaldo automático: con algún movimiento, si nunca se hizo o hace 7 días
/// o más.
bool isAutoBackupDue(int txnCount, DateTime? last, DateTime today) =>
    txnCount > 0 && (last == null || daysBetween(last, today) >= 7);

/// Recordar respaldo con ≥ 15 movimientos si nunca se respaldó o hace 30
/// días o más.
bool isBackupReminderDue(int txnCount, DateTime? lastBackup, DateTime today) =>
    txnCount >= 15 &&
    (lastBackup == null || daysBetween(lastBackup, today) >= 30);

/// "Último respaldo: hoy", "…: ayer", "…: hace 12 días" o "Nunca has
/// guardado un respaldo".
String lastBackupText(DateTime? lastBackup, DateTime today) {
  if (lastBackup == null) return 'Nunca has guardado un respaldo';
  final days = daysBetween(lastBackup, today);
  return switch (days) {
    <= 0 => 'Último respaldo: hoy',
    1 => 'Último respaldo: ayer',
    _ => 'Último respaldo: hace $days días',
  };
}

/// "Último: hoy", "Último: hace 3 días" o "Aún no se guarda ninguno".
String lastAutoBackupText(DateTime? last, DateTime today) {
  if (last == null) return 'Aún no se guarda ninguno';
  return switch (daysBetween(last, today)) {
    <= 0 => 'Último: hoy',
    1 => 'Último: ayer',
    final days => 'Último: hace $days días',
  };
}

/// "Revisada hoy", "Revisada ayer", "Revisada hace 3 días" o "Aún no se ha
/// revisado" (actualizaciones, §5i).
String lastUpdateCheckText(DateTime? last, DateTime today) {
  if (last == null) return 'Aún no se ha revisado';
  return switch (daysBetween(last, today)) {
    <= 0 => 'Revisada hoy',
    1 => 'Revisada ayer',
    final days => 'Revisada hace $days días',
  };
}

/// El aviso de la tarjeta en Inicio sale si la fecha límite cae a más tardar
/// estos días después del cobro (§5h).
const int kCardNoticeDays = 16;

/// Último estado de cuenta al configurar una tarjeta: su fecha límite y el
/// pago para no generar intereses (`null` = aún no se sabe).
typedef CardStatement = ({DateTime due, int? realCents});

/// Plan de pagos de un préstamo o MSI nuevo: se convierte en su fijo ligado.
typedef DebtPlan = ({
  int amountCents,
  Frequency frequency,
  DateTime firstPayment,
  int payments,
});

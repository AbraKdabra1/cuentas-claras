import 'dart:async';

import 'package:flutter/foundation.dart'
    show ChangeNotifier, ValueNotifier, listEquals;

import '../core/dates.dart';
import '../core/quincena.dart';
import '../core/recurrence.dart';
import '../data/auto_backup_gateway.dart';
import '../data/backup.dart';
import '../data/models.dart';
import '../data/reminder_scheduler.dart';
import '../data/repository.dart';
import 'debts.dart';
import 'quincena_plan.dart';
import 'reminders.dart';
import 'stats.dart';
import 'txn_filter.dart';

/// Estado global. Tiene en memoria categorías, fijos y **todos** los
/// movimientos (aun con años de uso son pocos miles) y recarga de la BD
/// después de cada cambio.
class AppState extends ChangeNotifier {
  AppState(
    this.repo, {
    DateTime Function()? clock,
    this.reminders,
    this.autoBackup,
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

  List<Category> _categories = const [];
  Map<int, Category> _categoryById = const {};
  List<Recurring> _recurring = const [];
  List<Txn> _txns = const [];
  List<Debt> _debts = const [];
  List<DebtMove> _debtMoves = const [];
  List<SetAside> _setAsides = const [];
  Map<String, String> _settings = const {};
  late DateTime _month;
  TxnFilter _filter = const TxnFilter();

  /// Quincena que se ve en Fijos > Quincena (su clave); `null` = la actual.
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

  /// Primer día del mes que se ve en Inicio y Movimientos.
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
      if (c.kind == kind.categoryKind && (!c.archived || c.id == including)) c,
  ];

  /// Saldo apartado de siempre: apartados menos retiros.
  int get savedBalance => netSaved(_txns);

  // ------------------------------------------------------------------- carga

  /// Pone al día los fijos y carga todo. Se llama al abrir la app.
  Future<void> init() async {
    await repo.generateDue(today);
    await reload();
  }

  Future<void> reload() async {
    final (cats, recs, txns, debts, moves, setAsides, settings) = await (
      repo.getCategories(),
      repo.getRecurring(),
      repo.getAllTxns(),
      repo.getDebts(),
      repo.getDebtMoves(),
      repo.getSetAsides(),
      repo.getAllSettings(),
    ).wait;
    _categories = cats;
    _categoryById = {for (final c in cats) c.id!: c};
    _recurring = recs;
    _txns = txns;
    _debts = debts;
    _debtMoves = moves;
    _setAsides = setAsides;
    _settings = settings;
    notifyListeners();
    unawaited(_syncReminders());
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

  /// Quita el movimiento de la lista en memoria **antes** de borrarlo en la
  /// BD; si no, `Dismissible` falla porque el elemento sigue en el árbol.
  Future<void> deleteTxn(Txn t) async {
    _txns = [
      for (final x in _txns)
        if (x.id != t.id) x,
    ];
    notifyListeners();
    await repo.deleteTxn(t.id!);
    await reload();
  }

  /// Deshace un borrado: vuelve a insertar el movimiento con su mismo id.
  Future<void> restoreTxn(Txn t) async {
    await repo.insertTxn(t);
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

  /// Guarda una categoría nueva (al final de su tipo) o editada.
  Future<void> saveCategory(Category c) async {
    if (c.id == null) {
      final last = _categories
          .where((x) => x.kind == c.kind)
          .fold(-1, (m, x) => x.sort > m ? x.sort : m);
      await repo.insertCategory(c.copyWith(sort: last + 1));
    } else {
      await repo.updateCategory(c);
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
    await repo.generateDue(today);
    await reload();
    await runAutoBackupIfDue();
  }

  /// Movimientos ya registrados por un fijo.
  int txnCountFor(int recurringId) =>
      _txns.where((t) => t.recurringId == recurringId).length;

  /// Guarda un fijo nuevo o editado y registra de una vez lo que ya venció
  /// (si el primer pago es una fecha pasada, todos los pagos desde entonces).
  /// Editar solo afecta pagos futuros. Pausar/reactivar sigue las reglas de
  /// [Repository.setRecurringActive]. Devuelve cuántos movimientos registró.
  Future<int> saveRecurring(Recurring r) async {
    final old = r.id == null ? null : recurringById(r.id!);
    if (old == null) {
      await repo.insertRecurring(r);
    } else {
      await repo.updateRecurring(r);
      if (old.active != r.active) {
        await repo.setRecurringActive(r.id!, r.active, today);
      }
    }
    // Los demás fijos ya están al día (se generan al abrir y al volver), así
    // que lo que se crea aquí es de este fijo.
    final created = await repo.generateDue(today);
    await reload();
    return created;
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
      debtId: t.debtId,
    ),
  );

  // --------------------------------------------------------- quincena (§5d)

  List<SetAside> get setAsides => _setAsides;

  /// Día de pago de las quincenas y el fijo de donde sale (si hay).
  ({int payDay, Recurring? source}) get payDayInfo =>
      quincenaPayDay(_recurring);

  Quincena get currentQuincena => Quincena.of(today, payDay: payDayInfo.payDay);

  /// La quincena que se ve en Fijos > Quincena.
  Quincena get quincena {
    final key = _quincenaKey;
    final q = key == null
        ? null
        : Quincena.fromKey(key, payDay: payDayInfo.payDay);
    return q ?? currentQuincena;
  }

  void setQuincena(Quincena q) {
    final key = q == currentQuincena ? null : q.key;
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

  /// "Hoy puedes gastar" de la quincena actual (ver [dailyAllowance]).
  DailyAllowance? allowanceFor(QuincenaPlan plan) =>
      dailyAllowance(plan, _txns, today);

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

  // ------------------------------------------- avisos y respaldo automático

  bool _flag(String key) => _settings[key] != '0';

  Future<void> _setFlag(String key, bool on) async {
    await repo.setSetting(key, on ? '1' : '0');
    await reload();
  }

  /// Aviso el día de quincena (CLAUDE.md §5e).
  bool get remindQuincena => _flag(SettingKeys.remindersQuincena);

  /// Aviso un día antes de cada cobro.
  bool get remindPayments => _flag(SettingKeys.remindersPayments);

  Future<void> setRemindQuincena(bool on) =>
      _setFlag(SettingKeys.remindersQuincena, on);

  Future<void> setRemindPayments(bool on) =>
      _setFlag(SettingKeys.remindersPayments, on);

  /// Se pide al tocar un aviso: Inicio la atiende y abre Fijos > Quincena.
  final ValueNotifier<bool> quincenaJump = ValueNotifier(false);

  void requestShowQuincena() {
    _quincenaKey = null; // la actual
    quincenaJump.value = true;
  }

  /// Los avisos que tocan ahora (ver [buildReminders]).
  List<Reminder> get pendingReminders => buildReminders(
    now: clock(),
    recurring: _recurring,
    planFor: planFor,
    payDay: payDayInfo.payDay,
    quincena: remindQuincena,
    payments: remindPayments,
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
        !(remindQuincena || remindPayments)) {
      return;
    }
    await repo.setSetting(SettingKeys.notifPermissionAsked, '1');
    await reload();
    try {
      await scheduler.requestPermission();
    } catch (_) {}
  }

  /// Pide el permiso (al encender un aviso). `true` si se tiene.
  Future<bool> requestNotificationPermission() async {
    try {
      return await reminders?.requestPermission() ?? false;
    } catch (_) {
      return false;
    }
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
      await repo.setSetting(SettingKeys.lastAutoBackup, toYmd(today));
      await reload();
      return where;
    } catch (e) {
      _autoBackupError = '$e';
      notifyListeners();
      return null;
    } finally {
      _autoBackupRunning = false;
    }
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

  DebtStatus statusOf(Debt d) => debtStatus(
    d,
    txns: _txns,
    moves: _debtMoves,
    recurring: _recurring,
    today: today,
  );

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
  /// crea su fijo ligado, que termina en el último pago. Devuelve el id.
  Future<int> saveDebt(Debt d, {DebtPlan? plan}) async {
    final id = d.id ?? await repo.insertDebt(d);
    if (d.id != null) await repo.updateDebt(d);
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
        ),
      );
    }
    await reload();
  }

  /// "Me prestó más": sube el saldo sin ser ingreso.
  Future<void> addDebtCharge(
    Debt d, {
    required int cents,
    required DateTime date,
    String? note,
  }) async {
    await repo.insertDebtMove(
      DebtMove(
        debtId: d.id!,
        date: date,
        kind: DebtMoveKind.charge,
        amountCents: cents,
        note: note,
        createdAt: clock(),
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
}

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

/// Plan de pagos de un préstamo o MSI nuevo: se convierte en su fijo ligado.
typedef DebtPlan = ({
  int amountCents,
  Frequency frequency,
  DateTime firstPayment,
  int payments,
});

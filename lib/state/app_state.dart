import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../core/dates.dart';
import '../core/recurrence.dart';
import '../data/models.dart';
import '../data/repository.dart';
import 'txn_filter.dart';

/// Estado global. Tiene en memoria categorías, fijos y **todos** los
/// movimientos (aun con años de uso son pocos miles) y recarga de la BD
/// después de cada cambio.
class AppState extends ChangeNotifier {
  AppState(this.repo, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now {
    final t = today;
    _month = DateTime.utc(t.year, t.month);
  }

  final Repository repo;

  /// Reloj inyectable para probar fechas.
  final DateTime Function() clock;

  List<Category> _categories = const [];
  Map<int, Category> _categoryById = const {};
  List<Recurring> _recurring = const [];
  List<Txn> _txns = const [];
  Map<String, String> _settings = const {};
  late DateTime _month;
  TxnFilter _filter = const TxnFilter();

  DateTime get today => dateOnly(clock());

  List<Category> get categories => _categories;
  List<Recurring> get recurring => _recurring;

  /// Todos los movimientos, del más reciente al más antiguo.
  List<Txn> get txns => _txns;
  Map<String, String> get settings => _settings;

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
  /// un movimiento viejo).
  List<Category> categoriesFor(TxnKind kind, {int? including}) => [
    for (final c in _categories)
      if (c.kind == kind && (!c.archived || c.id == including)) c,
  ];

  // ------------------------------------------------------------------- carga

  /// Pone al día los fijos y carga todo. Se llama al abrir la app.
  Future<void> init() async {
    await repo.generateDue(today);
    await reload();
  }

  Future<void> reload() async {
    final (cats, recs, txns, settings) = await (
      repo.getCategories(),
      repo.getRecurring(),
      repo.getAllTxns(),
      repo.getAllSettings(),
    ).wait;
    _categories = cats;
    _categoryById = {for (final c in cats) c.id!: c};
    _recurring = recs;
    _txns = txns;
    _settings = settings;
    notifyListeners();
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

  // ------------------------------------------------------------------ fijos

  /// Al volver a primer plano: pudo cambiar el día, así que registra lo que
  /// haya vencido mientras la app estaba en segundo plano.
  Future<void> onResumed() async {
    await repo.generateDue(today);
    await reload();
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
    ),
  );
}

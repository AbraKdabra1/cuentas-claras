import 'package:cuentas_claras/data/models.dart';
import 'package:cuentas_claras/state/app_state.dart';
import 'package:cuentas_claras/state/stats.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_state.dart';

/// Fase 17 (CLAUDE.md §5n): subcategorías en el estado y las cuentas.
void main() {
  late AppState s;

  setUp(() async => s = await openTestState());
  tearDown(() => s.repo.close());

  Category cat(String name) => s.categories.firstWhere((c) => c.name == name);

  test('etiqueta, subcategorías y principal', () {
    final hogar = cat('Hogar');
    final despensa = cat('Despensa');
    expect(s.categoryLabel(despensa.id!), 'Hogar › Despensa');
    expect(s.categoryLabel(hogar.id!), 'Hogar');
    expect(s.categoryLabel(cat('Mascotas').id!), 'Mascotas');
    expect(s.parentOf(despensa)?.id, hogar.id);
    expect(s.parentOf(hogar), isNull);
    expect(s.hasSubcategories(hogar.id!), isTrue);
    expect(s.hasSubcategories(cat('Mascotas').id!), isFalse);
    expect(s.subcategoriesOf(hogar.id!).map((c) => c.name), [
      'Renta',
      'Despensa',
      'Luz',
      'Agua',
      'Gas',
      'Internet y teléfono',
      'Limpieza y mantenimiento',
    ]);
  });

  test('recientes: las últimas subcategorías usadas, sin repetir', () async {
    for (final (day, name) in [
      (10, 'Despensa'),
      (12, 'Restaurantes'),
      (15, 'Despensa'),
      (16, 'Mascotas'), // principal sin subcategorías: ya está a un toque
      (17, 'Gasolina'),
    ]) {
      await s.saveTxn(
        txn(s, date: d(2026, 10, day), cents: 1000, category: name),
      );
    }
    expect(s.recentSubcategoryIds(TxnKind.expense), [
      categoryId(s, 'Gasolina'),
      categoryId(s, 'Despensa'),
      categoryId(s, 'Restaurantes'),
    ]);
    expect(s.recentSubcategoryIds(TxnKind.expense, limit: 1), [
      categoryId(s, 'Gasolina'),
    ]);
    expect(s.recentSubcategoryIds(TxnKind.income), isEmpty);
  });

  test('el filtro de una principal incluye a sus subcategorías', () async {
    await s.saveTxn(
      txn(s, date: d(2026, 10, 10), cents: 1000, category: 'Despensa'),
    );
    await s.saveTxn(
      txn(s, date: d(2026, 10, 11), cents: 2000, category: 'Luz'),
    );
    await s.saveTxn(
      txn(s, date: d(2026, 10, 12), cents: 3000, category: 'Restaurantes'),
    );
    final hogar = s.categoryFilter(cat('Hogar').id);
    expect(s.txns.where(hogar.matches).map((t) => t.amountCents).toSet(), {
      1000,
      2000,
    });
    final luz = s.categoryFilter(cat('Luz').id);
    expect(s.txns.where(luz.matches).single.amountCents, 2000);
    // Cambiar el tipo conserva la principal con sus subcategorías.
    expect(hogar.withKind(TxnKind.expense).matches(s.txns.last), isTrue);
    expect(s.categoryFilter(null).isEmpty, isTrue);
  });

  test('presupuestos por subcategoría y total por principal', () async {
    Future<void> budget(String name, int cents) => s.saveCategory(
      cat(name).copyWith(budgetCents: () => cents),
    );
    await budget('Despensa', 200000);
    await budget('Luz', 50000);
    await budget('Gasolina', 100000);
    for (final (name, cents) in [
      ('Despensa', 150000),
      ('Luz', 60000),
      ('Renta', 850000),
      ('Restaurantes', 45000),
      ('Mascotas', 9900),
    ]) {
      await s.saveTxn(
        txn(s, date: d(2026, 10, 10), cents: cents, category: name),
      );
    }
    final rows = categoryGroupSpending(
      monthSummary(s.txns, 2026, 10),
      s.categories,
    );
    // De la que más gastó a la que menos; Transporte entra por su
    // presupuesto aunque no tenga gasto.
    expect(rows.map((r) => r.category.name), [
      'Hogar',
      'Comida',
      'Mascotas',
      'Transporte',
    ]);
    final hogar = rows.first;
    expect(hogar.spent, 150000 + 60000 + 850000);
    expect(hogar.budget, 250000); // Despensa + Luz
    expect(hogar.subs.map((r) => r.category.name).toSet(), {
      'Despensa',
      'Luz',
      'Renta',
    });
    expect(rows[2].subs, isEmpty);
    expect(rows[2].budget, isNull);
    expect(rows[3].spent, 0);
    expect(rows[3].budget, 100000);

    // La dona del año suma por principal.
    final top = rollUpToTopCategories(
      monthSummary(s.txns, 2026, 10).expenseByCategory,
      s.categoryById,
    );
    expect(top[cat('Hogar').id], 1060000);
    expect(top[cat('Comida').id], 45000);
    expect(top[cat('Mascotas').id], 9900);
    expect(top.containsKey(cat('Despensa').id), isFalse);
  });

  group('editar categorías', () {
    test('una subcategoría nueva va al final de su grupo y toma su lugar '
        'en el orden', () async {
      final hogar = cat('Hogar');
      await s.saveCategory(
        Category(
          name: 'Predial',
          kind: TxnKind.expense,
          icon: 'home',
          color: hogar.color,
          parentId: hogar.id,
        ),
      );
      expect(s.subcategoriesOf(hogar.id!).last.name, 'Predial');
      expect(s.categoryLabel(categoryId(s, 'Predial')), 'Hogar › Predial');
    });

    test('la primera subcategoría de una principal con movimientos se los '
        'lleva, con su presupuesto', () async {
      final pets = cat('Mascotas');
      await s.saveCategory(pets.copyWith(budgetCents: () => 80000));
      await s.saveTxn(
        txn(s, date: d(2026, 10, 10), cents: 9900, category: 'Mascotas'),
      );
      await s.saveCategory(
        Category(
          name: 'Veterinario',
          kind: TxnKind.expense,
          icon: 'pets',
          color: pets.color,
          parentId: pets.id,
        ),
      );
      final vet = cat('Veterinario');
      expect(s.txns.single.categoryId, vet.id);
      expect(vet.budgetCents, 80000);
      expect(cat('Mascotas').budgetCents, isNull);
      expect(s.hasSubcategories(pets.id!), isTrue);
    });

    test('pasar los movimientos de una a otra', () async {
      await s.saveTxn(
        txn(s, date: d(2026, 10, 10), cents: 1000, category: 'Despensa'),
      );
      await s.saveTxn(
        txn(s, date: d(2026, 10, 11), cents: 2000, category: 'Despensa'),
      );
      final moved = await s.moveCategoryUsage(
        categoryId(s, 'Despensa'),
        categoryId(s, 'Restaurantes'),
      );
      expect(moved, 2);
      expect(
        s.txns.every((t) => t.categoryId == categoryId(s, 'Restaurantes')),
        isTrue,
      );
    });

    test('borrar una principal borra o archiva sus subcategorías', () async {
      await s.saveTxn(
        txn(s, date: d(2026, 10, 10), cents: 1000, category: 'Gasolina'),
      );
      final transporte = cat('Transporte');
      final archived = await s.deleteOrArchiveCategory(transporte);
      expect(archived, isTrue);
      // La usada se archiva con su principal; las demás se borran.
      expect(cat('Gasolina').archived, isTrue);
      expect(cat('Transporte').archived, isTrue);
      expect(s.categories.any((c) => c.name == 'Taxi y apps'), isFalse);
      // En la captura de ese movimiento siguen a la vista.
      final forEdit = s.categoriesFor(
        TxnKind.expense,
        including: categoryId(s, 'Gasolina'),
      );
      expect(
        forEdit.map((c) => c.name),
        containsAll(['Transporte', 'Gasolina']),
      );
      expect(
        s.categoriesFor(TxnKind.expense).any((c) => c.name == 'Gasolina'),
        isFalse,
      );

      // Reactivar la subcategoría reactiva a su principal.
      await s.saveCategory(cat('Gasolina').copyWith(archived: false));
      expect(cat('Transporte').archived, isFalse);

      // Sin movimientos, el grupo se borra entero.
      final vehiculo = cat('Vehículo');
      expect(await s.deleteOrArchiveCategory(vehiculo), isFalse);
      expect(s.categories.any((c) => c.name == 'Seguro'), isFalse);
      expect(s.categories.any((c) => c.name == 'Vehículo'), isFalse);
    });
  });
}

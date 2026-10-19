import 'package:cuentas_claras/data/seed.dart';
import 'package:cuentas_claras/ui/widgets/category_avatar.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('todas las categorías sembradas tienen ícono en el mapa', () {
    for (final c in [...kSeedExpenseCategories, ...kSeedIncomeCategories]) {
      expect(kCategoryIcons.containsKey(c.icon), isTrue, reason: c.name);
    }
  });
}

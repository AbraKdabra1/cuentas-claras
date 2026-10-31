import 'package:cuentas_claras/core/card_cycles.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int day) => DateTime.utc(y, m, day);

/// Fechas de los ciclos de la tarjeta (CLAUDE.md §5h).
void main() {
  group('fecha de corte', () {
    test('el día de corte o, si el mes no lo tiene, el último', () {
      expect(cutDateIn(2026, 10, 12), d(2026, 10, 12));
      expect(cutDateIn(2026, 4, 31), d(2026, 4, 30));
      expect(cutDateIn(2026, 2, 31), d(2026, 2, 28));
      expect(cutDateIn(2028, 2, 31), d(2028, 2, 29));
      expect(cutDateIn(2026, 13, 12), d(2027, 1, 12));
    });

    test('corte anterior y siguiente, también de diciembre a enero', () {
      expect(previousCut(d(2027, 1, 12), 12), d(2026, 12, 12));
      expect(nextCut(d(2026, 12, 12), 12), d(2027, 1, 12));
      // Con día 31 se topa cada mes por su cuenta.
      expect(nextCut(d(2026, 1, 31), 31), d(2026, 2, 28));
      expect(nextCut(d(2026, 2, 28), 31), d(2026, 3, 31));
    });
  });

  group('a qué ciclo entra una compra', () {
    test('el día de corte entra a ese corte; el día siguiente, al otro', () {
      expect(cycleCutFor(d(2026, 10, 12), 12), d(2026, 10, 12));
      expect(cycleCutFor(d(2026, 10, 13), 12), d(2026, 11, 12));
      expect(cycleCutFor(d(2026, 10, 1), 12), d(2026, 10, 12));
    });

    test('cambio de año', () {
      expect(cycleCutFor(d(2026, 12, 12), 12), d(2026, 12, 12));
      expect(cycleCutFor(d(2026, 12, 13), 12), d(2027, 1, 12));
      expect(cycleCutFor(d(2026, 12, 31), 12), d(2027, 1, 12));
    });

    test('día de corte 31 en meses cortos', () {
      expect(cycleCutFor(d(2026, 2, 28), 31), d(2026, 2, 28));
      expect(cycleCutFor(d(2026, 3, 1), 31), d(2026, 3, 31));
      expect(cycleCutFor(d(2026, 4, 30), 31), d(2026, 4, 30));
    });
  });

  group('fecha límite sugerida', () {
    test('corte + 20 días; en fin de semana pasa al lunes', () {
      // 12 oct + 20 = domingo 1 nov: lunes 2 nov.
      expect(suggestedDueDate(d(2026, 10, 12), 20), d(2026, 11, 2));
      // 11 oct + 20 = sábado 31 oct: lunes 2 nov.
      expect(suggestedDueDate(d(2026, 10, 11), 20), d(2026, 11, 2));
      // 12 nov + 20 = miércoles 2 dic: se queda.
      expect(suggestedDueDate(d(2026, 11, 12), 20), d(2026, 12, 2));
      expect(suggestedDueDate(d(2026, 11, 12), 25), d(2026, 12, 7));
    });
  });

  group('ciclos que faltan', () {
    test('recién configurada: su último corte y el abierto', () {
      expect(missingCuts(cutDay: 12, today: d(2026, 10, 31)), [
        d(2026, 10, 12),
        d(2026, 11, 12),
      ]);
      // El día de corte, el ciclo de hoy sigue abierto.
      expect(missingCuts(cutDay: 12, today: d(2026, 11, 12)), [
        d(2026, 10, 12),
        d(2026, 11, 12),
      ]);
    });

    test('después del último guardado, hasta el abierto (cruza el año)', () {
      expect(
        missingCuts(
          cutDay: 12,
          today: d(2026, 12, 20),
          lastCut: d(2026, 10, 12),
        ),
        [d(2026, 11, 12), d(2026, 12, 12), d(2027, 1, 12)],
      );
      expect(
        missingCuts(
          cutDay: 12,
          today: d(2026, 11, 2),
          lastCut: d(2026, 11, 12),
        ),
        isEmpty,
      );
    });
  });
}

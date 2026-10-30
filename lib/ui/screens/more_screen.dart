import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/money.dart';
import '../../state/debts.dart';
import 'debts_view.dart';
import 'recurring_screen.dart';
import 'savings_screen.dart';
import 'settings_screen.dart';

/// Pestaña Más (CLAUDE.md §5f): Fijos, Deudas, Ahorros y Ajustes, cada uno
/// en su propia pantalla.
class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final fixed = state.recurring.length;
    final owed = totalOwed([
      for (final d in state.debts)
        if (!d.closed) state.statusOf(d),
    ]);

    void open(Widget screen) =>
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => screen));

    Widget item({
      required IconData icon,
      required String title,
      required String subtitle,
      required Widget screen,
    }) => ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => open(screen),
    );

    return Column(
      children: [
        AppBar(title: const Text('Más')),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(top: 8, bottom: 32),
            children: [
              item(
                icon: Icons.event_repeat_rounded,
                title: 'Fijos',
                subtitle: switch (fixed) {
                  0 => 'Renta, teléfono, suscripciones y tu sueldo',
                  1 => '1 fijo',
                  _ => '$fixed fijos',
                },
                screen: const RecurringScreen(),
              ),
              item(
                icon: Icons.account_balance_wallet_rounded,
                title: 'Deudas',
                subtitle: owed > 0
                    ? 'Debes ${formatMoney(owed)}'
                    : 'Préstamos, meses sin intereses y tarjetas',
                screen: const DebtsScreen(),
              ),
              item(
                icon: Icons.savings_rounded,
                title: 'Ahorros',
                subtitle: 'Llevas ${formatMoney(state.savedBalance)} apartado',
                screen: const SavingsScreen(),
              ),
              item(
                icon: Icons.settings_rounded,
                title: 'Ajustes',
                subtitle: 'Categorías, meta de ahorro, avisos y respaldo',
                screen: const SettingsScreen(),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

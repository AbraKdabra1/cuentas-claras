/// El índice de la app (CLAUDE.md §5w): todas las funciones con su nombre,
/// para qué sirven y cómo abrirlas. Lo muestra `FeaturesScreen` ("¿Qué
/// quieres hacer?"). **Toda función nueva se agrega aquí.**
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../core/text.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import 'backup_actions.dart';
import 'screens/afore_screen.dart';
import 'screens/calendar_screen.dart';
import 'screens/categories_screen.dart';
import 'screens/debt_plan_screen.dart';
import 'screens/pay_sources_screen.dart';
import 'screens/pc_screen.dart';
import 'screens/placement_screen.dart';
import 'screens/savings_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/subscriptions_screen.dart';
import 'sheets/account_editor.dart';
import 'sheets/afore_editor.dart';
import 'sheets/debt_editor.dart';
import 'sheets/goal_editor.dart';
import 'sheets/lending_editor.dart';
import 'sheets/payday_sheet.dart';
import 'sheets/recurring_editor.dart';
import 'sheets/transfer_sheet.dart';
import 'sheets/txn_editor.dart';
import 'widgets/debt_widgets.dart';

/// Lugares de la barra de abajo a los que lleva una función.
enum HomePlace { home, movements, search, fixed, money, analysis }

/// Cierra lo que esté encima y va a ese lugar (lo da `HomeShell`).
typedef GoTo = void Function(HomePlace place);

enum FeatureGroup {
  register('Registrar'),
  payments('Pagos y deudas'),
  money('Mi dinero'),
  insight('Ver cómo voy'),
  app('Mis datos y la app');

  const FeatureGroup(this.title);
  final String title;
}

class Feature {
  const Feature(
    this.group,
    this.icon,
    this.name,
    this.hint, {
    this.words = '',
    required this.open,
  });

  final FeatureGroup group;
  final IconData icon;
  final String name;

  /// Para qué sirve, en una línea.
  final String hint;

  /// Otras palabras con las que se puede buscar.
  final String words;
  final void Function(BuildContext context, GoTo goTo) open;

  /// `true` si todas las palabras buscadas aparecen (sin acentos).
  bool matches(List<String> terms) {
    if (terms.isEmpty) return true;
    final text = foldForSearch('$name $hint $words ${group.title}');
    return terms.every(text.contains);
  }
}

void _push(BuildContext context, Widget screen) => unawaited(
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)),
);

/// Todas las funciones, en el orden en que se ven. Algunas cambian según lo
/// que ya hay (p. ej. Transferir necesita dos cuentas).
List<Feature> featuresFor(AppState state) {
  final canTransfer = state.activeAccounts.length >= 2;
  final card = state.configuredCards.firstOrNull;
  final store = state
      .creditDebts()
      .where((d) => d.type == DebtType.store)
      .firstOrNull;
  void settings(BuildContext c, SettingsPage page) =>
      unawaited(openSettings(c, page: page));

  return [
    // ------------------------------------------------------------ registrar
    Feature(
      FeatureGroup.register,
      Icons.remove_circle_outline_rounded,
      'Registrar un gasto',
      'Súper, gasolina, tacos… monto, categoría y listo.',
      words: 'compra pagar anotar efectivo dolares moneda extranjera',
      open: (c, _) => unawaited(showTxnEditor(c)),
    ),
    Feature(
      FeatureGroup.register,
      Icons.bolt_rounded,
      'Gastos frecuentes',
      state.frequent.isEmpty
          ? 'Lo que anotes dos veces igual saldrá aquí como un botón.'
          : 'Un toque registra el de siempre; mantenlo presionado para '
                'cambiarlo antes.',
      words: 'rapido repetir cafe favoritos atajo',
      open: (c, _) => unawaited(showTxnEditor(c)),
    ),
    Feature(
      FeatureGroup.register,
      Icons.payments_rounded,
      'Me pagaron',
      'Tu sueldo: cierra la quincena anterior y empieza una nueva.',
      words: 'cobro nomina salario quincena periodo ingreso',
      open: (c, _) => unawaited(showPaydaySheet(c)),
    ),
    Feature(
      FeatureGroup.register,
      Icons.add_circle_outline_rounded,
      'Registrar otro ingreso',
      'Una venta, un reembolso o dinero extra que no es tu sueldo.',
      words: 'entrada bono aguinaldo freelance honorarios',
      open: (c, _) => unawaited(showTxnEditor(c, initialKind: TxnKind.income)),
    ),
    Feature(
      FeatureGroup.register,
      Icons.savings_rounded,
      'Apartar para mi ahorro',
      'Separa dinero para que ya no cuente como libre para gastar.',
      words: 'guardar ahorrar apartado',
      open: (c, _) => unawaited(showTxnEditor(c, initialKind: TxnKind.saving)),
    ),
    Feature(
      FeatureGroup.register,
      Icons.outbox_rounded,
      'Retirar de mi ahorro',
      'Regresa parte de lo ahorrado a lo que puedes gastar.',
      words: 'sacar usar ahorro retiro',
      open: (c, _) =>
          unawaited(showTxnEditor(c, initialKind: TxnKind.withdrawal)),
    ),
    Feature(
      FeatureGroup.register,
      Icons.shopping_bag_rounded,
      'Compra a meses sin intereses',
      'Con tu tarjeta o con un crédito como Mercado Libre: cada mensualidad '
          'se anota sola.',
      words: 'msi mensualidades plazos abonos coppel mercado credito tdc',
      open: (c, _) => unawaited(showTxnEditor(c, installments: true)),
    ),
    Feature(
      FeatureGroup.register,
      Icons.credit_card_rounded,
      'Compra con tarjeta de crédito',
      card == null
          ? 'Primero agrega tu tarjeta de crédito.'
          : 'Te dice a qué corte entra y cuándo se paga.',
      words: 'tdc contado',
      open: (c, _) => unawaited(
        card == null
            ? showNewDebt(c, DebtType.card)
            : showTxnEditor(c, initialDebtId: card.id),
      ),
    ),
    Feature(
      FeatureGroup.register,
      Icons.swap_horiz_rounded,
      'Transferir entre cuentas',
      canTransfer
          ? 'Mueve dinero de una cuenta tuya a otra; no es un gasto.'
          : 'Necesitas dos cuentas: agrega la que te falta.',
      words: 'mover pasar efectivo cajero spei',
      open: (c, _) =>
          unawaited(canTransfer ? showTransferSheet(c) : showAccountEditor(c)),
    ),
    Feature(
      FeatureGroup.register,
      Icons.call_split_rounded,
      'Dividir un ticket',
      'Anota el total, elige una categoría y toca «Dividir».',
      words: 'separar repartir super partes categorias cuenta',
      open: (c, _) => unawaited(showTxnEditor(c)),
    ),
    Feature(
      FeatureGroup.register,
      Icons.volunteer_activism_outlined,
      'Presté dinero',
      'Anota a quién y cuánto: no cuenta como gasto.',
      words: 'prestar prestamo amigo familiar fiado me deben',
      open: (c, _) => unawaited(showLendingEditor(c)),
    ),
    // ------------------------------------------------------- pagos y deudas
    Feature(
      FeatureGroup.payments,
      Icons.calendar_month_rounded,
      'Calendario de pagos',
      'Qué se cobra cada día y cuánto te quedaría hasta tu próximo cobro.',
      words: 'proyeccion fechas mes agenda flujo futuro alcanza vencimientos',
      open: (c, _) => unawaited(openCalendar(c)),
    ),
    Feature(
      FeatureGroup.payments,
      Icons.event_repeat_rounded,
      'Pagos fijos',
      'Renta, Internet, Netflix: se registran solos cada vez que toca.',
      words: 'recurrentes suscripciones mensual pausar cancelar sueldo',
      open: (_, goTo) => goTo(HomePlace.fixed),
    ),
    Feature(
      FeatureGroup.payments,
      Icons.add_task_rounded,
      'Agregar un pago fijo',
      'Captúralo una vez con su frecuencia y olvídate.',
      words: 'nuevo recurrente suscripcion renta automatico',
      open: (c, _) => unawaited(showRecurringEditor(c)),
    ),
    Feature(
      FeatureGroup.payments,
      Icons.subscriptions_outlined,
      'Suscripciones',
      'Cuánto suman al mes y al año, y si alguna subió.',
      words: 'netflix spotify streaming gimnasio membresias precio aumento',
      open: (c, _) => unawaited(openSubscriptions(c)),
    ),
    Feature(
      FeatureGroup.payments,
      Icons.checklist_rounded,
      'Apartar para mis pagos de la quincena',
      'La mitad de lo mensual cada quincena; palomea lo que ya separaste.',
      words: 'palomitas sobres quincenal canva',
      open: (_, goTo) => goTo(HomePlace.fixed),
    ),
    Feature(
      FeatureGroup.payments,
      Icons.account_balance_wallet_outlined,
      'Separar mi dinero',
      'Cuánto dejar en tu tarjeta, cuánto pasar a otra cuenta y cuánto en '
          'efectivo.',
      words: 'repartir distribuir retirar cajero banco debito nomina quincena',
      open: (c, _) => unawaited(openPlacement(c)),
    ),
    Feature(
      FeatureGroup.payments,
      Icons.tune_rounded,
      'De dónde sale cada pago',
      'Marca cuáles pagas con tu tarjeta, con otra cuenta o en efectivo.',
      words: 'marcar elegir debito credito banco fijos',
      open: (c, _) => unawaited(openPaySources(c)),
    ),
    Feature(
      FeatureGroup.payments,
      Icons.credit_score_rounded,
      'Mis tarjetas y deudas',
      'Cuánto debes, qué toca pagar y antes de qué día.',
      words: 'tdc corte limite prestamo msi coppel liverpool intereses pagar',
      open: (_, goTo) => goTo(HomePlace.money),
    ),
    Feature(
      FeatureGroup.payments,
      Icons.flag_circle_outlined,
      'Plan para salir de deudas',
      'Cuál pagar primero, cuándo terminas y cuánto te ahorras si das más.',
      words: 'liquidar adelantar bola de nieve avalancha intereses acabar',
      open: (c, _) => unawaited(openDebtPlan(c)),
    ),
    Feature(
      FeatureGroup.payments,
      Icons.storefront_rounded,
      'Crédito de Mercado Libre o de tienda',
      store == null
          ? 'Agrégalo una vez: no debes nada hasta que compres con él.'
          : 'Tus compras con ${store.name} y lo que te falta pagar.',
      words: 'mercado credito linea meses sin tarjeta coppel elektra abonos',
      open: (c, _) => store == null
          ? unawaited(showNewDebt(c, DebtType.store))
          : openDebtDetail(c, store),
    ),
    Feature(
      FeatureGroup.payments,
      Icons.add_card_rounded,
      'Agregar una tarjeta o deuda',
      'Tarjetas, préstamos, crédito de tienda o lo que le debes a alguien.',
      words: 'nueva tdc credito prestamo abonos persona',
      open: (c, _) => unawaited(showDebtEditor(c)),
    ),
    Feature(
      FeatureGroup.payments,
      Icons.person_outline_rounded,
      'Quién me debe',
      'Cuánto te falta cobrar y los pagos que te han hecho.',
      words: 'prestamo cobrar abono presté amigo familiar',
      open: (_, goTo) => goTo(HomePlace.money),
    ),
    // ------------------------------------------------------------ mi dinero
    Feature(
      FeatureGroup.money,
      Icons.account_balance_wallet_rounded,
      'Mis cuentas',
      'Lo que tienes en débito, efectivo, ahorro e inversión.',
      words: 'saldo banco neto patrimonio',
      open: (_, goTo) => goTo(HomePlace.money),
    ),
    Feature(
      FeatureGroup.money,
      Icons.add_business_rounded,
      'Agregar una cuenta',
      'Con su saldo de hoy; sirve para saber de dónde sale cada gasto.',
      words: 'nueva debito efectivo mercado pago inversion gat',
      open: (c, _) => unawaited(showAccountEditor(c)),
    ),
    Feature(
      FeatureGroup.money,
      Icons.savings_outlined,
      'Mis ahorros',
      'Cuánto llevas y el historial de apartados y retiros.',
      words: 'apartado meta',
      open: (c, _) => _push(c, const SavingsScreen()),
    ),
    Feature(
      FeatureGroup.money,
      Icons.flag_rounded,
      'Ahorrar para algo',
      state.openGoals.isEmpty
          ? 'Un viaje, una moto: ponle fecha y te dice cuánto apartar.'
          : 'Cómo van tus metas y cuánto apartar por quincena.',
      words: 'meta objetivo viaje vacaciones enganche fondo emergencia juntar',
      open: (c, _) => state.openGoals.isEmpty
          ? unawaited(showGoalEditor(c))
          : _push(c, const SavingsScreen()),
    ),
    Feature(
      FeatureGroup.money,
      Icons.elderly_rounded,
      'Mi AFORE',
      'Cuánto tendrías al retirarte y qué pasa si aportas más.',
      words: 'retiro pension jubilacion imss vejez',
      open: (c, _) =>
          unawaited(state.afore == null ? showAforeEditor(c) : openAfore(c)),
    ),
    // ------------------------------------------------------- ver cómo voy
    Feature(
      FeatureGroup.insight,
      Icons.insights_rounded,
      'Análisis del mes y del año',
      'En qué se va tu dinero, con gráficas.',
      words: 'estadisticas graficas categorias resumen balance',
      open: (_, goTo) => goTo(HomePlace.analysis),
    ),
    Feature(
      FeatureGroup.insight,
      Icons.compare_arrows_rounded,
      'Comparar con el mes pasado',
      'En qué gastas más o menos que antes a estas alturas. Está en Análisis.',
      words: 'comparacion anterior diferencia promedio',
      open: (_, goTo) => goTo(HomePlace.analysis),
    ),
    Feature(
      FeatureGroup.insight,
      Icons.search_rounded,
      'Buscar un movimiento',
      'En todo tu historial: concepto, categoría, cuenta o monto.',
      words: 'encontrar editar borrar lista año mes',
      open: (_, goTo) => goTo(HomePlace.search),
    ),
    Feature(
      FeatureGroup.insight,
      Icons.category_rounded,
      'Categorías y presupuestos',
      'Ponle un tope al mes a cada categoría o crea las tuyas.',
      words: 'subcategorias limite icono color',
      open: (c, _) => _push(c, const CategoriesScreen()),
    ),
    Feature(
      FeatureGroup.insight,
      Icons.flag_rounded,
      'Meta de ahorro',
      'Qué parte de lo que entra quieres ahorrar.',
      words: 'objetivo porcentaje',
      open: (c, _) => settings(c, SettingsPage.goal),
    ),
    // ------------------------------------------------- mis datos y la app
    Feature(
      FeatureGroup.app,
      Icons.cloud_upload_outlined,
      'Enviar un respaldo',
      'Todo en un archivo a Huawei Drive o a tu correo, por si pierdes el '
          'teléfono.',
      words: 'guardar copia seguridad json backup nube whatsapp',
      open: (c, _) => unawaited(sendBackup(c)),
    ),
    Feature(
      FeatureGroup.app,
      Icons.restore_rounded,
      'Respaldos y restaurar',
      'Recupera tus datos o revisa el respaldo automático.',
      words: 'recuperar copia seguridad json',
      open: (c, _) => settings(c, SettingsPage.backup),
    ),
    Feature(
      FeatureGroup.app,
      Icons.grid_on_rounded,
      'Exportar a Excel',
      'Tus movimientos en un libro .xlsx o en .csv.',
      words: 'hoja calculo csv xlsx descargar',
      open: (c, _) => settings(c, SettingsPage.export),
    ),
    Feature(
      FeatureGroup.app,
      Icons.computer_rounded,
      'Ver en la PC',
      'Abre tu resumen en el navegador de tu computadora, por Wi-Fi.',
      words: 'computadora laptop web',
      open: (c, _) => unawaited(openPcScreen(c)),
    ),
    Feature(
      FeatureGroup.app,
      Icons.notifications_active_outlined,
      'Avisos',
      'Recordatorios de cobros, pagos, tarjeta y de anotar tus gastos.',
      words: 'notificaciones recordatorio alarma hora',
      open: (c, _) => settings(c, SettingsPage.alerts),
    ),
    Feature(
      FeatureGroup.app,
      Icons.fingerprint_rounded,
      'Bloqueo y widget',
      'Pide tu huella al abrir y elige qué se ve en la pantalla de inicio.',
      words: 'seguridad pin privacidad contraseña',
      open: (c, _) => settings(c, SettingsPage.security),
    ),
    Feature(
      FeatureGroup.app,
      Icons.system_update_rounded,
      'Versión y actualizaciones',
      'Busca e instala la versión más nueva sin perder tus datos.',
      words: 'actualizar descargar',
      open: (c, _) => settings(c, SettingsPage.version),
    ),
    Feature(
      FeatureGroup.app,
      Icons.delete_outline_rounded,
      'Borrar datos',
      'Un mes o todo; antes se guarda un respaldo.',
      words: 'eliminar reiniciar limpiar',
      open: (c, _) => settings(c, SettingsPage.reset),
    ),
  ];
}

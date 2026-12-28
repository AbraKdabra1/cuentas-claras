import 'package:flutter/material.dart';

import '../app.dart';
import '../core/dates.dart';
import '../data/auto_backup_gateway.dart';
import 'widgets/period_switcher.dart';

/// Palabra que hay que escribir para borrar todo.
const String kResetWord = 'BORRAR';

void _say(ScaffoldMessengerState messenger, String text) => messenger
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

String _plural(int n, String one, String many) => n == 1 ? '1 $one' : '$n $many';

ButtonStyle _dangerStyle(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  return FilledButton.styleFrom(
    backgroundColor: scheme.error,
    foregroundColor: scheme.onError,
  );
}

/// Guarda el respaldo de seguridad antes de borrar. Si falla, avisa y
/// devuelve `false` (no se borra nada).
Future<({bool ok, String? where})> _safetyBackup(
  BuildContext context,
  ScaffoldMessengerState messenger,
) async {
  try {
    final where = await AppScope.read(context).saveSafetyBackup();
    return (ok: true, where: where);
  } catch (e) {
    _say(
      messenger,
      'No se borró nada: no se pudo guardar el respaldo de seguridad. ($e)',
    );
    return (ok: false, where: null);
  }
}

/// "Borrar movimientos de un mes" (CLAUDE.md §5j): elegir el mes, ver qué se
/// borra y confirmar. Antes se guarda un respaldo en Descargas.
Future<void> deleteMonthData(BuildContext context) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final month = await showMonthYearPicker(
    context,
    initial: state.month,
    today: state.today,
  );
  if (month == null || !context.mounted) return;
  final label = formatMonthYear(month.year, month.month);
  final c = state.countInMonth(month);
  final total = c.txns + c.debtMoves + c.accountMoves + c.lendingMoves;
  if (total == 0) {
    _say(messenger, 'No hay movimientos en $label.');
    return;
  }

  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final lines = [
        if (c.txns > 0)
          '${_plural(c.txns, 'movimiento', 'movimientos')} (gastos, '
              'ingresos y apartados).',
        if (c.paydays > 0)
          '${c.paydays == 1 ? 'Incluye 1 cobro' : 'Incluye ${c.paydays} cobros'}'
              ': su periodo también se quita.',
        if (c.debtMoves > 0)
          '${_plural(c.debtMoves, 'pago o cambio', 'pagos o cambios')} de '
              'deudas y tarjeta.',
        if (c.accountMoves > 0)
          '${_plural(c.accountMoves, 'transferencia o ajuste', 'transferencias o ajustes')} '
              'de cuentas.',
        if (c.lendingMoves > 0)
          '${_plural(c.lendingMoves, 'préstamo o pago', 'préstamos o pagos')} '
              'de quienes te deben.',
        'Fijos, deudas, cuentas, categorías y ajustes no se tocan. Los pagos fijos '
            'borrados no se vuelven a registrar solos.',
        'Antes se guarda un respaldo en $kAutoBackupFolder.',
      ];
      return AlertDialog(
        scrollable: true,
        icon: const Icon(Icons.delete_sweep_rounded),
        title: Text('¿Borrar lo de $label?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final l in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('• $l'),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: _dangerStyle(ctx),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('Borrar $total'),
          ),
        ],
      );
    },
  );
  if (ok != true || !context.mounted) return;

  final backup = await _safetyBackup(context, messenger);
  if (!backup.ok) return;
  final n = await state.deleteMonth(month);
  _say(
    messenger,
    '${n == 1 ? 'Se borró 1 registro' : 'Se borraron $n registros'} de '
    '$label.'
    '${backup.where == null ? '' : ' Respaldo en ${backup.where}.'}',
  );
}

/// "Borrar todos los datos" (CLAUDE.md §5j): hay que escribir BORRAR. Antes
/// se guarda un respaldo en Descargas.
Future<void> deleteAllData(BuildContext context) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => _ResetAllDialog(
      txns: state.txns.length,
      recurring: state.recurring.length,
      debts: state.debts.length,
    ),
  );
  if (ok != true || !context.mounted) return;

  final backup = await _safetyBackup(context, messenger);
  if (!backup.ok) return;
  await state.resetAll();
  _say(
    messenger,
    'Se borraron todos los datos.'
    '${backup.where == null ? '' : ' Respaldo en ${backup.where}.'}',
  );
}

class _ResetAllDialog extends StatefulWidget {
  const _ResetAllDialog({
    required this.txns,
    required this.recurring,
    required this.debts,
  });

  final int txns;
  final int recurring;
  final int debts;

  @override
  State<_ResetAllDialog> createState() => _ResetAllDialogState();
}

class _ResetAllDialogState extends State<_ResetAllDialog> {
  final _word = TextEditingController();

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  bool get _confirmed => _word.text.trim().toUpperCase() == kResetWord;

  @override
  Widget build(BuildContext context) {
    final nav = Navigator.of(context);
    return AlertDialog(
      scrollable: true,
      icon: const Icon(Icons.warning_amber_rounded),
      title: const Text('¿Borrar todos los datos?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Se borran ${_plural(widget.txns, 'movimiento', 'movimientos')}, '
            '${_plural(widget.recurring, 'fijo', 'fijos')} y '
            '${_plural(widget.debts, 'deuda', 'deudas')} con sus pagos, '
            'además de periodos, palomitas y la tarjeta. Las categorías '
            'vuelven a las de fábrica. Se conservan tus ajustes (meta de '
            'ahorro, avisos y respaldo automático).',
          ),
          const SizedBox(height: 12),
          const Text(
            'Antes se guarda un respaldo en $kAutoBackupFolder: con él '
            'puedes recuperar todo en «Restaurar respaldo».',
          ),
          const SizedBox(height: 12),
          const Text('Escribe $kResetWord para confirmar.'),
          TextField(
            key: const ValueKey('reset-word'),
            controller: _word,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(hintText: kResetWord),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => nav.pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          style: _dangerStyle(context),
          onPressed: _confirmed ? () => nav.pop(true) : null,
          child: const Text('Borrar todo'),
        ),
      ],
    );
  }
}

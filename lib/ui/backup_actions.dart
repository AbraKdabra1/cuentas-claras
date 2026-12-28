import 'package:flutter/material.dart';

import '../app.dart';
import '../data/backup.dart';
import '../data/file_gateway.dart';
import '../data/repository.dart';
import '../data/share_gateway.dart';
import '../data/xlsx_report.dart';

void _say(ScaffoldMessengerState messenger, String text) => messenger
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Manda el respaldo fuera del teléfono con la hoja "Compartir" (§5y). Como
/// Android no dice si llegó, lo pregunta antes de anotarlo como último
/// respaldo.
Future<void> sendBackup(BuildContext context) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ShareGateway.instance.shareFile(
      fileName: Backup.suggestedFileName(state.clock()),
      bytes: await Backup.toJsonBytes(state.repo),
      mimeType: 'application/json',
      title: 'Enviar respaldo',
    );
  } catch (e) {
    _say(messenger, 'No se pudo enviar el respaldo. ($e)');
    return;
  }
  if (!context.mounted) return;
  // Queda debajo de "Compartir" y se ve al regresar.
  final done = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('¿Ya quedó fuera del teléfono?'),
      content: const Text(
        'Si lo mandaste a Huawei Drive, a tu correo o a otro lugar tuyo, lo '
        'anoto como tu último respaldo.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Todavía no'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Sí, ya quedó'),
        ),
      ],
    ),
  );
  if (done != true) return;
  await state.markBackedUp();
  _say(messenger, 'Respaldo anotado: hoy');
}

/// Guarda el respaldo completo (.json) donde elija el usuario y, si lo
/// guardó, lo anota como último respaldo.
Future<void> saveBackup(BuildContext context) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    final bytes = await Backup.toJsonBytes(state.repo);
    // El selector de archivos es otra pantalla: al volver no pide la huella.
    final saved = await state.whileExternal(
      () => FileGateway.instance.save(
        fileName: Backup.suggestedFileName(state.clock()),
        bytes: bytes,
        mimeType: 'application/json',
      ),
    );
    if (!saved) return;
    await state.markBackedUp();
    _say(messenger, 'Respaldo guardado');
  } catch (e) {
    _say(messenger, 'No se pudo guardar el respaldo. ($e)');
  }
}

/// Confirma, pide el archivo y reemplaza todo con el respaldo.
Future<void> restoreBackup(BuildContext context) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('¿Restaurar un respaldo?'),
      content: const Text(
        'Todo lo que hay ahora en la app (movimientos, fijos, deudas, '
        'categorías y ajustes) se reemplaza por lo del respaldo. No se puede '
        'deshacer.\n\nSi quieres conservar lo actual, guarda antes un '
        'respaldo.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Elegir respaldo'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  try {
    final bytes = await state.whileExternal(FileGateway.instance.open);
    if (bytes == null) return;
    await state.restoreBackup(bytes);
    final n = state.txns.length;
    _say(
      messenger,
      'Respaldo restaurado: ${n == 1 ? '1 movimiento' : '$n movimientos'}',
    );
  } on BackupException catch (e) {
    _say(messenger, e.message);
  } catch (e) {
    _say(messenger, 'No se pudo restaurar el respaldo. ($e)');
  }
}

/// Exporta los movimientos de `year` (o todos) a un .csv para Excel.
Future<void> exportCsv(BuildContext context, {int? year}) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    final bytes = CsvExport.bytes(
      txns: state.txns,
      debtMoves: state.debtMoves,
      categories: state.categories,
      recurring: state.recurring,
      debts: state.debts,
      accounts: state.accounts,
      accountMoves: state.accountMoves,
      lendings: state.lendings,
      lendingMoves: state.lendingMoves,
      year: year,
    );
    final saved = await state.whileExternal(
      () => FileGateway.instance.save(
        fileName: CsvExport.suggestedFileName(state.clock(), year: year),
        bytes: bytes,
        mimeType: 'text/csv',
      ),
    );
    if (saved) _say(messenger, 'Archivo para Excel guardado');
  } catch (e) {
    _say(messenger, 'No se pudo exportar. ($e)');
  }
}

/// Exporta el libro de Excel (.xlsx) de `year` (o de todo, §5s).
Future<void> exportXlsx(BuildContext context, {int? year}) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    final bytes = state.xlsxBytes(year: year);
    final saved = await state.whileExternal(
      () => FileGateway.instance.save(
        fileName: XlsxExport.suggestedFileName(state.clock(), year: year),
        bytes: bytes,
        mimeType: XlsxExport.mimeType,
      ),
    );
    if (saved) _say(messenger, 'Libro de Excel guardado');
  } catch (e) {
    _say(messenger, 'No se pudo exportar. ($e)');
  }
}

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../state/app_state.dart';
import '../../state/plans.dart';
import '../theme.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/glass.dart';

/// Abre una compra a meses o a abonos (CLAUDE.md §5p): cuánto falta, su
/// nombre y "Borrar compra".
Future<void> showPlanSheet(BuildContext context, {required int planId}) async {
  final messenger = ScaffoldMessenger.of(context);
  final message = await showGlassSheet<String>(
    context: context,
    builder: (_) => PlanSheet(planId: planId),
  );
  if (message == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// "3 de 12 · $500 al mes" o "3 de 52 · $150 cada semana".
String planEveryText(PlanSchedule s) {
  final freq = s.plan.frequency;
  final each = s.plan.installmentCents(0);
  return freq == null
      ? '${s.countText} · ${formatMoneyShort(each)} al mes'
      : '${s.countText} · ${storeEveryText(each, freq)}';
}

/// "Te faltan $4,500 · termina en sep 2027" o "Pagada".
String planRemainingText(PlanSchedule s) {
  if (s.finished) return 'Pagada';
  final end = s.endDate;
  final left = 'Te faltan ${formatMoneyShort(s.remainingCents)}';
  return end == null
      ? left
      : '$left · termina en ${kMonthShort[end.month - 1]} ${end.year}';
}

class PlanSheet extends StatefulWidget {
  const PlanSheet({super.key, required this.planId});

  final int planId;

  @override
  State<PlanSheet> createState() => _PlanSheetState();
}

class _PlanSheetState extends State<PlanSheet> {
  late final AppState _state = AppScope.read(context);
  late final TextEditingController _name = TextEditingController(
    text: _state.planById(widget.planId)?.name ?? '',
  );
  String? _nameError;
  String? _saveError;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final plan = _state.planById(widget.planId);
    if (plan == null || _saving) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Escribe un nombre');
      return;
    }
    final nav = Navigator.of(context);
    if (name == plan.name) {
      nav.pop();
      return;
    }
    setState(() => _saving = true);
    try {
      await _state.renamePlan(plan, name);
      nav.pop('Cambios guardados');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'No se pudo guardar. Intenta de nuevo. ($e)';
      });
    }
  }

  Future<void> _delete() async {
    final plan = _state.planById(widget.planId);
    if (plan == null) return;
    final count = _state.txnCountForPlan(plan.id!);
    final nav = Navigator.of(context);
    final deleteTxns = await showDialog<bool>(
      context: context,
      builder: (_) => _DeletePlanDialog(
        name: plan.name,
        txnCount: count,
        abonos: !plan.isMonthly,
      ),
    );
    if (deleteTxns == null || !mounted) return;
    setState(() => _saving = true);
    try {
      await _state.deletePlan(plan, deleteTxns: deleteTxns);
      nav.pop(
        count > 0 && deleteTxns
            ? 'Compra y sus pagos registrados eliminados'
            : 'Compra eliminada',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'No se pudo eliminar. Intenta de nuevo. ($e)';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = context.appColors;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final s = state.scheduleOf(widget.planId);
    if (s == null) {
      return const SheetBody(
        fields: [Text('Esta compra ya no existe')],
        actions: [],
      );
    }
    final p = s.plan;
    final today = state.today;
    final next = s.nextDate;
    final debt = state.debtById(p.debtId);
    return SheetBody(
      fields: [
        Text(
          p.isMonthly ? 'Compra a meses' : 'Compra a abonos',
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 4),
        Text(
          '${debt?.name ?? ''} · ${formatMoney(p.totalCents)} · '
          '${formatDateLong(p.purchaseDate, today)}',
          style: muted,
        ),
        const SizedBox(height: 16),
        Text(planEveryText(s), style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        RoundedProgress(value: s.progress, color: colors.income),
        const SizedBox(height: 8),
        Text(planRemainingText(s), style: muted),
        if (p.prior > 0)
          Text(
            p.prior == 1
                ? 'La primera ya había pasado al anotarla: no está en tus '
                      'gastos.'
                : 'Las primeras ${p.prior} ya habían pasado al anotarla: no '
                      'están en tus gastos.',
            style: muted,
          ),
        if (next != null)
          Text(
            '${p.isMonthly ? 'Siguiente mensualidad' : 'Siguiente abono'}: '
            '${relativeDayLabel(next, today).toLowerCase()} · '
            '${formatMoneyShort(s.nextCents!)}',
            style: muted,
          ),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('plan-name'),
          controller: _name,
          textCapitalization: TextCapitalization.sentences,
          maxLength: 60,
          decoration: InputDecoration(
            labelText: 'Nombre',
            border: const OutlineInputBorder(),
            errorText: _nameError,
            counterText: '',
          ),
          onChanged: (_) => setState(() => _nameError = null),
        ),
        if (_saveError != null) ErrorText(_saveError!),
      ],
      actions: [
        TextButton.icon(
          onPressed: _saving ? null : _delete,
          icon: const Icon(Icons.delete_outline_rounded),
          label: const Text('Borrar compra'),
          style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FilledButton(
            onPressed: _saving ? null : _save,
            child: const Text('Guardar'),
          ),
        ),
      ],
    );
  }
}

class _DeletePlanDialog extends StatefulWidget {
  const _DeletePlanDialog({
    required this.name,
    required this.txnCount,
    required this.abonos,
  });

  final String name;
  final int txnCount;

  /// Sus pagos se llaman abonos y no mensualidades.
  final bool abonos;

  @override
  State<_DeletePlanDialog> createState() => _DeletePlanDialogState();
}

class _DeletePlanDialogState extends State<_DeletePlanDialog> {
  bool _deleteTxns = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final nav = Navigator.of(context);
    final n = widget.txnCount;
    final what = widget.abonos
        ? (n == 1 ? 'su abono registrado' : 'sus $n abonos registrados')
        : (n == 1
              ? 'su mensualidad registrada'
              : 'sus $n mensualidades registradas');
    return AlertDialog(
      title: Text('¿Borrar «${widget.name}»?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.abonos
                ? 'Ya no se registrarán más abonos.'
                : 'Ya no se registrarán más mensualidades.',
          ),
          if (n > 0) ...[
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _deleteTxns,
              onChanged: (v) => setState(() => _deleteTxns = v ?? false),
              title: Text('Borrar también $what'),
            ),
            Text(
              _deleteTxns
                  ? 'Desaparecen de tu historial y de tus totales.'
                  : 'Se quedan en tu historial.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: nav.pop, child: const Text('Cancelar')),
        TextButton(
          onPressed: () => nav.pop(_deleteTxns),
          style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
          child: const Text('Borrar'),
        ),
      ],
    );
  }
}

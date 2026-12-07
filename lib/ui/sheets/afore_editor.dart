import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/afore.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../state/app_state.dart';
import '../../state/plans.dart' show formatRate, parseRate;
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/form_fields.dart';
import '../widgets/glass.dart';

/// Abre el editor de los datos de la AFORE (CLAUDE.md §5q).
Future<void> showAforeEditor(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final saved = await showGlassSheet<bool>(
    context: context,
    builder: (_) => const AforeEditorSheet(),
  );
  if (saved != true) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(const SnackBar(content: Text('Datos de tu AFORE guardados')));
}

/// Rendimiento real máximo que acepta el editor: 15 %.
const int kMaxAforeReturnBp = 1500;

class AforeEditorSheet extends StatefulWidget {
  const AforeEditorSheet({super.key});

  @override
  State<AforeEditorSheet> createState() => _AforeEditorSheetState();
}

class _AforeEditorSheetState extends State<AforeEditorSheet> {
  late final AppState _state = AppScope.read(context);
  late final AforeInput? _old = _state.afore;
  late final TextEditingController _balance = TextEditingController(
    text: _moneyText(_old?.balanceCents),
  );
  late final TextEditingController _salary = TextEditingController(
    text: _moneyText(_old?.monthlySalaryCents),
  );
  late final TextEditingController _return = TextEditingController(
    text: formatRate(
      _old?.returnBp ?? kDefaultAforeReturnBp,
    ).replaceAll(' %', ''),
  );
  late final TextEditingController _voluntary = TextEditingController(
    text: _moneyText(_old?.voluntaryCents),
  );

  /// El monto para un campo; vacío si no hay o es 0.
  static String _moneyText(int? cents) =>
      cents == null || cents == 0 ? '' : formatMoneyInput(cents);
  late DateTime _balanceDate = _old?.balanceDate ?? _state.today;
  late DateTime? _birth = _old?.birth;
  late int _retireAge = _old?.retireAge ?? kDefaultRetireAge;

  String? _balanceError;
  String? _salaryError;
  String? _birthError;
  String? _returnError;
  String? _voluntaryError;
  String? _saveError;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_balance, _salary, _return, _voluntary]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Monto opcional: vacío = 0.
  static ({int cents, String? error}) _optional(String text) {
    final t = text.trim();
    if (t.isEmpty) return (cents: 0, error: null);
    final cents = parseMoney(t);
    return cents == null || cents < 0
        ? (cents: 0, error: 'Monto no válido')
        : (cents: cents, error: null);
  }

  Future<void> _save() async {
    if (_saving) return;
    final balance = _optional(_balance.text);
    final voluntary = _optional(_voluntary.text);
    final salary = parseMoney(_salary.text.trim());
    final salaryError = _salary.text.trim().isEmpty
        ? 'Escribe tu sueldo mensual bruto'
        : salary == null || salary <= 0
        ? 'Monto no válido'
        : null;
    final rate = parseRate(_return.text);
    final returnError = rate == null || rate > kMaxAforeReturnBp
        ? 'Escribe un porcentaje de 0 a 15'
        : null;
    final birthError = _birth == null ? 'Elige tu fecha de nacimiento' : null;
    if (balance.error != null ||
        voluntary.error != null ||
        salaryError != null ||
        returnError != null ||
        birthError != null) {
      setState(() {
        _balanceError = balance.error;
        _voluntaryError = voluntary.error;
        _salaryError = salaryError;
        _returnError = returnError;
        _birthError = birthError;
      });
      return;
    }
    final nav = Navigator.of(context);
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await _state.saveAfore(
        AforeInput(
          balanceCents: balance.cents,
          balanceDate: _balanceDate,
          monthlySalaryCents: salary!,
          birth: _birth!,
          retireAge: _retireAge,
          returnBp: rate!,
          voluntaryCents: voluntary.cents,
        ),
      );
      nav.pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'No se pudo guardar. Intenta de nuevo. ($e)';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = context.appColors;
    final today = state.today;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final birth = _birth;
    return SheetBody(
      fields: [
        Text('Tu AFORE', style: theme.textTheme.titleLarge),
        const SectionLabel('Saldo de tu estado de cuenta'),
        AmountField(
          key: const ValueKey('afore-balance'),
          controller: _balance,
          color: colors.saving,
          autofocus: _old == null,
          errorText: _balanceError,
          onChanged: (_) => setState(() => _balanceError = null),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_rounded),
          title: const Text('Al día'),
          subtitle: Text(formatDateLong(_balanceDate, today)),
          onTap: () async {
            final d = await pickDate(
              context,
              initial: _balanceDate,
              today: today,
              helpText: 'Fecha del saldo',
            );
            if (d != null && mounted) setState(() => _balanceDate = d);
          },
        ),
        const SectionLabel('Sueldo mensual bruto'),
        _MoneyField(
          fieldKey: const ValueKey('afore-salary'),
          controller: _salary,
          label: 'Antes de impuestos',
          errorText: _salaryError,
          onChanged: (_) => setState(() => _salaryError = null),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'Con él la app estima tu salario base de cotización (con las '
            'prestaciones mínimas de ley).',
            style: muted,
          ),
        ),
        const SizedBox(height: 8),
        ListTile(
          key: const ValueKey('afore-birth'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.cake_rounded),
          title: const Text('Fecha de nacimiento'),
          subtitle: Text(
            birth == null
                ? 'Toca para elegirla'
                : '${formatDateLong(birth, today)} · ${ageOn(birth, today)} '
                      'años',
          ),
          onTap: () async {
            final d = await pickDate(
              context,
              initial: birth ?? DateTime.utc(today.year - 25, 1, 1),
              today: today,
              helpText: 'Fecha de nacimiento',
              firstDate: DateTime(1940),
            );
            if (d != null && mounted) {
              setState(() {
                _birth = d;
                _birthError = null;
              });
            }
          },
        ),
        if (_birthError != null) ErrorText(_birthError!),
        const SectionLabel('Edad de retiro'),
        SegmentedButton<int>(
          key: const ValueKey('afore-retire-age'),
          segments: const [
            ButtonSegment(value: 60, label: Text('60 años')),
            ButtonSegment(value: 65, label: Text('65 años')),
          ],
          selected: {_retireAge},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _retireAge = s.first),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            _retireAge == 60
                ? 'Cesantía: desde los 60, con menos años de ahorro.'
                : 'Vejez: a los 65, la edad de siempre.',
            style: muted,
          ),
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('afore-return'),
                controller: _return,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
                  LengthLimitingTextInputFormatter(5),
                ],
                decoration: InputDecoration(
                  labelText: 'Rendimiento real',
                  suffixText: '%',
                  border: const OutlineInputBorder(),
                  errorText: _returnError,
                ),
                onChanged: (_) => setState(() => _returnError = null),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _MoneyField(
                fieldKey: const ValueKey('afore-voluntary'),
                controller: _voluntary,
                label: 'Voluntaria al mes',
                errorText: _voluntaryError,
                onChanged: (_) => setState(() => _voluntaryError = null),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'Rendimiento ya sin inflación: 4 % es prudente (las AFORE han '
            'dado cerca de 5 % real en su historia). La voluntaria es '
            'opcional.',
            style: muted,
          ),
        ),
        if (_saveError != null) ErrorText(_saveError!),
      ],
      actions: [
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

class _MoneyField extends StatelessWidget {
  const _MoneyField({
    required this.fieldKey,
    required this.controller,
    required this.label,
    required this.onChanged,
    this.errorText,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final String label;
  final String? errorText;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: fieldKey,
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9.,]'))],
      decoration: InputDecoration(
        labelText: label,
        prefixText: r'$ ',
        border: const OutlineInputBorder(),
        errorText: errorText,
      ),
      onChanged: onChanged,
    );
  }
}

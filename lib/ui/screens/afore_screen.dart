import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/afore.dart';
import '../../core/money.dart';
import '../../core/periods.dart';
import '../../state/app_state.dart';
import '../../state/plans.dart' show formatRate;
import '../sheets/afore_editor.dart';
import '../theme.dart';
import '../widgets/collapsible_section.dart';
import '../widgets/common.dart';
import '../widgets/form_fields.dart';
import '../widgets/glass.dart';

/// Un monto redondeado a pesos, para cifras estimadas.
int _pesos(int cents) => (cents / 100).round() * 100;

String _approx(int cents) => '≈ ${formatMoneyShort(_pesos(cents))}';

/// Montos que se ofrecen en "¿Y si aportas más?".
const List<int> kAforeExtras = [50000, 100000, 200000];

Future<void> openAfore(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const AforeScreen()));

/// Banda AFORE de Dinero (§5q): el saldo y la pensión estimada, o la
/// invitación a calcularla. No suma a Tienes ni a Ahorro.
class AforeBand extends StatelessWidget {
  const AforeBand({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final input = state.afore;
    final p = state.aforeProjection;
    if (input == null || p == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Calcula cuánto tendrías para tu retiro con tu saldo, tu sueldo '
              'y tu edad.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            TextButton.icon(
              onPressed: () => unawaited(showAforeEditor(context)),
              icon: const Icon(Icons.calculate_rounded),
              label: const Text('Calcular'),
            ),
          ],
        ),
      );
    }
    return ListTile(
      key: const ValueKey('afore-band'),
      leading: Icon(Icons.elderly_rounded, color: context.appColors.saving),
      title: Text(
        'Saldo ${formatMoneyShort(input.balanceCents)}',
        style: const TextStyle(fontFeatures: kTabularFigures),
      ),
      subtitle: Text(
        'al ${formatDayMonthShort(input.balanceDate, state.today)} · '
        'a los ${input.retireAge}: ${_approx(p.monthlyPension)} al mes',
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => unawaited(openAfore(context)),
    );
  }
}

/// Calculadora de AFORE (§5q): cuánto tendrías al retirarte y tu pensión
/// estimada, lo que entra cada mes y qué pasa si aportas más.
class AforeScreen extends StatefulWidget {
  const AforeScreen({super.key});

  @override
  State<AforeScreen> createState() => _AforeScreenState();
}

class _AforeScreenState extends State<AforeScreen> {
  int _extra = kAforeExtras[1];

  Future<void> _otherExtra() async {
    final controller = TextEditingController();
    final cents = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Cuánto más al mes?'),
        content: TextField(
          key: const ValueKey('afore-extra'),
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            prefixText: r'$ ',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              final c = readAmount(controller.text).cents;
              Navigator.of(ctx).pop(c);
            },
            child: const Text('Calcular'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (cents != null && cents > 0 && mounted) setState(() => _extra = cents);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final input = state.afore;
    final p = state.aforeProjection;
    return GlassScaffold(
      appBar: AppBar(
        title: const Text('AFORE'),
        actions: [
          IconButton(
            tooltip: 'Editar datos',
            onPressed: () => unawaited(showAforeEditor(context)),
            icon: const Icon(Icons.edit_rounded),
          ),
        ],
      ),
      body: input == null || p == null
          ? EmptyState(
              icon: Icons.elderly_rounded,
              title: 'Calcula tu AFORE',
              message:
                  'Con tu saldo, tu sueldo y tu edad la app estima cuánto '
                  'tendrías al retirarte y tu pensión.',
              action: FilledButton.tonal(
                onPressed: () => unawaited(showAforeEditor(context)),
                child: const Text('Capturar datos'),
              ),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                _Headline(input: input, projection: p),
                _MonthlyBand(projection: p, today: state.today),
                _WhatIfBand(
                  input: input,
                  projection: p,
                  extra: _extra,
                  onExtra: (c) => setState(() => _extra = c),
                  onOther: _otherExtra,
                ),
                _DataBand(input: input, projection: p),
                const _Footnote(),
              ],
            ),
    );
  }
}

class _Headline extends StatelessWidget {
  const _Headline({required this.input, required this.projection});

  final AforeInput input;
  final AforeProjection projection;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final p = projection;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Card.filled(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              p.months == 0
                  ? 'Ya cumpliste ${input.retireAge}: tu saldo de hoy'
                  : 'A los ${input.retireAge} tendrías',
              style: theme.textTheme.titleMedium,
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                _approx(p.balanceAtRetirement),
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colors.saving,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ),
            Text(
              '${_approx(p.monthlyPension)} al mes hasta los $kPayoutUntilAge',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'En pesos de hoy, con ${formatRate(input.returnBp)} real al año.',
              style: muted,
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthlyBand extends StatelessWidget {
  const _MonthlyBand({required this.projection, required this.today});

  final AforeProjection projection;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final c = projection.now;
    final bracket = sbcBracket(projection.sbcDailyCents);
    final ceavNow = employerCeavMilli(today.year, bracket);
    final ceavLast = employerCeavMilli(kCeavLastYear, bracket);
    Widget row(String label, String detail, int cents, {bool bold = false}) =>
        ListTile(
          dense: true,
          title: Text(
            label,
            style: bold ? const TextStyle(fontWeight: FontWeight.w600) : null,
          ),
          subtitle: detail.isEmpty ? null : Text(detail),
          trailing: Text(
            formatMoneyShort(_pesos(cents)),
            style: TextStyle(
              fontFeatures: kTabularFigures,
              fontWeight: bold ? FontWeight.w600 : null,
            ),
          ),
        );
    return CollapsibleSection(
      id: Sections.aforeMonthly,
      title: 'Cada mes entra',
      padChild: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row(
            'Tu patrón',
            '${formatMilliPercent(kEmployerRetiroMilli)} retiro + '
                '${formatMilliPercent(ceavNow)} cesantía y vejez',
            c.employer,
          ),
          row('Tú', formatMilliPercent(kWorkerCeavMilli), c.worker),
          if (c.government > 0) row('Gobierno', 'Cuota social', c.government),
          if (c.voluntary > 0) row('Voluntaria', '', c.voluntary),
          row('En total', '', contributionTotal(c), bold: true),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              [
                'Salario base de cotización estimado: '
                    '${formatMoneyShort(projection.sbcDailyCents)} diarios.',
                if (today.year < kCeavLastYear && ceavLast > ceavNow)
                  'En $kCeavLastYear tu patrón aportará el '
                      '${formatMilliPercent(ceavLast)} de cesantía y vejez.',
              ].join(' '),
              style: muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _WhatIfBand extends StatelessWidget {
  const _WhatIfBand({
    required this.input,
    required this.projection,
    required this.extra,
    required this.onExtra,
    required this.onOther,
  });

  final AforeInput input;
  final AforeProjection projection;
  final int extra;
  final ValueChanged<int> onExtra;
  final VoidCallback onOther;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final colors = context.appColors;
    final more = projectAfore(input, state.today, extraMonthlyCents: extra);
    final dBalance = more.balanceAtRetirement - projection.balanceAtRetirement;
    final dPension = more.monthlyPension - projection.monthlyPension;
    final custom = !kAforeExtras.contains(extra);
    return CollapsibleSection(
      id: Sections.aforeWhatIf,
      title: '¿Y si aportas más?',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in kAforeExtras)
                ChoiceChip(
                  key: ValueKey('afore-extra-$c'),
                  label: Text('+${formatMoneyShort(c)}'),
                  selected: extra == c,
                  showCheckmark: false,
                  onSelected: (_) => onExtra(c),
                ),
              ChoiceChip(
                key: const ValueKey('afore-extra-other'),
                label: Text(custom ? '+${formatMoneyShort(extra)}' : 'Otro'),
                selected: custom,
                showCheckmark: false,
                onSelected: (_) => onOther(),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (projection.months == 0)
            Text(
              'Ya llegaste a la edad de retiro que elegiste.',
              style: theme.textTheme.bodyMedium,
            )
          else ...[
            Text(
              'Con ${formatMoneyShort(extra)} más al mes tendrías '
              '${_approx(more.balanceAtRetirement)} '
              '(+${formatMoneyShort(_pesos(dBalance))}).',
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'Tu pensión sería de ${_approx(more.monthlyPension)} al mes '
              '(+${formatMoneyShort(_pesos(dPension))}).',
              style: theme.textTheme.bodyLarge?.copyWith(color: colors.income),
            ),
          ],
        ],
      ),
    );
  }
}

class _DataBand extends StatelessWidget {
  const _DataBand({required this.input, required this.projection});

  final AforeInput input;
  final AforeProjection projection;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final today = state.today;
    Widget row(String label, String value) => ListTile(
      dense: true,
      title: Text(label),
      trailing: Text(
        value,
        style: const TextStyle(fontFeatures: kTabularFigures),
      ),
    );
    return CollapsibleSection(
      id: Sections.aforeData,
      title: 'Tus datos',
      padChild: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row(
            'Saldo al ${formatDayMonthShort(input.balanceDate, today)}',
            formatMoneyShort(input.balanceCents),
          ),
          row(
            'Sueldo mensual bruto',
            formatMoneyShort(input.monthlySalaryCents),
          ),
          row('Edad', '${ageOn(input.birth, today)} años'),
          row(
            'Te retiras',
            'a los ${input.retireAge} (${projection.retirement.year})',
          ),
          row('Rendimiento real', '${formatRate(input.returnBp)} al año'),
          if (input.voluntaryCents > 0)
            row(
              'Voluntaria',
              '${formatMoneyShort(input.voluntaryCents)} al mes',
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: TextButton.icon(
                onPressed: () => unawaited(showAforeEditor(context)),
                icon: const Icon(Icons.edit_rounded),
                label: const Text('Editar datos'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Footnote extends StatelessWidget {
  const _Footnote();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Text(
        'Estimación con las aportaciones del IMSS de 2026 y las de la reforma '
        'hasta $kCeavLastYear (UMA ${formatMoneyShort(kUmaDailyCents)}, salario '
        'mínimo ${formatMoneyShort(kMinWageDailyCents)}). No incluye tu subcuenta '
        'de vivienda (Infonavit) ni la pensión garantizada, y la pensión real '
        'la calcula tu AFORE o la aseguradora. Para pensionarte necesitas 60 '
        'años o más y semanas cotizadas (875 en 2026; suben cada año). Revisa '
        'tu estado de cuenta.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

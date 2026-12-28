/// Páginas que ve la PC por Wi-Fi (CLAUDE.md §5v): el código para entrar y
/// el panel. HTML hecho a mano, sin scripts. Funciones puras.
library;

import '../core/dates.dart';
import '../core/money.dart';

/// Un movimiento del mes en el panel.
class PcMovement {
  const PcMovement({
    required this.date,
    required this.concept,
    required this.category,
    required this.kind,
    required this.signedCents,
    this.foreign,
  });

  final DateTime date;
  final String concept;
  final String category;
  final String kind;

  /// Efecto en lo disponible: ingreso +, gasto −.
  final int signedCents;

  /// "20.00 USD" si se capturó en otra moneda.
  final String? foreign;
}

/// Gasto de una categoría principal en el mes, con su presupuesto y lo que
/// cuenta contra él (ver `CategoryGroupSpend.budgetedSpent`).
typedef PcCategoryRow = ({
  String name,
  int spent,
  int? budget,
  int budgetedSpent,
});

/// Ingresos y gastos de un mes del año.
typedef PcMonthRow = ({String label, int income, int expense});

/// Todo lo que muestra el panel (lo arma `AppState.pcDashboard`).
class PcDashboard {
  const PcDashboard({
    required this.now,
    required this.freeTitle,
    required this.freeLine,
    required this.hasAccounts,
    required this.have,
    required this.owe,
    this.lent = 0,
    required this.month,
    required this.income,
    required this.expense,
    required this.netSaved,
    required this.categories,
    required this.movements,
    required this.yearRows,
  });

  /// Cuándo se armó (hora del teléfono).
  final DateTime now;

  /// Lo de $: "Te queda el 62 %" y "Libre: $9,300 · cobro ≈ 30 oct".
  final String freeTitle;
  final String freeLine;

  final bool hasAccounts;
  final int have;
  final int owe;

  /// Lo que le deben (§5af); no suma al neto.
  final int lent;

  /// Primer día del mes que se ve.
  final DateTime month;
  final int income;
  final int expense;

  /// Apartado neto del mes (apartados − retiros).
  final int netSaved;
  final List<PcCategoryRow> categories;
  final List<PcMovement> movements;

  /// Los 12 meses del año del mes que se ve.
  final List<PcMonthRow> yearRows;
}

/// Escapa texto para HTML.
String htmlEscape(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

String _ym(DateTime m) => '${m.year}-${m.month.toString().padLeft(2, '0')}';

/// "2026-12" a su primer día; `null` si no se puede leer.
DateTime? parseYearMonth(String? text) {
  final m = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(text ?? '');
  if (m == null) return null;
  final month = int.parse(m.group(2)!);
  if (month < 1 || month > 12) return null;
  return DateTime.utc(int.parse(m.group(1)!), month);
}

const _style = '''
:root{--teal:#0F766E;--ink:#1F2937;--muted:#5B6472;--line:#E2E8E6;--bg:#F1F5F4;
--card:#FFFFFFEB;--income:#15803D;--expense:#DC2626}
@media (prefers-color-scheme:dark){:root{--ink:#F1F5F4;--muted:#B6C2BF;--line:#2B3A36;
--bg:#0E1513;--card:#17211EEB;--income:#4ADE80;--expense:#F87171;--teal:#5EEAD4}}
*{box-sizing:border-box}
body{margin:0;font-family:"Segoe UI",Roboto,system-ui,sans-serif;color:var(--ink);
background:radial-gradient(circle at 10% 0%,#0F766E33,transparent 40%),
radial-gradient(circle at 90% 20%,#2563EB22,transparent 40%),var(--bg);min-height:100vh}
main{max-width:1100px;margin:0 auto;padding:24px 16px 48px}
h1{font-size:22px;margin:0}h2{font-size:17px;margin:0 0 12px}
header{display:flex;flex-wrap:wrap;gap:12px;align-items:baseline;justify-content:space-between;margin-bottom:16px}
.muted{color:var(--muted);font-size:13px}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(260px,1fr));gap:16px;margin-bottom:16px}
.card{background:var(--card);border:1px solid var(--line);border-radius:24px;padding:20px;
backdrop-filter:blur(12px)}
.big{font-size:26px;font-weight:700;margin:4px 0}
.row{display:flex;justify-content:space-between;gap:12px;padding:6px 0;border-bottom:1px solid var(--line)}
.row:last-child{border-bottom:0}
table{width:100%;border-collapse:collapse;font-size:14px}
th,td{text-align:left;padding:8px 6px;border-bottom:1px solid var(--line);vertical-align:top}
th{color:var(--muted);font-weight:600}
td.n,th.n{text-align:right;font-variant-numeric:tabular-nums;white-space:nowrap}
.in{color:var(--income)}.out{color:var(--expense)}
a{color:var(--teal)}
.btn{display:inline-block;padding:8px 14px;margin:4px 6px 4px 0;border-radius:999px;
background:var(--teal);color:#fff;text-decoration:none;font-weight:600;font-size:14px}
.nav{display:flex;gap:12px;align-items:center;margin:8px 0 16px}
.bar{height:8px;border-radius:4px;background:var(--line);overflow:hidden;margin-top:4px}
.bar>span{display:block;height:100%;background:var(--teal)}
.bar>span.over{background:var(--expense)}
form{display:flex;flex-direction:column;gap:12px;max-width:320px}
input{font-size:28px;letter-spacing:6px;padding:10px 14px;border-radius:14px;
border:1px solid var(--line);background:var(--card);color:var(--ink);text-align:center}
button{font-size:16px;padding:12px;border:0;border-radius:999px;background:var(--teal);color:#fff;font-weight:600}
.error{color:var(--expense)}
''';

String _page(String title, String body) =>
    '<!DOCTYPE html><html lang="es-MX"><head><meta charset="utf-8">'
    '<meta name="viewport" content="width=device-width, initial-scale=1">'
    '<title>${htmlEscape(title)}</title><style>$_style</style></head>'
    '<body><main>$body</main></body></html>';

/// Página para escribir el código que muestra el teléfono.
String pcLoginHtml({String? error}) => _page(
  'Cuentas Claras',
  '<div class="card" style="max-width:420px;margin:48px auto">'
      '<h1>Cuentas Claras</h1>'
      '<p class="muted">Escribe el código que aparece en tu teléfono '
      '(Ajustes, Ver en la PC).</p>'
      '${error == null ? '' : '<p class="error">${htmlEscape(error)}</p>'}'
      '<form method="post" action="/entrar">'
      '<input name="codigo" inputmode="numeric" autocomplete="off" '
      'maxlength="7" autofocus aria-label="Código">'
      '<button type="submit">Entrar</button></form></div>',
);

String _money(int cents, {bool signed = false}) =>
    htmlEscape(formatMoney(cents, signed: signed));

/// El panel: lo de $, Tienes y Debes, el mes con sus categorías y
/// movimientos, el año mes por mes y las descargas.
String pcDashboardHtml(PcDashboard d) {
  final m = d.month;
  final prev = DateTime.utc(m.year, m.month - 1);
  final next = DateTime.utc(m.year, m.month + 1);
  final monthName = formatMonthYear(m.year, m.month);
  final b = StringBuffer()
    ..write('<header><h1>Cuentas Claras</h1>')
    ..write(
      '<span class="muted">Desde tu teléfono · ${htmlEscape(formatDateMedium(d.now))}, '
      '${d.now.hour}:${d.now.minute.toString().padLeft(2, '0')} · '
      '<a href="/salir">Salir</a></span></header>',
    )
    ..write('<div class="grid">')
    ..write(
      '<div class="card"><div class="muted">Hasta tu próximo cobro</div>'
      '<div class="big">${htmlEscape(d.freeTitle)}</div>'
      '<div class="muted">${htmlEscape(d.freeLine)}</div></div>',
    );
  if (d.hasAccounts || d.owe != 0 || d.lent != 0) {
    b.write(
      '<div class="card"><div class="muted">Neto (tienes menos debes)</div>'
      '<div class="big">${_money(d.have - d.owe)}</div>'
      '<div class="row"><span>Tienes</span><span>${_money(d.have)}</span></div>'
      '<div class="row"><span>Debes</span><span>${_money(d.owe)}</span></div>'
      '${d.lent == 0 ? '' : '<div class="row"><span>Te deben (aparte)</span>'
                '<span>${_money(d.lent)}</span></div>'}'
      '</div>',
    );
  }
  final y = m.year;
  b
    ..write(
      '<div class="card"><h2>Descargar</h2>'
      '<a class="btn" href="/descargar?que=excel&amp;anio=$y">Excel de $y</a>'
      '<a class="btn" href="/descargar?que=excel&amp;anio=todo">Excel con todo</a>'
      '<a class="btn" href="/descargar?que=csv&amp;anio=$y">CSV de $y</a>'
      '<a class="btn" href="/descargar?que=respaldo">Respaldo (.json)</a>'
      '<p class="muted">El respaldo sirve para restaurar todo en la app.</p>'
      '</div></div>',
    )
    ..write(
      '<div class="nav"><a href="/?mes=${_ym(prev)}">&lsaquo; Anterior</a>'
      '<h2 style="margin:0">${htmlEscape(monthName)}</h2>'
      '<a href="/?mes=${_ym(next)}">Siguiente &rsaquo;</a></div>',
    )
    ..write('<div class="grid">')
    ..write(
      '<div class="card"><h2>El mes</h2>'
      '<div class="row"><span>Entró</span><span class="in">${_money(d.income)}</span></div>'
      '<div class="row"><span>Gastaste</span><span class="out">${_money(d.expense)}</span></div>'
      '<div class="row"><span>Ingresos menos gastos</span><span>${_money(d.income - d.expense)}</span></div>'
      '<div class="row"><span>Apartaste (neto)</span><span>${_money(d.netSaved)}</span></div>'
      '</div>',
    )
    ..write('<div class="card"><h2>Por categoría</h2>');
  if (d.categories.isEmpty) {
    b.write('<p class="muted">Sin gastos en este mes.</p>');
  }
  for (final c in d.categories) {
    final budget = c.budget;
    final ratio = budget == null || budget <= 0
        ? null
        : c.budgetedSpent / budget;
    b.write(
      '<div class="row" style="display:block"><div style="display:flex;'
      'justify-content:space-between;gap:12px"><span>${htmlEscape(c.name)}</span>'
      '<span>${_money(c.spent)}'
      '${budget == null
          ? ''
          : c.budgetedSpent == c.spent
          ? ' <span class="muted">de ${_money(budget)}</span>'
          : ' <span class="muted">(${_money(c.budgetedSpent)} de ${_money(budget)} con presupuesto)</span>'}'
      '</span></div>',
    );
    if (ratio != null) {
      final pct = (ratio * 100).clamp(0, 100).round();
      b.write(
        '<div class="bar"><span${ratio > 1 ? ' class="over"' : ''} '
        'style="width:$pct%"></span></div>',
      );
    }
    b.write('</div>');
  }
  b
    ..write('</div></div>')
    ..write('<div class="card" style="margin-bottom:16px"><h2>Movimientos de ')
    ..write(htmlEscape(monthName))
    ..write('</h2>');
  if (d.movements.isEmpty) {
    b.write('<p class="muted">No hay movimientos en este mes.</p>');
  } else {
    b.write(
      '<table><tr><th>Fecha</th><th>Concepto</th><th>Categoría</th>'
      '<th>Tipo</th><th class="n">Monto</th></tr>',
    );
    for (final t in d.movements) {
      final cls = t.signedCents >= 0 ? 'in' : 'out';
      b.write(
        '<tr><td>${htmlEscape(formatDateMedium(t.date))}</td>'
        '<td>${htmlEscape(t.concept)}'
        '${t.foreign == null ? '' : ' <span class="muted">(${htmlEscape(t.foreign!)})</span>'}'
        '</td><td>${htmlEscape(t.category)}</td><td>${htmlEscape(t.kind)}</td>'
        '<td class="n $cls">${_money(t.signedCents, signed: true)}</td></tr>',
      );
    }
    b.write('</table>');
  }
  b
    ..write('</div>')
    ..write('<div class="card"><h2>$y mes por mes</h2>')
    ..write(
      '<table><tr><th>Mes</th><th class="n">Ingresos</th>'
      '<th class="n">Gastos</th><th class="n">Ingresos menos gastos</th></tr>',
    );
  var income = 0;
  var expense = 0;
  for (final r in d.yearRows) {
    income += r.income;
    expense += r.expense;
    b.write(
      '<tr><td>${htmlEscape(r.label)}</td>'
      '<td class="n in">${_money(r.income)}</td>'
      '<td class="n out">${_money(r.expense)}</td>'
      '<td class="n">${_money(r.income - r.expense)}</td></tr>',
    );
  }
  b
    ..write(
      '<tr><th>Total</th><th class="n">${_money(income)}</th>'
      '<th class="n">${_money(expense)}</th>'
      '<th class="n">${_money(income - expense)}</th></tr></table></div>',
    )
    ..write(
      '<p class="muted">Solo se puede ver mientras la pantalla "Ver en la '
      'PC" esté abierta en tu teléfono. Para ver lo más nuevo, recarga la '
      'página.</p>',
    );
  return _page('Cuentas Claras · $monthName', b.toString());
}

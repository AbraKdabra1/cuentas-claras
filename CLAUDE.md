# Cuentas Claras — app personal de finanzas (Flutter · Android/Huawei)

Este archivo es la fuente de verdad del proyecto. Léelo completo antes de escribir código y
respeta las decisiones de la sección 3 salvo que Abraham pida otra cosa.

## 1. Contexto

- **Dueño y único usuario:** Abraham. No se publica en tiendas; se instala por APK.
- **Teléfono:** Huawei **sin servicios de Google (GMS)**. Prohibido todo lo que dependa de GMS:
  Firebase, Google Play Services, Play Integrity, Google Sign-In, `google_fonts` (descarga
  fuentes en tiempo de ejecución), notificaciones push de FCM.
- **PC:** Windows 11 con Flutter, Android Studio y VS Code ya instalados. Comandos en PowerShell.
- **Idioma:** toda la interfaz y las respuestas en **español de México**.
- **Origen del pedido:** quería una plantilla para registrar ingresos y gastos **fijos, variables y
  de una sola exhibición**, más sencilla de llenar, dinámica, con gráficas, que "funcione sola"
  todo el año y sirva por muchos años. Luego pidió que fuera una app nativa en su teléfono.
- Nombre "Cuentas Claras" es **provisional**; centralízalo en una constante para cambiarlo fácil.

### Entorno de esta PC (configurado y verificado el 18-oct-2026)

- Windows 11, usuario `caop8`. El proyecto vive en el disco **D: (externo, "CAOP")**, que también
  se usa en otra PC con usuario `caop`: no guardes rutas absolutas de C: en archivos versionados
  (`android/local.properties` ya está en el `.gitignore` que genera Flutter; respétalo).
- Flutter 3.47.7 stable (Dart 3.13.5) en `C:\Users\caop8\develop\flutter`, en el PATH de usuario.
  Telemetría de Flutter y Dart desactivada.
- JDK: Temurin 21 en `C:\Users\caop8\develop\jdk-21`, fijado con `flutter config --jdk-dir`.
  **No uses el JBR de Android Studio** (es Java 25 y choca con Gradle).
- Android SDK en `C:\Users\caop8\AppData\Local\Android\Sdk` (`ANDROID_HOME` de usuario):
  platform-tools, `platforms/android-36`, `build-tools/37.0.0`, `ndk/28.2.13676358`. Licencias aceptadas.
  El `sdkmanager` de 2026 es un envoltorio del nuevo `android sdk` y nombra los paquetes con `/`
  (`platforms/android-36`), no con `;`.
- `adb` en el PATH (platform-tools). Git 2.55 en el PATH.
- `flutter doctor` marca Chrome y Visual Studio: son para web y escritorio Windows; ignóralos.
- La carpeta `_setup/` solo tiene los scripts que dejaron listo este entorno. No es parte de la app:
  agrégala al `.gitignore` y no la toques.

## 2. Qué debe hacer (alcance v1)

1. **Registrar en segundos** un gasto o ingreso: monto, categoría, tipo (Fijo / Variable / Único),
   fecha (hoy por defecto) y concepto opcional.
2. **Fijos que se registran solos:** sueldo, renta, teléfono, suscripciones, etc. Se capturan una vez
   con su frecuencia y la app crea el movimiento cada vez que vence, aunque la app no se abra ese día.
3. **Resumen del mes:** cuánto entró, cuánto salió, cuánto queda, % de ahorro, gasto por tipo,
   presupuesto por categoría, próximos pagos fijos y últimos movimientos.
4. **Análisis del año** con gráficas: ingresos vs gastos por mes, tipo de gasto por mes, gasto por
   categoría y ahorro acumulado. Selector de año: sirve para cualquier año, sin "reiniciar" nada.
5. **Categorías editables** con ícono, color y presupuesto mensual opcional.
6. **Respaldo y exportación:** respaldo completo en JSON (guardar y restaurar) y exportación CSV
   que abre en Excel. Recordatorio de respaldo, porque los datos viven solo en el teléfono.
7. **Deudas** (pedido el 19-oct-2026, fase 3b): préstamos, meses sin intereses, tarjetas de
   crédito y deudas con personas. Cada una con su saldo, los pagos que lo descuentan y el
   **restante por cubrir**. Reglas en §5b.
8. **Apartados de ahorro** (pedido el 19-oct-2026 al probar la app, fase 8): el ahorro voluntario
   que aparta cada quincena se registra como un fijo y baja lo disponible para gastar **sin contar
   como gasto**; también se puede retirar de lo apartado. Reglas en §5c.
9. **Vista por quincena** (pedido el 19-oct-2026, fase 9): Abraham aparta de cada quincena su parte
   de los pagos fijos (Canva $150 al mes, $75 cada quincena) para no sentir el pago de golpe. La
   app dice cuánto necesita apartar cada quincena, deja palomear lo que ya apartó y muestra cuánto
   lleva para cada pago. Reglas en §5d.
10. **Gasto diario, avisos y respaldo automático** (pedido el 20-oct-2026, fase 10): "Hoy puedes
    gastar $X" según la quincena; avisos el día de quincena y un día antes de cada cobro; respaldo
    automático semanal en Descargas. Reglas en §5e.

Fuera de v1 (ideas para después, no las hagas sin que las pida): bloqueo con PIN/huella,
recordatorio diario para registrar gastos, widget de pantalla de inicio, exportar .xlsx real,
sincronizar con la PC, varias monedas, saldos de cuentas de débito/efectivo (las tarjetas de
crédito sí se siguen, como deudas).

## 3. Decisiones tomadas

| Tema | Decisión | Por qué |
|---|---|---|
| Almacenamiento | SQLite local con `sqflite` | Datos privados, sin internet, robusto para años de registros |
| Montos | Enteros en **centavos** (`int`) | Evita errores de redondeo con `double` |
| Fechas | Texto `yyyy-MM-dd` (solo fecha, hora local) | Comparaciones simples, sin zonas horarias |
| Estado | `ChangeNotifier` + `InheritedNotifier` (sin paquetes de estado) | Pocas dependencias |
| Gráficas | `fl_chart` 1.x | Puro Dart, táctil |
| Archivos | `file_picker` 13: `FilePicker.saveFile(fileName, bytes, mimeType)` y `FilePicker.pickFile()` + `readAsBytes()` (ya no hay `withData`), detrás de `FileGateway` para poder probarlo | Usa el selector de Android (SAF), funciona sin GMS; no hace falta `share_plus` ni permisos de almacenamiento |
| Idioma | `flutter_localizations` con `Locale('es','MX')` para el selector de fecha | — |
| Formato | Moneda y meses formateados **a mano** en `lib/core` (no depender de `intl` ni de datos de locale) | Determinista y fácil de probar |
| Íconos de categoría | Mapa fijo `String → Icons.*_rounded` | `IconData` dinámico rompe el tree-shaking del build release |
| applicationId | `mx.abrakdabra.cuentas_claras` | **No cambiarlo nunca** después de instalar |
| Firma | Keystore propio y fijo (ver §9) | Si cambia la firma, actualizar exige desinstalar = **se pierden los datos** |
| Tema | Material 3, semilla `#0F766E` (verde azulado), claro/oscuro según el sistema | — |

Dependencias: `sqflite`, `path`, `fl_chart`, `file_picker`, `flutter_localizations`,
`flutter_local_notifications` (avisos locales con alarmas de Android, sin GMS; pide
desugaring en Gradle) y `timezone` (lo exige su API para programar).
Dev: `flutter_test`, `flutter_lints`, `sqflite_common_ffi` (pruebas de BD en la PC),
`flutter_launcher_icons`. Verifica en pub.dev las versiones actuales compatibles con el Flutter
instalado antes de fijarlas, y no agregues otras sin justificarlo.

Evita APIs deprecadas del Flutter actual: `withOpacity` → `withValues(alpha:)`,
`Color.value` → `toARGB32()`, `DropdownButtonFormField(value:)`, `RadioListTile(groupValue:)`,
`WillPopScope`. No pongas `GridView` dentro de `AlertDialog` (error de intrinsics); usa `Wrap`.
En textos de la UI no uses "→" (Roboto no la trae y sale un cuadro); escribe la frase completa.

## 4. Modelo de datos

```sql
CREATE TABLE categories(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  kind TEXT NOT NULL,              -- 'expense' | 'income'
  icon TEXT NOT NULL,              -- clave del mapa de íconos
  color INTEGER NOT NULL,          -- ARGB
  budget_cents INTEGER,            -- presupuesto MENSUAL, solo gastos, opcional
  sort INTEGER NOT NULL DEFAULT 0,
  archived INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE recurring(            -- "Fijos"
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  kind TEXT NOT NULL,
  category_id INTEGER NOT NULL,
  amount_cents INTEGER NOT NULL,
  frequency TEXT NOT NULL,         -- weekly|biweekly|monthly|bimonthly|quarterly|semiannual|annual
  day INTEGER NOT NULL,            -- día de cobro (sale de start_date)
  start_date TEXT NOT NULL,        -- primer pago
  end_date TEXT,                   -- opcional, inclusivo
  active INTEGER NOT NULL DEFAULT 1,
  generated_until TEXT,            -- último día ya procesado
  note TEXT
);
CREATE TABLE txns(                 -- movimientos
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  date TEXT NOT NULL,
  kind TEXT NOT NULL,              -- 'expense' | 'income'
  nature TEXT NOT NULL,            -- 'fixed' | 'variable' | 'one_time'
  category_id INTEGER NOT NULL,
  amount_cents INTEGER NOT NULL,   -- siempre positivo; el signo lo da kind
  note TEXT,
  recurring_id INTEGER,            -- si lo generó un fijo
  created_at TEXT NOT NULL
);
CREATE INDEX idx_txns_date ON txns(date);
CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT);  -- savings_goal, last_backup
```

Usa `onUpgrade` con versiones numeradas desde la v1 para que futuras migraciones no borren datos.

### Categorías iniciales (se siembran en `onCreate`)

Gastos: Vivienda, Servicios (luz, agua, gas, internet), Súper y despensa, Comida fuera, Transporte,
Vehículo (moto/auto), Salud, Escuela, Suscripciones, Ropa y cuidado personal, Entretenimiento,
Mascotas, Regalos, Deudas y tarjetas, Otros.

Ingresos: Sueldo, Honorarios / freelance, Bonos y aguinaldo, Ventas, Rendimientos,
Regalos recibidos, Reembolsos, Otros ingresos.

Sin presupuestos precargados. **No** incluyas "Ahorro" como categoría de gasto: lo que no se gasta
es el ahorro y así el % de ahorro sale correcto. El ahorro apartado usa categorías de tipo
`'saving'` (la migración v3 crea "Ahorro"; ver §5c).

## 5. Reglas de los fijos (recurrencia)

Implementa la lógica como **funciones puras** en `lib/core/recurrence.dart`, con pruebas.

`occurrencesBetween(frequency, day, start, end?, from, to)` devuelve las fechas de pago dentro de
`[max(from, start), min(to, end)]`, ambos extremos inclusivos:

- **Semanal:** `start`, `start + 7`, `start + 14`… (calcula días con `DateTime.utc` para no
  depender de horario de verano).
- **Quincenal:** dos pagos por mes. `a = day > 15 ? day - 15 : day`; si `a >= 15` los días son
  15 y el último día del mes; si no, `a` y `a + 15` (topado al último día). Así "día 15" produce
  15 y 30/31 (28/29 en febrero).
- **Mensual, bimestral (2), trimestral (3), semestral (6), anual (12):** cada *n* meses desde el
  mes de `start`, en `day`, topado al último día del mes (día 31 → 30 de abril, 28/29 de febrero).
- Equivalente mensual para totales: semanal ×52/12, quincenal ×2, mensual ×1, bimestral ÷2,
  trimestral ÷3, semestral ÷6, anual ÷12.

**Generación** (`generateDue(today)` en el repositorio, dentro de una transacción):
- Para cada fijo activo, crea un movimiento `nature='fixed'`, `recurring_id`, `note = nombre del
  fijo` por cada fecha en `(generated_until, today]` (o desde `start_date` si nunca se generó).
  Después pone `generated_until = today`. Correr dos veces el mismo día no duplica nada.
- Se ejecuta al abrir la app, al volver a primer plano (`AppLifecycleState.resumed`) y al guardar
  un fijo. Si la app no se abrió en semanas, al abrirla se ponen al día todos los pagos.
- Si el primer pago es una fecha pasada, se registran los pagos desde entonces (dilo en la UI).
- Editar un fijo afecta solo pagos futuros; los movimientos ya creados no cambian.
- Pausar = `active = 0`. Al reactivar, `generated_until = ayer` para no cobrar el periodo pausado.
- Borrar un fijo conserva sus movimientos (pone `recurring_id = NULL`), salvo que pida borrarlos.
- Un movimiento generado se puede editar individualmente (p. ej. el recibo de luz cambió).

**Pagos por venir** (no se guardan, se calculan): próximos 30 días para la lista del resumen, y
lo que falta del mes visible para la proyección "quedarían $X". Para meses futuros, la proyección
es el mes completo.

## 5b. Deudas (fase 3b; aprobado por Abraham el 19-oct-2026)

Esquema **v2** con migración en `onUpgrade` (nunca recrear tablas):

```sql
CREATE TABLE debts(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,                -- "Moto", "Tarjeta BBVA", "Tío Juan"
  type TEXT NOT NULL,                -- 'loan' | 'msi' | 'card' | 'person'
  opening_cents INTEGER NOT NULL,    -- saldo al empezar a seguirla (con intereses si aplica)
  opening_date TEXT NOT NULL,
  installments INTEGER,              -- préstamo/MSI: número de pagos, opcional
  limit_cents INTEGER,               -- tarjeta: límite de crédito, opcional
  closed INTEGER NOT NULL DEFAULT 0, -- liquidada y archivada
  note TEXT
);
CREATE TABLE debt_moves(             -- cambios de saldo que NO son gasto ni ingreso
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  debt_id INTEGER NOT NULL,
  date TEXT NOT NULL,
  kind TEXT NOT NULL,                -- 'payment' (pago sin gasto) | 'charge' (me prestó más) | 'adjust'
  amount_cents INTEGER NOT NULL,     -- positivo sube la deuda, negativo la baja
  note TEXT,
  created_at TEXT NOT NULL
);
ALTER TABLE txns ADD COLUMN debt_id INTEGER;
ALTER TABLE recurring ADD COLUMN debt_id INTEGER;   -- sus movimientos generados heredan debt_id
```

- **Saldo** = `opening_cents` + Σ `debt_moves` + efecto de los gastos ligados, contando solo lo
  fechado **desde `opening_date`** (el saldo inicial ya incluye lo anterior; así un fijo con
  primer pago pasado no descuenta dos veces). Restante por cubrir = saldo.
- **Préstamo, MSI y persona:** un gasto ligado es un **abono**: baja el saldo y cuenta como gasto
  (la compra original no se registró como gasto, así no se cuenta dos veces).
- **Registrar pago** en préstamo, MSI y persona tiene el interruptor "Contarlo como gasto"
  (encendido por defecto): encendido crea un gasto ligado (categoría Deudas y tarjetas); apagado
  crea un `debt_move` 'payment' que solo baja el saldo (sirve si lo que se compró con un préstamo
  de una persona ya se registró como gasto). En tarjetas no hay interruptor: el pago siempre es un
  `debt_move`, porque un gasto ligado a una tarjeta es una compra y subiría el saldo.
- **Tarjeta:** un gasto ligado es una **compra con la tarjeta**: sube el saldo y cuenta como gasto en
  su categoría. El **pago de la tarjeta** es un `debt_move` negativo: baja el saldo y **no** cuenta
  como gasto (las compras ya se contaron). "Actualizar saldo" con el estado de cuenta crea un
  `debt_move` de ajuste.
- **Persona:** "me prestó más" es un `debt_move` positivo.
- **MSI y préstamo:** al crearlos se ofrece crear su fijo ligado (monto, frecuencia, próximo pago,
  número de pagos; en MSI el pago se calcula como saldo ÷ meses redondeado hacia arriba), con
  fecha de fin en el último pago; los pagos que genera bajan el saldo solos. Se muestra "faltan
  N pagos · termina en mayo 2027" (N = saldo ÷ pago, redondeado hacia arriba).
- Saldo ≤ 0 → se ofrece marcarla liquidada (`closed = 1`, pausa su fijo ligado); no se borra su
  historial. Borrar una deuda borra sus `debt_moves` y desliga (no borra) sus gastos y fijos.
- El respaldo JSON y el CSV incluyen deudas y `debt_moves`.

## 5c. Apartados de ahorro (fase 8)

- `txns.kind` admite además `'saving'` (**apartado**) y `'withdrawal'` (**retiro de ahorro**);
  `categories.kind` admite `'saving'` (los retiros usan las mismas categorías). Esquema **v3**: solo
  agrega la categoría "Ahorro" (`'saving'`, ícono `savings`) si no hay ninguna de ese tipo; también
  se asegura al restaurar un respaldo viejo.
- Apartados y retiros **no** son gasto ni ingreso: no cambian ingresos, gastos, el ahorro del mes
  (ingresos − gastos) ni el % de ahorro; tampoco la dona de categorías.
- **Disponible para gastar** = ingresos − gastos − (apartados − retiros) del mes. El efecto de un
  movimiento en lo disponible (`signedCents`): ingreso +, gasto −, apartado −, retiro +.
- **Saldo apartado** = Σ apartados − Σ retiros de siempre (total y por categoría de ahorro).
- Un fijo puede ser de tipo apartado (p. ej. quincenal): genera apartados solos. No hay fijos de
  retiro. Los apartados no se ligan a deudas.
- Fijos: "Para variables" = ingresos fijos − gastos fijos − apartados fijos. La proyección de
  Inicio también resta los apartados fijos pendientes.
- CSV: tipo "Apartado"/"Retiro de ahorro", sin "Monto con signo" (no alteran ingresos − gastos).

## 5d. Vista por quincena (fase 9; Abraham eligió "Quincena con palomitas")

- **Quincenas:** empiezan el día de pago y terminan el día antes del siguiente. Los días de pago
  son los del ingreso fijo quincenal activo de mayor monto (sus dos días, como en
  `biweeklyDaysInMonth`); si no hay, 15 y último. Con 15 y último: 15–30 oct y 31 oct–14 nov
  (en febrero, 15–27 y 28 feb–14 mar). Funciones puras en `lib/core/quincena.dart`.
- Cada quincena se identifica como `yyyy-MM-1` o `yyyy-MM-2` (1.ª o 2.ª del mes en que empieza),
  para que cambiar el día de pago no pierda lo palomeado.
- **Parte por quincena** de cada gasto fijo y apartado fijo activo, redondeada hacia arriba al
  centavo: semanal ×13/6, quincenal ×1, mensual ÷2, bimestral ÷4, trimestral ÷6, semestral ÷12,
  anual ÷24. Los ingresos fijos no tienen parte. Un fijo entra en la quincena si su próximo pago
  (desde el inicio de la quincena) cae dentro de un ciclo: 7 días después del fin de la quincena
  (semanal), 16 (quincenal) o *n* meses después del inicio (mensual o mayor). Así uno que empieza
  en diciembre aparece en las dos quincenas antes de su primer pago, no antes.
- **Palomear** guarda la parte de ese momento en `set_asides` (esquema **v4**). Es solo un
  registro: **no** crea movimientos ni cambia Disponible, gastos ni % de ahorro. Despalomear lo
  borra. **Mantener presionado** un fijo pide el monto que de verdad apartó (sugiere el de "para
  llegar" si lo hay), para poder ponerse al corriente. Borrar un fijo borra sus marcas; pausado no
  se muestra pero se conservan.
  ```sql
  CREATE TABLE set_asides(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    recurring_id INTEGER NOT NULL,
    quincena TEXT NOT NULL,          -- 'yyyy-MM-1' | 'yyyy-MM-2'
    amount_cents INTEGER NOT NULL,
    created_at TEXT NOT NULL,
    UNIQUE(recurring_id, quincena)
  );
  ```
- **Lo que llevas para el pago** (solo mensual o mayor): el pago es el primero desde el inicio de
  la quincena vista; "llevas" suma las marcas del fijo en quincenas que empiezan después del pago
  anterior y a más tardar el día del pago. Si con la parte normal no alcanza, sugiere "para llegar:
  $X por quincena" (lo que falta ÷ quincenas que quedan hasta el pago; la vista cuenta si no está
  palomeada).
- **Resumen:** para fijos = Σ partes; apartado = Σ marcas; entra = ingresos registrados en la
  quincena + ingresos fijos por registrar en ella; para variables = entra − para fijos; gastado
  fuera de los fijos = gastos de la quincena que no generó un fijo; te quedan = para variables −
  gastado fuera de los fijos.
- En Inicio (mes actual, si hay partes): tarjeta "Quincena: apartaste $X de $Y" que abre la vista.
- El respaldo JSON incluye `set_asides`.

## 5e. Gasto diario, avisos y respaldo automático (fase 10)

- **Hoy puedes gastar** (solo en la quincena actual y si entra algo en ella): por día =
  (para variables − gastado fuera de los fijos *antes de hoy*) ÷ días que faltan de la quincena
  contando hoy, redondeado hacia abajo a pesos. Hoy te quedan = por día − gastado hoy fuera de los
  fijos. Si lo de variables ya se acabó: "Ya no queda para variables en esta quincena". Se ve en la
  tarjeta de la quincena de Inicio y en Fijos > Quincena. Función pura `dailyAllowance`.
- **Avisos** (notificaciones locales; alarmas *inexactas*, sin permiso de alarmas exactas):
  - Día de quincena a las 9:00: "Llegó tu quincena" con cuánto apartar para fijos (y cuánto
    queda para variables). Solo si la quincena tiene partes.
  - Un día antes de cada cobro de gasto fijo (no semanales) a las 19:00: "Mañana se cobra Canva:
    $150" con lo que llevas o lo que falta. Los del mismo día van en un solo aviso.
  - Se programan los de los próximos 35 días (función pura `buildReminders`) al abrir la app y
    después de cada cambio, solo si cambió algo; el texto se calcula al programar. Tocar un aviso
    abre Fijos > Quincena en la quincena actual.
  - Dos interruptores en Ajustes, encendidos por defecto. El permiso de notificaciones (Android
    13+) se pide una sola vez al abrir. En Huawei hay que permitir el inicio automático de la app
    para que lleguen (se explica en Ajustes).
- **Respaldo automático:** al abrir o volver a la app, si hay movimientos y pasaron 7 días o más
  desde el último automático, guarda `cuentas-claras-auto-yyyy-MM-dd.json` (mismo formato que el
  manual) en **Descargas/Cuentas Claras** con MediaStore (canal propio en `MainActivity.kt`,
  Android 10+, sin permisos) y conserva los 8 más recientes que creó la app. Sobrevive a
  desinstalar la app. No apaga el aviso de respaldo de 30 días, porque sigue en el teléfono: ese
  aviso pide copiarlo fuera. Interruptor en Ajustes (encendido) con "Último automático: hace N días".
- Ajustes en `settings`: `reminders_quincena`, `reminders_payments`, `auto_backup` (`'0'`/`'1'`,
  encendidos si faltan), `last_auto_backup`, `notif_permission_asked`. Las partes de Android
  (avisos y archivos) van detrás de `ReminderScheduler` y `AutoBackupGateway` para probarlas con
  dobles.

## 6. Pantallas

Barra inferior (`NavigationBar`, `IndexedStack`): **Inicio · Movimientos · Fijos · Análisis · Ajustes**.

**Captura (hoja inferior, desde el botón + de Inicio y Movimientos)**
- Gasto / Ingreso (`SegmentedButton`); monto grande con teclado numérico y foco automático.
- Tipo: Variable (por defecto) / Único / Fijo, con una línea de ayuda que cambia según el tipo.
- Si elige Fijo en un movimiento nuevo: interruptor "Repetir automáticamente" (encendido) y
  frecuencia. Al guardar crea el fijo (empieza en la fecha elegida) y su primer movimiento.
- Categorías como chips con ícono; fecha (Hoy por defecto, selector en español); concepto opcional.
- Al editar: botón Eliminar. Aceptar "1234.5", "1,234.50" o "12,5" como montos válidos.

**Inicio (mes seleccionado, ‹ octubre 2026 ›, tocar el mes abre un selector de mes/año)**
- Tarjeta principal: Disponible (ingresos − gastos), ingresos, gastos, barra de "has gastado el X %
  de lo que entró", % de ahorro contra la meta (20 % por defecto, editable).
- En el mes actual: "Faltan fijos por $X → quedarían $Y".
- Gasto por tipo: barra apilada Fijo/Variable/Único con montos.
- Por categoría: gastado vs presupuesto con barra verde/ámbar/roja; tocar abre Movimientos filtrado.
- Próximos pagos fijos (30 días). Últimos 5 movimientos con "Ver todos".
- Aviso de respaldo si hay ≥15 movimientos y no se respalda hace 30 días o nunca.

**Movimientos:** mes seleccionado, filtro Todo/Gastos/Ingresos, filtro por categoría y búsqueda
(sin distinguir acentos). Lista agrupada por día con total del día ("Hoy", "Ayer", "Sáb 17 oct").
Tocar edita; deslizar borra con "Deshacer" (quita el elemento de la lista en memoria *antes* de
borrar en BD, o `Dismissible` lanza error).

**Fijos:** totales mensuales equivalentes (ingresos fijos, gastos fijos, lo que queda para
variables). Lista de ingresos fijos y gastos fijos con frecuencia ("Quincenal · días 15 y último",
"Anual · 5 de marzo"), próximo pago y monto; pausados atenuados. Editor con nombre, tipo, monto,
categoría, frecuencia, primer pago, fecha de fin opcional, pausar y eliminar.

**Quincena (fase 9):** pestaña interna de Fijos (Fijos | Quincena | Deudas). ‹ Quincena del 15 oct ›,
resumen (para fijos, apartado, entra, para variables, gastado fuera de los fijos) y lista de gastos
y apartados fijos con su parte, palomita y lo que lleva para su pago. Reglas en §5d.

**Deudas (fase 3b):** sección dentro de la pestaña Fijos (pestañas internas Fijos | Quincena |
Deudas; la barra inferior se queda en 5). Arriba el total adeudado; por deuda: nombre, tipo, restante por
cubrir, barra de avance, y según el tipo "faltan N pagos · termina en mayo 2027" o "usado 45 % del
límite". Detalle con su historial y acciones (abonar, pagar tarjeta, actualizar saldo, liquidar).
En la captura, un gasto se puede ligar a una deuda ("Abono a…" / "Con tarjeta…"). En Inicio, una
tarjeta "Deudas: te faltan $X".

**Análisis (año seleccionado):** tarjetas de ingresos, gastos, ahorro, % ahorro, gasto promedio
mensual (dividido entre meses con datos, no entre 12, porque empieza a usarla en octubre) y mes
más caro. Gráficas: barras agrupadas ingresos vs gastos por mes; barras apiladas por tipo; dona por
categoría (7 mayores + "Otras") con lista y %; línea de ahorro acumulado (hasta el mes actual si es
el año en curso). Tabla compacta mes por mes. Tooltips táctiles con montos completos.

**Ajustes:** Categorías (pestañas Gastos/Ingresos; crear, editar, borrar; si tiene movimientos se
**archiva** en lugar de borrar), meta de ahorro (deslizador 0–50 %), Guardar respaldo (.json),
Restaurar respaldo (confirmar: reemplaza todo), Exportar a Excel (.csv del año o de todo, UTF-8
con BOM para que Excel respete acentos), "Último respaldo: hace N días", versión y la nota "Tus
datos se guardan solo en este teléfono".

Diseño: limpio, números grandes y legibles, colores fijos por significado (ingreso verde, gasto
rojo, fijo azul, variable ámbar, único morado) en claro y oscuro. Pensado para una mano en un
teléfono de ~390 dp de ancho: nada debe desbordar.

## 7. Arquitectura sugerida

```
lib/
  main.dart                 abre BD, AppState.init(), runApp
  app.dart                  MaterialApp, tema, localización, AppScope (InheritedNotifier)
  core/      dates.dart  money.dart  recurrence.dart          (puro, sin Flutter)
  data/      models.dart database.dart seed.dart repository.dart backup.dart (CSV)
  state/     app_state.dart  stats.dart                        (stats puro)
  ui/        home_shell.dart  theme.dart
             screens/ summary, movements, recurring, analysis, settings, categories
             sheets/  txn_editor, recurring_editor, category_editor
             widgets/ period_switcher, category_avatar, txn_tile, charts, common
test/
```

`Repository.open({DatabaseFactory? factory, String? path})` para que las pruebas usen
`databaseFactoryFfi` con `inMemoryDatabasePath`. `AppState` recibe un reloj inyectable
(`DateTime Function() clock`) para probar fechas. Carga todos los movimientos en memoria (aun con
varios años son pocos miles) y recarga después de cada cambio.

## 8. Pruebas obligatorias

- `money`: formato (`$1,234,567.89`, negativos, cero) y lectura de montos con coma/punto.
- `recurrence`: día 31 en febrero y abril; quincenal día 15 y día 5; bimestral desde enero
  (ene, mar, may…); anual; semanal; fecha de fin; inicio a mitad de mes; rango vacío.
- `repository` (con ffi en memoria): fijo mensual desde 15-ene con hoy = 18-oct genera 10
  movimientos; volver a generar no duplica; avanzar a 16-nov agrega 1; pausar y reactivar no
  cobra lo pausado; respaldo JSON → restaurar en BD nueva conserva conteos y totales.
- `stats`: totales por mes y tipo, % de ahorro, suma por categoría, ahorro acumulado.
- Deudas: saldo por tipo; abono de préstamo baja el saldo y cuenta como gasto; compra con tarjeta
  lo sube y cuenta como gasto; pago de tarjeta lo baja y no cuenta; el fijo ligado de un MSI baja
  el saldo al generarse; migración v1→v2 conserva datos; el respaldo incluye deudas.
- Apartados: no cambian ingresos, gastos ni % de ahorro; bajan lo disponible; el retiro lo sube;
  saldo apartado; fijo quincenal de apartado se genera solo; filtro "Ahorro" incluye retiros;
  migración v2→v3 y respaldo viejo dejan una categoría de ahorro.
- Quincena: límites con 15 y último (también febrero y diciembre→enero) y con sueldo en días 4 y
  19; parte por frecuencia; qué fijos entran; "llevas" de un mensual y de un anual con "para
  llegar"; palomear y despalomear; borrar el fijo borra sus marcas; migración v3→v4; el respaldo
  incluye las marcas.
- Fase 10: monto diario (con y sin gasto hoy, pasado, sin ingresos); avisos de quincena y de
  pagos (texto, hora, agrupados, sin semanales, interruptores, solo reprograma si cambió);
  respaldo automático (cada 7 días, apagado, sin movimientos, fallo del canal).
- Widget: la app arranca con BD en memoria en pantalla de teléfono
  (`tester.view.physicalSize = Size(1080, 2340)`, `devicePixelRatio = 2.75`), recorre las 5
  pestañas y abre la hoja de captura **sin errores de desbordamiento**. Con BD usa `tester.runAsync`.

Puerta de cada fase: `flutter analyze` sin errores ni warnings y `flutter test` en verde.

## 9. Firma, versión e instalación

1. Crear una sola vez el keystore **fuera del repo** con
   `powershell -ExecutionPolicy Bypass -File tool\crear_llave.ps1` (lo corre Abraham: pide la
   contraseña oculta, usa `keytool` de `develop\jdk-21`, crea `%USERPROFILE%\keys\cuentas_claras.jks`
   y `android/key.properties`, y se niega a reemplazar una llave existente). En otra PC: copiar el
   `.jks` y crear `key.properties` desde `android/key.properties.example`.
   `build.gradle.kts` **no compila el release** si falta `key.properties` (nunca firma con la llave
   de depuración).
2. `android/key.properties` (en `.gitignore`) con la ruta y contraseñas; `build.gradle.kts` firma
   el release con esa llave. Llave creada el 19-oct-2026 (`CN=Cuentas Claras, O=Personal, C=MX`,
   alias `cuentas`); huella SHA-256 del certificado:
   `2b831b0973b976216cc5b23ef4c4f10a8834d68dc2c50c53d561ab17a057a0a6`. Todo APK release debe
   mostrarla en `apksigner verify --print-certs`. Recuérdale a Abraham **guardar copia del .jks y su contraseña**:
   si se pierde, la siguiente actualización obliga a desinstalar.
3. Subir `versionCode` en cada entrega (`version: 1.0.0+N` en `pubspec.yaml`) y `kAppVersion` en
   `lib/core/app_info.dart`.
4. **Compilar en GitHub (forma normal, decidido el 19-oct-2026):** repo privado `cuentas-claras` en la
   cuenta de Abraham. `.github/workflows/apk.yml` corre al subir una etiqueta `vX.Y.Z` (debe coincidir
   con `pubspec.yaml`): analiza, prueba, firma con la llave de los Secrets
   (`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, subidos con
   `tool\subir_llave_github.ps1`) y publica `CuentasClaras-X.Y.Z.apk` en Releases. Entregar =
   commit con la versión nueva, `git tag vX.Y.Z` y `git push origin main vX.Y.Z`.
   Compilar en la PC también sirve: `flutter build apk --release` → renombrar
   `build/app/outputs/flutter-apk/app-release.apk` a `CuentasClaras-<versión>.apk`.
5. Instalar: descargar el APK del Release desde el navegador del teléfono (repo privado: iniciar
   sesión en GitHub) y abrirlo; o, por USB con depuración activada, `adb install -r <apk>` (el `-r`
   conserva datos). En Huawei puede hacer falta permitir "instalar apps desconocidas" o desactivar
   el Modo Puro temporalmente.
6. Ícono: moneda blanca con palomita sobre `#0F766E` (clásico, adaptable y monocromo). Los PNG
   se generan con `flutter test tool/generate_icon_test.dart --update-goldens` y luego
   `dart run flutter_launcher_icons`. Nombre visible: "Cuentas Claras".

Antes de entregar un APK, prueba en el teléfono que actualizar sobre la versión anterior conserva
los datos.

## 10. Plan por fases

Trabaja una fase a la vez; al cerrar cada una, resume en 5 líneas qué quedó y qué sigue.

| Fase | Entregable | Listo cuando |
|---|---|---|
| 0 | `flutter create --org mx.abrakdabra --project-name cuentas_claras --platforms android .`, dependencias, lints, git | Compila y corre el esqueleto |
| 1 | `core/`, modelos, BD, siembra, repositorio, `generateDue` | Pruebas de §8 (money, recurrence, repository) en verde |
| 2 | Captura y Movimientos | Registrar, editar, borrar/deshacer, filtrar y buscar funcionan |
| 3 | Fijos | Crear/editar/pausar/borrar; se generan solos al abrir y al volver |
| 3b | Deudas (§5b): esquema v2 con migración, pantalla, abonos, compras y pagos de tarjeta, fijo ligado para MSI/préstamos | Saldos correctos por tipo; la migración v1→v2 conserva los datos; el respaldo incluye deudas |
| 4 | Inicio (incluye la tarjeta de deudas) | Resumen, presupuestos, próximos pagos, proyección del mes |
| 5 | Análisis | 4 gráficas + tarjetas + tabla, selector de año |
| 6 | Ajustes, categorías, respaldo/restauración, CSV, recordatorio de respaldo | Respaldo → borrar datos → restaurar deja todo igual |
| 7 | Ícono, firma fija, APK release, instalación en el Huawei | Instalado; una actualización conserva los datos |
| 8 | Apartados de ahorro (§5c): tipo de movimiento, fijos de apartado, Inicio, Fijos, Movimientos, categorías, CSV | Disponible para gastar y % de ahorro correctos con apartados y retiros; migración v2→v3 |
| 9 | Vista por quincena (§5d): quincenas, parte de cada fijo, palomitas, avance por pago, tarjeta en Inicio | Partes y avance correctos; palomear sobrevive a respaldo y restauración; migración v3→v4 |
| 10 | Gasto diario, avisos y respaldo automático (§5e) | Monto diario correcto; avisos con el texto y la hora correctos; respaldo semanal en Descargas; probado en el teléfono |

Después de la fase 7, pídele a Abraham que use la app una semana y anote lo que le estorbe antes
de agregar funciones nuevas.

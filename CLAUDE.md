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

### Entorno de la otra PC (usuario `caop`, revisado el 30-oct-2026)

- Flutter **3.47.7 (Dart 3.13.5)** en `C:\Users\caop\develop\flutter` (instalado el 30-oct-2026 con
  `git clone --branch 3.47.7`; telemetría apagada). **No está en el PATH**: llámalo con la ruta
  completa (`C:\Users\caop\develop\flutter\bin\flutter.bat`). El del PATH es un 3.44.5 viejo en
  `C:\Users\caop\Documents\Development\flutter` que no alcanza para `sdk: ^3.13.5`; no lo uses.
- Android SDK en `C:\Users\caop\AppData\Local\Android\sdk`; Java 21 del JBR de Android Studio (en
  esta PC sí es 21). Faltan licencias de Android: `flutter doctor --android-licenses` (las acepta Abraham).
- No está la llave: `android/key.properties` apunta a `C:/Users/caop8/keys/`. Aquí solo se compila
  el APK de prueba (`--profile`, firma de depuración); el release se compila en GitHub.
- Git rechaza la carpeta por "dubious ownership" (disco externo sin dueños): usa
  `git -c safe.directory=<ruta>` o agrégala una vez a `safe.directory` global.

## 2. Qué debe hacer (alcance v1)

1. **Registrar en segundos** un gasto o ingreso: monto, categoría, tipo (Fijo / Variable / Único),
   fecha (hoy por defecto) y concepto opcional.
2. **Fijos que se registran solos:** sueldo, renta, teléfono, suscripciones, etc. Se capturan una vez
   con su frecuencia y la app crea el movimiento cada vez que vence, aunque la app no se abra ese día.
   Desde la fase 11 el sueldo quincenal es de **cobro manual** ("Me pagaron", §5f).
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
11. **Periodos de cobro a cobro** (pedido el 30-oct-2026, fase 11): simplificar. Inicio dice cuánto
    queda **libre para gastar hasta el siguiente cobro**; el sueldo se registra con "Me pagaron" y
    abre un periodo nuevo. **Reemplaza** la vista por quincena (punto 9) y "Hoy puedes gastar"
    (punto 10). Reglas en §5f.
12. **Rediseño** (pedido el 30-oct-2026, fase 12): menos números, Inicio con barras y efecto de
    cristal, barra de 5 pestañas con deslizamiento, bandas plegables y, en Fijos, las palomitas de
    quincena de vuelta. Reglas en §5g.
13. **Tarjeta de crédito** (pedido el 31-oct-2026, fase 13): ciclos de corte y fecha límite, monto
    real del estado de cuenta, pagos que no son gasto, aviso al cobrar y recordatorios. Tarjeta de
    Abraham: BBVA Azul, corte día 12; el corte del 12-oct-2026 (límite 3-nov) ya está pagado ($0.00).
    Reglas en §5h.
14. **Actualizaciones dentro de la app** (pedido el 1-dic-2026, fase 14): Ajustes busca en GitHub
    si hay versión nueva, la descarga y abre el instalador de Android, que la instala encima
    como actualización (mismos datos). También revisa sola al abrir y avisa en Inicio. Reglas en §5i.
15. **Borrar datos** (pedido el 1-dic-2026, fase 14): en Ajustes, hasta abajo, borrar los
    movimientos de un mes o todos los datos, con confirmación fuerte y respaldo de seguridad
    antes. Reglas en §5j.
16. **Cristal tipo iOS en toda la app** (pedido en noviembre y confirmado el 1-dic-2026, fase 14):
    lo que en la fase 12 era solo de Inicio pasa a todas las pantallas, hojas y diálogos. Reglas
    en §5k.
17. **Fluidez y barras animadas** (pedido el 1-dic-2026 al probar la 1.4.0, fase 15): Inicio se
    sentía lento y trabado; quitarlo. Todas las barras de porcentaje se llenan con una animación.
    Reglas en §5l.
18. **Ajustes en un engrane y cambios de pantalla tipo iPhone** (pedido el 7-dic-2026, fase 16).
    Reglas en §5m. Es la primera fase del plan de §11 (fases 16 a 20).
19. **Subcategorías** (pedido el 7-dic-2026, fase 17): "Hogar › Despensa". La captura elige la
    categoría y luego la subcategoría (2 toques; las recientes, 1). Presupuesto por subcategoría.
    Reglas en §5n.
20. **Cuentas y pestaña Dinero** (pedido el 7-dic-2026, fase 18): débito, efectivo, cajas de
    ahorro e inversión que agrega Abraham, con su saldo; transferencias; rendimiento con su GAT;
    barra **$ · Movimientos · Dinero · Análisis** (Fijos dentro de Movimientos). Reglas en §5o.
21. **Tarjetas completas** (pedido el 7-dic-2026, fase 19): varias tarjetas (bancarias,
    Liverpool, Palacio) y créditos de tienda con abonos (Coppel); compras a meses dentro de cada
    tarjeta ("3 de 12") y compras a abonos en la tienda; compras por ciclo con su estado; pago
    mínimo, intereses y comisiones (gasto) y estimado de intereses con la tasa; "Pagado con" como
    lista desplegable en la captura. Reglas en §5p.
22. **Calculadora de AFORE** (pedido el 7-dic-2026, fase 20): saldo del estado de cuenta, sueldo,
    edad y aportaciones del IMSS (con las de la reforma de 2020 hasta 2030), proyección al retiro
    en pesos de hoy, pensión estimada y "¿y si aporto más?". Reglas en §5q.

23. **Recordatorio diario y bloqueo con huella** (pedido el 7-dic-2026, fase 21). Reglas en §5r.
24. **Exportar a Excel de verdad** (.xlsx con varias hojas; fase 22). Reglas en §5s.
25. **Gastos en otra moneda** con tipo de cambio (fase 23). Reglas en §5t.
26. **Widget de la pantalla de inicio** con lo que queda y "+ Gasto" (fase 24). Reglas en §5u.
27. **Ver y descargar desde la PC por Wi-Fi** (fase 25). Reglas en §5v.
28. **Interfaz más sencilla** (pedido el 22-dic-2026, fase 26): menos ruido visual y funciones más
    fáciles de encontrar y de entender, sin quitar ninguna. Reglas en §5w.

29. **Buscar en todo el historial y gastos frecuentes** (pedido el 27-dic-2026, fase 27). Reglas en
    §5x.
30. **Respaldo fuera del teléfono** (pedido el 27-dic-2026, fase 28): mandarlo a Huawei Drive, al
    correo o a donde sea con la hoja "Compartir". Reglas en §5y.
31. **Comparar con meses anteriores** (pedido el 27-dic-2026, fase 29): "Llevas $600 más que en
    noviembre a estas alturas" y en qué categorías. Reglas en §5z.
32. **Metas de ahorro con nombre y fecha** (pedido el 27-dic-2026, fase 30): "Viaje: llevas $8,000 de
    $20,000; aparta $2,000 por quincena para tenerlo el 31 dic". Reglas en §5aa.
33. **Plan para salir de deudas** (pedido el 28-dic-2026, fase 32): cuándo termina, cuál pagar
    primero y cuánto se ahorra si da un poco más cada quincena. Reglas en §5ab.
34. **La pestaña de Inicio solo muestra el símbolo $** (pedido el 28-dic-2026, fase 32), en lugar
    de la casa y sin texto. Reglas en §5ab.
35. **Registrar bien una compra a meses sin intereses** (pedido el 28-dic-2026, fase 33): "De
    contado | A meses" a la vista en todo gasto. Reglas en §5ac.
36. **Crédito de Mercado Libre** (pedido el 28-dic-2026, fase 33): una línea de crédito para comprar
    a meses sin tarjeta, que solo cuenta si la usa. Reglas en §5ac.
37. **Selector de categorías minimalista** (pedido el 28-dic-2026, fase 34): sin el recuadro fijo a
    un lado. Reglas en §5ad.
38. **Calendario de pagos con proyección** (pedido el 28-dic-2026, fase 35): qué se cobra cada día y
    cuánto le quedaría hasta el siguiente cobro. Reglas en §5ae.
39. **Me deben** (pedido el 28-dic-2026, fase 36): lo que presta, los abonos que recibe y cuánto
    falta. Reglas en §5af.
40. **Dividir un ticket** (pedido el 28-dic-2026, fase 37): una compra en varias categorías. Reglas en
    §5ag.
41. **Suscripciones** (pedido el 28-dic-2026, fase 38): cuánto suman al mes y al año, y aviso si una
    subió. Reglas en §5ah.
42. **Separar el dinero** (pedido el 29-dic-2026, fase 39): marcar de dónde sale cada pago y ver
    cuánto dejar en la cuenta donde le pagan, cuánto pasar a otra y cuánto en efectivo. Reglas en
    §5ai.
43. **Fecha y concepto a la vista en la captura** (pedido el 29-dic-2026, fase 40): en una cinta de
    opciones debajo de "Pagado con", sin entrar a "Más opciones". Reglas en §5aj.

Las ideas que estaban "fuera de v1" (bloqueo, recordatorio diario, widget, .xlsx, PC y monedas) ya
se hicieron en las fases 21 a 25 (§12). El 27-dic-2026 Abraham aceptó otras cinco mejoras (fases 27
a 31, §13). Lo nuevo, solo si Abraham lo pide.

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
| Actualizaciones | GitHub Releases del repo **público**; descarga con `dart:io` y se instala con `FileProvider` + `ACTION_VIEW` (canal propio) | Sin tienda ni GMS; Android verifica que la firma sea la misma |

Dependencias: `sqflite`, `path`, `fl_chart`, `file_picker`, `flutter_localizations`,
`flutter_local_notifications` (avisos locales con alarmas de Android, sin GMS; pide
desugaring en Gradle), `timezone` (lo exige su API para programar) y `local_auth` 3.x con
`local_auth_android` (bloqueo con huella, BiometricPrompt de AndroidX, sin GMS; §5r).
En Gradle, `androidx.core:core` (el `FileProvider` de las actualizaciones). Permisos:
`INTERNET` y `REQUEST_INSTALL_PACKAGES` (fase 14), además de los de avisos y `USE_BIOMETRIC`
(lo declara `local_auth`). El widget (§5u), el .xlsx (§5s) y el servidor para la PC (§5v) no usan
paquetes extra.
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
  sort INTEGER NOT NULL DEFAULT 0,    -- orden entre hermanas
  archived INTEGER NOT NULL DEFAULT 0,
  parent_id INTEGER                  -- v7: su principal; NULL = principal (§5n)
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

Desde la v7 (§5n) las de gastos se agrupan con subcategorías (`kCategoryGroupsV7`); la siembra de
la v1 no cambia porque la v7 reconoce las viejas por nombre.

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
- **Tasa de un préstamo** (opcional, fase 32): se captura en su editor (`rate_bp`) y solo sirve para el
  plan de deudas (§5ab); no cambia su saldo, que ya incluye los intereses.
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

> **Retirada en la fase 11 (§5f) y de vuelta en la fase 12 (§5g)**, más sencilla: como banda de la
> pestaña Fijos, sin "Hoy puedes gastar", sin "llevas / para llegar" y sin el resumen de entra /
> para variables. Siguen igual las quincenas, la parte por frecuencia, qué fijos entran y palomear.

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

> **Fase 11 (§5f):** se quitaron "Hoy puedes gastar" y el aviso "Llegó tu quincena" (su
> interruptor es ahora el de "¿Ya te pagaron?"); el aviso de pagos ya no dice "llevas / te falta".
> El respaldo automático sigue igual.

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

## 5f. Periodos de cobro a cobro (fase 11; pedido el 30-oct-2026)

La app deja de organizarse por mes y por quincena para el día a día: lo que importa es cuánto queda
**desde que me pagaron hasta el siguiente cobro**. Reemplaza la vista por quincena (§5d) y "Hoy
puedes gastar" (§5e). Funciones puras en `lib/core/periods.dart` (límites, duración estimada) y
`lib/state/period_stats.dart` (Libre, pendientes).

**Periodos.** Esquema **v5** con migración en `onUpgrade`; no se borra ningún dato.

```sql
CREATE TABLE periods(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  start_date TEXT NOT NULL,                -- fecha del cobro que lo abrió
  end_date TEXT,                           -- día antes del siguiente cobro; NULL = abierto
  income_txn_id INTEGER NOT NULL UNIQUE,   -- el ingreso registrado con "Me pagaron"
  carry_cents INTEGER NOT NULL DEFAULT 0,  -- lo que pasó del periodo anterior (negativo = faltante)
  leftover TEXT                            -- su sobrante al cerrarse: NULL/'carry' (pasó) | 'saving'
);
ALTER TABLE recurring ADD COLUMN manual INTEGER NOT NULL DEFAULT 0;  -- 1 = cobro manual
```

- Un periodo empieza el día de su cobro y termina el día antes del siguiente; solo el último está
  abierto. Los límites salen siempre de las fechas de los cobros ordenadas: no se enciman ni dejan
  huecos. No se permiten dos cobros el mismo día ni cobros con fecha futura.
- Un movimiento pertenece al periodo que contiene su fecha. Lo anterior al primer periodo no es de
  ninguno (sigue en Movimientos y Análisis).
- **Me pagaron** (botón en Inicio): monto (sugiere el del último cobro; si no hay, el del fijo de
  cobro manual de mayor monto) y fecha (hoy, editable). Al guardar, en una transacción: registra el
  ingreso (`nature='fixed'`, categoría y `recurring_id` del fijo de cobro manual si hay; si no,
  categoría del último cobro o "Sueldo"), cierra el periodo que contiene esa fecha el día anterior y
  abre uno nuevo. Un cobro con fecha pasada que cae en un periodo ya cerrado lo parte en dos.
- **Editar o borrar el cobro** (en Movimientos, que avisa que ese ingreso abrió un periodo)
  recalcula los límites. Borrarlo quita su periodo: el anterior se extiende hasta el siguiente cobro
  o vuelve a quedar abierto. Un apartado de sobrante ya creado se conserva.
- **Lo que pasó** (`carry_cents`) = ingresos + lo que pasó − gastos − apartados + retiros del
  periodo anterior; el primer periodo empieza en 0. Se recalcula en cadena cada vez que cambia un
  cobro o un movimiento de un periodo cerrado; nunca se captura a mano.
- **Migración v5:** crea `periods`, marca como cobro manual **todos** los ingresos fijos quincenales
  y abre el primer periodo en el último ingreso de sueldo registrado (el más reciente hasta hoy de
  un fijo de cobro manual o de la categoría "Sueldo"). Si no hay ninguno no crea periodos e Inicio
  pide registrar el último cobro. Restaurar un respaldo de antes de la v5 aplica lo mismo. El
  respaldo JSON incluye `periods`.

**Al cerrar un periodo** (justo después de guardar "Me pagaron"):
- Si sobró: "Te sobraron $X. ¿Pasarlos al nuevo periodo o mandarlos a ahorro?". A ahorro crea un
  apartado por el sobrante (categoría de ahorro elegible, la primera por defecto) fechado el último
  día del periodo cerrado, así lo que pasa queda en 0. Si cierra la pregunta sin elegir, se pasa.
- Si faltó: no pregunta. Se descuenta del nuevo periodo (lo que pasó es negativo) y la tarjeta de
  Libre lo dice: "Faltaron $X del periodo anterior".

**Cobro manual.**
- El sueldo ya no se genera solo: `generateDue` se salta los fijos con `manual = 1`. En el editor de
  fijos de ingreso hay un interruptor "Cobro manual" (encendido por defecto si es quincenal). Siguen
  en Fijos ("Cobro manual · días 15 y último") y cuentan en "Para variables".
- **¿Ya te pagaron?** Fecha habitual = próximo día del fijo de cobro manual (si no hay, el próximo
  cobro estimado). Desde ese día Inicio muestra el aviso con el botón "Me pagaron" hasta que se
  registre el cobro; con el interruptor encendido, también una notificación a las 9:00 ese día. No
  sale si ya hubo un cobro en los 5 días anteriores a esa fecha (pagaron antes).
- Otros ingresos (capturados o de fijos que no son de cobro manual) se suman al periodo abierto
  sin cerrarlo.

**Libre para gastar** (periodo abierto):
- Libre = ingresos del periodo + lo que pasó − gastos − (apartados − retiros) − pendientes.
- Pendientes = pagos de gastos fijos y apartados fijos activos con fecha **después de hoy y antes
  del próximo cobro estimado** (lo de hoy ya se generó). Próximo cobro estimado = inicio del periodo
  + duración estimada; duración estimada = promedio en días de los últimos periodos cerrados (hasta
  6), redondeado; 15 si no hay historial. Si esa fecha ya pasó, no hay pendientes.
- Barra de lo gastado: gastos del periodo contra ingresos + lo que pasó, con los colores de los
  presupuestos.
- **Por pagar antes del próximo cobro:** los pendientes por fecha, cada uno con "Ya lo pagué", que
  registra hoy el movimiento igual que `generateDue` (fijo, `recurring_id`, nombre, deuda ligada) y
  pone `generated_until` en la fecha de ese pago para que no se repita. Solo el pago más próximo de
  cada fijo tiene el botón. Al reactivar un fijo pausado, `generated_until` = el mayor entre ayer y
  el que tenía (para no repetir un pago adelantado).

> **Fase 12 (§5g):** cambió Inicio, volvió la barra de 5 pestañas (sin Más) y volvieron las
> palomitas de quincena. Lo de abajo sobre Inicio, "Se quita" y Navegación es historia; manda §5g.

**Inicio** muestra solo, en este orden: aviso "¿Ya te pagaron?" (si toca); tarjeta **Libre para
gastar** (periodo "desde el 15 oct · próximo cobro ≈ 31 oct", barra de lo gastado, lo que pasó o
faltó, botón "Me pagaron"); **Por pagar antes del próximo cobro**; **últimos 5 movimientos** con
"Ver todos"; botón flotante "+ Gasto". Se conserva el aviso de respaldo (§6) porque protege los
datos. Sin periodos: tarjeta "Registra tu último cobro para empezar". Sin selector de mes.

**Se quita:** "Hoy puedes gastar", la vista Quincena con palomitas (la tabla `set_asides` se
conserva y sigue en el respaldo, pero la app ya no la lee ni escribe), y de Inicio las tarjetas de
quincena, deudas, apartado y próximos pagos. El aviso "Llegó tu quincena" se reemplaza por "¿Ya te
pagaron?" (usa el mismo interruptor `reminders_quincena`, con otro texto en Ajustes). El aviso un
día antes de cada cobro sigue, sin "llevas / te falta". Tocar un aviso abre Inicio.

**Navegación:** barra inferior **Inicio · Movimientos · Análisis · Más**. Más es una lista que abre
**Fijos** y **Deudas** (cada una con su botón +), **Ahorros** (saldo apartado total y por categoría,
sus apartados y retiros, botones Apartar y Retirar) y **Ajustes**. Tocar otra pestaña o un aviso
cierra esas pantallas. Análisis tiene dos vistas:
**Mes** (‹ octubre 2026 ›: tarjeta del mes, % de ahorro contra la meta, gasto por tipo y
presupuestos por categoría, lo que antes estaba en Inicio) y **Año** (lo de §6).

**Captura:** a la vista solo un título ("Nuevo gasto"…), monto (foco automático), categorías y
Guardar. **Más opciones** (plegado, con un resumen "Gasto · Variable · Hoy"; abierto al editar y al
registrar algo ligado a una deuda) tiene Gasto / Ingreso / Ahorro, fecha, nota, tipo (Variable /
Único / Fijo, con "Repetir automáticamente") y la deuda ligada. "+ Gasto" abre como gasto;
Movimientos y Ahorros abren la misma hoja con el tipo que toque. Al elegir Ingreso, una línea
sugiere usar "Me pagaron" para el sueldo. Un cobro se edita como "Editar cobro": avisa que abrió un
periodo, no deja cambiar su tipo y valida la fecha (ni futura ni el día de otro cobro).

## 5g. Rediseño: pocas cifras, cristal y bandas plegables (fase 12; pedido el 30-oct-2026)

A Abraham no le gustó cómo se veía la 1.1.0: demasiados números en cada pantalla. Pidió volver a la
barra anterior, poder deslizar entre pestañas, ver sus gastos fijos y si ya los cubrió, bandas que
se plieguen y un Inicio con barras y efecto de cristal como en iOS. Eligió: "cubierto" = **ya
apartaste su parte de la quincena** (vuelven las palomitas de §5d) y que deslizar **cambie de
pestaña** (borrar pasa a mantener presionado). Los periodos, "Me pagaron", el cobro manual y la
captura plegada de §5f siguen igual.

**Navegación:** barra inferior de nuevo **Inicio · Movimientos · Fijos · Análisis · Ajustes**, con
`PageView`: se cambia tocando la barra o **deslizando a los lados** en cualquier parte de la
pantalla. Cada pestaña conserva su estado (`AutomaticKeepAliveClientMixin`). La pestaña Más
desaparece: Deudas va como banda en Fijos y Ahorros se abre desde la barra de ahorro de Inicio.
Tocar otra pestaña o un aviso cierra las pantallas abiertas encima. Botón flotante: "+ Gasto" en
Inicio, + en Movimientos y "Nuevo fijo" en Fijos.

**Inicio** (de cristal, pocas cifras), en este orden:
- Avisos de respaldo y "¿Ya te pagaron?" como tarjetas de cristal con un toque de color.
- **Barra general:** "Te queda el 62 % de tus ingresos" (Libre ÷ (ingresos del periodo + lo que
  pasó), §5f) con una barra verde / ámbar bajo 20 % / roja sin nada, y una línea chica "Libre: $9,300
  · próximo cobro ≈ 30 oct". Si te pasaste: "Te pasaste por $X". Botón de cristal "Me pagaron".
  Sin periodos: "Registra tu último cobro para empezar".
- **Barra de ahorro:** lo apartado neto en el periodo contra la meta = % de Ajustes × lo que entró
  en el periodo ("Ahorro: llevas el 67 % de tu meta", "Apartaste $2,000 de $3,000 (20 % de lo que
  entró)"). Tocarla abre Ahorros.
- **Próximos pagos**, en pequeño y en banda plegable: hasta 4 pagos de gastos y apartados fijos de
  los próximos 30 días ("Netflix · Dom 25 oct · $219"). Tocar el más próximo de cada fijo pregunta
  "¿Ya lo pagaste?" ("Ya lo pagué" de §5f).
- Ya no están el desglose de Libre, "Por pagar antes del próximo cobro" ni los últimos movimientos.

**Cristal** (`lib/ui/widgets/glass.dart`): `GlassBackground` (manchas suaves de los colores del tema
detrás de Inicio) y `GlassCard` / `GlassButton` (`BackdropFilter` con desenfoque 20, relleno blanco
translúcido, borde blanco fino, esquinas de 24). En la fase 12 solo en Inicio; desde la fase 14 en
toda la app (§5k).

**Bandas plegables** (`CollapsibleSection`): el encabezado pliega o despliega con animación y se
recuerda en `settings` (`collapsed_sections`, claves separadas por comas; ver `Sections` en
`app_state.dart`). Plegada por defecto solo "Cada mes (equivalente)" de Fijos.

**Fijos** (pestaña), en bandas: **Quincena del 15 oct** (‹ › para moverse; "Apartaste $X de $Y" con
barra; cada gasto fijo y apartado fijo con su palomita, cuándo se cobra y su parte; tocar palomea,
mantener presionado anota otro monto; reglas de §5d, sin "llevas / para llegar" ni el resumen de
entra / para variables), **Gastos fijos**, **Ingresos fijos**, **Apartados fijos**, **Deudas** (con
+ para agregar; total adeudado y tarjetas) y **Cada mes (equivalente)**. Los fijos ya no muestran
"≈ $/mes". Sin fijos: aviso "Aún no tienes fijos" y, debajo, la banda de Deudas.

**Movimientos:** mantener presionado un movimiento lo borra con "Deshacer" (también "Eliminar" en su
hoja); deslizar a los lados cambia de pestaña.

**Análisis > Mes:** "Gasto por tipo" y "Por categoría" son bandas plegables. **Ajustes** vuelve a
ser pestaña.

## 5h. Tarjeta de crédito: ciclos, pagos y avisos (fase 13; aprobado el 31-oct-2026)

Se monta sobre las deudas de tipo tarjeta (§5b): un gasto ligado sigue siendo una compra que cuenta
como gasto en su fecha, y un pago a la tarjeta sigue siendo un `debt_move` 'payment' que **no** es
gasto (no entra en totales, gráficas, Libre ni Análisis). Lo nuevo: ciclos (estados de cuenta), la
pantalla Tarjeta, un aviso en Inicio y recordatorios. Mínimo de cifras. Fuera de alcance (v2): meses
sin intereses, cálculo de intereses, varias tarjetas en la UI (el modelo sí las soporta), conexión
con BBVA y contar como gasto la diferencia real − estimado.

**Esquema v6** (migración en `onUpgrade`, sin borrar nada):

```sql
ALTER TABLE debts ADD COLUMN cut_day INTEGER;                      -- tarjeta: día de corte; NULL = sin configurar
ALTER TABLE debts ADD COLUMN due_days INTEGER NOT NULL DEFAULT 20; -- días del corte a la fecha límite
CREATE TABLE card_cycles(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  debt_id INTEGER NOT NULL,
  cut_date TEXT NOT NULL,
  due_date TEXT NOT NULL,
  due_manual INTEGER NOT NULL DEFAULT 0,   -- 1 = fecha límite editada a mano
  real_cents INTEGER,                      -- "pago para no generar intereses"; NULL = solo estimado
  UNIQUE(debt_id, cut_date)
);
```

**Fechas** (puras, `lib/core/card_cycles.dart`):
- Corte de un mes = el día de corte, topado al último día del mes (31 da 30 de abril y 28/29 de
  febrero).
- Una compra el día de corte o antes entra al ciclo que corta ese día; después, al del mes siguiente
  (diciembre pasa a enero).
- Fecha límite sugerida = corte + `due_days`; si cae en sábado o domingo, el lunes siguiente. Editada
  a mano (`due_manual = 1`) ya no se recalcula. Los inhábiles bancarios se corrigen a mano.
- Cada ciclo va del día siguiente al corte anterior (el de la fila anterior) a su corte.

**Ciclos guardados:** al configurar la tarjeta (primera vez que tiene día de corte) se crean su último
corte ("último estado de cuenta") y el ciclo abierto; al abrir la app se agregan los que falten hasta
el abierto. Cambiar el día de corte borra y vuelve a crear los ciclos que aún no cortan; cambiar
`due_days` solo mueve sus fechas límite no editadas. Al configurarla, el editor pide el último estado
de cuenta (fecha límite y pago para no generar intereses, $0.00 válido) y "Compras del ciclo sin
registrar" (`opening_cents`; `opening_date` pasa a ser ese día).

**Montos** (puros, `lib/state/card_stats.dart`):
- Estimado = compras con la tarjeta fechadas en el ciclo (aunque sean de antes de configurarla) +
  "compras del ciclo sin registrar" si `opening_date` cae en él. Esas compras sin registrar no cuentan
  como gasto.
- A pagar = monto real si existe; si no, el estimado (más lo arrastrado, abajo).
- El primer ciclo sin monto real queda **por capturar**: ni pagado ni pendiente.
- Estados: **abierto** (hoy ≤ corte), **cortado** (debe algo), **pagado**, **incluido en el siguiente
  corte** y **por capturar**.

**Pagos:** se registran en cualquier momento; el reparto se recalcula cada vez (no se guarda):
- En orden de fecha, cada pago va primero al ciclo cortado pendiente; lo que sobre es adelanto del
  ciclo abierto en la fecha del pago. Nunca hay dos ciclos cortados pendientes.
- A un ciclo **con monto real** solo se le restan pagos con fecha posterior a su corte: sus adelantos
  (pagos hasta su corte) se descartan con todo y sobrante, porque BBVA ya los contó.
- A un ciclo **solo con estimado** se le restan sus adelantos; lo que sobre pasa como adelanto al
  siguiente.
- Los pagos con fecha hasta el corte del primer ciclo no cuentan (ya están en su estado de cuenta).
- Monto real de $0.00 (o estimado de $0 sin estar por capturar): pagado al cortar y sin avisos de
  pago.
- Un ciclo que llega al siguiente corte sin pagarse: si el nuevo solo tiene estimado, a pagar del
  nuevo = pendiente del anterior + su estimado; si el nuevo tiene monto real, el anterior queda
  "incluido en el siguiente corte" y su pendiente ya no se suma. En ambos casos sale la alerta "El
  corte del 12 oct no se pagó a tiempo: ese saldo generó intereses".
- En Deudas, el saldo de una tarjeta configurada = pendiente del ciclo cortado + estimado del abierto
  − sus adelantos; "Actualizar saldo" se oculta.

**Pantalla Tarjeta** (tocando la tarjeta en Fijos > Deudas, desde el aviso de Inicio o un
recordatorio): arriba "Paga $X antes del 3 nov" (o "Pagado" o "Captura tu último estado de cuenta")
con "Registrar pago"; tocar el monto abre el ciclo (pago para no generar intereses y fecha límite);
en medio "Llevas $Y · corta el 12 nov"; abajo "Si compras hoy, tienes N días para pagar". En la barra:
historial (el detalle de deuda de siempre) y editar.

**Captura:** interruptor "Pagado con tarjeta" a la vista en gastos nuevos y editados cuando hay
exactamente una tarjeta configurada, con "Entra al corte del 12 nov". Con varias, la lista de
deudas de "Más opciones".

**Inicio:** un solo aviso de cristal cuando hay un ciclo cortado pendiente cuya fecha límite cae a
más tardar 16 días después del inicio del periodo abierto (o ya pasó): "Aparta $X para la tarjeta —
límite: 3 nov", con "Llevas $Y en el ciclo actual — corta el 12 nov" en chico y la alerta de
intereses si aplica. Tocarlo abre Tarjeta.

**Recordatorios** (mismo `ReminderScheduler`, a las 9:00; interruptor "Tarjeta de crédito" en
Ajustes, `reminders_card`): el día de corte del ciclo abierto, "Hoy corta tu tarjeta: revisa tu
estado de cuenta y captura el pago para no generar intereses"; del ciclo cortado pendiente, 3 días
antes del límite "Paga $X de tu tarjeta antes del 3 nov" y el día del límite (solo si sigue
pendiente). Se reprograman con cada cambio. Tocar uno abre Tarjeta.

## 5i. Actualizaciones dentro de la app (fase 14; pedido el 1-dic-2026)

Abraham quería instalar cada versión nueva encima de la anterior sin buscar el APK a mano. Ya
se podía (mismo `applicationId`, misma llave, `versionCode` mayor); lo nuevo es que la app lo haga.

- **De dónde:** `GET https://api.github.com/repos/AbraKdabra1/cuentas-claras/releases/latest`, sin
  token: el repo es **público** desde el 1-dic-2026 (lo cambió Abraham; el código no tiene
  secretos, la llave vive en los Secrets). Borradores y versiones previas no cuentan. Se toma el
  archivo `CuentasClaras-X.Y.Z.apk` cuya versión coincide con la etiqueta `vX.Y.Z`, solo con
  enlace `https`. Funciones puras en `lib/core/updates.dart` (`parseVersion`, `compareVersions`,
  `isNewerVersion`, `releaseFromGitHubJson`, `formatBytes`).
- **Hay versión nueva** si la publicada es mayor que `kAppVersion` (número por número: 1.10.0 >
  1.9.9).
- **Revisión automática** (interruptor "Buscar al abrir la app" en Ajustes, encendido por defecto,
  `auto_update_check`): siempre al abrir la app y, al volver a ella, una vez al día
  (`last_update_check`). Si falla (sin internet) no avisa nada. Si hay versión nueva, Inicio
  muestra un aviso de cristal "Versión X disponible. Actualiza sin perder tus datos." con
  "Actualizar" y "Ahora no" (cierra el aviso solo para esa versión: `update_dismissed`).
- **Ajustes > Versión y actualizaciones:** la versión instalada; "Buscar actualización" (o
  "Actualizar a la X" si ya se encontró) con "Revisada hoy / ayer / hace N días"; el interruptor.
  Al revisar a mano: "Ya tienes la versión más reciente (X)" o el error.
- **Actualizar:** diálogo con la versión y el tamaño. Si Android aún no permite que la app
  instale ("apps desconocidas", Android 8+), explica y abre ese ajuste; Abraham regresa y vuelve a
  tocar Actualizar. Si sí, descarga con avance (no se puede cerrar) a `cacheDir/updates` y abre el
  instalador de Android (`FileProvider` con autoridad `${applicationId}.updates`), que pide
  confirmar. Si la descarga queda incompleta (tamaño distinto al de GitHub) no se instala. Al abrir
  la app se borran los APK descargados antes.
- Android solo instala encima si la firma es la misma: una versión "(prueba)" (`.prueba`, llave de
  depuración) nunca reemplaza a la real, a propósito.
- Lo de Android va detrás de `UpdateGateway` (`lib/data/update_gateway.dart`; canal
  `cuentas_claras/updates` en `MainActivity.kt`) para probarlo con un doble.

## 5j. Borrar datos (fase 14; pedido el 1-dic-2026)

En Ajustes, **hasta abajo** y en rojo ("Borrar datos"), para que no se toque por error:

- **Borrar movimientos de un mes:** se elige el mes (selector de mes y año) y un diálogo dice qué
  se borra: N movimientos (gastos, ingresos y apartados), cuántos son cobros ("su periodo también se
  quita") y N pagos o cambios de deudas y tarjeta (`debt_moves` de ese mes). Botón rojo "Borrar N".
  Fijos, deudas, categorías, palomitas, ciclos de tarjeta y ajustes no se tocan; los pagos fijos
  borrados **no** se vuelven a registrar solos (`generated_until` no cambia). Los periodos se
  recalculan (`Repository.deleteBetween`). Mes vacío: solo "No hay movimientos en …".
- **Borrar todos los datos:** hay que escribir **BORRAR** (sin importar mayúsculas) para que se
  active "Borrar todo". Deja la app como recién instalada (`Repository.resetAll`): sin movimientos,
  fijos, deudas, periodos, palomitas ni ciclos, y con las categorías de fábrica más "Ahorro". Se
  conservan los ajustes (meta de ahorro, avisos, respaldo automático, bandas plegadas).
- **Respaldo de seguridad** antes de borrar, en los dos casos: `cuentas-claras-antes-de-borrar-
  yyyy-MM-dd-HHmm.json` en Descargas/Cuentas Claras con el mismo canal del respaldo automático,
  pero fuera de su rotación (otro prefijo). Si no se puede guardar, **no se borra nada** y se avisa.
  El mensaje final dice dónde quedó; con él se recupera todo en "Restaurar respaldo".

## 5k. Cristal tipo iOS en toda la app (fase 14)

Centralizado en `lib/ui/theme.dart` (`glassFill`, `glassBorder`, `kGlassRadius`) y
`lib/ui/widgets/glass.dart`:

- **Fondo:** `GlassBackground` (degradado suave + manchas de color de la app) detrás de todas las
  pantallas. Las pestañas comparten uno (en `HomeShell`, queda quieto al deslizar); cada pantalla
  que se abre encima usa `GlassScaffold` (su propio fondo, para transiciones limpias). En claro el
  fondo es apenas más oscuro que el blanco de los paneles para que se distingan.
- **Barras:** `AppBar` transparentes (íconos de la barra de estado según el tema); barra inferior
  translúcida con una línea clara arriba.
- **Tarjetas:** todas las `Card` salen translúcidas con borde claro y esquinas de 24 (por el tema);
  las bandas plegables son `GlassCard`. El desenfoque real (`BackdropFilter`) **solo en las hojas**
  (desde la fase 15, §5l: en las tarjetas de Inicio trababa al desplazar).
- **Hojas inferiores:** todas se abren con `showGlassSheet` (desenfoque 30, relleno translúcido,
  asa propia). No uses `showModalBottomSheet` directo.
- **Diálogos:** casi opacos (94 %) con borde claro, para que se lean bien.
- Contraste: el texto usa los colores del esquema; revisar claro y oscuro.

## 5l. Fluidez y barras animadas (fase 15; pedido el 1-dic-2026)

Con la 1.4.0 Abraham notó Inicio lento y trabado. Causas y reglas:

- **Sin `BackdropFilter` en tarjetas** ni en nada que se desplace o esté en las pestañas: se
  recalcula en cada cuadro al desplazar o deslizar y sobre el fondo de manchas no se nota.
  `GlassCard` viene sin desenfoque (`blur: false`); el cristal sale del relleno translúcido con
  degradado y el borde claro. El desenfoque real solo en las hojas (`showGlassSheet`), que no se
  desplazan con el fondo. Prueba: Inicio sin `BackdropFilter`.
- **Fondo en su propia capa:** `GlassBackground` pinta degradado y manchas dentro de un
  `RepaintBoundary`, para no repintarlos al desplazar.
- **Cálculos guardados:** `periodNow` y `cardNotice` se calculan una vez por cambio de datos o de
  día (`_cached` en `AppState`; `notifyListeners` los borra). Antes Inicio calculaba el periodo
  tres veces por cuadro.
- **Arranque ligero:** el respaldo automático, la limpieza de APK y la revisión de actualización
  esperan 3 s después de abrir (`kStartupWorkDelay` en `main.dart`). La revisión automática no
  reconstruye la app al empezar, al terminar solo si encontró algo distinto, y nunca recarga la BD
  (guarda el ajuste con `_putSetting`); igual el respaldo automático y "Ahora no".
- **Barras animadas** (`lib/ui/widgets/charts.dart`): `RoundedProgress` (todas las barras de
  avance: Inicio, presupuestos, deudas, tarjeta, quincena…) se llena desde 0 al aparecer y se
  desliza al cambiar (900 ms, `easeOutCubic`), con relleno en degradado y un brillo arriba. La
  barra apilada (`StackedBar`) crece de izquierda a derecha con sus partes en proporción. En
  Inicio, "Te queda el X %" y "Ahorro: llevas el X %" suben al mismo ritmo (`CountUp`). Con
  "reducir animaciones" del teléfono todo aparece de golpe. La barra de descarga de una
  actualización no se anima (es avance real).

## 5m. Ajustes en un engrane y cambios de pantalla (fase 16; pedido el 7-dic-2026)

- **Barra inferior:** Inicio · Movimientos · Fijos · Análisis. **Ajustes** sale de la barra: se
  abre con un engrane (tooltip "Ajustes") arriba a la derecha de Inicio, como pantalla propia
  (`openSettings`, `GlassScaffold` con Atrás). En la fase 18 la barra queda en **Inicio ·
  Movimientos · Dinero · Análisis** (§11).
- **Cambios de pantalla como en iPhone:** `CupertinoPageTransitionsBuilder` en el tema (la pantalla
  nueva entra deslizándose y se regresa arrastrando desde el borde izquierdo). Es más ligero que
  el zoom con desvanecido de Android.
- **Hojas:** el desenfoque se enciende cuando la hoja terminó de subir (`BackdropFilter.enabled`
  según el estado de la animación de su ruta); mientras sube, baja o se arrastra va sin
  desenfoque y más opaca. El `BackdropFilter` siempre está en el árbol para no perder el estado de
  la hoja.
- Pruebas: `openTab(tester, 'Ajustes')` del arnés toca el engrane; `closeScreens` cierra lo que
  esté encima antes de cambiar de pestaña.

## 5n. Categorías y subcategorías (fase 17; pedido el 7-dic-2026)

Abraham contestó: **presupuesto por subcategoría** y **cada movimiento se guarda en una
subcategoría** (una principal sin subcategorías cuenta como una más).

**Esquema v7** (migración en `onUpgrade`, sin borrar movimientos):
`ALTER TABLE categories ADD COLUMN parent_id INTEGER` (NULL = principal). Un solo nivel: una
subcategoría no tiene subcategorías.

**Lista** (`kCategoryGroupsV7` en `seed.dart`; los grupos van primero, en este orden, y las
subcategorías toman el color de su grupo):

| Grupo | Subcategorías (de cuál de la v1 sale) |
|---|---|
| Hogar | Renta (Vivienda), Despensa (Súper y despensa), Luz, Agua, Gas, Internet y teléfono, Limpieza y mantenimiento |
| Comida | Restaurantes (Comida fuera), Antojos y café, A domicilio |
| Transporte | Transporte público, Gasolina, Taxi y apps, Casetas y estacionamiento |
| Vehículo | Mantenimiento y refacciones, Seguro, Trámites |
| Salud | Consultas, Medicinas, Seguro médico |
| Educación | Colegiatura, Libros y material, Cursos |
| Suscripciones | Streaming, Apps y software, Membresías |
| Personal | Ropa, Cuidado personal, Gimnasio |
| Ocio | Salidas, Viajes, Hobbies |

Mascotas, Regalos, Deudas y tarjetas y Otros siguen como principales sin subcategorías, después de
los grupos (y las que haya creado Abraham, después de esas). Las de ingresos y ahorro no cambian.

**Migración** (`applyCategoryGroupsV7`; la usan la migración, restaurar un respaldo de antes de la
v7 y "Borrar todo"; no hace nada si ya hay subcategorías):
- Las que se vuelven subcategoría (Vivienda, Súper y despensa, Comida fuera) se renombran y
  conservan id, movimientos, fijos y presupuesto.
- Las generales que se reparten (Servicios, Transporte, Vehículo, Salud, Escuela, Suscripciones,
  Ropa y cuidado personal, Entretenimiento): si tienen movimientos, fijos o presupuesto se quedan
  como una subcategoría más de su grupo, al final, con `keptSubcategoryName`: sin lo de los
  paréntesis y "Otros" si se llama como el grupo ("Salud › Otros", "Hogar › Servicios",
  "Educación › Escuela"). Si no se usan, se borran.
- Ningún movimiento cambia de categoría; Abraham los reacomoda con "Pasar sus movimientos a…".

**Reglas:**
- Una principal **con** subcategorías activas no recibe movimientos ni fijos ni tiene presupuesto
  propio: su presupuesto es la suma de los de sus subcategorías.
- Agregar la primera subcategoría a una principal que tenía movimientos, fijos o presupuesto se los
  pasa a esa subcategoría (`moveParentUsageTo`), y el editor lo avisa antes de guardar.
- Borrar una principal se lleva a sus subcategorías: cada una se borra o, si tiene movimientos, se
  archiva; la principal se archiva si alguna se archivó. Reactivar una subcategoría reactiva a su
  principal.
- Sin nombres repetidos entre hermanas (sin importar acentos ni mayúsculas).
- Etiqueta completa "Hogar › Despensa" (`categoryLabel`) donde hace falta saber el grupo: filtro de
  Movimientos, búsqueda (buscar "hogar" encuentra sus subcategorías), archivadas y el diálogo de
  pasar movimientos. En la lista de movimientos basta el nombre de la subcategoría.

> **Fase 34 (§5ad):** las dos listas de rectángulos se cambiaron por una cuadrícula de íconos; en la
> captura manda §5ad.

**Captura** (`CategoryChips`, también en el editor de fijos; rediseñada el 7-dic-2026 con un dibujo
de Abraham): a la izquierda la **lista de categorías** y, al tocar una con subcategorías, **a un
lado la lista de sus subcategorías**. Todas son rectángulos iguales (`CategoryTile`: mismo ancho
y alto de 52, bordes redondeados de 14, ícono y nombre de hasta dos renglones; la elegida se tiñe
con su color). Cada lista muestra 5½ y se desplaza si hay más. Las que tienen subcategorías llevan
una flecha a la derecha; abrir otra deja la elección pendiente. Las principales sin subcategorías
se eligen en un toque (el lado derecho dice "Sin subcategorías"; sin nada abierto, "Toca una
categoría"). Si ninguna tiene subcategorías (ingresos, ahorro) van en dos columnas iguales.
Arriba, **Recientes**: hasta 6 subcategorías usadas hace poco (`recentSubcategoryIds`), en una
fila de los mismos rectángulos, a un toque; se ocultan al abrir un grupo. Guardar con un grupo
abierto y sin subcategoría muestra "Elige una subcategoría". Al editar, el grupo de la
subcategoría sale abierto.

**Pantallas:**
- **Categorías** (Ajustes): árbol, cada principal con sus subcategorías sangradas debajo ("7
  subcategorías · presupuesto $X al mes"); en cada principal un botón "Agregar subcategoría a …".
  El editor tiene "Dentro de" (principal o "Ninguna"), sin presupuesto en una principal con
  subcategorías, y "Pasar sus N movimientos a…" (pasa también sus fijos).
- **Movimientos:** el filtro muestra el árbol; elegir una principal incluye a sus subcategorías
  (`categoryFilter`, `TxnFilter.includeIds`).
- **Análisis > Mes:** cada principal con su gasto y la suma de los presupuestos de sus
  subcategorías y, debajo, sus subcategorías (`categoryGroupSpending`). "Te pasaste por $X" solo en
  la subcategoría (o principal sin subcategorías) que se pasó; el grupo solo pinta su barra.
  Tocar una fila abre Movimientos filtrado.
- **Análisis > Año:** la dona suma por principal (`rollUpToTopCategories`).
- **CSV:** columnas "Categoría" (la principal) y "Subcategoría".
- **Ajustes:** "N de gastos (M subcategorías) · N de ingresos · N de ahorro".

## 5o. Cuentas, pestaña Dinero y pestaña $ (fase 18; pedido el 7-dic-2026)

Decisiones de Abraham (7-dic-2026): las cuentas **las agrega él** (no hay cuentas precargadas);
todo ingreso y gasto lleva cuenta con la **principal preseleccionada**; el saldo inicial es el de
hoy (lo pasado no lo cambia); apartar = mover dinero a una cuenta de ahorro; la pestaña Inicio se
llama **$** y lleva lo libre arriba y debajo Tienes, Debes y Ahorro; lo apartado hasta hoy se
**ofrece** pasar a su primera cuenta de ahorro; el rendimiento se **estima con el GAT y se confirma
al actualizar el saldo** (no es ingreso para gastar); **Libre sigue por periodo** (§5f), sin
cambios.

**Esquema v8** (migración en `onUpgrade`, sin borrar nada; no crea cuentas):

```sql
CREATE TABLE accounts(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,                -- "BBVA débito", "Efectivo", "Mercado Pago"
  type TEXT NOT NULL,                -- 'debit' | 'cash' | 'savings' | 'investment'
  opening_cents INTEGER NOT NULL,    -- saldo el día que se agregó
  opening_date TEXT NOT NULL,
  gat_bp INTEGER,                    -- ahorro/inversión: GAT anual en centésimas de punto (10.5 % = 1050)
  main INTEGER NOT NULL DEFAULT 0,   -- la principal (solo débito o efectivo)
  sort INTEGER NOT NULL DEFAULT 0,
  archived INTEGER NOT NULL DEFAULT 0,
  note TEXT
);
CREATE TABLE account_moves(          -- cambios de saldo que no son gasto, ingreso ni apartado
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  account_id INTEGER NOT NULL,
  date TEXT NOT NULL,
  kind TEXT NOT NULL,                -- 'transfer' | 'adjust' | 'yield' (rendimiento)
  amount_cents INTEGER NOT NULL,     -- con signo
  transfer_id INTEGER,               -- las dos mitades de una transferencia: el id de la primera
  note TEXT,
  created_at TEXT NOT NULL
);
ALTER TABLE txns ADD COLUMN account_id INTEGER;      -- ingreso: a dónde entra; gasto: de dónde sale;
ALTER TABLE txns ADD COLUMN to_account_id INTEGER;   -- apartado y retiro: de cuál (account_id) a cuál
ALTER TABLE recurring ADD COLUMN account_id INTEGER;
ALTER TABLE recurring ADD COLUMN to_account_id INTEGER;
ALTER TABLE debt_moves ADD COLUMN account_id INTEGER; -- pago de tarjeta o deuda desde una cuenta
```

**Tipos:** Débito y Efectivo son **para gastar**; Ahorro (cajas) e Inversión son **de ahorro**. La
principal es una de débito o efectivo: la primera que se agrega, o la que él marque; si se
archiva, pasa a la siguiente.

**Saldo** de una cuenta (puro, `lib/state/accounts.dart`) = saldo inicial + lo fechado **desde su
`opening_date`**: ingresos a ella (+), gastos de ella (−), apartados y retiros (− en la de origen,
+ en la de destino), `account_moves` (con su signo) y `debt_moves` con esa cuenta (un pago es
negativo y la baja; "me prestó más" es positivo y la sube). Lo que no tiene cuenta no mueve ningún
saldo.

**Transferir** (De, A, monto, fecha, nota): según los tipos se guarda como
- de una para gastar a una de ahorro: **apartado** (`txns.kind = 'saving'`), baja lo libre y cuenta
  para la meta de ahorro, igual que §5c;
- de una de ahorro a una para gastar: **retiro de ahorro**, vuelve a lo libre;
- entre dos para gastar o dos de ahorro: dos `account_moves` `'transfer'` (no cambia lo libre).
La hoja dice cuál de las tres es antes de guardar. Borrar una mitad borra las dos.

**Cuenta en la captura:** con cuentas activas, "Más opciones" tiene la cuenta (chips) y el resumen
la nombra ("Gasto · Variable · Hoy · BBVA"); la principal viene elegida. Apartado: De (para gastar,
la principal) y A (de ahorro, obligatoria si hay alguna); retiro: De (de ahorro) y A (para gastar).
Con "Pagado con tarjeta" no hay cuenta (es compra a crédito). Un movimiento viejo sin cuenta se
edita con "Sin cuenta" elegido. Sin cuentas, la captura queda como antes.

**Cuenta por defecto** cuando no se elige (fijos generados, "Ya lo pagué", "Me pagaron", pagos de
deudas, sobrante a ahorro): la del fijo si tiene; si no, la principal (ingresos, gastos y origen
de apartados) y la primera de ahorro (destino de apartados). Un gasto ligado a una tarjeta nunca
lleva cuenta. "Me pagaron" y los pagos de tarjeta o deuda tienen su selector ("A la cuenta",
"Desde").

**Actualizar saldo:** se captura el saldo real; la diferencia es un `account_move` de ajuste. En
una de ahorro o inversión, si subió, es **rendimiento** (`'yield'`): sube su saldo y el ahorro,
pero no es ingreso (no cambia lo libre, el % de ahorro ni Análisis). **Rendimiento estimado** =
saldo × GAT ÷ 12 ("GAT 10.5 % · ≈ $87 al mes").

**Lo apartado sin cuenta** = apartados sin cuenta de destino − retiros sin cuenta de origen − lo ya
pasado a una cuenta (`savings_absorbed`, en `settings`; "Borrar todo" lo pone en 0). Al agregar la
primera cuenta de ahorro o inversión, si hay algo sin cuenta, la app pregunta: "Ya están en esta
cuenta" (solo lo da por pasado), "Súmalos a esta cuenta" (además un ajuste por ese monto) o "Ahora
no". Desde Dinero se puede pasar después.

**Totales:** Tienes = suma de las cuentas activas. Debes = lo que falta de las deudas abiertas
(§5b, §5h). Ahorro = cuentas de ahorro e inversión + lo apartado sin cuenta. Neto = Tienes − Debes.

**Navegación:** barra **$ · Movimientos · Dinero · Análisis** ("$" es Inicio: misma pantalla,
engrane de Ajustes incluido). Movimientos lleva arriba un selector **Movimientos | Fijos**; Fijos
es la pantalla de siempre (quincena, palomitas, bandas) sin la banda de Deudas. Botón flotante:
"+ Gasto" en $, + o "Nuevo fijo" en Movimientos según el selector, "Agregar cuenta" en Dinero.

**$ (Inicio):** avisos, lo libre ("Te queda el X %", "Me pagaron"), luego dos tarjetas **Tienes**
("en tus cuentas"; sin cuentas: "Agrega tus cuentas") y **Debes** ("deudas y tarjetas"), que abren
Dinero, la barra de ahorro (con "Tienes ahorrado $X" si hay cuentas de ahorro o algo sin cuenta) y
Próximos pagos.

**Dinero:** arriba el **neto** (Tienes − Debes) en grande y "Tienes $X · Debes $Y"; bandas
**Cuentas** (débito y efectivo, la principal marcada), **Ahorro e inversión** (con el estimado de
rendimiento, "Apartado sin cuenta" y "Ver apartados y retiros"), **Deudas y tarjetas** (la banda de
siempre) y las archivadas. "Transferir" en la barra (con dos o más cuentas). Tocar una cuenta abre
su pantalla: saldo, tipo, GAT y estimado, "Transferir", "Actualizar saldo", su historial (saldo
inicial, movimientos con su efecto en esa cuenta) y editar (nombre, tipo, GAT, principal,
archivar/eliminar; el saldo solo cambia con "Actualizar saldo"). Una cuenta con movimientos se
archiva en vez de borrarse.

**Otros:** respaldo JSON con `accounts` y `account_moves`; "Borrar un mes" también borra las
transferencias y ajustes de ese mes; "Borrar todo" borra las cuentas; el CSV agrega la columna
"Cuenta" ("BBVA › Mercado Pago" en apartados y retiros) y las filas de transferencias, ajustes y
rendimientos (tipo "Cuenta").

## 5p. Tarjetas completas: varias tarjetas, compras a meses y a abonos (fase 19; pedido el 7-dic-2026)

Respuestas de Abraham (7-dic-2026): la app debe servir para **cualquier tarjeta** (otras
bancarias, Liverpool o Palacio y Coppel), aunque por ahora solo tiene la BBVA Azul; en la captura,
**"Pagado con" es una lista desplegable** con sus cuentas y tarjetas (más compacto); el **pago
mínimo se captura** del estado de cuenta; **intereses y comisiones cuentan como gasto**. Decisión
anterior (§11): una compra a meses cuenta **una mensualidad por corte**. Sigue todo lo de §5h; esto
lo amplía. Fuera de alcance: meses con intereses, conexión con bancos, saldo a favor de la tienda.

**Tipos de deuda:**
- **Tarjeta de crédito** (`'card'`): bancarias y departamentales con corte y fecha límite
  (Liverpool, Palacio). Cada una con sus ciclos, avisos y pantalla (§5h); el modelo ya soportaba
  varias, ahora también la interfaz.
- **Crédito de tienda** (`'store'`, nuevo): Coppel y parecidas, sin corte: **cada compra se paga
  en abonos fijos** (semanales, quincenales o mensuales). Un gasto ligado es un abono (baja el
  saldo), como en préstamos. Saldo inicial "Lo que ya debías" (0 por defecto).

**Esquema v9** (migración en `onUpgrade`, sin borrar nada):

```sql
ALTER TABLE debts ADD COLUMN rate_bp INTEGER;   -- tarjeta: tasa de interés anual (52 % = 5200)
ALTER TABLE debts ADD COLUMN cat_bp INTEGER;    -- tarjeta: CAT sin IVA, solo informativo
ALTER TABLE card_cycles ADD COLUMN min_cents INTEGER;       -- pago mínimo del estado de cuenta
ALTER TABLE card_cycles ADD COLUMN interest_txn_id INTEGER; -- gasto de intereses y comisiones del corte
CREATE TABLE plans(                  -- compras a meses (tarjeta) o a abonos (tienda)
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  debt_id INTEGER NOT NULL,
  name TEXT NOT NULL,                -- "Celular", "Refrigerador"
  category_id INTEGER NOT NULL,      -- categoría de sus mensualidades o abonos
  purchase_date TEXT NOT NULL,
  total_cents INTEGER NOT NULL,      -- lo que se paga en total
  installments INTEGER NOT NULL,     -- número de mensualidades o abonos
  frequency TEXT,                    -- tienda: weekly | biweekly | monthly; tarjeta: NULL (una por corte)
  first_date TEXT,                   -- tienda: primer abono; tarjeta: NULL
  account_id INTEGER,                -- tienda: de qué cuenta salen los abonos (NULL = la principal)
  generated INTEGER NOT NULL DEFAULT 0,   -- cuántas ya se registraron
  note TEXT,
  created_at TEXT NOT NULL
);
ALTER TABLE txns ADD COLUMN plan_id INTEGER;  -- mensualidad o abono que registró una compra
```

**Montos y fechas** (puros, `lib/state/plans.dart`):
- Mensualidad o abono = total ÷ número, redondeado hacia arriba al centavo (`msiInstallment`); el
  último es lo que falta (total − los demás). No se guarda.
- **A meses con tarjeta:** la 1.ª mensualidad cae en el corte del ciclo al que entra la compra
  (`cardCutFor`) y una en cada corte siguiente (los ciclos guardados y, después, los que tocan por
  el día de corte). Solo en tarjetas configuradas.
- **A abonos en tienda:** desde el primer abono con su frecuencia, con las reglas de
  `recurrence.dart` (semanal cada 7 días; quincenal día y día + 15; mensual el mismo día, topado).
  El primer abono sugerido es una frecuencia después de la compra (7 días, 15 días o un mes).

**Registro** (en `generateDue`, al abrir, al volver y al guardar): cada mensualidad o abono con
fecha hasta hoy que falte (índice ≥ `generated`) se registra como **gasto** en la categoría de la
compra: `nature='fixed'`, `plan_id`, `debt_id` de su tarjeta o tienda, nota "Celular (3 de 12)",
fechado el día que toca; en tienda con la cuenta de la compra o la principal, en tarjeta sin cuenta
(es a crédito). Luego sube `generated`. Correr dos veces no duplica; borrar un movimiento
registrado no lo vuelve a crear; "Borrar un mes" no cambia `generated` (como en los fijos).

**Cómo cuentan:**
- **A meses (tarjeta):** la compra no es gasto; cada mensualidad sí, el día de su corte, y es una
  compra del ciclo que corta ese día. La mensualidad del ciclo abierto ya suma en "Llevas" aunque
  aún no se registre; las de ciclos posteriores suman a lo que debes de la tarjeta (Debes y
  Deudas), no al estado de cuenta.
- **Tienda:** saldo = lo que ya debías + el total de sus compras − sus abonos − pagos. Una compra y
  sus abonos cuentan aunque la compra sea de antes del saldo inicial (el resto de sus movimientos
  sigue la regla de §5b). Cada abono es gasto de la categoría de la compra.
- Las mensualidades y abonos por venir entran a los **pendientes de Libre** (§5f) y a **Próximos
  pagos** de $ ("Celular · 3 de 12"), sin "Ya lo pagué". El aviso "Un día antes de cada pago"
  incluye los abonos de tienda (las mensualidades se pagan con la tarjeta).

> **Fase 33 (§5ac):** cambió cómo se captura una compra a meses o a abonos; en eso manda §5ac.

**Captura: "Pagado con"** (`PaymentSourceField`, lista desplegable a la vista, debajo de las
categorías; reemplaza el interruptor "Pagado con tarjeta" y los chips de cuenta de "Más opciones"):
- **Gasto:** "Pagado con" lista las cuentas activas (para gastar primero), las tarjetas abiertas y,
  solo en gastos nuevos, los créditos de tienda; al final "Sin cuenta". Viene la principal (o
  "Sin cuenta" si no hay cuentas). Elegir una tarjeta liga el gasto a ella sin cuenta; elegir una
  cuenta lo desliga de la tarjeta. Solo se muestra si hay cuentas, tarjetas o tiendas.
- **Con tarjeta configurada:** "Entra al corte del 12 nov · se paga antes del 2 dic" y, en gastos
  nuevos, "De contado | A meses"; A meses elige 3, 6, 9, 12, 18 o 24 y muestra "12 mensualidades
  de $500 · la primera en el corte del 12 dic". Guardar a meses crea la compra (no un gasto).
- **Con tienda** (solo nuevos): el monto es el total a pagar en abonos; "Número de abonos",
  frecuencia (Semanal / Quincenal / Mensual) y "Primer abono", con "52 abonos semanales de $150 ·
  el primero el vie 14 dic". Guardar crea la compra.
- **Ingreso:** "Entra a" (cuentas). **Apartado y retiro:** "De" y "A" lado a lado (§5o).
- En "Más opciones", la Deuda ligada ya no lista tarjetas y se oculta si "Pagado con" es una
  tarjeta; el resumen plegado ya no nombra la cuenta.

**Ciclo de tarjeta** (hoja del corte): además del pago para no generar intereses, **"Pago mínimo"**
(opcional) e **"Intereses y comisiones"** (opcional). Los intereses se guardan como un gasto
(categoría de deudas, Único, ligado a la tarjeta, sin cuenta, fechado el día del corte, nota
"Intereses y comisiones · corte 12 nov") cuyo id queda en `interest_txn_id`: cambiar el monto lo
edita, vaciarlo lo borra. Entra al ciclo de ese corte.

**Intereses estimados** (`estimatedInterest`, puro): saldo × tasa ÷ 360 × días × 1.16 (IVA),
redondeado al peso; días = del corte al siguiente corte. En Tarjeta, con el estado de cuenta
pendiente y tasa capturada: "Si pagas solo el mínimo ($M): ≈ $X de intereses" (saldo = pendiente −
mínimo; solo si hay mínimo) y "Si no pagas nada: ≈ $Y de intereses, más la comisión por pago
tardío" (saldo = pendiente). Sin tasa: "Agrega la tasa de interés de tu tarjeta para estimar
intereses". Es aproximado (no separa las mensualidades sin intereses).

**Pantalla Tarjeta** (además de §5h): "Mínimo: $M" en el estado de cuenta si se capturó; banda
**Compras** con el ciclo abierto ("Ciclo actual · corta el 12 nov"), el cortado ("Por pagar antes
del 3 nov", "Pagado · corte del 12 oct" o "Incluido en el siguiente corte") y sus compras (las
mensualidades como "Celular · 3 de 12"); banda **A meses** con cada compra: "3 de 12 · $500 al
mes", barra y "Te faltan $4,500 · termina en sep 2027"; tocarla abre la hoja de la compra
(nombre, "Borrar compra", que pregunta si borrar también sus mensualidades registradas). Al pie,
tasa y CAT si se capturaron.

**Pantalla del crédito de tienda** (su detalle de deuda): banda **Compras a abonos** con cada una
("3 de 52 · $150 cada semana · siguiente: vie 14 dic") y "Agregar compra" (abre la captura con
"Pagado con" en esa tienda). En Dinero: "Faltan N abonos · termina en mayo 2027".

**Varias tarjetas:** en $, un aviso por cada tarjeta con estado de cuenta pendiente (regla de §5h
por tarjeta, `cardNotices`); los recordatorios ya eran por tarjeta. El editor de deuda agrega el
tipo Crédito de tienda y, en tarjetas, "Tasa de interés anual" y "CAT" (opcionales, en %), con la
nota de que Liverpool y Palacio van como tarjeta de crédito.

**Otros:** borrar una deuda borra sus compras a meses o abonos (sus gastos se conservan
desligados); "Borrar todo" las borra; el respaldo JSON incluye `plans` (uno v8 sin ellas se
restaura igual); el CSV no cambia (las mensualidades y abonos son gastos).

## 5q. Calculadora de AFORE (fase 20; pedido el 7-dic-2026)

Respuestas de Abraham (7-dic-2026): cotiza en el **IMSS** (Ley 97, cuenta individual); el saldo de
la AFORE va **aparte** (se ve en Dinero, pero no suma a Tienes, Debes, neto ni "Tienes ahorrado":
no se puede usar hasta el retiro); la proyección usa **4 % real** al año por defecto; el sueldo se
captura como **sueldo mensual bruto** y la app estima el salario base de cotización. Todo se
calcula en **pesos de hoy** (rendimiento real; sueldo, UMA y salario mínimo crecen con la
inflación). Fuera de alcance: ISSSTE, Ley 73, subcuenta de vivienda (Infonavit), pensión
garantizada y semanas cotizadas (solo una nota).

**Datos vigentes en 2026** (verificados el 7-dic-2026; constantes en `lib/core/afore.dart`, hay que
actualizarlas cada año):
- UMA diaria **$117.31** (INEGI, desde el 1-feb-2026); salario mínimo general **$315.04** diarios
  (CONASAMI); tope del salario base de cotización: 25 UMA = $2,932.75 diarios.
- **Tú** (cesantía y vejez): **1.125 %** del salario base de cotización. **Tu patrón:** retiro
  **2 %** más cesantía y vejez según el salario y el año (reforma del 16-dic-2020; desde 2030 se
  queda en lo de 2030):

| Salario base de cotización | 2023 | 2024 | 2025 | 2026 | 2027 | 2028 | 2029 | 2030 |
|---|---|---|---|---|---|---|---|---|
| 1.00 SM | 3.150 | 3.150 | 3.150 | 3.150 | 3.150 | 3.150 | 3.150 | 3.150 |
| 1.01 SM a 1.50 UMA | 3.281 | 3.413 | 3.544 | 3.676 | 3.807 | 3.939 | 4.070 | 4.202 |
| 1.51 a 2.00 UMA | 3.575 | 4.000 | 4.426 | 4.851 | 5.276 | 5.701 | 6.126 | 6.552 |
| 2.01 a 2.50 UMA | 3.751 | 4.353 | 4.954 | 5.556 | 6.157 | 6.759 | 7.360 | 7.962 |
| 2.51 a 3.00 UMA | 3.869 | 4.588 | 5.307 | 6.026 | 6.745 | 7.464 | 8.183 | 8.902 |
| 3.01 a 3.50 UMA | 3.953 | 4.756 | 5.559 | 6.361 | 7.164 | 7.967 | 8.770 | 9.573 |
| 3.51 a 4.00 UMA | 4.016 | 4.882 | 5.747 | 6.613 | 7.479 | 8.345 | 9.211 | 10.077 |
| 4.01 UMA en adelante | 4.241 | 5.331 | 6.422 | 7.513 | 8.603 | 9.694 | 10.784 | 11.875 |

  El renglón sale del salario base de cotización: hasta 1 SM el primero; si no, según cuántas UMA
  son (con el salario mínimo de 2026, todo el que gana más del mínimo cae arriba de 2.5 UMA).
- **Gobierno** (cuota social): solo hasta 4 UMA, por día cotizado: $10.75, $10.00, $9.25,
  $8.50, $7.75, $7.00 y $6.25 por renglón (montos de la ley; se actualizan con la inflación, así
  que la estimación queda un poco corta). Arriba de 4 UMA, nada.

**Cálculo** (puro, `lib/core/afore.dart`):
- Salario base de cotización diario ≈ sueldo mensual bruto × 12 ÷ 365 × 1.0493 (aguinaldo de 15
  días y prima vacacional del 25 % sobre 12 días de vacaciones, lo mínimo de ley), topado a 25 UMA.
- Aportación obligatoria de un mes = salario base × 365 ÷ 12 × (2 % + cesantía del patrón de ese
  año + 1.125 %) + cuota social × 365 ÷ 12. Más la aportación voluntaria mensual que capture.
- **Proyección** mes a mes desde hoy hasta el mes en que cumple la edad de retiro (65 por defecto;
  60 también se puede, cesantía): saldo = saldo × (1 + r) + aportaciones del mes, con r = (1 +
  rendimiento real anual)^(1/12) − 1. Si ya pasó esa edad, el saldo de hoy.
- **Pensión estimada** = el saldo al retiro repartido en pagos mensuales hasta los 85 años con el
  mismo rendimiento (fórmula de anualidad: saldo × r ÷ (1 − (1 + r)^−n)). Es aproximada: no es la
  renta vitalicia ni el retiro programado que calcula la aseguradora o la AFORE.
- **¿Y si aportas más?:** la misma proyección con $500, $1,000 o $2,000 más al mes (o otro
  monto): saldo y pensión, y cuánto más.

**Datos guardados** en `settings` (sin cambio de esquema; entran al respaldo como todos los
ajustes): `afore_balance` (centavos), `afore_balance_date`, `afore_salary` (sueldo mensual bruto
en centavos), `afore_birth` (fecha de nacimiento), `afore_retire_age` (60 o 65), `afore_return_bp`
(rendimiento real en centésimas de punto, 400 por defecto) y `afore_voluntary` (aportación
voluntaria mensual en centavos). Sin sueldo o sin fecha de nacimiento no hay proyección. "Borrar
todo" los borra (son datos, no ajustes).

**Pantallas:**
- **Dinero:** banda **AFORE** después de Deudas y tarjetas (se consulta menos). Sin datos: "Calcula cuánto tendrías
  para tu retiro" con el botón "Calcular". Con datos: el saldo ("al 30 nov") y "A los 65: ≈ $X al
  mes". Tocarla abre la pantalla AFORE.
- **AFORE** (`AforeScreen`): arriba "A los 65 tendrías ≈ $X" y "≈ $Y al mes hasta los 85" (pesos
  de hoy); banda **Cada mes entra** (tu patrón, tú, el gobierno si aplica y lo voluntario, con
  "En 2030 tu patrón aportará el 11.875 %" si aún no llega); banda **¿Y si aportas más?** (chips
  +$500, +$1,000, +$2,000 y "Otro"); banda **Tus datos** (saldo y su fecha, sueldo, edad, edad de
  retiro, rendimiento, voluntaria) con "Editar"; al pie, la nota de qué no incluye, que se
  necesitan 60 años y semanas cotizadas (875 en 2026, suben cada año) y que conviene revisar el
  estado de cuenta.
- **Editor** (`AforeEditorSheet`): saldo y su fecha (del estado de cuenta), sueldo mensual bruto,
  fecha de nacimiento, edad de retiro (60 | 65), rendimiento real (%, 4 por defecto) y aportación
  voluntaria al mes (opcional).

## 5r. Recordatorio diario y bloqueo con huella (fase 21; pedido el 7-dic-2026)

Abraham pidió los pendientes de "Fuera de v1" y eligió: bloqueo con **la huella o el bloqueo del
teléfono** (sin PIN propio que olvidar).

**Recordatorio diario** (avisos de §5e, mismo `ReminderScheduler`):
- Todos los días a las **21:00** (hora editable en Ajustes): "¿Ya anotaste tus gastos de hoy?".
  Hoy no se recuerda si ya se registró algo a mano hoy (`loggedToday`: un movimiento con
  `created_at` de hoy que no registró solo un fijo ni una compra a meses o a abonos; puede tener
  otra fecha). Se programan los de hoy a 35 días, como los demás avisos, y se reprograman con
  cada cambio (registrar algo quita el de hoy).
- Tocarlo abre $ con la captura de un gasto encima (`kCapturePayload = 'gasto'`,
  `AppState.captureJump`; el widget de la fase 24 usa lo mismo).
- Ajustes > Avisos: interruptor "Registrar tus gastos" (`reminders_daily`, encendido si falta) y
  "Hora del recordatorio" (`daily_reminder_time`, "21:00"; selector de hora).

**Bloqueo** (`local_auth` 3.x con `local_auth_android` para los textos en español; usa el
BiometricPrompt de AndroidX, sin GMS; `MainActivity` hereda de `FlutterFragmentActivity`):
- Ajustes > **Seguridad** (solo si hay `LockGateway`): "Bloquear con huella" (`app_lock`, `'1'` =
  encendido; **apagado** si falta). Encenderlo pide la huella para confirmar; si el teléfono no
  tiene huella ni bloqueo de pantalla, no se enciende y lo explica. "Pedirla de nuevo al volver a
  la app": Al salir, **1 minuto** (por defecto) o 5 minutos (`app_lock_after`, en segundos).
- Al abrir la app con el bloqueo encendido empieza bloqueada. Al volver a primer plano se bloquea
  si estuvo fuera (desde `onHide`) al menos ese tiempo. No cuenta el tiempo mientras se pide la
  huella ni mientras la propia app abre otra pantalla de Android: selector de archivos, permiso de
  notificaciones, instalador y ajuste de "apps desconocidas" (`AppState.whileExternal`).
- La pantalla de bloqueo (`LockGate` en `MaterialApp.builder`) tapa todo, también hojas y
  diálogos, sin quitar lo de abajo (al desbloquear sigue donde estaba). Pide la huella sola al
  aparecer; si la cancela, botón "Desbloquear". El diálogo es del sistema: huella y, si falla, el
  PIN, patrón o contraseña del teléfono.
- Si el teléfono ya no tiene ningún bloqueo: "Entrar y quitar el bloqueo" (cualquiera entra al
  teléfono, así que no protege nada).
- No cifra la base de datos ni oculta la vista previa de Recientes; los avisos siguen llegando.
  El tema de arranque no es AppCompat: en Android 8 o menos el diálogo podría fallar (el Pura 70
  usa uno más nuevo).
- Lo de Android va detrás de `LockGateway` (`lib/data/lock_gateway.dart`) para probarlo con un
  doble (`FakeLock`).

## 5s. Exportar a Excel de verdad (.xlsx) (fase 22; pedido el 7-dic-2026)

Además del CSV (que se queda), Ajustes > Exportar a Excel tiene **"Libro de Excel de 2026"** y
**"Libro de Excel con todo"**: un `.xlsx` real que abre en Excel con formato, sin pasos extra.

- **Escritor propio** (`lib/data/xlsx.dart`, sin dependencias): un .zip (deflate de `dart:io`,
  CRC-32 propio) con el XML mínimo de Office Open XML: `[Content_Types].xml`, `_rels/.rels`,
  `xl/workbook.xml` (+ rels), `xl/styles.xml` y una hoja por pestaña con texto en línea
  (`inlineStr`). Celdas con tipo: texto, número, fecha (`DateTime`, número de serie de Excel con
  formato `dd/mm/yyyy`), moneda (`Cents`, número con formato `"$"#,##0.00`) y porcentaje
  (`Percent`, `0.0%`). Encabezado en negritas con fondo verde claro, fijo al desplazar y con
  filtro; filas de totales en negritas; anchos de columna. Nombres de hoja sin `[]:*?/\`, de 31
  caracteres como máximo y sin repetir.
- **Hojas** (`lib/data/xlsx_report.dart`, `XlsxExport`):
  1. **Movimientos:** las mismas filas y columnas del CSV (`CsvExport.table`, compartidas), con la
     fecha como fecha y los montos como pesos.
  2. **Por mes:** mes, ingresos, gastos, ingresos menos gastos, % de ahorro (vacío sin ingresos),
     apartado neto (apartados − retiros), gasto fijo, variable y único; fila Total. Del año: sus
     12 meses; con todo: del primer al último mes con movimientos.
  3. **Por categoría:** solo gastos; categoría y subcategoría (en el orden de la app) con una
     columna por mes (del año) o por año (con todo), más Total; fila Total.
  4. **Cuentas y deudas** (solo si hay): saldo de hoy de cada cuenta activa, "Tienes", lo que
     falta de cada deuda abierta, "Debes" y "Neto (tienes menos debes)".
- Nombre: `CuentasClaras-2026.xlsx` o `CuentasClaras-todo-2026-12-07.xlsx`; se guarda con el
  selector de archivos (`FileGateway`, tipo
  `application/vnd.openxmlformats-officedocument.spreadsheetml.sheet`).
- Revisado con openpyxl (el formato lo abre Excel); las pruebas descomprimen el archivo y revisan
  el XML.

## 5t. Gastos en otra moneda (fase 23; pedido el 7-dic-2026)

Abraham eligió **"Gastos en otra moneda"**: capturar, p. ej., 20 USD (viajes, compras en línea) y
que la app lo guarde en pesos con el tipo de cambio que él pone. No hay cuentas en otra moneda ni
tipo de cambio automático (sin internet ni servicios).

**Esquema v10** (migración en `onUpgrade`, sin borrar nada):

```sql
ALTER TABLE txns ADD COLUMN currency TEXT;          -- 'USD'…; NULL = pesos
ALTER TABLE txns ADD COLUMN foreign_cents INTEGER;  -- el monto en esa moneda, en centésimas
ALTER TABLE txns ADD COLUMN rate_e4 INTEGER;        -- pesos por 1 unidad × 10,000 (17.85 = 178500)
```

- `amount_cents` **sigue en pesos** (= `pesosFromForeign(foreign_cents, rate_e4)`, redondeado al
  centavo): totales, Libre, cuentas, tarjetas, Análisis y presupuestos no cambian nada.
- Monedas (`kCurrencies`, `lib/core/currency.dart`): USD, EUR, CAD, GBP, JPY (sin decimales) y CNY.
  Funciones puras: `pesosFromForeign`, `parseFxRate` ("17.85", "17,85", hasta 4 decimales),
  `formatFxRate` ("17.85"), `formatForeign` ("20.00 USD", "1,500 JPY") y `fxRateLabel`.
- **Captura:** en "Más opciones", lista **Moneda** (Pesos mexicanos por defecto) en gastos e
  ingresos sueltos (no en apartados, compras a meses o a abonos, fijos nuevos ni cobros). Con otra
  moneda: el monto lleva el código ("USD") en lugar de "$", aparece **Tipo de cambio** ("1 USD =
  $", trae el último usado de esa moneda, `fx_rate_USD` en `settings`) y la línea "Son $357.00 en
  pesos". Sin tipo de cambio no se guarda. El resumen plegado dice la moneda. Al editar, el monto
  sale en la otra moneda.
- **Movimientos:** el renglón agrega "· 20.00 USD".
- **CSV y Excel:** si algún movimiento exportado está en otra moneda, se agregan las columnas
  "Moneda original", "Monto original" y "Tipo de cambio" (`CsvExport.table`); si no, quedan como
  antes. El respaldo JSON las lleva solas.

## 5u. Widget de la pantalla de inicio (fase 24; pedido el 7-dic-2026)

Abraham eligió **"Libre y botón de gasto"**: "Te queda el 62 %", una barra, "Libre: $9,300 · cobro
≈ 30 oct" y el botón **+ Gasto**.

- **Android** (`LibreWidget.kt`, `res/layout/widget_libre.xml`, `res/xml/widget_libre_info.xml`,
  colores en `values/widget.xml` y `values-night/widget.xml`): un `AppWidgetProvider` sin
  paquetes extra (RemoteViews con TextView, ProgressBar y Button). No calcula nada: pinta lo que la
  app guardó en sus `SharedPreferences` (`cuentas_claras_widget`). Fondo de cristal claro (oscuro
  en modo oscuro), esquinas de 24; título en ámbar si queda menos del 20 % y en rojo si te pasaste.
  Tocar el widget abre la app; **+ Gasto** la abre con la captura de un gasto encima.
- **Texto** (puro, `lib/state/home_widget_data.dart`, `homeWidgetData`): lo mismo que la barra de
  $ (§5g): "Te queda el X %" y "Libre: $X · cobro ≈ 30 oct"; "Te pasaste por $X"; "Aún no entra
  nada"; sin periodos, "Registra tu último cobro". Se actualiza después de cada cambio y al volver a
  la app, solo si cambió lo que muestra (`_syncHomeWidget`). Si la app no se abre, el widget se
  queda con lo último.
- **Canal** `cuentas_claras/widget` (`MainActivity.kt`, `HomeWidgetGateway`): `update` guarda y
  repinta; `takeLaunchAction` da "gasto" si el botón abrió la app; con la app abierta, el botón
  llega por `onNewIntent` como `action`. "gasto" usa lo mismo que el recordatorio diario
  (`kCapturePayload`, `captureJump`, §5r). Con el bloqueo encendido, primero se desbloquea.
- **Ajustes > Widget:** "Mostrar cifras en el widget" (`widget_amounts`, encendido si falta);
  apagado, el widget solo dice "Cuentas Claras" y el botón (con el bloqueo encendido lo advierte:
  las cifras se ven aunque la app esté bloqueada). Cómo ponerlo: mantener presionada la pantalla de
  inicio, Widgets, Cuentas Claras.
- Pruebas con `FakeHomeWidget`; lo de Kotlin se comprueba al compilar el APK en GitHub y en el
  teléfono.

## 5v. Ver y descargar desde la PC por Wi-Fi (fase 25; pedido el 7-dic-2026)

Abraham eligió **"Ver y descargar por Wi-Fi"**: sin internet, sin cuentas ni nube. La PC solo lee;
no se captura desde ahí.

- **Ajustes > Tu PC > Ver en la PC** abre `PcScreen`: prende un servidor HTTP en el teléfono
  (`PcServer`, `lib/data/pc_server.dart`, `dart:io`, puerto **8765** o el siguiente libre) y
  muestra "1. En el navegador de tu PC abre: http://192.168.1.20:8765" (las IPv4 privadas del
  teléfono, la del Wi-Fi primero; `localNetworkAddresses`) y "2. Escribe este código: 482 913".
  Sin Wi-Fi lo dice. Mientras está abierta, la pantalla no se apaga (canal
  `cuentas_claras/screen`, `FLAG_KEEP_SCREEN_ON`); al salir de ella (o si la app se bloquea, §5r)
  el servidor se apaga y la PC ya no ve nada.
- **Entrar:** código de 6 dígitos al azar (`Random.secure`), se aceptan espacios. Bien escrito,
  el navegador recibe una cookie de sesión (`cc`, 32 bytes al azar, `HttpOnly`,
  `SameSite=Strict`). 5 intentos equivocados cambian el código. "Cambiar código" lo cambia y saca
  a los navegadores que ya entraron; "Salir" en la página cierra esa sesión. Sin sesión solo se ve
  la página del código: todo lo demás regresa ahí.
- **Panel** (HTML hecho a mano sin scripts, `lib/state/pc_page.dart`; claro y oscuro según la
  PC; todo el texto escapado): lo de $ ("Te queda el X %", libre y próximo cobro, igual que el
  widget), Tienes, Debes y Neto (con cuentas o deudas), el mes (‹ Anterior · octubre 2026 ·
  Siguiente ›, `?mes=2026-10`): entró, gastaste, ingresos menos gastos, apartado neto, por
  categoría principal con su presupuesto y barra, y todos sus movimientos (con la moneda original,
  §5t); y el año mes por mes con total. Datos de `AppState.pcDashboard`; para ver lo nuevo se
  recarga la página.
- **Descargas** (`/descargar?que=…&anio=…`, `AppState.pcDownload`): Excel del año y con todo
  (§5s), CSV del año y el respaldo `.json` (el mismo de "Guardar respaldo"; desde la fase 28
  descargarlo cuenta como último respaldo, §5y).
- **Seguridad:** encabezados `Cache-Control: no-store`, `X-Frame-Options: DENY`,
  `Content-Security-Policy` sin scripts, `Referrer-Policy: no-referrer`. Es HTTP sin cifrar dentro
  de la red de la casa; en redes públicas no conviene usarlo (se dice en la pantalla). El cuerpo
  del formulario se lee hasta 2 KB.
- Pruebas: el servidor de verdad en `127.0.0.1` con puerto libre (código, sesión, descargas, 404,
  cambiar código, salir, intentos), el HTML (escapado, enlaces) y la pantalla con un servidor
  falso.

## 5w. Interfaz más sencilla (fase 26; pedido el 22-dic-2026)

Abraham pidió "una interfaz un poco más sencilla, reduciendo el ruido visual, y que las funciones
sean más accesibles y se puedan entender". No se quita ninguna función ni cambia ningún cálculo
(salvo los dos arreglos del final). Donde esta sección contradiga a otra sobre cómo se ve algo,
manda esta.

**Reglas para todo lo nuevo:**
- Una pantalla contesta una pregunta y tiene **una sola cifra grande**.
- **El color avisa.** Rojo solo para lo que hay que atender (te pasaste, saldo negativo, se venció,
  borrar). En listas y saldos un gasto va en el color normal del texto; un ingreso, en verde; un
  apartado, en verde azulado. Las gráficas conservan sus colores por significado.
- Montos **sin ".00"** cuando son pesos cerrados (`formatMoneyShort`), en todas las pantallas. Con
  centavos: archivos exportados y diálogos que confirman un monto.
- Todo botón de acción lleva **nombre**; un ícono solo se usa para lo universal (buscar, atrás,
  engrane, ‹ ›).
- Un dato sale **una vez** por pantalla.
- Fondo de cristal (§5k) más tranquilo: manchas al 12 % en claro y 16 % en oscuro, y paneles más
  opacos, para que el texto se lea sin competir.

**Navegación:** la barra no cambia (desde la fase 32, la pestaña de Inicio es solo el símbolo $,
§5ab). El botón flotante dice lo que hace y hace siempre lo mismo:
**"+ Gasto"** en $, Movimientos y Dinero; **"+ Fijo"** en Fijos. Agregar cuenta y agregar deuda son
botones con nombre al final de su banda en Dinero.

**$ (Inicio):** avisos; lo libre ("Te queda el X %", barra, "Libre: $X · próximo cobro ≈ …");
**cuatro accesos** con ícono y nombre (**Me pagaron**, **Ahorrar**, **Pagos fijos**, **Todo**);
**Próximos pagos** (3, cada uno con un círculo a la izquierda para marcarlo como pagado, "Ya lo
pagué" de §5f); y una sola tarjeta **Tu dinero** con tres renglones: Tienes, Debes y Ahorro (con su
barra contra la meta), que abren Dinero y Ahorros.

**"¿Qué quieres hacer?"** (`FeaturesScreen`, acceso **Todo**): el índice de la app. Todas las
funciones con ícono, nombre y una línea que explica para qué sirven, en cinco grupos (Registrar,
Pagos y deudas, Mi dinero, Ver cómo voy, Mis datos y la app), con buscador que no distingue acentos
y entiende sinónimos ("tdc", "excel", "msi"). Tocar una la abre. **Regla: toda función nueva se
agrega a `lib/ui/features.dart`.**

**Captura:** Gasto / Ingreso / Ahorro **arriba y siempre a la vista** (en un movimiento nuevo
reemplaza al título). La fecha y el concepto van en una cinta a la vista (§5aj); "Más opciones" tiene
tipo, repetir, moneda y deuda. El selector de categorías es el de §5ad.

**Movimientos:** los totales del mes son los filtros: tres recuadros **Entró**, **Salió** y
**Ahorro**; tocar uno muestra solo eso y tocarlo de nuevo quita el filtro (reemplaza Todo / Gastos /
Ingresos / Ahorro). Cada renglón: nombre, categoría y monto; ya no dice "Variable" (sí "Fijo",
"Único", la deuda o la moneda). El total de cada día va en gris. Con una categoría elegida solo queda
el recuadro de su tipo; se quita con la x de su etiqueta.

**Fijos:** cada fijo en dos renglones: nombre y "Mensual · mié 21 oct" (frecuencia y próximo pago).
La banda "Cada mes (equivalente)" se llama **Resumen de cada mes**.

**Dinero:** Transferir es un botón con nombre. La banda se llama **Tarjetas y deudas** y son
renglones (no tarjetas dentro de una tarjeta) con lo que toca hacer: "Paga $1,850 antes del 3 nov",
"Faltan 8 pagos · termina en mayo 2027", y su barra. Ya no se repite "Debes en total" en la banda
(está arriba). Sin cuentas pero con deudas, arriba dice "Debes en total $12,000" en vez de un neto
negativo en rojo.

**Análisis > Mes:** la tarjeta dice **Balance del mes** (lo que entró menos lo que salió y
apartaste; antes "Disponible", que se confundía con Libre), con Entró, Salió y Apartaste, la barra
de lo gastado, el % de ahorro contra la meta y, en el mes actual, "Con tus fijos pendientes el mes
cerraría en ≈ $X". **Por categoría** muestra solo las principales; tocar una con subcategorías las
despliega, con "Ver los movimientos de …" al final (las que no tienen abren Movimientos, como
antes). Si te pasaste en alguna, la principal lo dice: "Te pasaste $35 en Restaurantes".

**Ajustes:** un menú corto con el estado de cada cosa (Categorías y presupuestos, Meta de ahorro,
Avisos, Respaldo, Excel y PC, Seguridad y widget, Versión, Borrar datos); cada renglón abre su
página (`SettingsScreen(page: …)`).

**Arreglos de cálculo:**
- `pendingFixedInMonth`: un ingreso de cobro manual (§5f) solo está pendiente si su día es
  **después de hoy**; antes el sueldo ya cobrado se volvía a sumar.
- La barra de una categoría principal compara contra su presupuesto **solo lo gastado en las
  subcategorías que tienen presupuesto** (`CategoryGroupSpend.budgetedSpent`); antes la renta, sin
  presupuesto, la pintaba de rojo. También en el panel de la PC.

## 5x. Buscar en todo el historial y gastos frecuentes (fase 27; pedido el 27-dic-2026)

**Búsqueda.** Antes solo buscaba en el mes a la vista ("llantas" de octubre no salía en diciembre).
- En Movimientos, al escribir algo en Buscar se busca en **todos** los movimientos, sin importar el
  mes. Sin escribir nada sigue el mes. Mientras se busca, en lugar de ‹ mes › dice "12 movimientos en
  todo tu historial"; Entró, Salió y Ahorro suman lo encontrado ("¿cuánto llevo en llantas?") y
  siguen filtrando, igual que la categoría. Los días de otro año dicen el año. Cerrar la búsqueda
  regresa al mes.
- Se busca en el concepto, la categoría completa ("Vehículo › Seguro"), el monto y con qué se pagó
  (cuentas y tarjeta) (`searchText`); además, un mes o un año **completos** limitan por fecha
  ("gasolina octubre", "llantas 2025"). Todas las palabras deben coincidir. El texto de cada
  movimiento se arma una vez por cambio de datos (`AppState.searchTexts`), no en cada letra.

**Gastos frecuentes** (puro, `lib/state/frequent.dart`):
- Frecuente = un gasto anotado a mano al menos **2 veces en los últimos 60 días** con la misma
  categoría, el mismo concepto (sin acentos ni mayúsculas) y el mismo monto. No cuentan fijos,
  mensualidades o abonos, otra moneda, abonos a deudas ni categorías archivadas. Hasta 6: primero los
  más repetidos. No hay lista que mantener: lo que se deja de comprar se va solo.
- En la captura de un gasto nuevo, debajo del monto: "Frecuentes: un toque los registra" con un botón
  por cada uno ("Café $45"). **Un toque** lo registra con la fecha elegida (hoy), la misma
  categoría, concepto, tipo y cuenta o tarjeta que la última vez (si esa cuenta ya no está, la
  principal) y cierra la hoja con "Café: $45 registrado" y **Deshacer**. **Mantener presionado** llena
  la hoja para cambiar algo antes de guardar. Al escribir un monto se pliegan.

## 5y. Respaldo fuera del teléfono (fase 28; pedido el 27-dic-2026)

El respaldo automático (§5e) queda en el mismo teléfono: si se pierde, se pierde todo. Lo que se
investigó (27-dic-2026, soporte de Huawei): la **copia de seguridad en la nube de Huawei no guarda
los archivos descargados** y solo incluye los datos de algunas apps de terceros, así que no cubre
esta app; en cambio, desde "Compartir" se puede "Guardar en Huawei Drive". Una subida automática a la
nube pediría cuenta y contraseña dentro de la app o servicios de Google: no se hizo.

- **Enviar respaldo** (`sendBackup`): abre "Compartir" de Android con el `.json` completo (el mismo de
  "Guardar respaldo"), para mandarlo a Huawei Drive, al correo, a WhatsApp… Está en Ajustes >
  Respaldo ("Enviar respaldo fuera del teléfono", primero), en el aviso de respaldo de Inicio (en
  lugar de "Guardar respaldo") y en el índice de funciones.
- Android no dice si de verdad se mandó: al regresar, la app pregunta "¿Ya quedó fuera del teléfono?"
  y solo con "Sí, ya quedó" lo anota como último respaldo. "Todavía no" deja el aviso.
- **Descargar el respaldo desde la PC** (§5v) ahora sí cuenta como último respaldo (cambia lo que
  decía §5v): ya está fuera del teléfono.
- El archivo no va cifrado: la página lo dice ("mándalo solo a un lugar tuyo").
- Android: canal `cuentas_claras/share` (`ShareGateway`, `MainActivity.kt`): copia el archivo a
  `cacheDir/share` (borra los de días anteriores) y lo presta con el `FileProvider` de las
  actualizaciones (`ACTION_SEND` con permiso de lectura). Sin permisos ni paquetes nuevos.

## 5z. Comparar con meses anteriores (fase 29; pedido el 27-dic-2026)

Banda **"Comparado con noviembre"** en Análisis > Mes, entre el balance y "Por categoría". Puro en
`lib/state/compare.dart` (`compareMonth`):

- **Mes en curso:** cuenta los gastos de los dos meses **hasta el día de hoy** ("Llevas $600 más que
  en noviembre a estas alturas."). El último día del mes, y en los meses cerrados, los dos completos
  ("Gastaste $4,190 menos que en noviembre."). Si el anterior es más corto, va completo.
- **Donde más cambió:** hasta 3 categorías principales (con lo de sus subcategorías) que cambiaron $50
  o más, de mayor a menor: "Comida · $1,900, antes $1,300 · $600 más" con una flecha. Sin rojo: gastar
  más que antes no es por sí mismo un error (§5w). Tocar una abre sus movimientos.
- **Tu promedio de 3 meses** (hasta el mismo día), si hay tres completos.
- **Cuándo no sale:** en meses futuros, sin gastos en ninguno de los dos, o si el mes anterior no se
  anotó completo: el primer movimiento anotado a mano (los que registran solos los fijos con fechas
  pasadas no cuentan) debe ser del día 5 o antes. Así el mes en que empezó a usar la app no parece
  barato.

## 5aa. Metas de ahorro con nombre y fecha (fase 30; pedido el 27-dic-2026)

Además de la meta general de ahorro (% de lo que entra, §5g), que sigue igual: metas para algo en
concreto (un viaje, la moto, emergencias) con su monto y, opcional, para cuándo.

**Esquema v11** (migración en `onUpgrade`, sin borrar nada):

```sql
CREATE TABLE goals(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  target_cents INTEGER NOT NULL,
  target_date TEXT,                          -- opcional
  opening_cents INTEGER NOT NULL DEFAULT 0,  -- "ya tenía para esto"; no mueve ningún saldo
  closed INTEGER NOT NULL DEFAULT 0,         -- terminada
  created_at TEXT NOT NULL
);
ALTER TABLE txns ADD COLUMN goal_id INTEGER;       -- apartado para la meta o retiro de ella
ALTER TABLE recurring ADD COLUMN goal_id INTEGER;  -- sus apartados generados la heredan
```

- **Lo que lleva** = lo que ya tenía + apartados con esa meta − retiros con esa meta. La meta solo
  etiqueta apartados y retiros: todo lo de §5c y §5o (lo libre, saldos, % de ahorro) sigue igual.
- **Cuánto por quincena** (puro, `lib/state/goals.dart`): lo que falta ÷ las quincenas (§5d) que
  empiezan hasta la fecha; la actual cuenta si aún no se aparta nada para la meta en ella. Se sugiere
  redondeado hacia arriba a pesos. Si la meta tiene apartados fijos activos, se descuentan los pagos
  que de verdad van a hacer de mañana a la fecha (un fijo puede empezar después o terminar antes):
  "Vas bien: con tu apartado fijo lo tendrás el 31 dic" o "Además de tu apartado fijo,
  aparta $500 por quincena…". Sin fecha: "Te faltan $12,000". Vencida: "La fecha ya pasó: te faltan
  $X" (sin rojo). Juntada: "¡Ya lo juntaste!".
- **Ahorros** (`SavingsScreen`): "Tus metas" debajo del total, cada una con su %, barra, "$8,000 de
  $20,000" y qué toca; "Nueva meta"; las terminadas, plegadas. Tocar una abre su pantalla
  (`GoalScreen`): **Apartar** (la captura con el monto sugerido, la categoría y la meta: solo
  Guardar), **Retirar**, **Apartar en automático** (abre el editor de fijos ya lleno:
  quincenal, desde la siguiente quincena y hasta su fecha, con lo que falta entre los pagos que
  caben), su historial, editar y **Terminar meta**
  (pausa sus apartados fijos; el dinero sigue en el ahorro; se puede reabrir).
- **Captura, fijos y Transferir:** con metas abiertas, en apartados y retiros sale "Para la meta" /
  "De la meta" (opcional). El aviso al guardar dice cómo va: "«Viaje»: llevas $10,000 de $20,000". Los
  renglones y la búsqueda incluyen el nombre de la meta. Con una sola categoría de ahorro, la captura
  ya la trae elegida.
- **Eliminar** una meta desliga sus apartados, retiros y fijos (no se borran). "Borrar todo" sí borra
  las metas. El respaldo JSON incluye `goals` (uno de antes de la v11 se restaura igual); el CSV y el
  Excel no cambian.
- **Arreglo:** editar una mensualidad o un abono (§5p) ya no lo separa de su compra (`plan_id` se
  perdía al guardar).

## 5ab. Plan para salir de deudas y pestaña $ (fase 32; pedido el 28-dic-2026)

**Pestaña $:** en la barra, Inicio es solo el ícono `attach_money_rounded` (30), centrado y sin
texto (`_HomeDestination` en `home_shell.dart`); el lector de pantalla y el tooltip siguen diciendo
"Inicio". Las demás pestañas no cambian.

**Plan de deudas** (puro, `lib/state/payoff.dart`; pantalla `DebtPlanScreen`). Contesta: ¿cuándo
termino?, ¿a cuál le doy primero? y ¿cuánto gano si doy más? No mueve dinero ni crea movimientos: es
una estimación que se recalcula con cada cambio.

**Esquema v12** (migración en `onUpgrade`, sin borrar nada):

```sql
ALTER TABLE debts ADD COLUMN pay_cents INTEGER;  -- lo que le paga al mes a mano; NULL = no se ha
                                                 -- dicho; 0 = tarjeta que paga completa cada mes
```

En `settings`: `debt_extra` (lo que da de más cada quincena, en centavos; si no existe, aún no usa el
plan) y `debt_order` (`interest` | `small`). Son datos: "Borrar todo" los quita; van en el respaldo.

**Cómo se paga cada deuda:**
- Con un fijo ligado activo o abonos de tienda: **sola**, con sus fechas.
- Si no: lo que dijo que le paga al mes (el último día del mes; en una tarjeta configurada, en sus
  fechas límite) o, en préstamos y meses sin intereses con número de pagos, lo que falta ÷ los pagos
  que faltan. Si no se sabe, la app **pregunta** (`DebtPaySheet`).
- **Tarjeta** configurada y al corriente: se da por hecho que la paga completa. No cobra intereses,
  así que queda **fuera del plan** (abajo, "La pagas completa cada mes", con cuándo terminan sus
  compras a meses). Atrasada, sin configurar o marcada "Solo una parte": entra al plan.

**Intereses:** solo de tarjetas que no se pagan completas y de préstamos con tasa: saldo × tasa ÷ 360 ×
días × 1.16 (IVA). El saldo de un préstamo ya incluye sus intereses; con la tasa, lo que se debe hoy es
el valor presente de los pagos que faltan (`loanPrincipal`), y por eso adelantar ahorra. Sin tasa, el
plan ofrece "Agregar la tasa de X".

**Reparto:** lo que da de más va a la **primera** de la lista; al terminarla, lo que le pagaba pasa a la
siguiente. "Como vas" es sin dar de más ni pasar nada. Orden: **Más intereses** (por defecto; una
tarjeta sin tasa va primero y los empates, la más chica) o **Más chica**; se puede elegir solo si
cambia algo, y dice la diferencia ("Pagas ≈ $175 menos que empezando por la más chica"). La quincena
actual cuenta mientras no haya dado a mano lo de más; lo ya dado se descuenta (`handPaidIn`), también
si con eso terminó una. Se calcula hasta 40 años: más que eso es "Así no terminas".

**Pantalla**, en este orden: "Terminas de pagar en **septiembre 2027**" con "9 meses antes que como vas
y pagas ≈ $3,367 menos de intereses"; lo que falta por decir; "¿Cuánto más puedes dar cada quincena?"
(Nada, $200, $500, $1,000, Otro) con lo que suele sobrarle por periodo (`averageLeftover`, hasta 3
cerrados); qué toca esta quincena ("Da $500 a Moto" con **Registrar pago**, que abre el pago con el
monto puesto); las deudas en su orden; las tarjetas que paga completas; y la nota de que es una
estimación y de pedir que los adelantos de un préstamo se vayan a capital. Tocar una deuda cambia
cuánto le paga (si se paga sola, abre su detalle).

**Entradas:** "Plan para salir de deudas" al final de la banda Tarjetas y deudas de Dinero (solo si hay
algo que adelantar; en uso dice "Terminas en …") y en "¿Qué quieres hacer?".

**Al liquidar** una deuda con el plan en uso y otras por pagar, la app ofrece sumar lo que le pagaba
(la mitad de lo de un mes, en pesos cerrados) a lo que da de más cada quincena.

## 5ac. Compras a meses en la captura y crédito de Mercado Libre (fase 33; pedido el 28-dic-2026)

Abraham dijo que no había forma adecuada de registrar un gasto a meses sin intereses. Sí existía
(§5p), pero escondida: solo salía al elegir en "Pagado con" una tarjeta que ya tuviera día de corte.
También tiene un crédito de Mercado Libre que solo cuenta si lo usa, y lo usaría **para comprar a
meses** (no para recibir dinero en efectivo).

**Captura:** debajo del monto, en todo gasto, **De contado | A meses** (`txn-msi`). A meses:
- **Pagado con** lista solo tarjetas y créditos; viene el de la última compra a meses (`usualCredit`).
  Sin ninguno: botones "Mi tarjeta de crédito" y "Crédito de Mercado Libre o tienda", que lo agregan
  sin salir de la captura (`showNewDebt`); con alguno, "Agregar otra tarjeta o crédito". A una
  tarjeta sin día de corte se le pide ahí mismo ("Poner día de corte").
- Con un crédito: **¿Cada cuándo se paga?** Mensual (por defecto), Quincenal o Semanal; viene como en
  su última compra (`storeFrequencyOf`), y la fecha del primer pago se puede cambiar.
- **¿A cuántos meses?** 3, 6, 9, 12, 18, 24 u **Otro**; si no es mensual, número de abonos.
- **El monto es** Toda la compra | Lo de cada mes (total = monto × número).
- **¿Qué compraste?** y **¿Cuándo la compraste?** a la vista; no hay "Más opciones".
- Abajo, lo que se va a guardar (`newPlanText`): "12 mensualidades de $500 · la primera en el corte
  del 12 nov". Si pasa de lo disponible lo avisa, sin impedir guardar.
- Volver a "De contado" regresa a la cuenta o tarjeta de antes. Elegir un crédito de tienda o app en
  "Pagado con" de contado pasa solo a "A meses".
- **Cambiar un gasto ya registrado:** al editar uno suelto de contado también sale el selector; al
  guardar, la compra lo reemplaza (`insertPlan(replacingTxn:)`, en una transacción). No sale en
  pagos, mensualidades, los de un fijo, los de otra moneda ni los intereses de un corte.

**Compra que ya se venía pagando:** si hay pagos con fecha antes de hoy, el interruptor "Ya pasaron 3:
anotarlas como gasto". Apagado (así viene si la compra es de hace más de 31 días) se dan por pagadas:
sin gasto ni efecto en periodos pasados, y solo cuenta lo que falta. Encendido (así viene en una
reciente) se registran con su fecha. Esquema **v13** (migración en `onUpgrade`, sin borrar nada):

```sql
ALTER TABLE plans ADD COLUMN prior INTEGER NOT NULL DEFAULT 0;  -- pagos ya hechos al anotarla, sin gasto
```

`generated` empieza en `prior`; el saldo de un crédito resta lo ya pagado (`priorCents`).

**Crédito de Mercado Libre:** es el tipo `'store'` de §5p, que ahora se llama **"Crédito de tienda o
app"** y acepta un **límite** opcional ("Tu línea de crédito"). Sin compras dice "No debes nada ·
disponible $10,000": no suma a Debes, no entra al plan de deudas y no da avisos. Cada compra ocupa la
línea y cada pago la libera. Con pagos mensuales se dice "mensualidad" y "Faltan 6 pagos"; quincenal o
semanal, "abono".

**Otras entradas:** "Agregar compra a meses" en la pantalla Tarjeta (banda A meses, siempre a la
vista) y, en "¿Qué quieres hacer?", "Compra a meses sin intereses" y "Crédito de Mercado Libre o de
tienda".

**Arreglo:** una compra a meses de hace varios cortes se saltaba los de antes del primer ciclo
guardado y terminaba meses después (`installmentCuts`).

## 5ad. Selector de categorías en cuadrícula (fase 34; pedido el 28-dic-2026)

A Abraham le parecía feo el recuadro que siempre estaba a un lado de las categorías (el lugar de las
subcategorías, vacío hasta abrir una). Pidió algo "más estético, minimalista pero funcional".
Reemplaza las dos listas de §5n en la captura y en el editor de fijos (`CategoryPicker`,
`lib/ui/widgets/category_picker.dart`):

- **Eligiendo:** las principales en una cuadrícula de íconos en círculo con su nombre debajo, sin
  bordes; cuatro por renglón (tres con la letra grande), todas a la vista: nada se desplaza dentro
  del selector.
- **Subcategorías:** tocar una principal que las tiene llena su círculo de color y las despliega como
  pastillas **justo debajo de su renglón**, sobre un tono suave de su color con una punta que la
  señala. Ese panel solo existe mientras hay una abierta; tocarla otra vez lo cierra. Las que no
  tienen subcategorías se eligen de un toque.
- **Recientes:** arriba, en pastillas, a un toque; ya no se ocultan al abrir un grupo (nada brinca
  bajo el dedo).
- **Elegida:** todo se pliega en un renglón: ícono, "Consultas", "Salud" y **Cambiar**, que regresa a
  la cuadrícula con su grupo abierto. Al editar un movimiento sale así desde el principio, igual que
  la única categoría de ahorro.
- Lo que se despliega se acomoda solo para que no quede debajo de Guardar o del teclado. Animaciones
  de 220 ms (con "reducir animaciones", de golpe; `AnimatedSize` no admite duración cero).
- No cambian las reglas de §5n: abrir otra principal deja la elección pendiente y guardar así dice
  "Elige una subcategoría".

## 5ae. Calendario de pagos con proyección (fase 35; pedido el 28-dic-2026)

Contesta: ¿qué me van a cobrar y cuánto me quedaría cada día? No guarda nada: se calcula
(`lib/state/calendar.dart`, puro) y se ve en `CalendarScreen`, que se abre con "Ver calendario" al
final de Próximos pagos de $ y desde "¿Qué quieres hacer?".

**Qué sale en cada día** (de mañana en adelante; lo de hoy ya se registró al abrir):
- Gastos fijos, apartados fijos, mensualidades y abonos (los mismos de Próximos pagos).
- Ingresos fijos que se registran solos.
- El **próximo cobro estimado** (§5f, la misma fecha que dice $) y, después, los días habituales del
  fijo de cobro manual (no se repite uno a 5 días o menos del estimado).
- De cada tarjeta configurada: su fecha límite (con lo pendiente o, la del ciclo abierto, lo que
  lleva) y su corte. Son informativos: esas compras **ya se contaron** como gasto, así que no bajan la
  proyección. Una fecha límite que ya pasó sin pagarse sale hoy.

**Proyección** ("te quedarían $X"), solo de hoy al día antes del próximo cobro estimado:
- Hoy = lo del periodo sin contar pendientes (ingresos + lo que pasó − gastos − apartado neto).
- Cada día resta sus gastos y apartados fijos, mensualidades y abonos, y suma los ingresos fijos que
  se registran solos. Sin ingresos por llegar, el último día es igual a **Libre** (§5f).
- Supone que no gasta en nada más y la pantalla lo dice.

**Pantalla:** arriba "Llegas a tu próximo cobro con $X" (o, en rojo, "Te faltarían $X antes de tu
próximo cobro") y "Si no gastas en nada más · ≈ 30 oct"; si algún día antes queda en negativo, avisa
cuál. Luego ‹ octubre 2026 › (del mes actual a 12 meses adelante), la cuadrícula (empieza en domingo,
como el selector de fecha, y sin las semanas que ya pasaron) con lo que se paga cada día, el día de
cobro en verde y un punto de la tarjeta; en rojo solo los días en que faltaría dinero. Tocar un día lo
explica abajo: "Te quedarían
$X" y su lista. El círculo de un pago es el "Ya lo pagué" de Próximos pagos (`PaymentRow`,
`confirmPayEarly`). Sin periodos, el calendario sale igual, sin proyección.

## 5af. Me deben (fase 36; pedido el 28-dic-2026)

Lo contrario de una deuda con una persona. Prestar **no es un gasto** y que le paguen **no es un
ingreso**: no cambian ingresos, gastos, % de ahorro ni Análisis. Pero el dinero sí se va y regresa, así
que cambian lo **libre** y el saldo de la cuenta.

**Esquema v14** (migración en `onUpgrade`, sin borrar nada):

```sql
CREATE TABLE lendings(                       -- quién le debe
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,                        -- "Juan", "Mi hermana"
  opening_cents INTEGER NOT NULL DEFAULT 0,  -- lo que ya le debía al anotarlo; no mueve nada
  opening_date TEXT NOT NULL,
  due_date TEXT,                             -- cuándo quedó de pagar (opcional)
  note TEXT
);
CREATE TABLE lending_moves(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  lending_id INTEGER NOT NULL,
  date TEXT NOT NULL,
  kind TEXT NOT NULL,                        -- 'lend' (presté) | 'collect' (me pagó) | 'forgive' (ya no me lo paga)
  amount_cents INTEGER NOT NULL,             -- con signo: prestar sube lo que debe; lo demás lo baja
  account_id INTEGER,                        -- de cuál salió o a cuál entró
  note TEXT,
  created_at TEXT NOT NULL
);
```

- **Te debe** = lo que ya debía + Σ movimientos (puro, `lib/state/lendings.dart`). En $0 está pagado: no
  hay un estado aparte que guardar.
- **Libre:** prestar lo baja y cobrar lo sube, en el periodo de su fecha (`lentOut`). No, si el dinero
  salió o entró de una cuenta de ahorro o inversión: ese no era para gastar. Lo dado por perdido no
  mueve nada (ya se había restado al prestarlo). Cuenta igual en lo que pasa de un periodo a otro y en
  la proyección de §5ae.
- **Cuenta:** prestar sale de ella y cobrar entra; viene la principal (§5o).
- **Anotar** (`LendingEditorSheet`): "¿Quién te debe?", monto y **Se lo presto ahora | Ya me debía**. Lo
  primero registra el préstamo (fecha y cuenta); lo segundo solo pone el saldo, sin mover lo libre ni
  cuentas. Opcional: "¿Cuándo quedó de pagarte?" y una nota.
- **Pantalla de cada persona** (`LendingScreen`): "Te debe $X", cuánto ha pagado y su fecha; **Me pagó**
  (con lo que falta ya puesto; no acepta de más), **Le presté más**, su historial (tocar uno lo corrige
  o lo borra), editar y **Ya no me va a pagar** (deja lo que falta en $0). Al pagar todo pasa a "Ya te
  pagaron" y regresa si le presta más.
- **Dinero:** banda "Me deben" con cada quien y lo que falta ("quedó de pagar el 15 nov"; en rojo si ya
  pasó) y "Anotar un préstamo". **No suma** a Tienes ni al neto: es dinero que aún no tiene.
- **$:** el renglón "Te deben" en Tu dinero solo si alguien le debe.
- **Aviso** a las 9:00 del día en que quedó de pagar ("Hoy quedó de pagarte Juan: $500"), con el mismo
  interruptor de los pagos; tocarlo abre su pantalla. También sale en el calendario, sin sumarlo.
- **Otros:** el respaldo JSON incluye las dos tablas; el CSV y el Excel, sus movimientos (tipo "Me
  deben") y "Te deben" en Cuentas y deudas; la PC, el total; "Borrar un mes" borra los de ese mes y
  "Borrar todo", todo. Borrar a una persona borra su historial (lo libre se recalcula) y lo avisa.

## 5ag. Dividir un ticket (fase 37; pedido el 28-dic-2026)

Una compra con cosas de varias categorías: $1,200 en el súper, $200 de medicinas y $150 de ropa.

**Esquema v15:** `ALTER TABLE txns ADD COLUMN split_id INTEGER` (el id de su primera parte; NULL = no se
dividió). Cada parte es un movimiento normal con la misma fecha, concepto, tipo y cuenta o tarjeta:
así los totales, presupuestos, Análisis, ciclos de tarjeta, CSV y Excel salen bien sin cambiar nada.

- **Captura:** en un gasto de contado, al elegir la categoría sale debajo **Dividir en varias
  categorías**. El monto
  sigue siendo el total; se agregan partes (monto y categoría, `SplitPartSheet`) y la categoría
  principal **se queda con el resto**: "Despensa: $850 (lo que queda)". Las partes deben sumar menos que
  el total. Tocar una la cambia; la x la quita; sin partes vuelve a ser un gasto normal.
- No se ofrece a meses, en otra moneda, en un fijo que se repite, ni en un abono a una deuda.
- **Movimientos:** cada parte es un renglón en su categoría ("Medicinas · de un ticket de $1,200"), para
  que los filtros y las sumas cuadren. Tocar cualquiera abre el **ticket completo**; borrar una borra
  todo el ticket y lo dice, con "Deshacer".
- Las partes no cuentan como gastos frecuentes (§5x). Guardar es una sola transacción
  (`Repository.saveSplit`).

## 5ah. Suscripciones (fase 38; pedido el 28-dic-2026)

Siguen siendo gastos fijos (§5): se registran solas. Lo nuevo es verlas juntas y enterarse si suben.

**Esquema v16:** `ALTER TABLE recurring ADD COLUMN subscription INTEGER NOT NULL DEFAULT 0`. La migración (y
restaurar un respaldo de antes) marca los gastos fijos de la categoría Suscripciones y sus
subcategorías. En el editor de fijos, interruptor **Es una suscripción** (solo gastos): viene encendido
al elegir una categoría de ese grupo, hasta que se toque.

- **Pantalla** (`SubscriptionsScreen`): "Pagas **$548 al mes**" y "≈ $6,576 al año"; cada una con su
  frecuencia y próximo cobro, de la más cara a la más barata al mes ("≈ $75 al mes" si no es mensual),
  y las pausadas aparte. "Agregar suscripción" abre el editor ya listo. Tocar una lo edita.
- **Subió o bajó** (puro, `lib/state/subscriptions.dart`, `priceChange`): compara lo que cuesta ahora con
  el último cobro registrado con otro monto, de los últimos 13 meses (para alcanzar el cobro pasado de
  una anual): "Subió $30 en octubre (antes $219)" o, si aún no se cobra así, "Sube $30 en el próximo
  cobro (antes $219)". Menos de $1 no cuenta. Arriba, si aplica: "En el último año subieron $50 al mes".
- **Cuando sube:** al corregir el monto de su último cobro registrado, la app pregunta "¿Netflix ahora
  cuesta $249?" y, si sí, cambia el fijo ("Solo esta vez" no). Al cambiar el monto en el editor, el
  mensaje dice cuánto es al año: "Netflix subió $30: $360 más al año". El aviso de un día antes (§5e)
  agrega "Subió $30 desde el último cobro" en el primero con el precio nuevo.
- **Entradas:** en Fijos, al final de Gastos fijos, "Suscripciones: $548 al mes" (si hay alguna), y en
  "¿Qué quieres hacer?".

## 5ai. Separar el dinero (fase 39; pedido el 29-dic-2026)

A Abraham le costaba saber, al cobrar, qué parte de sus pagos se queda en la tarjeta (débito), qué parte
pasa a otra cuenta y qué parte en efectivo. Los "lugares" son sus **cuentas** (§5o): no hay etiquetas
aparte que mantener.

**Marcar** ("¿De dónde sale?"): cada gasto fijo sale de una cuenta (`recurring.account_id`; sin marcar,
la principal) o se carga a una tarjeta de crédito (`recurring.debt_id`). Lo que abona a otra deuda solo
elige cuenta y la sigue abonando. Se marca en el editor de fijos o todo de una vez en `PaySourcesScreen`:
gastos fijos, compras con crédito de tienda y con qué cuenta se paga cada tarjeta. Solo cambia los
próximos pagos.

**Esquema v17** (migración en `onUpgrade`, sin borrar nada):

```sql
ALTER TABLE debts ADD COLUMN account_id INTEGER;  -- tarjeta: con qué cuenta se paga; NULL = la principal
CREATE TABLE payment_marks(                       -- palomitas de lo que no es fijo
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  kind TEXT NOT NULL,                             -- 'card' (estado de cuenta) | 'plan' (abonos de tienda)
  ref_id INTEGER NOT NULL,                        -- card_cycles.id | plans.id
  quincena TEXT NOT NULL,                         -- 'plan': su quincena; 'card': vacía
  amount_cents INTEGER NOT NULL,
  created_at TEXT NOT NULL,
  UNIQUE(kind, ref_id, quincena)
);
```

**Reparto** de una quincena (puro, `lib/state/placement.dart`, `placementFor`), por lugar:
- Cada gasto fijo con su parte de la quincena (§5d); usa **la misma palomita** de Fijos. Lo que se carga
  a una tarjeta de crédito se guarda en la cuenta con la que se paga esa tarjeta.
- Los apartados fijos, en su cuenta de ahorro.
- El estado de cuenta pendiente de cada tarjeta configurada, completo, en la quincena de su fecha
  límite. Se le resta lo ya palomeado para los fijos cargados en ese corte (`alreadySetAside`), para no
  pedir dos veces el mismo dinero; un pago parcial se toma primero de eso. Si el monto sube después de
  palomearlo, falta la diferencia.
- Los abonos de tienda sin registrar que caen en la quincena, completos.
- Lo vencido sin pagar sale en la quincena que toca; una que ya pasó solo muestra sus fijos.
- Orden: donde le pagan (`paydayAccountId`), las demás para gastar, ahorro y lo que no tiene cuenta.
- **La quincena que toca** (`payQuincena`): la actual o, si le pagaron hasta 5 días antes, la siguiente.
  Es la que abren Fijos y esta pantalla; al registrar un cobro vuelven a ella.

**Pantalla "Separa tu dinero"** (`PlacementScreen`): "Te falta separar $X" con su barra y una tarjeta por
lugar: cuánto y qué hacer ("Déjalo aquí", "Pásalo de BBVA débito", "Retíralo de BBVA débito") y sus pagos
con palomita (mantener presionado un fijo anota otro monto). **Ya lo separé** palomea todo lo de ese lugar;
en otra cuenta o en efectivo, **Ya lo pasé** / **Ya lo retiré** abre Transferir con todo puesto y
palomea al guardar (así su saldo queda bien). A una de ahorro no se ofrece transferir: contaría como
apartado. Palomear no registra gastos ni mueve lo libre. Sin cuentas, explica para qué agregarlas.

**Entradas:** en la quincena de Fijos, "Cuánto dejar en cada lugar" con el resumen ("BBVA débito $434 ·
Efectivo $3,000"); al registrar "Me pagaron", si hay algo por separar en dos lugares o más; y en "¿Qué
quieres hacer?". En Fijos, cada pago que no sale de donde le pagan dice de dónde.

**Otros:** al pagar una tarjeta, "Desde" trae su cuenta. Borrar o archivar una cuenta regresa a la
principal los fijos, abonos y tarjetas que la usaban. Borrar una compra o una deuda borra sus palomitas;
"Borrar todo" también. El respaldo JSON las incluye (uno de antes de la v17 se restaura igual).

## 5aj. Fecha y concepto a la vista en la captura (fase 40; pedido el 29-dic-2026)

La fecha y el concepto estaban escondidos en "Más opciones". Abraham los quiere a la vista, como una
cinta debajo de "Pagado con" y sin perder lo minimalista. Cambia lo que §5f, §5w y §6 dicen de "Más
opciones".

- **La cinta** (`_dateAndNote`, en gastos, ingresos y ahorro): **Hoy · Ayer · Otra fecha · Concepto**, en
  un renglón de 360 dp (con letra grande, dos). "Otra fecha" abre el calendario y, elegida, dice cuál
  ("5 oct"). **Concepto** al tocarlo se vuelve el campo para escribirlo, debajo de la cinta; si ya tiene
  texto (al editar o desde un frecuente) sale abierto.
- **A meses:** la misma cinta debajo de "Pagado con", con "¿Cuándo la compraste?" y el campo "¿Qué
  compraste?" siempre abierto, porque le da nombre a la compra.
- **Más opciones** queda para el tipo, repetir, la moneda y la deuda ("Variable" plegado). No sale si no
  hay nada que elegir (un retiro de ahorro).
- **Pastilla común** (`OptionPill`): sin borde, blanca translúcida; elegida, con el tono suave de los
  demás selectores. La usan las categorías, las fechas de todas las hojas (`DateChips`) y las opciones de
  una compra a meses.

## 6. Pantallas

Barra inferior (`NavigationBar` con `PageView`; se desliza entre pestañas), desde la fase 18
(§5o): **$ · Movimientos · Dinero · Análisis** ("$" es Inicio y solo lleva ese símbolo, sin texto,
§5ab); Ajustes con el engrane de $; Fijos dentro de Movimientos (selector Movimientos | Fijos).

**Captura (hoja inferior, desde "+ Gasto" de Inicio, el + de Movimientos y Ahorros)**
- En gastos, debajo del monto, **De contado | A meses** (§5ac).
- A la vista: Gasto / Ingreso / Ahorro (`SegmentedButton`), monto grande con teclado numérico y foco
  automático, categorías en cuadrícula (§5ad), "Pagado con" (o "Entra a", "De" y "A"; §5p), la cinta
  con la fecha (Hoy por defecto, selector en español) y el concepto opcional (§5aj) y Guardar.
- Más opciones: tipo Variable (por defecto) / Único / Fijo, con una línea de ayuda que cambia según
  el tipo; moneda; deuda ligada.
- Si elige Fijo en un movimiento nuevo: interruptor "Repetir automáticamente" (encendido) y
  frecuencia. Al guardar crea el fijo (empieza en la fecha elegida) y su primer movimiento.
- En un gasto de contado con la categoría elegida, **Dividir en varias categorías** (§5ag).
- Al editar: botón Eliminar. Aceptar "1234.5", "1,234.50" o "12,5" como montos válidos.

**Inicio (periodo abierto):** ver §5g. Avisos de respaldo (≥15 movimientos y sin respaldo hace 30
días o nunca) y "¿Ya te pagaron?", barra general de lo que te queda, barra de ahorro, próximos pagos
en pequeño; todo de cristal. Botón flotante "+ Gasto".

**Movimientos:** mes seleccionado, Entró / Salió / Ahorro como filtros (§5w), filtro por categoría y
búsqueda en todo el historial (sin distinguir acentos, §5x). Lista agrupada por día con total del
día ("Hoy", "Ayer", "Sáb 17 oct").
Tocar edita; mantener presionado borra con "Deshacer" (quita el elemento de la lista en memoria
*antes* de borrar en BD).

**Fijos (pestaña, bandas plegables, §5g):** la quincena con sus palomitas; listas de gastos, ingresos
y apartados fijos con frecuencia ("Quincenal · días 15 y último", "Anual · 5 de marzo"), próximo
pago ("Cobro manual · próximo: …" en los de cobro manual) y monto, pausados atenuados; Deudas; y los
totales mensuales equivalentes (ingresos fijos, gastos fijos, lo que queda para variables). Editor
con nombre, tipo, monto, categoría, frecuencia, primer pago, fecha de fin opcional, "Cobro manual"
(ingresos), pausar y eliminar.

**Suscripciones (desde Fijos y el índice de funciones, §5ah):** cuánto suman al mes y al año, y si
alguna subió.

**Separa tu dinero y ¿De dónde sale? (desde Fijos, al cobrar y el índice de funciones, §5ai):** cuánto va
en cada cuenta y en efectivo, y marcar con qué se paga cada cosa.

**Deudas (banda en Fijos, fase 3b):** arriba el total adeudado; por deuda: nombre, tipo, restante
por cubrir, barra de avance, y según el tipo "faltan N pagos · termina en mayo 2027" o "usado 45 %
del límite". Detalle con su historial y acciones (abonar, pagar tarjeta, actualizar saldo,
liquidar). En la captura, un gasto se puede ligar a una deuda ("Abono a…" / "Con tarjeta…").

**Ahorros (se abre desde la barra de ahorro de Inicio y desde Dinero):** ver §5f; "Tus metas" y la
pantalla de cada una (§5aa); con cuentas, "Tienes ahorrado" y sus cuentas de ahorro (§5o).

**Dinero (fase 18, §5o):** neto, Cuentas, Ahorro e inversión, Deudas y tarjetas, Me deben (§5af),
AFORE (§5q),
archivadas; pantalla de cada cuenta con su historial, Transferir y Actualizar saldo. Al final de las
deudas, el **Plan para salir de deudas** (§5ab).

**Análisis > Mes (mes seleccionado, ‹ octubre 2026 ›, tocar el mes abre un selector de mes/año;
lo que antes estaba en Inicio):**
- "Comparado con …": cuánto más o menos que el mes anterior y en qué (§5z).
- Tarjeta del mes: Disponible (ingresos − gastos), ingresos, gastos, barra de "has gastado el X %
  de lo que entró", % de ahorro contra la meta (20 % por defecto, editable).
- En el mes actual: "Faltan fijos por $X; al cerrar el mes quedarían $Y".
- Gasto por tipo: barra apilada Fijo/Variable/Único con montos.
- Por categoría: gastado vs presupuesto con barra verde/ámbar/roja; tocar abre Movimientos filtrado.

**Análisis > Año (año seleccionado):** tarjetas de ingresos, gastos, ahorro, % ahorro, gasto promedio
mensual (dividido entre meses con datos, no entre 12, porque empieza a usarla en octubre) y mes
más caro. Gráficas: barras agrupadas ingresos vs gastos por mes; barras apiladas por tipo; dona por
categoría (7 mayores + "Otras") con lista y %; línea de ahorro acumulado (hasta el mes actual si es
el año en curso). Tabla compacta mes por mes. Tooltips táctiles con montos completos.

**Calendario de pagos (desde Próximos pagos de Inicio, §5ae):** con cuánto llega al próximo cobro y qué
se paga cada día.

**¿Qué quieres hacer? (acceso Todo de Inicio, §5w):** todas las funciones con una línea que las
explica, por grupo y con buscador; tocar una la abre.

**Ajustes (engrane de Inicio, §5m; menú y páginas, §5w):** Categorías (pestañas Gastos/Ingresos/Ahorro; crear, editar, borrar; si
tiene movimientos se **archiva** en lugar de borrar), meta de ahorro (deslizador 0–50 %), avisos
("¿Ya te pagaron?", "Un día antes de cada pago" y "Tarjeta de crédito"), Guardar respaldo (.json),
Restaurar respaldo (confirmar: reemplaza todo), Exportar a Excel (libro .xlsx del año o de todo,
§5s, y .csv del año o de todo, UTF-8 con BOM para que Excel respete acentos), "Último respaldo:
hace N días", **Seguridad** (bloqueo con huella, §5r), el recordatorio diario y su hora (§5r),
**Widget** (§5u), **Tu PC** ("Ver en la PC", §5v), **Versión y actualizaciones** (§5i, con la nota
"Tus datos se guardan solo en este teléfono") y, hasta abajo, **Borrar datos** (§5j).

Diseño: limpio, números grandes y legibles, colores fijos por significado en las gráficas (ingreso
verde, gasto rojo, fijo azul, variable ámbar, único morado) en claro y oscuro; en listas y saldos el
gasto va en color normal y el rojo solo avisa (§5w). Pensado para una mano en un teléfono de ~390 dp
de ancho: nada debe desbordar, tampoco con la letra del teléfono al 140 %.

## 7. Arquitectura sugerida

```
lib/
  main.dart                 abre BD, AppState.init(), runApp
  app.dart                  MaterialApp, tema, localización, AppScope (InheritedNotifier)
  core/      dates.dart  money.dart  recurrence.dart  periods.dart  quincena.dart
             card_cycles.dart  updates.dart  afore.dart  currency.dart  (puro)
  data/      models.dart database.dart seed.dart repository.dart backup.dart (CSV)
             xlsx.dart (escritor .xlsx)  xlsx_report.dart  pc_server.dart
             reminder_scheduler.dart  auto_backup_gateway.dart  file_gateway.dart  share_gateway.dart
             update_gateway.dart  lock_gateway.dart  home_widget_gateway.dart
  state/     app_state.dart  stats.dart  period_stats.dart  quincena_plan.dart  debts.dart
             card_stats.dart  reminders.dart  accounts.dart  plans.dart
             home_widget_data.dart  pc_page.dart  frequent.dart  compare.dart  goals.dart
             payoff.dart (plan de deudas)  calendar.dart  lendings.dart
             subscriptions.dart  placement.dart
             (puros salvo app_state)
  ui/        home_shell.dart (PageView de 4 pestañas)  theme.dart
             features.dart (índice de funciones, §5w)
             backup_actions.dart  update_actions.dart  reset_actions.dart
             screens/ summary ($), movements_hub (Movimientos | Fijos), movements, recurring,
                      money (Dinero), account, analysis + month_view, settings, debts_view
                      (banda), savings, goal, categories, debt_detail, debt_plan, card, afore,
                      pc, calendar, lending (Me deben), subscriptions,
                      placement (Separa tu dinero), pay_sources (¿De dónde sale?),
                      features (¿Qué quieres hacer?)
             sheets/  txn_editor, payday_sheet, recurring_editor, debt_editor, category_editor,
                      card_cycle_sheet, account_editor, transfer_sheet, plan_sheet,
                      afore_editor, goal_editor, debt_pay_sheet, lending_editor,
                      split_part_sheet
             widgets/ glass, collapsible_section, period_switcher, category_avatar,
                      category_picker, txn_tile, charts, common, payment_source_field,
                      goal_widgets, payment_row, set_aside_tile, option_pill,
                      lock_gate
android/…/kotlin/…/  MainActivity.kt (canales)  LibreWidget.kt (widget)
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
- Fase 11: límites de periodos (cierre del abierto el día anterior y apertura del nuevo; cobro con
  fecha pasada, también dentro de un periodo cerrado; editar la fecha y borrar el cobro; no dos el
  mismo día ni a futuro); lo que pasó en cadena (sobrante pasado, sobrante a ahorro deja 0,
  faltante negativo, cambiar un movimiento de un periodo cerrado); Libre (pendientes antes del
  próximo cobro estimado, promedio de duración, 15 días sin historial); "Ya lo pagué" no se repite
  al generar ni al reactivar; el cobro manual no se genera solo; "¿Ya te pagaron?" (cuándo sale y
  cuándo no); migración v4→v5 sin pérdida de datos (mismos conteos y totales, primer periodo en el
  último sueldo, quincenales a cobro manual); restaurar un respaldo v4 hace lo mismo; el respaldo
  incluye periodos. Widget: 4 pestañas, Más y sus 4 pantallas, "Me pagaron" y la captura plegada
  sin desbordes.
- Fase 12: Inicio (cuánto queda en %, "Te pasaste por", barra de ahorro contra la meta, próximos
  pagos y "Ya lo pagué" desde ellos, cristal, sin desglose ni últimos movimientos); deslizar cambia
  de pestaña; borrar manteniendo presionado y deshacer; la quincena en Fijos (parte, palomear,
  plegar); las bandas se pliegan y se recuerdan; quincena y palomitas de §5d (pruebas de la fase 9
  de vuelta).
- Fase 13 (tarjeta): corte el mismo día y al día siguiente; diciembre a enero; día 31 en meses
  cortos; fecha límite en fin de semana; fecha límite editada que no se pisa; cambio de días o de
  día de corte; los datos iniciales de Abraham (corte 12-oct pagado con $0.00, ciclo abierto 13-oct
  al 12-nov, 32 días para pagar, solo el aviso de corte); monto real que manda; pago parcial y
  completo; adelanto con solo estimado (resta y pasa el sobrante); adelanto de $1,000 + compras de
  $2,500 + real de $1,500 = $1,500; ciclo A real $2,500 con pago de $3,000 y B con su real
  completo; ciclo sin pagar al siguiente corte (con estimado se suma, con real queda incluido; con
  alerta); real de $0.00 sin avisos; gasto registrado que se pasa a la tarjeta; primer ciclo por
  capturar; compras sin registrar que no son gasto; el pago no es gasto en totales, categorías,
  año ni Libre; saldo en Deudas; aviso de Inicio dentro y fuera de los 16 días; migración v5→v6 y
  respaldo v5; pantalla Tarjeta, configuración en el editor, interruptor en la captura y pago.
- Fase 14: versiones (x.y.z con o sin "v", número por número, ilegible = vieja); respuesta de
  GitHub (APK de esa versión, sin tamaño, sin https, borrador, previa, etiqueta rara); revisión
  (más nueva, igual, vieja, ninguna, error sin anotar la revisión), automática (al abrir siempre,
  al volver una vez al día, apagada), cerrar el aviso por versión, descargar e instalar (avance,
  falla sin instalar, estado limpio), permiso de instalar; borrar un mes (solo ese mes, cobro con
  su periodo, pagos de deudas, fijos que no se regeneran, mes vacío), borrar todo (categorías de
  fábrica, ajustes conservados), respaldo de seguridad (nombre, fuera de la rotación, se restaura,
  si falla no se borra); widgets de Ajustes (buscar, instalar, al día, sin internet, sin permiso),
  aviso de Inicio y "Ahora no", borrar un mes y borrar todo (BORRAR), y el cristal (un fondo para
  las pestañas, hojas con desenfoque).
- Fase 15: barras que se llenan desde 0, se deslizan al cambiar, se recortan fuera de rango y
  aparecen de golpe con "reducir animaciones"; el porcentaje que sube; la barra apilada que crece
  en proporción; Inicio sin `BackdropFilter` y con el fondo en su capa; la revisión automática sin
  reconstrucciones de más; el periodo calculado una vez por cambio o por día.
- Fase 16: Ajustes con el engrane y Atrás, 4 pestañas, engrane solo en Inicio, transiciones tipo
  iPhone, la hoja sin desenfoque mientras sube y con desenfoque al terminar.
- Fase 17: instalación nueva con los grupos y sus subcategorías; migración v6→v7 con datos
  (renombradas que conservan id y presupuesto, generales usadas que quedan como "Otros" o sin
  paréntesis, no usadas borradas, propias al final, movimientos y fijos intactos); respaldo v6 que
  se agrupa al restaurar; "Borrar todo" deja la lista nueva; etiqueta y recientes; filtro de una
  principal con sus subcategorías; presupuesto por subcategoría y total por grupo; dona por
  principal; primera subcategoría que se lleva los movimientos y el presupuesto; pasar
  movimientos; borrar o archivar un grupo; CSV con subcategoría. Widgets: captura en 2 toques
  (error sin subcategoría, recientes, editar), filtro y búsqueda por grupo, Categorías (árbol,
  agregar subcategoría, pasar movimientos, grupo sin presupuesto propio).
- Fase 18: saldo (inicial + lo fechado desde ese día, sin lo que no tiene cuenta, pagos de deudas
  desde la cuenta), rendimiento estimado, GAT, tipo de transferencia, lo apartado sin cuenta; la
  principal (la primera para gastar, cambiarla, al archivar pasa a la siguiente; una de ahorro no
  lo es); cuenta por defecto en fijos generados, "Me pagaron" y apartados fijos, sin cuenta en
  compras con tarjeta; transferir (apartado, retiro, neutra; borrar una mitad borra las dos);
  actualizar saldo (rendimiento o ajuste, no es ingreso); pasar lo apartado ("ya están" y
  "súmalos"); Tienes, Debes y Ahorro; borrar un mes y borrar todo; respaldo con cuentas, respaldo
  v7 sin ellas; CSV con la columna Cuenta; migración v7→v8. Widgets: agregar cuenta en Dinero y
  verla en $, la captura con la principal y otra cuenta, transferir y actualizar saldo, la oferta
  de pasar lo apartado, Fijos dentro de Movimientos.
- Fase 19: fechas de mensualidades (corte del ciclo de la compra, compra el día de corte y al día
  siguiente, cortes guardados y calculados, día 31) y de abonos (semanal, quincenal, mensual);
  montos con el último ajustado; registro al abrir (no duplica, sube `generated`, nota "3 de 12",
  sin cuenta en tarjeta y con la principal en tienda, borrar uno no lo regenera); la mensualidad
  del ciclo abierto en "Llevas" y las posteriores en lo que debes; saldo de tienda (compras −
  abonos, compra anterior al saldo inicial); pendientes de Libre y Próximos pagos con
  mensualidades y abonos; aviso de abonos un día antes; intereses (gasto ligado al corte que se
  edita y se borra) y su estimado (mínimo, sin pagar, sin tasa); un aviso por tarjeta en $; borrar
  una deuda borra sus compras; "Borrar todo"; respaldo con compras y respaldo v8 sin ellas;
  migración v8→v9. Widgets: "Pagado con" (cuenta, tarjeta, sin cuenta, editar), compra a meses y
  a abonos desde la captura, Entra a y De/A, pantalla Tarjeta con compras y A meses, hoja del
  ciclo con mínimo e intereses, tienda con sus compras, tasa y CAT en el editor.
- Fase 20: renglón de la tabla (hasta 1 SM, por UMA, arriba de 4 UMA), cesantía del patrón por
  año (2026, 2029 y después de 2030), salario base estimado y su tope, cuota social solo hasta 4
  UMA, aportación del mes, proyección (sin rendimiento = suma; con rendimiento; voluntaria; edad
  ya cumplida), pensión con la fórmula de anualidad, "¿y si aportas más?"; datos en ajustes,
  "Borrar todo" los borra y no suman a Tienes ni a Ahorro. Widgets: la banda en Dinero sin y con
  datos, el editor y la pantalla AFORE con sus cifras.
- Fase 21: recordatorio diario (todos los días de hoy a 35 días, hoy no si ya se registró algo a
  mano o ya pasó la hora, a la hora elegida, apagado, lo de un fijo no cuenta, tocarlo abre la
  captura); bloqueo (apagado por defecto, encender con la huella, sin bloqueo en el teléfono no
  se enciende, 1 minuto / al salir / 5 minutos, el selector de archivos no cuenta, empieza
  bloqueada al abrir, entrar y quitarlo sin bloqueo en el teléfono, sin doble no hay bloqueo).
  Widgets: Ajustes (hora y apagado, Seguridad solo con doble), la pantalla de bloqueo que tapa y
  se quita con la huella.
- Fase 22: escritor .xlsx (columnas A…AAA, fecha de Excel, CRC-32, zip que se vuelve a leer,
  partes del libro, tipos y estilos, filtro y panel fijo, nombres de hoja); libro (nombre, año y
  todo, por mes con totales y %, por categoría en el orden de la app, cuentas y deudas);
  exportar desde Ajustes. Revisar un ejemplo con openpyxl cuando cambie el escritor.
- Fase 23: pesos desde otra moneda (redondeo), leer y escribir el tipo de cambio, montos en otra
  moneda; un gasto en dólares en pesos con lo original y el último tipo de cambio; respaldo;
  columnas del CSV solo si hacen falta; migración v9→v10. Widgets: captura en dólares (código en
  el monto, sin tipo de cambio no guarda, "Son $X en pesos", lo recuerda, volver a pesos) y
  editar uno en euros.
- Fase 24: texto del widget (sin periodo, sin cifras, te queda, poco, te pasaste), solo se
  actualiza si cambió, el interruptor de cifras, "+ Gasto" abre la captura.
- Fase 25: servidor (código, sesión con cookie, panel y descargas, 404, código con espacios, 5
  intentos, cambiar código y salir, apagado); HTML (escapado, entrada, panel con enlaces);
  `pcDashboard` y `pcDownload`; pantalla "Ver en la PC" (dirección, código, cambiar, terminar,
  sin Wi-Fi).
- Fase 26: montos sin ".00"; el sueldo de cobro manual ya cobrado no se suma otra vez a la
  proyección (15 y 31, el mismo día, mes futuro); la barra de una principal solo cuenta lo que tiene
  presupuesto. Widgets: el índice de funciones (sin repetidas, buscar por sinónimos y sin acentos,
  **cada función abre lo suyo**, lo que le falta a una lo dice); accesos de $ y Tu dinero; el círculo
  de un próximo pago; el botón flotante por pestaña; Entró, Salió y Ahorro como filtros; el menú de
  Ajustes con sus estados y páginas; letra al 140 % en 360 dp sin desbordes.
- Fase 27: búsqueda por cuenta, mes y año completos; frecuentes (mismo concepto sin acentos,
  categoría y monto; orden; lo que no cuenta; 60 días; máximo 6; registrar uno con la cuenta de la
  última vez, la principal si ya no está, o la tarjeta). Widgets: buscar en todo el historial con su
  total y volver al mes; un toque con "Deshacer", mantener presionado, plegarse al escribir, solo en
  gastos.
- Fase 28: enviar el respaldo (archivo completo que se puede restaurar, se anota solo si dice que
  quedó, si falla lo dice); el aviso de Inicio; descargarlo desde la PC cuenta.
- Fase 29: comparación hasta el mismo día, último día y meses cerrados completos, enero contra
  diciembre, febrero corto, sin mes anterior completo, promedio de 3 meses, las 3 categorías.
- Fase 30: cuánto apartar por quincena (la actual, después de apartar, redondeo, la última, con
  apartado fijo que alcanza o no), sin fecha, vencida, juntada; el primer apartado fijo en un día que
  sirva (febrero); el fijo le suma solo; terminar pausa el fijo; borrar no borra lo apartado; orden;
  Transferir; respaldo con metas y v10 sin ellas; migración v10→v11. Widgets: crear, apartar con el
  monto sugerido, retirar, dejarlo fijo, terminar, editar, eliminar, la captura solo en ahorro, letra
  grande. Editar un abono conserva su compra.
- Fase 32: plan de deudas (lo que se libera pasa a la siguiente, dar de más, un extra que se reparte
  entre dos, intereses mes por mes, un pago que no alcanza, préstamo con tasa: como va paga lo mismo y
  adelantar ahorra, los dos órdenes, sin saber cuánto paga); con sus deudas (fijo ligado, lo ya dado en
  la quincena, tarjeta completa / en parte / atrasada / sin configurar, tienda, préstamo sin fijo, lo
  que se libera al liquidar, lo que suele sobrar); respaldo y v11 sin la columna; migración v11→v12.
  Widgets: la pestaña $ sin texto ni casa y centrada, del dato que falta al plan, el orden, registrar
  el pago, otro monto, tarjeta en parte, sin deudas, la tasa de un préstamo, sumar lo que se libera,
  letra grande.
- Fase 33: crédito sin usar (no es deuda ni entra al plan), compra que ocupa la línea y pagos que la
  liberan, compra que ya se venía pagando (con crédito y con tarjeta: solo lo que falta, sigue en la
  que toca), la de hoy no cuenta como pasada, cortes de antes del primer ciclo, cambiar a meses un
  gasto de contado, crédito y frecuencia sugeridos, aviso "mensualidad", respaldo y v12 sin la
  columna, migración v12→v13. Widgets: sin tarjetas agrega el crédito y compra, volver a "De contado",
  otro número y monto de cada mes, compra vieja con el interruptor, tarjeta sin día de corte, editar
  un gasto, una mensualidad no se divide, el crédito en Dinero y su disponible, desde Tarjeta, letra
  grande.
- Fase 34: selector de categorías: solo la cuadrícula sin nada abierto (sin recuadro ni listas que se
  desplacen), subcategorías debajo de su renglón y una abierta a la vez, a la vista con el teclado
  abierto, plegado al elegir y "Cambiar", cambio de tipo, en los fijos, letra grande y "reducir
  animaciones".
- Fase 35: calendario: cada día resta lo suyo y el último es igual a Libre, el ingreso que entra solo,
  el primer día en que faltaría, el cobro estimado sin repetir el habitual, tarjeta informativa (límite,
  corte, vencida sale hoy), mensualidades, sin periodos y con el cobro atrasado. Widgets: con cuánto
  llega, tocar un día, semana en domingo, marcar un pago, otros meses, cuando no alcanza, sin cobros,
  letra grande.
- Fase 36: me deben: prestar baja lo libre y el saldo de la cuenta sin ser gasto, cobrar los sube sin
  ser ingreso, desde una cuenta de ahorro no cambia lo libre, lo que ya debía y lo dado por perdido no
  mueven nada; un periodo cerrado y lo que pasa; avisos y su pantalla; calendario sin sumarlo; borrar un
  mes, a alguien y todo; respaldo y v13 sin las tablas; CSV, Excel y PC; migración v13→v14. Widgets:
  anotar, cobrar de más, pagar todo, darlo por perdido, corregir, la cuenta, letra grande.
- Fase 37: dividir un ticket: las partes suman el total y cada categoría lo suyo, editarlo (cambiar,
  agregar y quitar partes, volver a uno normal), borrar una borra todo y "Deshacer", no son frecuentes,
  con tarjeta suma al corte, respaldo y v14 sin la columna, migración v14→v15. Widgets: pide el total,
  lo que queda, partes de más, tocar cualquiera abre el ticket, cuándo no se ofrece, letra grande.
- Fase 38: suscripciones: suma al mes y al año por frecuencia, orden, pausadas y terminadas aparte;
  subió o bajó (en qué mes, aún sin cobrarse, una anual, centavos que no cuentan), cuánto subieron en
  el año; aviso con lo que subió solo en su primer cobro; el fijo creado desde la captura; respaldo y
  v15 sin la columna, migración v15→v16. Widgets: agregar, desde Fijos, el interruptor según la
  categoría, corregir un cobro pregunta por el precio (y no en uno viejo), letra grande.
- Fase 39: separar el dinero: cada fijo a su lugar (sin marcar, a la principal; donde le pagan, primero;
  lo de ahorro aparte), cuenta archivada; palomear un lugar es lo mismo que en Fijos y no crea
  movimientos; estado de cuenta (su quincena, su cuenta, si sube, pagado, vencido, sin pedir otra vez
  lo ya apartado, pago parcial); abonos de tienda; de cuenta a tarjeta y de vuelta, lo que abona a un
  préstamo; la quincena que toca al cobrar antes; respaldo y v16 sin las palomitas; borrar; migración
  v16→v17. Widgets: desde Fijos, "Ya lo retiré" con Transferir (y cerrarla sin guardar), marcar todo de
  una vez, el editor, al cobrar, sin cuentas, letra grande.
- Fase 40: la cinta debajo de "Pagado con" y antes de "Más opciones"; ayer y con concepto sin abrirlas
  (el campo queda listo para escribir y "Listo" guarda); otra fecha dice cuál; en ingresos, ahorro y a
  meses; al editar; letra grande con el teclado abierto.
- Widget: la app arranca con BD en memoria en pantalla de teléfono
  (`tester.view.physicalSize = Size(1080, 2340)`, `devicePixelRatio = 2.75`), recorre las
  pestañas (y Fijos y Ajustes) y abre la hoja de captura **sin errores de desbordamiento**. Con BD usa
  `tester.runAsync`. Ayudas de `test/support/harness.dart`: `openTab` ('Inicio' es la pestaña $,
  'Fijos' toca el selector de Movimientos, 'Ajustes' el engrane), `scrollDown` (las pestañas
  son un PageView horizontal y `tester.scrollUntilVisible` no sabría qué lista mover), `tapAndSettle`
  (no usa `tester.ensureVisible`, que movería el PageView) y `goBack` (tooltip "Atrás";
  `tester.pageBack()` busca "Back").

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
4. **Compilar en GitHub (forma normal, decidido el 19-oct-2026):** repo `cuentas-claras` en la
   cuenta de Abraham (público desde el 1-dic-2026, §5i). `.github/workflows/apk.yml` corre al subir una etiqueta `vX.Y.Z` (debe coincidir
   con `pubspec.yaml`): analiza, prueba, firma con la llave de los Secrets
   (`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, subidos con
   `tool\subir_llave_github.ps1`) y publica `CuentasClaras-X.Y.Z.apk` en Releases. Entregar =
   commit con la versión nueva, `git tag vX.Y.Z` y `git push origin main vX.Y.Z`. Desde la 1.4.0
   la app instalada encuentra sola el Release nuevo (§5i): **nunca** publiques un Release normal
   con un APK que no esté listo (para probar usa la ejecución manual, que deja un artefacto, o
   márcalo como versión previa).
   Compilar en la PC también sirve: `flutter build apk --release` → renombrar
   `build/app/outputs/flutter-apk/app-release.apk` a `CuentasClaras-<versión>.apk`.
5. Instalar: desde la 1.4.0, Ajustes > Buscar actualización (§5i). A mano: descargar el APK del
   Release desde el navegador del teléfono (repo público, sin iniciar sesión) y abrirlo; o, por
   USB con depuración activada, `adb install -r <apk>` (el `-r` conserva datos). En Huawei puede hacer falta permitir "instalar apps desconocidas" o desactivar
   el Modo Puro temporalmente.
6. Ícono: moneda blanca con palomita sobre `#0F766E` (clásico, adaptable y monocromo). Los PNG
   se generan con `flutter test tool/generate_icon_test.dart --update-goldens` y luego
   `dart run flutter_launcher_icons`. Nombre visible: "Cuentas Claras".

Antes de entregar un APK, prueba en el teléfono que actualizar sobre la versión anterior conserva
los datos.

**Cada cuándo se publica (decidido el 7-dic-2026):** Abraham prefiere **actualizaciones grandes**:
las mejoras se juntan en `main` y se publica una versión solo cuando él lo pide, no después de
cada fase o arreglo. La 1.7.0 (fases 18 a 20 y el selector de categorías) se publicó el
7-dic-2026 y la 1.8.0 (fases 21 a 25, §12) después. La 1.9.0 (fase 26, §5w) se publicó el
23-dic-2026, la 1.10.0 (fases 27 a 31, §13) el 27-dic-2026 y, el 28-dic-2026, la 1.11.0 (fases 32,
§5ab, y 33, §5ac), la 1.12.0 (fase 34, §5ad) y la 1.13.0 (fases 35 a 38, §5ae a §5ah). La 1.14.0
(fases 39, §5ai, y 40, §5aj) se publicó el 29-dic-2026.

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
| 11 | Periodos de cobro a cobro (§5f): esquema v5, "Me pagaron", sobrante/faltante, cobro manual, Libre para gastar, por pagar, Inicio simple, pestaña Más, Ahorros, Análisis Mes/Año, captura plegada; quitar quincena y gasto diario | Pruebas de §8 en verde; migración v4→v5 sin pérdida de datos; APK de prueba (`flutter build apk --profile`) compilado |
| 12 | Rediseño (§5g): 5 pestañas con deslizamiento, Inicio con barras y cristal, bandas plegables, palomitas de quincena en Fijos, Deudas como banda, borrar manteniendo presionado | Pruebas de §8 en verde; APK de prueba compilado; Abraham lo aprueba en el teléfono |
| 13 | Tarjeta de crédito (§5h): esquema v6, ciclos de corte y fecha límite, monto real, pagos que no son gasto (con adelantos y arrastre), pantalla Tarjeta, interruptor en la captura, aviso en Inicio, recordatorios | Pruebas de §8 en verde; migración v5→v6 sin pérdida; release publicado |
| 14 | Actualizaciones dentro de la app (§5i), borrar datos (§5j) y cristal en toda la app (§5k); repo público | Pruebas de §8 en verde; release 1.4.0 publicado; desde ella, la app se actualiza sola |
| 15 | Fluidez de Inicio y barras animadas (§5l) | Pruebas de §8 en verde (la 1.4.1 no se publicó; va dentro de la 1.5.0) |
| 16 | Ajustes en un engrane, 4 pestañas, transiciones tipo iPhone, hojas más ligeras (§5m) | Pruebas de §8 en verde; release 1.5.0 (publicado el 7-dic-2026) |
| 17 | Categorías y subcategorías (§5n): esquema v7, captura en 2 toques con recientes, presupuesto por subcategoría, árbol en Categorías, Movimientos y Análisis, CSV | Pruebas de §8 en verde; migración v6→v7 sin perder movimientos; release 1.6.0 |
| 18 | Cuentas y Dinero (§5o): esquema v8, cuentas manuales con principal, saldo, transferencias (apartado, retiro o neutra), actualizar saldo y rendimiento, lo apartado sin cuenta, barra $ · Movimientos · Dinero · Análisis, Fijos dentro de Movimientos | Pruebas de §8 en verde; migración v7→v8 sin pérdida; release 1.7.0 |
| 19 | Tarjetas completas (§5p): esquema v9, varias tarjetas y créditos de tienda, compras a meses (una mensualidad por corte) y a abonos, compras por ciclo, mínimo, intereses como gasto y su estimado, "Pagado con" desplegable, un aviso por tarjeta | Pruebas de §8 en verde; migración v8→v9 sin pérdida; va en la siguiente versión grande |
| 20 | Calculadora de AFORE (§5q): datos del IMSS 2026 y de la reforma hasta 2030, salario base estimado, proyección en pesos de hoy, pensión estimada, "¿y si aportas más?", banda en Dinero y pantalla AFORE | Pruebas de §8 en verde; release 1.7.0 |
| 21 | Recordatorio diario y bloqueo con huella o el bloqueo del teléfono (§5r) | Pruebas de §8 en verde; APK compilado en GitHub |
| 22 | Exportar a Excel de verdad: libro .xlsx con 4 hojas (§5s) | Pruebas de §8 en verde; ejemplo revisado con openpyxl |
| 23 | Gastos en otra moneda con tipo de cambio (§5t): esquema v10 | Pruebas de §8 en verde; migración v9→v10 sin pérdida |
| 24 | Widget de la pantalla de inicio (§5u) | Pruebas de §8 en verde; APK compilado en GitHub |
| 25 | Ver y descargar desde la PC por Wi-Fi (§5v) | Pruebas de §8 en verde; va en la 1.8.0 |
| 26 | Interfaz más sencilla (§5w): accesos en $, índice de funciones, filtros con los totales, Dinero en renglones, Análisis plegado, Ajustes en páginas, color solo para avisar | Pruebas de §8 en verde; ninguna función menos; va en la 1.9.0 |
| 27 | Buscar en todo el historial y gastos frecuentes (§5x) | Pruebas de §8 en verde |
| 28 | Respaldo fuera del teléfono con "Compartir" (§5y) | Pruebas de §8 en verde; APK compilado; Abraham lo prueba en su Huawei |
| 29 | Comparar con meses anteriores en Análisis (§5z) | Pruebas de §8 en verde |
| 30 | Metas de ahorro con nombre y fecha (§5aa): esquema v11 | Pruebas de §8 en verde; migración v10→v11 sin pérdida |
| 31 | Revisión final y versión 1.10.0 (fases 27 a 30) | Capturas en claro, oscuro y letra al 140 % revisadas; release 1.10.0 publicado |
| 32 | Plan para salir de deudas y pestaña $ sin texto (§5ab): esquema v12 | Pruebas de §8 en verde; migración v11→v12 sin pérdida; va en la siguiente versión |
| 33 | Compras a meses a la vista en la captura y crédito de Mercado Libre (§5ac): esquema v13 | Pruebas de §8 en verde; migración v12→v13 sin pérdida; va en la siguiente versión |
| 34 | Selector de categorías en cuadrícula (§5ad) | Pruebas de §8 en verde; release 1.12.0 |
| 35 | Calendario de pagos con proyección (§5ae) | Pruebas de §8 en verde |
| 36 | Me deben (§5af): esquema v14 | Pruebas de §8 en verde; migración v13→v14 sin pérdida |
| 37 | Dividir un ticket en varias categorías (§5ag): esquema v15 | Pruebas de §8 en verde; migración v14→v15 sin pérdida |
| 38 | Suscripciones (§5ah): esquema v16 | Pruebas de §8 en verde; migración v15→v16 sin pérdida |
| 39 | Separar el dinero por cuenta y efectivo (§5ai): esquema v17 | Pruebas de §8 en verde; migración v16→v17 sin pérdida |
| 40 | Fecha y concepto a la vista en la captura (§5aj) | Pruebas de §8 en verde |

Después de la fase 7, pídele a Abraham que use la app una semana y anote lo que le estorbe antes
de agregar funciones nuevas.

## 11. Plan acordado el 7-dic-2026 (fases 16 a 20)

Abraham pidió 11 mejoras. Orden acordado (cada fase se prueba en el teléfono antes de la
siguiente) y decisiones que ya tomó. Al empezar cada fase, escribe sus reglas en §5 con detalle y
pregúntale lo que falte (las preguntas pendientes están abajo).

| Fase | Qué | Pedido |
|---|---|---|
| 16 | Ajustes en un engrane de Inicio; transiciones más fluidas (§5m) | 6, 11 |
| 17 | **Categorías y subcategorías:** "Hogar → Despensa"; la captura elige categoría y luego subcategoría en 2 toques | 2 |
| 18 | **Cuentas** (débito, efectivo, cajas de ahorro e inversión): saldo de cada una, ingresos y gastos por cuenta, transferencias que no son gasto, "Actualizar saldo", rendimiento estimado con su GAT, total "lo que tienes − lo que debes"; nueva pestaña **Dinero** | 5, 7, 10 |
| 19 | **Tarjetas completas:** varias TDC y departamentales (Liverpool/Palacio como TDC; Coppel con abonos fijos por compra), compras con estado (ciclo actual, por pagar en tal fecha, pagada) y MSI dentro de cada tarjeta ("3 de 12"), en qué fecha se paga cada compra, corte y límite con avisos por tarjeta, CAT y tasa anual para estimar intereses si solo paga el mínimo o no paga | 3, 4, 8, 9 |
| 20 | **Calculadora de AFORE:** saldo (capturado del estado de cuenta), salario, edad, aportaciones obligatorias (suben hasta 2030 por la reforma de 2020; verificar tasas vigentes antes de programar), voluntarias y rendimiento estimado; proyección a los 65 y "qué pasa si aporto $X más" | 5 |

Lo que se mantiene en todas: la estética de cristal (§5k) y la fluidez (§5l, §5m).
El punto 1 (descargar e instalar desde la app) ya está desde la 1.4.0 (§5i); el repo es público
desde el 1-dic-2026.

**Decisiones de Abraham (7-dic-2026):**
- **MSI:** una compra a meses cuenta como gasto **una mensualidad por corte**, no completa el día
  de la compra (así "Libre" no se desploma). Las compras normales con tarjeta siguen contando el
  día de la compra (§5h).
- **Cuentas:** todo ingreso y gasto lleva cuenta; la **principal viene preseleccionada** en la
  captura para que siga igual de rápida. El saldo inicial de cada cuenta es el de hoy (lo pasado
  no lo cambia).
- **Ahorro:** "apartar" pasa a ser **mover dinero a una cuenta de ahorro** (p. ej. la caja de
  Mercado Pago); lo apartado hasta hoy se pasa a una cuenta "Ahorro".
- **Barra:** **$ · Movimientos · Dinero · Análisis** (confirmó el 7-dic-2026 que "$" sustituye a
  Inicio y que ahí va el resumen de deudas, ahorro y dinero en cuentas). Fijos, con sus palomitas
  de quincena, pasa a estar dentro de Movimientos. Dinero reúne cuentas, tarjetas, créditos, ahorro
  e inversión y AFORE.
- **Cuentas (7-dic-2026):** las agrega él a mano; sin cuentas precargadas. Detalle en §5o.

**Preguntas pendientes** (hacerlas al empezar cada fase):
- 17: contestadas (presupuesto por subcategoría; cada movimiento en una subcategoría). La lista de
  §5n la propuso Claude: preguntarle si quiere cambiarla.
- 18: contestadas (las agrega él; el efectivo es una cuenta más si la agrega). Ver §5o.
- 19: contestadas (todas las tarjetas, aunque por ahora solo tiene la BBVA Azul; "Pagado con"
  desplegable; mínimo capturado; intereses como gasto). Ver §5p. Sus datos de tasa y CAT los
  captura él en el editor.
- 20: contestadas (IMSS; saldo aparte; 4 % real; sueldo mensual bruto). Ver §5q.

## 12. Pendientes de "fuera de v1" (pedido el 7-dic-2026, fases 21 a 25)

Mientras publicaba la 1.7.0, Abraham pidió hacer las ideas que estaban "fuera de v1". Respuestas
(7-dic-2026):

| Fase | Qué | Eligió |
|---|---|---|
| 21 | Recordatorio diario y bloqueo (§5r) | Huella o el bloqueo del teléfono (sin PIN propio) |
| 22 | Exportar .xlsx real (§5s) | (sin pregunta) libro con Movimientos, Por mes, Por categoría y Cuentas y deudas |
| 23 | Varias monedas (§5t) | Gastos en otra moneda con tipo de cambio que él pone |
| 24 | Widget (§5u) | "Te queda el X %", lo libre y el botón "+ Gasto" |
| 25 | Sincronizar con la PC (§5v) | Ver y descargar por Wi-Fi, desde el navegador (solo lectura) |

Todo va en la 1.8.0. Lo de Android (huella, widget, servidor en el teléfono) solo se pudo probar
compilando en GitHub: hay que revisarlo en el Pura 70 antes de darlo por bueno (que la huella
aparezca y deje entrar, que el widget se pueda agregar y "+ Gasto" abra la captura, y que la PC
abra la dirección en la misma red).

## 13. Plan acordado el 27-dic-2026 (fases 27 a 31)

Abraham preguntó qué más se podía mejorar y aceptó estas cinco, todas en **una sola versión grande**,
que se publica solo cuando estén completas (un commit por fase; autorizó hacer los commits y
publicar al final):

| Fase | Qué |
|---|---|
| 27 | Buscar en todo el historial y gastos frecuentes en un toque (§5x) |
| 28 | Respaldo fuera del teléfono (§5y) |
| 29 | Comparar con meses anteriores (§5z) |
| 30 | Metas de ahorro con nombre y fecha (§5aa) |
| 31 | Revisión final (claro, oscuro, letra grande, migración, compilar) y publicación |

**Para después**, fuera de esta versión salvo que lo pida: un plan para liquidar deudas antes (hecho en
la fase 32, §5ab), y los datos de AFORE de 2027 (el salario mínimo cambia el 1-ene y la UMA el 1-feb:
actualizar los dos en febrero, §5q).

## 14. Ideas propuestas el 28-dic-2026

Abraham pidió comparar la app con otras (YNAB, Wallet, Toshl, Monarch, PocketGuard, Splitwise…) y ver
qué le falta. El mismo día aprobó las **primeras cuatro**, todas en una sola versión grande (fases 35 a
38, un commit por fase); las demás, **no hacerlas hasta que las pida**:

1. Calendario de pagos con proyección: cuánto quedaría cada día hasta el siguiente cobro (§5ae).
2. "Me deben": dinero que él prestó y los abonos que recibe (§5af).
3. Dividir un ticket en varias categorías (§5ag).
4. Suscripciones: cuánto suman al mes y al año, y aviso si una subió (§5ah).
5. Evolución del patrimonio (Tienes − Debes) mes por mes.
6. Foto del ticket y fecha de garantía (hay que decidir si las fotos van en el respaldo).
7. Leer los avisos de compra del banco en el teléfono y proponer el gasto, sin conexión bancaria.
8. Importar el estado de cuenta (CSV o Excel) sin duplicar lo ya anotado.

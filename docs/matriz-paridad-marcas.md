# House Control — Matriz de paridad por marca con la app nativa

> Objetivo fijado por Andres el 2027-01-01: obtener todas las funciones app
> por app de cada marca, comprobar si se pueden realizar aquí y realizar todo
> lo que hacen las apps nativas con una interfaz mejorada y acorde a la
> estética actual de House Control.
>
> Esta matriz es por marca y por función de la app nativa. Complementa
> `docs/matriz-paridad-familias.md` (qué familia tiene cada marca) y
> `docs/catalogo-ramas-producto.md` (ramas de producto): aquí la pregunta es
> función a función, si se puede hacer aquí y en qué estado está verificado
> contra el código.

## Método y reglas

- **Fuentes de la función nativa:** ayuda y producto oficiales de la marca
  (URLs literales devueltas por la búsqueda, citadas en cada sección) y, como
  apoyo, los documentos del repositorio citados arriba. Lo que no consta en
  esas fuentes se marca «no consta»; no se inventan funciones.
- **Estado verificado contra el código:** cada fila cita archivo y símbolo o
  endpoint. «Ausente» significa buscado y no encontrado, indicando dónde se
  buscó. La cabeza contra la que se verifica se anota en cada sección.
- **Sin cuenta real = no verificado.** Que una función esté en el código no
  prueba que funcione contra la nube de la marca: falta compilar y probar
  con una cuenta real, y así se dice en cada sección.
- **Viabilidad:** «cuenta en la nube» = se puede hacer con la cuenta del
  usuario sin servidor local ni Home Assistant; «identidad necesaria» = la
  vía exige una identidad de aplicación que la marca no ofrece a terceros o
  un acuerdo; «imposible / no consta vía» = no hay vía conocida con la cuenta
  o exige proximidad física y aprovisionamiento de la app oficial.
- **Nada de asistentes de voz** (Andres, 2027-01-01): ni Alexa, ni Bixby
  ni similares. Constan como fuera de alcance, no como ausentes a cerrar, y
  ningún agente gasta trabajo en eso. Foco: dispositivos, configuraciones,
  interfaces y uso.
- **Prioridad de cierre** (Andres, 2027-01-01): cámaras y enchufes primero
  en todas las marcas; termómetros y sensores de puerta de Xiaomi y Aqara
  también prioritarios. Las luces quedan detrás de eso. Lo ya cerrado de luz
  no se deshace: el siguiente cierre de cada marca va a cámara/enchufe (y en
  Xiaomi/Aqara, termómetro o sensor de puerta).
- **Capacidades escondidas:** no solo lo que la app nativa enseña; también
  lo que la API declara y la oficial no enseña o entierra, sacado a la
  interfaz unificada con su rango, sin inventar payloads.
- **Interfaz:** lo que se cierre va en el supercomponente único de su familia
  (`VistaFamiliaDispositivo` en iOS y su gemela de Mac), mostrando solo
  capacidades presentes con sus rangos, sin copiar la interfaz de la marca y
  sin pedir más datos que la app oficial.

- **Cierre de tipo cámara (2027-01-02, sobre `f316dd1`, pendiente de
  integrar, compilar y cuenta real):** el supercomponente de
  cámara/mirilla narra solo lo declarado sea la marca que sea
  (detecciones legibles sin códigos crudos, intercomunicación y giro
  con sus ejes o «ejes sin dato», presencia y fecha de lectura,
  desactivada/tapa/sonido/patrulla en el actual), enseña el recorrido
  declarado de cada control numérico y el PTZ sin grados inventados
  en el zoom, y no ofrece selector ni deslizador sin valor o sin
  escritura. Al panel viajan `nightModes` (la visión nocturna solo en
  los modos declarados; «auto» ya no se aplasta a sí/no ni se ofrece a
  quien no lo declara), controles agrupados con rango/valores,
  intercomunicación, timbre aparte de mirilla e identidad completa
  (nombre en su cuenta, marca, habitación y casa) para que el objeto
  3D conserve quién es. Siguen ausentes sin vía constatada, como dicen
  sus filas: directo/grabaciones de Ring, Aqara, Tapo y Hue Secure,
  audio bidireccional como sesión y altas de dispositivo.

### Leyenda de estado

- **Hecho en código**: cliente e interfaz existen; sin verificar con cuenta
  real salvo que se diga lo contrario.
- **Parcial**: existe una parte; la fila dice qué parte falta.
- **Cliente sin interfaz**: el cliente lo sabe hacer pero ninguna pantalla lo
  ofrece; para el usuario es como si no existiera.
- **Ausente**: buscado en el código y no está.
- **No consta**: la función o su vía no consta en las fuentes revisadas.
- **Fuera de alcance**: no se cierra ni se persigue (asistentes de voz).

## Auditoría 2027-01-01 contra la cabeza `e9c83bc`

- Las secciones de abajo se verificaron contra cabezas anteriores
  (`be08bd9`, `256a9f8`, `91e2f4b`, `c7718b6`…) y describen muchos
  cierres como «en local», «cierre local» o «pendiente de integrar /
  de push». Esos cierres **ya están integrados** en la cadena que
  termina en `e9c83bc`: Ring `a383842`, Xiaomi `408431e` (con
  `fe85f84` y `5b702f6`), Aqara `46c7273` (con `140d9b6` y
  `39ea4a7`), Tapo `7385b9b` (con `ef82d19` y `73af78c`), Tuya
  `05c3166` (con `45785c2` y `810f888`), SmartThings `602de5c` (con
  `4054add` y `87ffeec`), Hue `64e778e` (con `aa562d3`), Ariston
  `91d1f06` (con `80d253c`), 4HEAT `fd57b11` (con `0282e89`),
  Roborock `e2fcceb`, reparación de historiales `ca59eb6` y datos
  en su sitio del 3D `e9c83bc`. Donde una fila diga «pendiente de
  integrar», léase «integrado en esa cadena, pendiente de compilar
  y de cuenta real». Sin cuenta real sigue sin estar verificado
  nada contra la nube de ninguna marca.
- La auditoría encontró en esa cabeza, por tandas simultáneas, que
  la sección «Historial» y la sección «Historial de energía» del
  supercomponente de familia compartían nombres de estado
  incompatibles en iOS y en Mac (`sinDatoHistorial` sin declarar y
  `cargandoHistorial`/`problemaHistorial` usados como conjunto y
  diccionario estando declarados como booleano y texto): la vista
  no compilaba. También que `historialEnergia` salía siempre vacío
  porque `energiaPorCodigo` nunca se rellenaba en `Familias.swift`,
  y que una magnitud de energía con unidad declarada habría salido
  dos veces (en «Historial de energía» y en «Historial»). Las tres
  cosas quedan corregidas en la tanda de auditoría, pendiente de
  integrar y de compilar; los conteos por marca no cambian.
- Sin marcadores de conflicto ni definiciones repetidas en los
  proveedores Xiaomi, Aqara y Tapo ni en el supercomponente
  revisados en esta auditoría; los duplicados de capacidad
  conocidos (color, desbloqueo remoto y privacidad de cámara en
  Aqara; campos consumidos en Tapo; propiedades de cámara en
  Xiaomi) ya se suprimen en el mapeo, como dicen sus filas.

- **Pasada de tipo enchufe/regleta (2027-01-02, en local sobre la
  cabeza `f316dd1`, pendiente de integrar, compilar y cuenta real):**
  el supercomponente ya traía canales, potencia ahora, consumos,
  tensión/corriente, cuenta atrás por canal e histórico declarado
  (`EstadoEnchufe` en `CapacidadesAmpliadas.swift`, sección gemela en
  iOS y Mac). Huecos cerrados en esta pasada: consumo de hoy y del
  mes ahora son filas fijas como el total (valor o «sin dato», antes
  se omitían si no se declaraban); la fila «Historial por periodo»
  nombra las magnitudes declaradas en la propia sección en vez de
  desaparecer cuando hay serie; una medida declarada sin valor ya no
  tapa el dato real de otro código de la misma magnitud, lo
  duplicado (mismo código y magnitud) no se repite y un valor no
  finito es «sin dato», nunca «nan W»; con canales leídos a medias
  se dice cuántos van sin dato en la sección y en el listado, sin
  dar por apagado el resto; y el histórico conserva las magnitudes
  declaradas de cada código (`EnergyHistoryState.kinds`, antes solo
  el código y la primera magnitud), ofreciendo una serie por
  magnitud solo con la unidad de su misma medida, sin prestarla de
  otra. Identidad en el objeto 3D: `objetos` del plano admite
  `enchufe` y `regleta` (`canales` 2–8 declarado en el plano) con
  toma europea y luz de estado por canal solo si `datos.canales`
  los trae, verde solo encendido que consta y apagada sin dato
  (`web/src/three/objetos.js`, `config.js`, icono y hoja en
  `panel.js`). Sigue sin constar y no se inventa: que el editor
  cree/enlace el objeto enchufe (fuera de este subconjunto), que el
  lado nativo rellene `datos`/`datos.canales` desde el enchufe real,
  horarios/umbrales/tarifa de las marcas sin vía constatada en sus
  filas, e histórico donde la marca no lo expone (Hue, Aqara).
  Test nuevo `testEnchufeFilasFijasEHistorialPorMagnitud` en
  `FamiliasTests.swift`. Sin cuenta real = no verificado.

## Índice de marcas (orden de Andres)

| # | Marca | Estado de su sección |
|---|---|---|
| 1 | Ring | Sección completa abajo, verificada contra `be08bd9` e integrada el 2027-01-01: eventos activos de cámara/timbre dentro de la app; sirena tipada ya en código; grabación de cada evento del historial y auditoría de datos falsos integradas en `a383842`; cierre local 2027-01-01 sobre `e9c83bc`: detección avanzada de movimiento y «detectar solo personas» si la cuenta los declara; cierre local datos 2027-01-01: historial de hoy de cámara/timbre como instantes en datos-en-su-sitio y actual de cámara solo declarado; cierre local datos 2027-01-02: batería declarada sin valor válido como «sin dato» (no desaparece) y batería junto al actual de cámara en su sitio; cierre local datos 2027-01-02 (0217, sobre `77909d4`): señal wifi, luz y sirena declaradas sin valor válido también «sin dato» con título legible, sin fingir apagado; pendiente integrar, compilar y cuenta real |
| 2 | Xiaomi | Sección completa abajo, verificada contra `be08bd9` e integrada el 2027-01-01: medición completa del enchufe (potencia, consumo acumulado, tensión, corriente); modos MIoT enumerados ya en código; cierre local datos 2027-01-01: enchufe completo etiquetado en su sitio y batería de puerta (porcentual o enumerada declarada) junto al actual; cierre local datos 2027-01-02: historial de tensión/corriente del enchufe por estadísticas, eventos de presencia desde muestras reportadas si la especificación declara `notify`, refresco parcial/fallido sin valor anterior como actual y enchufe completo de verdad en su sitio (tensión/corriente y consumos no se perdían); pendiente compilar y cuenta real |
| 3 | Aqara | Sección completa abajo, verificada contra `be08bd9` e integrada el 2027-01-01: sensores de puerta/presencia y seguridad legibles; color Hue/Saturation ya en código; actuales sin datos falsos integrados en `46c7273` e historial ausente sin vía constatada; firmware en Datos y privacidad de cámara sin dato visible en local sobre `e9c83bce`; cierre local datos 2027-01-01: medidas declaradas de solo lectura con unidad (presión, humedad «%RH») y batería en el actual en su sitio, historial sigue ausente sin vía constatada; cierre local datos 2027-01-02: enchufe Aqara completo en su sitio (tensión/corriente, consumos y batería junto al actual) y batería sola enseñable sin otra medida; cierre local datos 2027-01-02 (0217, sobre `77909d4`): humedad/batería con unidad distinta de % (p. ej. «%RH») junto a las medidas del termómetro sin convertir ni duplicar, y temperatura sin unidad declarada ya no se enseña con «°C» inventado en iOS/Mac; historial sigue ausente sin vía constatada; pendiente compilar, identidad y cuenta real |
| 4 | Roborock | Sección completa abajo, verificada contra `be08bd9` e integrada el 2027-01-01: mapa en solo lectura en la hoja del aspirador; paredes virtuales y zonas prohibidas en solo lectura en local sobre `e9c83bc`; cierre local datos 0217 sobre `77909d4`: bloques del mapa no interpretados anunciados por tipo en la leyenda, sin inventar qué son; pendiente integrar, compilar y cuenta/robot reales |
| 5 | Philips Hue | Sección completa abajo, reverificada contra `256a9f8` el 2027-01-01: arquetipo «plug» → enchufe del plano, del editor y de la hoja, y estado actual real de enchufe/sensor, integrados en `64e778e`: movimiento, luz ambiental en lux y batería solo si el bridge los da por válidos, con fecha del último informe cuando la trae, sin historial (el bridge no lo expone); pasada local sobre `e9c83bc`: sensor de contacto Secure en solo lectura (abierto/cerrado con fecha y batería, fuera del selector de termómetro); pendiente integrar y bridge real; sin cuenta Hue, excepción local anotada, decisión cuenta/nube de Andres pendiente |
| 6 | Tapo | Sección completa abajo, verificada contra `be08bd9` e integrada el 2027-01-01: extras declarados no mapeados siempre visibles en solo lectura con aviso; detección/privacidad/PTZ ya en código; casas/habitaciones por URL NBU opcional en local sobre `e9c83bc`; pendiente integrar, compilar y cuenta real |
| 7 | Tuya | Sección completa abajo, reverificada contra `e9c83bc` el 2027-01-01: cuenta atrás, grabación/patrulla, «al volver la corriente» (`relay_status`, integrado en `810f888`), giro/LED de cámara y energía/histórico solo con unidad declarada ya en la cabeza; cierre local: detección de sonido y sensibilidades de movimiento/sonido de cámara legibles y con confirmación, solo sobre puntos declarados; pendiente integrar, compilar y cuenta real |
| 8 | SmartThings | Sección completa abajo, verificada contra `be08bd9` e integrada el 2027-01-01: directo de cámara `videoStream` en iOS y Mac; persiana `windowShadeLevel` ya en código; cierre local sobre `e9c83bc`: pantalla de historial (energía por periodo y eventos de cámara, «sin dato» sin serie) e instantánea de cámara desde `imageCapture` declarada; cierre local datos 2027-01-02: sensores de seguridad y movimiento de cámara legibles, solo atributo principal y sin «no» fingido ante valores no oficiales; pendiente integrar, compilar, identidad/plan y cuenta real |
| 9 | Ariston NET | Sección completa abajo (27 funciones), verificada contra `be08bd9` e integrada el 2027-01-01: impulsión, reducida y exterior enseñadas y títulos legibles; cierre local sobre `e9c83bc`: encendido de planta GALEVO como modo `PlantMode` con confirmación y vuelta al modo anterior en sesión, y consigna de zona escrita en el item que se enseña; cierre local datos 0217 sobre `77909d4`: modo BSB/VELIS desconocido o sin termostato y campos conocidos no legibles ya no se pierden excluidos de las extra; pendiente integrar, compilar y cuenta real |
| 10 | 4HEAT | Sección completa abajo; actuales reales con fecha de lectura, unidades solo declaradas, código de alarma conservado, «en línea» ya no fingido sin dato e historial declarado ausente sin gráfico inventado, integrados en `fd57b11`; cierre local sobre `e9c83bc`: alarma afirmativa visible en la fila del listado (iOS y Mac) con su código tal cual, resumen de fila por el perfil caldera y asignación `sinMapaConfirmado` restaurada; Chrono/24Heating/gráficos siguen sin formato constatado; cierre local datos 0217 sobre `77909d4`: segunda alarma/estado declarado (o sin valor) ya no se descarta, queda en «Más controles»; pendiente integrar, compilar y cuenta/caldera reales |

---

## Pasada por tipo: termómetros y sensores de puerta/ventana (2027-01-02, local, sin cuenta real)

Sobre la cabeza `f316dd1`, sin importar la marca y sin datos falsos:
lectura actual con su fecha cuando la cuenta la declara
(`PerfilDispositivo.fechaLectura`, una sola vía ISO/epoch para ficha y
3D; Hue suma el `changed` del informe de temperatura, que ya traía el
de contacto), gráfico del día con intervalos apertura-cierre pedidos
desde ayer para emparejar una apertura de anoche (recortados a hoy en
dibujo, lista y total; un cierre sin apertura se dice tal cual),
temperatura y humedad del mismo termómetro como dos series con título
en su sitio del 3D (antes solo viajaba la primera), serie sin unir
huecos largos ni muestras futuras o de otro día, extremos de hoy con
su hora, y sin conexión el actual se enseña como última lectura sin
girar la hoja ni encender la pantalla del termómetro. Huecos que
quedan por marca: Aqara sigue sin historial ni fecha de lectura por
vía constatada (actual sin hora, sin gráfico); Hue no expone historial
en el bridge (actual fechado, sin intervalos); SmartThings entra ahora
por el mismo `history/devices` de la energía para
temperatura/humedad/contacto si hay ubicación, pendiente de cuenta
real que confirme atributos y unidades; Xiaomi y Tuya ya declaraban
`sensorHistory` y heredan lo anterior. Sin cuenta real = no
verificado; falta compilar y probar con un termómetro y un sensor de
puerta reales de cada marca que los declare.

## 1. Ring

Verificado contra el código en la cabeza `256a9f87fc3bbbc36cb33fc40037b82367194040`
(rama `espanol-integraciones-directas`; sirena tipada, instantánea/
historial y eventos activos en app ya integrados, `c02cff2`), más el
cierre local de volumen del timbre y etiquetas legibles descrito en
sus filas (2027-01-01, pendiente de integración), más el cierre local
de la tanda de historiales y datos actuales (2027-01-01, pendiente de
integración): grabación por evento del historial y retirada de datos
que se enseñaban sin constar (ver filas de grabaciones, ubicaciones,
batería/salud, notificaciones y abrir puerta). Archivos de la base parcial revisados:
`core/Sources/HouseProviders/Ring.swift` (1051 líneas tras ese cierre), `Familias.swift`, `Capacidades.swift`,
`CapacidadesAmpliadas.swift`, `VariantesCamara.swift`, `Proveedor.swift`,
`Modelos.swift`, `MapeadorFunciones.swift`,
`core/Sources/HouseProvidersBridge/{FabricaProveedores,CredencialesProveedores,GestorProveedores,ServicioProveedorDirecto}.swift`,
`ios/Sources/{VistaFamiliaDispositivo,ProveedoresDirectosView,AppModel,CasaCompletaView,DevicesView,ConnectionViews}.swift`,
`macos/Sources/HouseControl/{VistaFamiliaDispositivoMac,ProveedoresDirectosMac,AppDelegate,WebHost}.swift`,
`web/src/{store.js,ui/camera.js,ui/panel.js}` y los documentos citados.
Sin cuenta Ring real: **nada de lo siguiente está verificado contra la nube
de Ring**, solo contra el código.

Hecho de partida que condiciona toda la tabla: Ring no ofrece API pública
para cuentas de usuario. El cliente usa la nube privada de la app oficial
(`Ring.swift`, cabecera del archivo): OAuth en `oauth.ring.com` con el
`client_id` público de la app oficial de Android (`ring_official_android`,
línea 227) y un `hardware_id` estable. Es decir: casi todo es «cuenta en la
nube», pero con identidad de la app oficial, no con una identidad propia de
House Control; puede cambiar sin aviso y no hay control local.

### Cómo se obtiene el listado y qué declara la API (ORM)

- **Listado real manda:** tras OAuth y `POST /clients_api/session`,
  `discoverDevices()` (`Ring.swift:366`) pide `GET /clients_api/ring_devices`
  y recorre **todas** las categorías que devuelva la cuenta, sin lista
  cerrada: cada clave con un array entra como familia (`doorbots`,
  `authorized_doorbots`, `stickup_cams`, `chimes`, `other` y cualquier
  categoría nueva). De cada elemento se leen `id`, `kind`,
  `description`/`name`, `online` y el payload completo (con su
  `location_id` crudo dentro, sin enseñarlo como nombre de casa), que
  se conserva crudo en `ProviderDevice.raw` (`Modelos.swift`) para no
  perder lo que aún no se mapea.
- **Ramas/tipos conocidos:** vídeo si la familia es `doorbots`,
  `authorized_doorbots` o `stickup_cams`, o `kind == intercom_handset_video`;
  intercom si `kind` empieza por `intercom_handset` o
  `settings.intercom_settings` es un objeto de ajustes (la clave
  presente sin objeto —`null`, `false`, texto vacío— no declara
  intercom ni ofrece abrir la puerta; cierre local 2027-01-02,
  pieza 32 de la cola 0223); Chime si la familia es `chimes`. Un tipo
  nuevo dentro de una familia de vídeo conocida entra con las capacidades
  que declare; una categoría nueva entra como dispositivo genérico con
  capacidad `unknown` (código = `kind` o familia) si nada más se puede
  mapear, sin control inventado. Prueba de fuego parcial: se lista y se
  conserva, pero su control exige mapear lo que declare.
- **Qué declara la API y mapeo al ORM** (`makeRecord`, `Ring.swift:405`):
  `settings.motion_detection_enabled` → `.camera(motionDetection:)` (o
  genérico `ring_motion_detection` fuera de vídeo);
  `features.show_recordings` → genérico de solo lectura
  `ring_show_recordings` (papel «Grabaciones disponibles», no estado
  actual de grabación; cierre local 2027-01-02, pieza 14 de la cola
  0223); familias de vídeo e
  Intercom con vídeo → `.doorViewer(hasEventHistory, hasSnapshot,
  hasActiveEvents)`; `battery_life`/`battery_life_2` (mínimo) →
  `.battery` en % (solo valores 0–100; fuera de ahí, sin dato);
  `health.latest_signal_strength` o
  `wifi_signal_strength` → sensor `wifi_rssi` en dBm; `led_status`
  `on`/`off` → `.power(code: "ring_light")` (otro valor: sin dato,
  no apagado); `siren_status.seconds_remaining` →
  capacidad tipada `.siren` en esta cabeza (ver su fila); `settings.doorbell_volume` → genérico `ring_volume` **sin rango
  declarado** y `settings.volume` de Chime → `ring_volume` con rango
  0–11 conservado; `settings.chime_settings.enable` → genérico
  `ring_in_home_chime`; familia `chimes` → enum `ring_chime_sound` con
  valores declarados `ding`/`motion`; intercom → `.lock` con código
  `ring_intercom_open`; `subscribed_motions` → genérico de solo lectura
  `ring_motion_events` (capacidad que la API declara y la interfaz solo
  cataloga en «Más controles», sin escritura inventada);
  `settings.advanced_motion_detection_enabled` → genérico escribible
  `ring_advanced_motion_detection` y
  `settings.advanced_motion_detection_human_only_mode` →
  `ring_people_only_motion`, solo si constan como booleanos en una
  familia de vídeo (cierre local 2027-01-01 sobre `e9c83bc`, pendiente
  de integrar y de cuenta real).
- **Acciones solo si constan:** `perform` (`Ring.swift:729`) rechaza con
  error claro lo que el payload no declara (luz sin `led_status`, sirena
  sin `siren_status`, volumen fuera de 0–11 en Chime, cerrar el intercom).
  Eventos: historial `GET /clients_api/doorbots/<id>/history`, activos
  `GET /clients_api/dings/active`, instantánea e última grabación como
  dicen sus filas; la fecha de un evento solo se acepta si consta en
  formato conocido y un evento activo solo se atribuye si su `doorbot_id`
  coincide con el dispositivo.

| Función de la app Ring | Qué hace | ¿Se puede aquí? | Estado verificado contra el código | Qué falta |
|---|---|---|---|---|
| Inicio de sesión y verificación en dos pasos | Entrar con correo y contraseña; código de seis dígitos por SMS, app de autenticación o WhatsApp al entrar en un dispositivo nuevo | Cuenta en la nube, con identidad de la app oficial; se pide lo mismo que en la app oficial | **Hecho en código.** `RingProvider.login(username:password:code:)` (`Ring.swift:257`): `grant_type=password` contra `https://oauth.ring.com/oauth/token`; HTTP 412 → `RingError.necesitaCodigoVerificacion` y reintento con cabeceras `2fa-support`/`2fa-code`. Interfaz: correo, contraseña y código en `ios/Sources/ProveedoresDirectosView.swift:461` y gemela de Mac `:514`; orquestación en `GestorProveedores.conectarRing` (`GestorProveedores.swift:1083`) | Probar con cuenta real; aprobación por notificación push y clave de acceso de la app oficial: no consta vía y no están |
| Sesión guardada y renovación | No volver a pedir la contraseña en cada arranque | Cuenta en la nube | **Hecho en código.** `connect()`/`refreshAccessToken()` (`Ring.swift:280`, `:312`) con `grant_type=refresh_token`; cada rotación se persiste vía `onSessionUpdated` (`RingSession` con refresh token + `hardwareID`); la contraseña no se guarda (`CredencialesRing` solo guarda el identificador de hardware, `CredencialesProveedores.swift:151`); sesión creada con `POST /clients_api/session` (`Ring.swift:297`). Cierre local 2027-01-02 (pieza 46 de la cola 0223, pendiente de subir, compilar y cuenta real): una rotación `refresh_token` vacía o solo espacios en un 200 ya no sobrescribe ni manda a persistir sobre el token bueno (se ignora como si la clave no viniera), un `access_token` vacío es `respuestaInvalida` sin tocar la sesión y un token guardado vacío se trata como sin sesión. Prueba `testRotacionVaciaNoDestruyeLaSesion` | Probar con cuenta real que la rotación sobrevive a reinicios sin llenar los dispositivos autorizados |
| Listado de dispositivos | Ver todos los dispositivos de la cuenta: videotimbres, cámaras, Chime, Intercom y compartidos | Cuenta en la nube | **Hecho en código.** `discoverDevices()` (`Ring.swift:374`): `GET /clients_api/ring_devices`, itera todas las categorías que devuelva la cuenta sin lista cerrada (`doorbots`, `authorized_doorbots`, `stickup_cams`, `chimes`, `other` y cualquier categoría nueva entra como genérica) y mapea capacidades en `makeRecord`. Cierre local 2027-01-02 (pieza 37): un 200 sin ninguna categoría array (objeto de error o categorías no-array) ya no se lee como «sin dispositivos» ni borra los conocidos: lanza `respuestaInvalida` antes de tocar estado; categorías con arrays vacíos siguen siendo cuenta sin dispositivos; prueba `testListadoIlegibleNoEsSinDispositivos`, sin compilar ni cuenta real. Cierre local 2027-01-02 (pieza 45): categorías con entradas y ninguna legible (sin identificador o no-objetos) tampoco se leen como «sin dispositivos» ni borran los conocidos; si alguna entrada se lee, el parcial legible se acepta; misma prueba ampliada, sin compilar ni cuenta real. Cierre local 2027-01-02 (pieza 50): el identificador de dispositivo debe ser texto no vacío o entero exacto positivo (`identificador`); uno fraccionario ya no se trunca a otro dispositivo, uno enorme ya no tumba la app en `Int(...)` y uno vacío no crea dispositivo fantasma; misma prueba ampliada, sin compilar ni cuenta real | Probar con cuenta real; las categorías sin mapeo (Alarm, Smart Lighting) entran sin control, ver filas de abajo |
| Ubicaciones | Agrupar dispositivos por ubicación/casa y cambiar entre ubicaciones | Cuenta en la nube | **Parcial, sin dato falso en local** (2027-01-01, tanda historiales, pendiente de integración). Ya no se enseña el identificador como casa: `homeName` queda `nil` (`Ring.swift:530`) y `location_id` solo vive en el payload crudo; no hay llamada de ubicaciones en todo `Ring.swift` | Resolver el nombre de la ubicación y agrupar por ella; hasta entonces la casa se asigna a mano, sin número disfrazado de nombre |
| Vídeo en directo | Ver el directo del videotimbre o la cámara hasta 10 minutos, sin suscripción | Cuenta en la nube, pero es WebRTC con señalización propia de Ring; identidad de la app oficial | **Ausente, y dicho en la interfaz.** `videoURL(for:)` lanza `RingError.videoEnDirectoPendiente` (`Ring.swift:722`); la pantalla de familia pide la URL y enseña el error (`VistaFamiliaDispositivo.swift:107` y `cargarVideo()`), y el texto de conexión avisa «pero no vídeo en directo» (`ProveedoresDirectosView.swift:687`). `FormatoVideo.esperado(marca: .ring)` declara `.webRTC` (`VariantesCamara.swift:35`) | Implementar la señalización WebRTC de Ring y el reproductor; es el hueco mayor de la marca |
| Intercomunicador (hablar y escuchar) | Comunicación bidireccional durante el directo; en Ring Intercom, hablar con la visita | Cuenta en la nube, atado al directo WebRTC | **Ausente.** Sin directo no hay audio; buscado en `Ring.swift` y en las vistas de familia: ningún símbolo de audio/intercomunicación salvo la apertura de puerta (fila siguiente). La variante se declara «por declarar» (`VariantesCamara.swift`, `intercomunicacion`) | Va con el directo WebRTC; en Intercom de audio, su canal propio: no consta vía en las fuentes revisadas |
| Abrir la puerta con Ring Intercom | Abrir la entrada del edificio desde la app | Cuenta en la nube | **Hecho en código.** Capacidad `.lock(code: "ring_intercom_open")` si el dispositivo es intercom (`Ring.swift:486`) y acción `setLock(false)` → `openIntercom` (`:785`, `:825`): `PUT /commands/v1/devices/<id>/device_rpc` con `unlock_door`, exigiendo código de resultado 0; cerrar se rechaza con error claro. Ser intercom exige `kind` de auricular o `intercom_settings` objeto, en lectura y en escritura (`esIntercom`): la clave presente sin objeto ya no ofrece ni envía la apertura (cierre local 2027-01-02, pieza 32 de la cola 0223, prueba `testIntercomSinObjetoNoAbrePuerta`). En local (2027-01-01, tanda historiales, pendiente de integración) la pantalla de familia (iOS y Mac) ya no lo pinta como interruptor «Cerrada» apagado y deshabilitado —eso fingía puerta abierta y además impedía abrir—: sin estado declarado enseña «Cerradura: sin dato» y botón «Abrir puerta» con confirmación; y `filaInterruptor` sin dato ya no pinta interruptor apagado en ninguna fila | Probar con un Intercom real |
| Instantánea | Ver una imagen reciente del dispositivo sin abrir el directo | Cuenta en la nube | **Hecho en código en la cabeza `be08bd9`, pendiente de cuenta real**. `snapshot(deviceID:)` sigue pidiendo `GET https://app-snaps.ring.com/snapshots/next/<id>` con respaldo `GET /clients_api/snapshots/image/<id>`, y ahora entra por la vía genérica `DeviceProvider.snapshotImage(deviceID:)` (default `nil` en `Proveedor.swift`), puente `GestorProveedores.instantanea` y sección «Instantánea y eventos» en `VistaFamiliaDispositivo` (iOS) y `VistaFamiliaDispositivoMac` (Mac), solo si la capacidad `.doorViewer` declara `hasSnapshot`. Se enseña la hora de carga y se avisa de que puede ser la última imagen guardada por la cuenta. Cierre local 2027-01-02: un 200 que no es imagen (objeto de error o HTML) en la vía principal ya no bloquea el respaldo ni se devuelve como foto; ambas vías exigen cabecera JPEG/PNG (`esImagen`) y sin imagen en ninguna hay error claro, con prueba `testInstantaneaNoImagenCaeAlRespaldo` | Compilar en Xcode y probarlo con cuenta Ring real; sin eso no está verificado contra la nube |
| Historial de eventos | Lista y cronología de timbres, movimientos y demás eventos, con filtros | Cuenta en la nube; los vídeos grabados exigen suscripción Ring (hasta 180 días) | **Hecho en código en la cabeza `be08bd9`, pendiente de cuenta real**. Ring emite `.doorViewer(hasEventHistory: true, hasSnapshot: true, hasActiveEvents: true)` para familias de vídeo (`doorbots`, `authorized_doorbots`, `stickup_cams`) e Intercom con vídeo, e implementa `DeviceProvider.doorEvents(deviceID:query:)` mapeando `history(deviceID:limit:)` (`GET /clients_api/doorbots/<id>/history`) a `DoorEvent` sin inventar campos: la fecha solo se acepta si consta en el payload en formato conocido (ISO 8601 o epoch, claves `created_at` y equivalentes) y un evento sin fecha legible se descarta de la lista. Puente `GestorProveedores.eventosPuerta`; la pantalla de familia (iOS y Mac) lista los últimos 30 días con tipo en español (timbre/movimiento/apertura/otro) y hora, y el vacío avisa de que sin plan de grabación puede no haber historial o de que la fecha no se haya podido leer. Cierre local 2027-01-02 (pieza 35): un 200 ilegible en historial o en `dings/active` (objeto de error o no-JSON) ya no se lee como «sin eventos»: `parseEvents` lanza `respuestaInvalida`, el sondeo no borra los conocidos ni consume el intervalo mínimo y un `[]` legítimo sigue vacío; prueba `testEventosIlegiblesNoSonSinEventos`, sin compilar ni cuenta real. Cierre local 2027-01-02 (pieza 45): un array de eventos con entradas y ninguna legible tampoco es «sin eventos» en historial ni en `dings/active` (no borra activos ni consume el intervalo); misma prueba ampliada, sin compilar ni cuenta real. Cierre local 2027-01-02 (pieza 50): el identificador de evento y el `doorbot_id` pasan por la misma regla de entero exacto positivo o texto no vacío; un evento con id fraccionario o vacío no es legible y un `doorbot_id` fraccionario no se atribuye truncado a otro dispositivo; misma prueba ampliada, sin compilar ni cuenta real | Compilar y probar con cuenta real qué formato de fecha devuelve hoy Ring (si no es ninguno de los conocidos, la lista saldrá vacía y habrá que ajustar el parseo con evidencia); filtros por tipo como en la app oficial: no están |
| Grabaciones (ver el vídeo de un evento) | Reproducir, compartir y guardar los vídeos de eventos con plan Ring | Cuenta en la nube con suscripción Ring del usuario | **Parcial, con grabación por evento en local** (2027-01-01, tanda historiales, pendiente de integración y de cuenta real). Nueva vía genérica `DeviceProvider.recordingURL(deviceID:eventID:)` (default `nil` en `Proveedor.swift`, puente `GestorProveedores.grabacionURL`): Ring la implementa (`Ring.swift:744`) con la misma vía ya conocida `GET /clients_api/dings/<id>/share/play` y el identificador tal como lo lista el historial de ese dispositivo —si el evento no consta en ese historial no se pide nada, y solo se acepta la `url` que declare la cuenta, sin campos inventados—. La pantalla de familia (iOS y Mac) pone botón de reproducción en cada evento del historial solo si la cuenta declara grabación (`features.show_recordings`) y enseña junto al reproductor la fecha real de ese evento. «Ver última grabación» sigue, pero la más reciente ya se elige por la fecha declarada de cada evento (`lastRecordingURL`, `Ring.swift:761`), no por el orden de la lista: sin fecha legible en ningún evento devuelve `nil` y la interfaz lo dice, en vez de enseñar otra como última. Compartir/guardar: no consta vía revisada. Cierre local 2027-01-02 (pieza 14 de la cola 0223, pendiente de subir, compilar y cuenta real): `features.show_recordings` ya no entra como `.camera(recording:)` —se enseñaba «grabando» en presente y en el resumen actual, un dato falso: el campo declara que la cuenta muestra grabaciones, no que grabe ahora—; entra como genérico de solo lectura `ring_show_recordings` con papel «Grabaciones disponibles» en la sección Cámara (iOS y Mac, «sin dato» si no consta booleano, sin fila si no consta el campo) y es esa declaración la que sigue habilitando el botón de reproducción por evento y «Ver última grabación». Prueba `testGrabacionesDisponiblesNoEsGrabandoAhora` en `RingTests.swift` | Integrarlo, compilar y probar con cuenta real con plan que `share/play` responde así por evento; compartir/guardar cuando conste su vía |
| Notificaciones de movimiento y timbre | Avisos en el teléfono cuando llaman o hay movimiento; llamadas de timbre a pantalla completa con plan | Cuenta en la nube; el push exige registrar el cliente en el servicio de notificaciones de Ring | **Parcial en local, pendiente de integración y de cuenta real** (2027-01-01, sobre `be08bd9`). Los eventos activos ya se enseñan dentro de la app: Ring declara `hasActiveEvents` en `.doorViewer` para familias de vídeo e Intercom con vídeo (`Ring.swift:435`) e implementa la vía genérica `DeviceProvider.activeDoorEvents(deviceID:)` (`Ring.swift:559`, default vacío en `Proveedor.swift`) sobre el sondeo ya existente `pollEvents()` (`GET /clients_api/dings/active`, intervalo mínimo 60 s, `Ring.swift:532`), con puente `GestorProveedores.eventosActivosPuerta` y bloque «Ahora mismo» en `VistaFamiliaDispositivo` (iOS) y `VistaFamiliaDispositivoMac` (Mac), que se consulta al abrir y con «Actualizar» y dice que no es un aviso en el teléfono/ordenador; desde el cierre local de historiales (2027-01-01) el vacío ya no afirma «sin llamada ni movimiento activo», sino que la cuenta no ha devuelto ninguno con fecha legible, porque un activo sin fecha legible se descarta de la lista. Sin inventar campos: un evento solo se atribuye si su `doorbot_id` coincide con el dispositivo y solo se enseña si su fecha consta en formato conocido; `pollEvents` ahora sustituye la lista activa en vez de acumularla, para que una llamada terminada no siga como activa. Sigue sin push: `RingPushEventSource` e `ingestPushEvent` (`Ring.swift:170`, `:572`) son solo contrato, sin registro ni notificación fuera de la app, y sin llamada a pantalla completa | Integrarlo, compilar en Xcode y probar con cuenta real que `dings/active` trae `doorbot_id` y fecha legible así; el push real después, con su registro. Sin push, House Control solo enseña la llamada si la app está abierta en ese dispositivo |
| Zonas de movimiento | Hasta tres zonas por dispositivo para detectar solo donde importa | Cuenta en la nube | **Ausente.** Buscado «zone» en `Ring.swift`: nada. Tampoco hay editor de zonas en la pantalla de familia | Leer y editar zonas sobre la instantánea; exige conocer el formato de ajustes de la cuenta, hoy no consta en el código |
| Ajustes de movimiento | Activar/desactivar detección, sensibilidad, frecuencia, alertas inteligentes (personas/paquetes/vehículos), horarios de silencio | Cuenta en la nube; alertas inteligentes con plan Ring | **Parcial, con detección avanzada y solo personas en local** (2027-01-01, sobre `e9c83bc`, pendiente de integrar, compilar y cuenta real). Encender/apagar detección: capacidad `.camera(motionDetection:)` desde `settings.motion_detection_enabled` y acción `setCameraMotionDetection` con `PATCH /devices/v1/devices/<id>/settings`, con interruptor en la pantalla de familia. Nuevo: si el listado declara como booleanos `settings.advanced_motion_detection_enabled` y/o `settings.advanced_motion_detection_human_only_mode` en una familia de vídeo, entran como genéricos escribibles `ring_advanced_motion_detection` / `ring_people_only_motion` en «Más controles» del supercomponente único (iOS y Mac, etiquetas «Detección avanzada de movimiento» y «Detectar solo personas») y se escriben por ese mismo PATCH dentro de `motion_settings` con el nombre de campo declarado (`setMotionSetting` en `Ring.swift`, que rechaza el campo si el listado no lo declara booleano). Vía constatada en los tipos públicos de ring-client-api (`CameraData.settings` los declara; `CameraDeviceSettingsData.motion_settings` los escribe), no inventada; sin declaración no se ofrece interruptor. Sensibilidad, frecuencia, paquetes/vehículos y horarios: no están como escritura. Cierre local 2027-01-02 (pieza 9 de la cola 0223, pendiente de subir, compilar y cuenta real): los ajustes que la cuenta ya declara en `settings` y se descartaban —`motion_zones.sensitivity`, `enable_audio_recording`, `motion_announcement` (aviso de voz al detectar movimiento) y `live_view_disabled`, constatados en los tipos públicos de ring-client-api, la misma fuente de la detección avanzada— entran en solo lectura en «Más controles» del supercomponente único (iOS y Mac, títulos legibles), sensibilidad sin rango porque la cuenta no lo declara y sin deslizador; campo presente sin valor válido entra «sin dato» y sin el campo no hay fila. Escribirlos no consta en el cliente: `perform` los rechaza por defecto, sin payload inventado. Prueba `testAjustesCamaraDeclaradosEnSoloLectura` en `RingTests.swift`. Cierre local 2027-01-02 (pieza 23 de la cola 0223, pendiente de subir, compilar y cuenta real): la detección base, la avanzada y «solo personas» declaradas en `settings` sin booleano ya no desaparecen ni se escriben —antes la avanzada/solo personas se omitían, la base en familia de vídeo no pintaba fila y `setCameraMotionDetection` escribía con el campo presente aunque no constara booleano—; quedan «sin dato» en solo lectura en «Más controles» (iOS y Mac, títulos ya legibles), con booleano siguen escribibles sin duplicar la base, sin el campo no hay fila y escribirlas sin booleano se rechaza sin petición. Prueba `testMovimientoDeclaradoSinBooleanoNoSeEscribe` en `RingTests.swift` | Integrarlo, compilar y probar con cuenta real que el PATCH acepta ambos campos así y que esos cuatro ajustes llegan en `settings` tal cual; escribir sensibilidad/audio/aviso/directo solo cuando conste su vía, sin inventar rangos |
| Sirena | Activar la sirena de la cámara desde la app (25 s en el directo oficial) | Cuenta en la nube | **Hecho en código con capacidad tipada, en local y pendiente de integración y de cuenta real** (2027-01-01, tanda paralela). Si la cuenta declara `siren_status.seconds_remaining`, se emite `.siren(SirenState(code: "ring_siren", encendida: segundos > 0, codigo: "ring_siren"))` (`Ring.swift:449`), la misma capacidad común que emite el mapeador de funciones; el código no cambia, así que la acción sigue siendo `PUT .../siren_on?duration=30` / `siren_off` (`Ring.swift:723`) sin payload nuevo. Ya no cae en «Más controles» como genérico: sale en la sección «Sirena» del supercomponente de familia con confirmación previa (`VistaFamiliaDispositivo.swift:717` y gemela de Mac `:651`, `pedir(..., sensible: true)`), y `VariantesCamara` lee la sirena también del caso tipado (`VariantesCamara.swift:143`). `seconds_remaining` solo prueba si está sonando, no la duración configurada: `duracionSegundos` queda sin declarar. Cierre local 2027-01-02 (pieza 27 de la cola 0223): `siren_status` declarado sin `seconds_remaining` numérico entra «sin dato» en solo lectura (sin código escribible; iOS y Mac enseñan «Sirena · sin dato» en su sección) y la acción se rechaza sin enviar `siren_on`/`siren_off`; con segundos sigue el interruptor con confirmación. Cierre local 2027-01-02 (pieza 30 de la cola 0223): `seconds_remaining` negativo tampoco es estado válido (0 sí es apagada): entra «sin dato» sin código escribible y la acción se rechaza sin enviar, en vez de pintarse apagada y escribible. Prueba `testLuzYSirenaSinDatoNoSeEscriben` ampliada; sin compilar ni cuenta real: no verificado | Integrarlo, compilar en Xcode y probar con cuenta real que `siren_status` llega así y la duración real al activarla |
| Luz / foco | Encender el foco de las cámaras Floodlight/Spotlight | Cuenta en la nube | **Hecho en código.** Capacidad `.power(code: "ring_light")` si la cuenta declara `led_status` (`Ring.swift:447`) y acción `PUT .../floodlight_light_on|off` (`:721`); se ofrece como interruptor de encendido de la familia. Desde la tanda paralela del 2027-01-01 (en local, pendiente de integración) `VariantesCamara` reconoce además ese encendido como luz integrada de la cámara (`VariantesCamara.swift:152`); antes solo miraba genéricos booleanos y `ring_light` no contaba como variante. Cierre local 2027-01-02 (pieza 27 de la cola 0223): `led_status` declarado con valor distinto de `on`/`off` ya no entra como encendido sin estado escribible: queda «Luz de la cámara · sin dato» en solo lectura en «Más controles» (iOS y Mac) y `setPower` se rechaza sin enviar `floodlight_light_on|off`; con `on`/`off` manda el interruptor sin duplicar. Prueba `testLuzYSirenaSinDatoNoSeEscriben`; sin compilar ni cuenta real: no verificado | Probar con cuenta real; ajustes de luz por movimiento de la app oficial: no están y no consta su formato; el interruptor se sigue llamando «Encendido», no «Foco» |
| Respuestas rápidas | Contestador del videotimbre/Intercom: mensaje preestablecido y buzón de la visita; también reproducirlas en el directo | Cuenta en la nube; sin suscripción para activarlas, grabación de la visita con plan | **Ausente.** Buscado «quick» en `Ring.swift`: nada; ninguna pantalla las menciona | Activar/desactivar, mensaje y tiempo de respuesta (inmediato o 2–20 s según la ayuda oficial) cuando conste el formato en la cuenta |
| Modos y Ring Alarm | Modos desarmado/en casa/fuera para alarma, cámaras y timbres; armar/desarmar, sensores, retrasos, programaciones | Cuenta en la nube; modos y armado digital con suscripción Ring | **Ausente.** Buscado «alarm» y «mode» en `Ring.swift`: nada. Si la cuenta lista la base o sensores, entran como categoría sin mapeo y capacidad `unknown` (`makeRecord`, `:486`), sin control. Coincide con `docs/catalogo-ramas-producto.md`: Alarm y Smart Lighting pendientes | Familia/capacidad de alarma con modos y sensores; es trabajo grande y exige cuenta con Alarm para verificar |
| Smart Lighting | Luces y sensores exteriores con bridge | Cuenta en la nube | **Ausente.** Sin mapeo en `Ring.swift`; entrarían como `unknown` si la cuenta los lista | Mapear cuando conste cómo los lista la cuenta; hoy no consta en el código |
| Batería y salud del dispositivo | Nivel de batería, fuente de alimentación, intensidad de señal, estado, reinicio, prueba wifi | Cuenta en la nube | **Parcial, sin datos falsos en local** (2027-01-01, tanda historiales, pendiente de integración). Batería (mínimo de `battery_life`/`battery_life_2`, solo si consta entre 0 y 100; fuera de ahí sin dato, `batteryPercentage` `Ring.swift:540`), señal wifi en dBm desde `health.latest_signal_strength` y en línea/fuera de línea solo si la cuenta lo declara: «Datos» (iOS) ya enseña «sin dato» cuando `isOnline` es `nil`, antes decía «en línea» por defecto. Fuente de alimentación, solar, MAC, reinicio y prueba wifi: no están. Cierre local datos 2027-01-02: si el listado trae `battery_life`/`battery_life_2` aunque el valor no conste o no sea un porcentaje válido, la batería entra declarada «sin dato» en vez de desaparecer (como Xiaomi/Aqara); sin el campo no hay fila, y la batería con valor acompaña al actual de cámara en su sitio. Cierre local datos 2027-01-02 (0217, sobre `77909d4`): la misma regla para el resto de la salud/actual de cámara ya declarado en el listado — `health.latest_signal_strength`/`wifi_signal_strength` presente sin número entra sensor `wifi_rssi` «sin dato» (título «Señal wifi» en iOS y Mac, y el sensor sin valor ya no enseña su código crudo), `led_status` presente con valor distinto de `on`/`off` entra luz `ring_light` sin estado (no apagada fingida ni desaparecida) y `siren_status` presente sin `seconds_remaining` entra sirena tipada «sin dato»; sin el campo no se crea fila. Prueba `testSaludDeclaradaSinValorNoDesaparece` en `RingTests.swift`; sin compilar ni cuenta real: no verificado | Completar la salud con lo que la cuenta ya devuelve en `health`/`raw` sin pedir nada nuevo; aviso de batería baja propio |
| Chime (vincular, tonos, volumen, posponer) | Que suene en casa al llamar o detectar movimiento; tono por evento, volumen y silencio temporal | Cuenta en la nube | **Parcial.** Volumen del Chime 0–11 con rango declarado (`Ring.swift:468`) y escritura validada (`setVolume`, `:795`); prueba de sonido `play_sound?kind=ding|motion` como enum genérico `ring_chime_sound`, ya con etiqueta legible «Probar sonido del Chime» y valores «Sonido de timbre»/«Sonido de movimiento» en «Más controles» (iOS y Mac, cierre local 2027-01-01; el código y los valores enviados no cambian). Vincular Chime a timbres/cámaras, elegir tono por evento y posponer: no están | Vinculación y tonos cuando conste el formato |
| Volumen del timbre y chime interior | Volumen del sonido del timbre en el dispositivo; activar el timbre interior de la casa | Cuenta en la nube | **Parcial, sin rango inventado** (cierre local 2027-01-01, pendiente de integración). `ring_volume` desde `settings.doorbell_volume` sigue **sin rango declarado** (`range: nil`), pero ya se emite en solo lectura (`writable: false`) y la pantalla de familia (iOS y Mac) enseña el valor como dato en vez del deslizador 0–100 inventado que tenía el volumen tipado sin rango; el volumen del Chime (0–11 declarado) sigue con deslizador escribible. Cierre local 2027-01-02 (pieza 20 de la cola 0223, pendiente de subir, compilar y cuenta real): `setVolume` ya no escribe el volumen del timbre —antes aceptaba cualquier valor ≥ 0 sin techo pese a constar en solo lectura— y lo rechaza sin enviar nada; el Chime exige familia `chimes`, valor numérico declarado y 0–11, un `volume` en otra familia no hereda rango ni escritura, y `doorbell_volume` presente sin número entra «sin dato». Prueba `testVolumenTimbreSoloLecturaNoSeEscribe` en `RingTests.swift`. Chime interior `ring_in_home_chime` hecho como genérico y ya con etiqueta legible «Timbre interior de la casa» (también «Detección de movimiento» y «Avisos de movimiento» para sus genéricos). Cierre local 2027-01-02 (pieza 28 de la cola 0223, pendiente de subir, compilar y cuenta real): un `chime_settings.enable` presente sin booleano ni número válido constaba escribible sin estado y se escribía igual; ahora queda «Timbre interior de la casa · sin dato» en solo lectura en «Más controles» (iOS y Mac) y la acción se rechaza sin enviar petición, con booleano o número sigue el interruptor. Prueba `testTimbreInteriorSinValorValidoNoSeEscribe` en `RingTests.swift` | Declarar el rango real del volumen del timbre cuando conste con cuenta real y reactivar su escritura; hasta entonces no se ofrece deslizador |
| Compartir usuarios y permisos | Invitar a familiares/amigos/instaladores con niveles limitado/estándar/avanzado por ubicación y dispositivo | Cuenta en la nube | **Ausente.** Ninguna llamada de usuarios/permisos en `Ring.swift`. Lo compartido *con* el usuario sí se lista (`authorized_doorbots`), pero no se puede invitar ni cambiar permisos desde aquí | Invitar y gestionar permisos; mientras tanto, decir en la interfaz que se hace en la app de Ring |
| Añadir un dispositivo nuevo | Configurar un timbre/cámara/Chime nuevo guiado por la app, con su wifi y ubicación | No consta vía con la cuenta: exige proximidad y aprovisionamiento de la app oficial | **Ausente.** Ningún flujo de alta en el código descargado; House Control solo lee la cuenta ya configurada | No prometerlo: guiar a darlo de alta en la app de Ring y que aparezca aquí al refrescar |

### Conteo Ring (23 funciones)

- **Hecho en código (9):** inicio de sesión con 2FA, sesión guardada,
  listado de dispositivos, abrir puerta Intercom, sirena, luz/foco, chime
  interior, instantánea e historial de eventos. Instantánea e historial
  ya están en la cabeza `be08bd9`; sirena tipada y luz como variante
  constan en sus filas como pendientes de integración. Todo sin
  verificar con cuenta real. El chime interior vive dentro de la fila
  Chime, contada parcial abajo: por eso 9 + 7 + 8 suma 24 menciones
  sobre 23 filas (contando filas).
- **Parcial (7):** ubicaciones, notificaciones (eventos activos dentro de
  la app en local, sin push), ajustes de movimiento, batería/salud, Chime,
  volumen del timbre, grabaciones (por evento y la última, en local).
- **Cliente sin interfaz (0):** instantánea, historial, última grabación
  y eventos activos ya tienen pantalla; falta integrarlo y probarlo.
- **Ausente (8):** vídeo en directo, intercomunicador de audio,
  zonas de movimiento, respuestas rápidas, modos/Ring Alarm,
  Smart Lighting, compartir usuarios, añadir dispositivo.

### Siguiente paso de mayor valor en Ring

Eventos activos dentro de la app cerrados **en local** (2027-01-01, sobre
`be08bd9`): falta integrarlo, compilar en Xcode y probarlo con una cuenta
Ring real (en especial que `dings/active` traiga `doorbot_id` y fecha en
formato conocido; si no, el bloque saldrá vacío y habrá que ajustar el
parseo con evidencia, sin inventar la hora). El siguiente cierre de mayor
valor en Ring es el push real de timbre/movimiento con su registro, para
avisar fuera de la app; el vídeo en directo WebRTC vale más a la larga,
pero es trabajo grande y frágil, y va después o en paralelo si se asume
ese coste. Cerrado en local (2027-01-01, pendiente de integración): etiquetas
legibles para los genéricos `ring_*` de «Más controles» y volumen del
timbre sin deslizador inventado (solo lectura hasta conocer su rango
real con cuenta real). Zonas de movimiento y respuestas rápidas siguen
sin vía declarada en el cliente: no se inventa su payload. Cierre local
2027-01-02 (pieza 9 de la cola 0223): sensibilidad de movimiento,
grabación de audio, aviso de voz y directo desactivado ya leídos en
`settings` se enseñan en solo lectura en «Más controles» (iOS y Mac)
en vez de descartarse; escribirlos sigue sin vía constatada. Cerrado en
local en la tanda de historiales y datos actuales (2027-01-01,
pendiente de integración, compilar y cuenta real): grabación de cada
evento del historial por la vía `share/play` ya conocida, «última
grabación» elegida por fecha declarada y no por orden de lista, y
auditoría de datos falsos de la marca —`location_id` ya no se enseña
como casa, `led_status` distinto de `on`/`off` ya no es «apagado»,
batería fuera de 0–100 ya no se enseña, caducidad del token sin
`expires_in` ya no se inventa (antes 3600 s por defecto), «Estado: en
línea» sin dato ya es «sin dato», el vacío de eventos activos ya no
afirma que no haya llamada, y la cerradura sin estado (intercom) ya
no se pinta abierta ni bloquea el botón de abrir—. La instantánea ya
era honesta: enseña la hora de carga y avisa de que puede ser la
última imagen guardada; la cuenta no devuelve su fecha de captura en
la vía revisada y no se fabrica. Cierre local posterior
(2027-01-01, sobre `e9c83bc`, pendiente de integrar, compilar y
cuenta real): detección avanzada de movimiento y «detectar solo
personas» en «Más controles» del supercomponente único, solo si la
cuenta declara ambos booleanos en `settings`, escritos por el PATCH
de ajustes ya conocido dentro de `motion_settings`; es el siguiente
cierre de cámara sin inventar payload (push y WebRTC siguen siendo
los huecos mayores, sin vía cerrada en esta tanda).

### Fuentes Ring

Ayuda y producto oficiales (URLs literales de la búsqueda, 2027-01-01):

- Verificación en dos pasos: https://ring.com/es/es/support/articles/2mmqs/setting-up-two-step-verification-for-Ring
- Vídeo en directo e intercomunicador: https://ring.com/es/es/support/articles/sjo2f/Using-Live-View
- Historial de eventos: https://Ring.com/es/es/support/articles/16fks/Using-Event-History-Timeline
- Planes Ring Protect: https://ring.com/es/es/plans
- Zonas de movimiento: https://ring.com/es/es/support/articles/85pqb/Using-Camera-Motion-Zones
- Detección de movimiento: https://Ring.Com/es/es/support/articles/q986o/using-motion-detection
- Alertas de timbre y movimiento: https://ring.com/es/es/support/articles/d6p12/priority-alerts-ios-do-not-disturb-mode
- Respuestas rápidas: https://ring.com/es/es/support/articles/ztd70/Setting-up-Quick-Replies-in-the-Ring-App
- Modos del dispositivo: https://ring.com/es/es/support/articles/p0klz/Controlling-Your-Ring-Devices-with-Modes
- Armar y desarmar Ring Alarm: https://ring.com/es/es/support/articles/8fscc/Arming-Disarming-and-Setting-Modes-on-your-Ring-Alarm
- Permisos de usuarios compartidos: https://ring.com/mx/es/support/articles/clv68/managing-permissions-for-users
- Gestionar acceso a la cuenta: https://ring.com/es/es/support/articles/hpw10/manage-access-ring-account-devices
- Estado del dispositivo: https://ring.com/mx/es/support/articles/1irvs/Device-Health-Ring-App
- Notificaciones de batería baja: https://ring.com/es/es/support/articles/hof51/Learn-About-Low-Battery-Notifications
- Vincular Chime y tonos: https://ring.com/es/es/support/articles/l3fb7/Setting-Up-Chime-Tones-Ring-Doorbell
- Ring Intercom: https://ring.com/es/es/support/articles/xwk4u/Ring-Intercom-Support
- Floodlight Cam (foco y sirena): https://ring.com/es/es/products/floodlight-cam-4k-plus

Del repositorio: `docs/matriz-paridad-familias.md` (Ring vertical de
seguridad/puerta; historial tras Protect; sin SD/RTSP/PTZ local que conste),
`docs/catalogo-ramas-producto.md` (9 ramas Ring; Alarm, Smart Lighting,
Z-Wave y garaje pendientes; solo 3 familias de vídeo + chime + intercom
mapeadas), `docs/plan-espanol-integraciones-directas.md` (login con 2FA y
token renovable; directo WebRTC pendiente explícito) y
`docs/fuentes-home-assistant.md` (qué expone la vía abierta de Ring; no es
contrato nativo).

---

## 2. Xiaomi (Mi Home / Xiaomi Home)

Verificado contra el código en la cabeza `be08bd9b9d89204fabf4734456df3228c40c7927`
(rama `espanol-integraciones-directas`): `Xiaomi.swift` de 1359 líneas
(blob `3e167e4ada952a2e9d7bca884c595ae03f3d2dc1`), `Familias.swift`,
`Capacidades.swift`, `CapacidadesAmpliadas.swift`, `MapeadorFunciones.swift`,
`Modelos.swift` y `VistaFamiliaDispositivo` en iOS y Mac, tal como vienen en
la base de esta pasada. Sin cuenta Xiaomi real: **nada está verificado contra
la nube de Xiaomi**, solo contra el código, y sin compilar (no hay toolchain
Swift en esta máquina). Nota de integración del coordinador: el árbol local de esta pasada traía un `Xiaomi.swift` anterior a `be08bd9`; en la cabeza sí están los modos enumerados MIoT (`valueList` con valor y etiqueta), los botones de acción MIoT y el genérico numérico sin rango en solo lectura, y el cierre de esta pasada se fusionó a tres vías sobre esa cabeza sin perderlos. En esta pasada se cierra además la medición del enchufe (potencia,
consumo acumulado, tensión y corriente semánticos), sin compilar y sin
verificar con cuenta real. Tanda posterior sobre la cabeza
`256a9f87fc3bbbc36cb33fc40037b82367194040` (acciones MIoT, modos
enumerados y medición de enchufe ya cerrados, sin duplicarlos): sensor
de puerta legible abierto/cerrado y batería enumerada sin fingir
porcentaje, también sin compilar y sin cuenta real. Tanda de
historiales y datos actuales (sin compilar, sin cuenta real):
`history()` por la vía de estadísticas documentada por Xiaomi
(`app/v2/user/statistics`, clave `siid.piid`) y, para sensores,
historial de propiedades reportadas (`app/user/get_user_device_data`);
sección «Historial» en la ficha de familia iOS/Mac con «sin dato» si
la cuenta no devuelve serie, fecha de última lectura solo si
`prop/get` trae `updateTime`, y auditoría de datos falsos de la
marca (rangos 0–100/1700–6500 K por defecto, °C y porcentaje
supuestos, región pintada como categoría y «en línea» sin dato:
retirados). Idea de Andres incorporada en el modelo de datos: los
datos viven en su sitio del modelo 3D —al acercarse a la puerta,
hora de apertura/cierre y gráfico del día con apertura y cierre
emparejados como inicio/fin de la misma línea
(`IntervaloApertura.intervalos`, `Familias.swift`); al acercarse a
la habitación/objeto del termómetro, dato actual e histórico—.
En esta tanda la ficha enseña esos intervalos y la serie; el
pintado por proximidad en el 3D queda preparado en el modelo
(intervalos con extremos `nil` = sin dato) y depende de que la
API dé muestras de contacto con fecha, que es lo que falta
confirmar con cuenta real. Tanda de cámara sobre la cabeza
`e9c83bce04c520a15b48e9af418bb4ab84778843` (sin compilar, sin
cuenta real): la cámara se reconoce por lo que declara su
especificación (servicio `camera-control` o propiedades/acciones
de cámara), no solo por «.camera.» en el modelo; `ptz-camera` en
falso ya no enseña PTZ en una cámara fija; y la visión nocturna
se lee y se escribe por la descripción declarada de cada valor
de `night-shot`, porque hay especificaciones con
0 = encendido/1 = apagado/2 = auto y otras con
0 = apagado/1 = encendido/2 = auto —el código anterior trataba
0 como apagado y escribía 0/2 fijos, así que en el primer
dialecto apagar encendía—. Sin lista declarada identificable,
`night-shot` queda genérico con sus opciones y el interruptor
no inventa ningún número. Títulos en español en iOS y Mac para
lo genérico declarado de cámara/enchufe (`recording-mode`,
`detection-sensitivity`, `default-power-on-state`, etc.); las
opciones enumeradas no se traducen porque la etiqueta casa con
el valor declarado que se escribe.

Hecho de partida: Xiaomi no ofrece a terceros una API de cuenta de usuario
equivalente a Mi Home en las fuentes revisadas. El cliente habla con la nube
privada de la cuenta (`account.xiaomi.com` y `*.api.io.mi.com` por región,
`Xiaomi.swift:18` y `cloud` `:1049`) con identidad de cliente inyectada y vacía por
defecto (`XiaomiClientIdentity`, `:45`): es
«cuenta en la nube» con identidad necesaria/no oficial, no con identidad
propia concedida. La especificación MIoT de cada modelo se descarga en tiempo
de ejecución de `miot-spec.org` (`:90`, `loadSpec` `:724`), así que el control
depende de lo que declare esa especificación, no de una lista de modelos.

### Cómo se obtiene el listado y qué declara la API (ORM)

- **Listado real manda.** Por cada región con sesión se pide
  `app/home/device_list` (`deviceList`, `Xiaomi.swift:694`) y se conserva
  `did`, nombre, modelo, casa/habitación si vienen, en línea y URN de
  especificación si viene; la clave es `región|did` (`XiaomiRawDevice.key`,
  `:261`), así que el mismo `did` en dos regiones son dos dispositivos y cada
  acción enruta a la región guardada de ese dispositivo (`cloud(region:)`,
  `:1049`). Una región caída no tumba las demás (`discoverDevices`, `:651`).
- **Declaración MIoT completa, leída en tiempo de ejecución.** Modelo → URN →
  especificación en `miot-spec.org/miot-spec-v2/instance` (`loadSpec`, `:724`,
  con caché por URN y por modelo). `parseSpec` (`:753`) lee servicios
  (`siid`) con propiedades (`piid`: nombre corto del URN, formato,
  lectura/escritura, unidad, rango `value-range` mínimo/máximo y
  `value-list` con valor y descripción de cada opción) y acciones
  (`aiid`). No lee eventos MIoT ni el paso (`step`) del rango. Sin especificación, el dispositivo entra como
  desconocido de solo lectura (`providerDevice`, `:1162`), nunca con comandos
  inventados: es la prueba de fuego para un modelo nuevo mañana.
- **Mapeo ORM.** `capability` (`Xiaomi.swift:1405`) traduce por nombre MIoT a la capacidad
  unificada conservando la correspondencia nativa en el código
  `siid:piid:nombre` (y `action:siid:aiid:nombre` en acciones): encendido,
  brillo y temperatura de color con su rango declarado, temperatura (unidad
  declarada `celsius`/`fahrenheit` enseñada como °C/°F), humedad,
  batería solo si es porcentaje (enumerada, p. ej. 0 = llena y 1 = baja,
  entra genérica con su descripción, nunca como «0 %»), presencia, energía
  (potencia/consumo/tensión/corriente) y algún electrodoméstico. El sensor
  de puerta se decide por servicio y propiedad: `contact-state` booleano
  del servicio `magnet-sensor` (servicio conservado en `XiaomiProperty`,
  `:231`, desde `parseSpec`) entra en solo lectura siempre y se pinta
  «Puerta / ventana: cerrado/abierto» en iOS y Mac; el mismo nombre en
  otro servicio (p. ej. una aspiradora) sigue genérico sin semántica de
  puerta. La familia sensor también se deduce de `magnet` en el modelo o
  del código `:contact-state` (`Familias.swift:167`, `:211`), para que un
  sensor sin batería porcentual no caiga en genérico; la cámara se agrupa en
  `camera`/`cameraControl` si su especificación declara el servicio
  `camera-control` o propiedades/acciones de cámara (`night-shot`,
  `recording-mode`, seguimiento, `ptz-camera`, `ptz-calibrate`,
  `ptz-move`, `start-hls-stream`), sin depender de «.camera.» en el
  modelo y sin lista cerrada de modelos. Solo se consumen en la
  sección Cámara los interruptores declarados booleanos y
  `night-shot` con lista identificable; el resto queda genérico. Todo lo demás declarado entra
  genérico por tipo (bool/número con rango y unidad/enumerado/texto) en «Más
  controles» del supercomponente único iOS+Mac, y las acciones declaradas
  como botón con confirmación. La familia se deduce de modelo y capacidades
  (`Familias.swift`), sin lista blanca de modelos.
- **Escritura validada.** `perform` (`:877`) → `write`
  (`app/miotspec/prop/set`, `:940`) rechaza propiedades no escribibles y
  valores fuera del rango declarado; `runAction`
  (`app/miotspec/action`, `:973`) solo ejecuta acciones declaradas. Lo que
  MIoT declara y Mi Home esconde (p. ej. tensión/corriente del enchufe) sale
  por esta vía genérica/semántica sin inventar payloads.

| Función de la app Xiaomi Home | Qué hace | ¿Se puede aquí? | Estado verificado contra el código | Qué falta |
|---|---|---|---|---|
| Inicio de sesión | Entrar con la cuenta Xiaomi (correo, teléfono o ID) y contraseña; captcha o código solo si Xiaomi lo exige | Cuenta en la nube, identidad necesaria (cliente no oficial inyectado); se pide lo mismo que en la app oficial | **Hecho en código.** `XiaomiProvider.login(username:password:captcha:code:region:)` (`Xiaomi.swift:480`): `pass/serviceLogin` previo + `pass/serviceLoginAuth2`, captcha/código como estados sin bucle; orquestación `GestorProveedores.conectarXiaomi` (`GestorProveedores.swift:1016`) e interfaz usuario/contraseña en iOS (`ProveedoresDirectosView.swift:438`) y Mac. Teléfono español sin prefijo se normaliza a +34 (`normalizarUsuario`, `:587`) | Probar con cuenta real; sin identidad de cliente válida puede fallar el login y hay que decirlo, no fingirlo |
| Entrada por QR | Escanear con Mi Home un QR mostrado en otro dispositivo | Cuenta en la nube; solo tiene sentido con segundo dispositivo | **Hecho en código como alternativa en Mac.** `beginQRLogin`/`completarLoginQR` (`Xiaomi.swift:417`, `:442`), `conectarXiaomiQR`/`completarQRXiaomi` en el gestor (`:1079`, `:1105`) y pantalla QR solo en Mac; en iPhone no se ofrece porque no se puede escanear a sí mismo | Probar con cuenta real |
| Sesión guardada | No volver a pedir la contraseña en cada arranque | Cuenta en la nube | **Hecho en código.** Sesiones persistidas por callback (`XiaomiSession` con token y secreto por región, `:112`), contraseña nunca guardada (`CredencialesXiaomi` solo usuario/regiones/identidad); `connect()` reanuda (`:351`). No hay renovación automática: si caduca, `sesionCaducada` y a reconectar (`cloud`, `:1049`) | Probar caducidad real; renovación sin contraseña si la nube la permite: no consta |
| Multirregión | La app oficial trabaja en una región cada vez; los dispositivos de otra región no aparecen hasta cambiarla | Cuenta en la nube; aquí se puede mejorar: misma cuenta, sesión por región a la vez | **Hecho en código, mejor que la oficial.** Ocho regiones (`XiaomiRegion`, `:18`), una sesión por región (`sessions`, `regionStates`), `anadirRegion` sin reintroducir contraseña (`:363`), clave de dispositivo `región|did` (`XiaomiRawDevice.key`, `:261`), cada acción enruta a la región del dispositivo (`cloud(region:)`) y una región caída no tumba las demás (`discoverDevices`, `:651`). Interfaz: región principal + «buscar en todas» en iOS/Mac | Probar con cuenta con dispositivos en dos regiones; que una región pida captcha/código no debe bloquear las demás (en código no bloquea) |
| Listado de dispositivos | Ver todos los dispositivos de la cuenta y su estado en tiempo real | Cuenta en la nube | **Hecho en código.** `discoverDevices` (`:651`) + `deviceList` (`app/home/device_list`, `:694`) por región, deduplicado por `región|did`; estado por sondeo de propiedades legibles en lote (`refresh` `:804`, `app/miotspec/prop/get`) con presupuesto de peticiones y backoff por región | Probar con cuenta real qué devuelve el listado (nombres de casa/habitación, en línea); tiempo real es sondeo, no push |
| Casas y habitaciones | Organizar por hogares y habitaciones; varios hogares por cuenta | Cuenta en la nube para leer la propuesta; la organización propia es local a House Control | **Parcial.** Se leen `home_name`/`room_name` si el listado los trae (`:711`) y entran como propuesta editable en las casas propias multifabricante (`Casas.swift`, `importarPropuesta` `:310`); no se escribe casa/habitación en la cuenta Xiaomi (buscado en `Xiaomi.swift`: ninguna llamada de casas) | Confirmar con cuenta real si el listado trae casa/habitación; escribir en la cuenta solo si constara la vía |
| Añadir un dispositivo nuevo | Alta guiada por wifi/Bluetooth/QR, con su red y habitación | No consta vía con la cuenta: exige proximidad y aprovisionamiento de la app oficial | **Ausente.** Ningún flujo de alta en `Xiaomi.swift` ni en las pantallas de conexión; solo se lee la cuenta ya configurada | No prometerlo: guiar a darlo de alta en Xiaomi Home y que aparezca aquí al refrescar |
| Control de propiedades del dispositivo | Ajustar todo lo que el modelo declara: encendido, niveles, modos y ajustes propios | Cuenta en la nube vía MIoT-Spec del modelo | **Parcial.** Escritura validada por rango contra la especificación (`perform` `:877`, `write` `app/miotspec/prop/set` `:940`); mapeo semántico solo para encendido, brillo, temperatura de color, temperatura, humedad, batería, presencia, energía y algún electrodoméstico (`capability`, `:1239`), el resto genérico en «Más controles» con título legible (sin prefijo `siid:piid:`) y número sin rango declarado en solo lectura, sin deslizador inventado (iOS `VistaFamiliaDispositivo.swift:1092`, Mac gemela). Los enumerados MIoT conservan valor y descripción de cada opción de `value-list`, el actual casa por el valor declarado y al elegir se escribe ese valor, nunca la etiqueta | Probarlo con un modo real de cámara, enchufe o luz |
| Acciones del dispositivo | Ejecutar acciones propias del modelo: iniciar/pausar limpieza, volver a la base, alimentar, etc. según declare | Cuenta en la nube vía acción MIoT | **Hecho en código en `be08bd9`, sin verificar con cuenta real.** `runAction` (`app/miotspec/action`, `:973`) y «Más controles» en iOS y Mac muestra un botón por acción declarada, con confirmación previa y título legible (iOS `VistaFamiliaDispositivo.swift:1111`); el código `action:siid:aiid:nombre` conserva la correspondencia nativa | Probar con cuenta real; acciones que exijan argumentos de entrada seguirán fallando con error visible (se envía `in: []`, `:973`), y nombres de acción en inglés de la especificación sin traducir |
| Luz | Encendido, brillo, temperatura de color, color y escenas de luz según modelo | Cuenta en la nube | **Parcial.** Encendido/brillo/temperatura de color semánticos con rango de la especificación (`capability`, `:1247`); sin rango declarado no se inventa 0–100 / 1700–6500 K: entra genérico en solo lectura (auditoría de datos falsos de esta tanda). Los modos de luz enumerados entran enumerados con valor y etiqueta declarados. Color: no hay caso semántico en `capability` (buscado «color» en `Xiaomi.swift`: solo temperatura de color), cae a genérico. Escenas de luz: no están | Color semántico cuando conste su formato MIoT en un modelo real |
| Clima y ventilador | Aire acondicionado (consigna, modo, ventilador), ventilador (velocidad, oscilación), purificador/humidificador | Cuenta en la nube | **Parcial, con cierre local 2027-01-02 (tipo TV) pendiente de integrar, compilar y cuenta real: no verificado.** La consigna (`target-temperature`) y el modo enumerado del servicio de clima declarado en la especificación MIoT entran como termostato de familia con su rango y opciones declarados (sin rango, consigna en solo lectura en iOS/Mac, sin stepper inventado; unidad solo la declarada), el ventilador enumerado (`fan-level`) se agrupa en la sección Clima junto al termostato y la cortina declarada (`target-position`/`current-position` con rango) entra como persiana con posición en palabras; sin rango declarado la persiana sigue genérica. Escribir va a la propiedad declarada validando rango/lista (`setThermostatTarget`/`setThermostatMode`/`setCoverPosition` en `Xiaomi.swift`), el modo escribe el valor de la opción, no su etiqueta. Ventilador suelto, purificador/humidificador y oscilación siguen genéricos declarados en «Más controles» | Probar con aire y cortina reales qué servicios/propiedades declara su especificación y si acepta las escrituras; ventilador/purificador como tipo solo con papeles constatados |
| Enchufe y energía | Encendido, horarios y estadística de consumo en modelos compatibles | Cuenta en la nube | **Parcial, con la medición cerrada en esta pasada** (sin compilar, no verificado con cuenta real). Encendido semántico y medición completa si la especificación la declara (`capability`, `:1281`): `electric-power` como potencia instantánea, `power-consumption` como consumo acumulado —antes se pintaba también como potencia, pese a coexistir con `electric-power` como propiedad distinta en los enchufes MIoT—, `voltage` como tensión y `electric-current` como corriente, conservando la unidad declarada y el código `siid:piid:nombre`; la pantalla de familia ya sabía pintar las cuatro magnitudes (`nombreEnergia`, iOS `VistaFamiliaDispositivo.swift:1212`). Los modos enumerados que declare (p. ej. estado tras corte) entran con valor y etiqueta declarados. Histórico de potencia/consumo/tensión/corriente: `history()` (`Xiaomi.swift`) pide `app/v2/user/statistics` con clave `siid.piid` y `stat_hour_v3`/`stat_day_v3`/`stat_month_v3`, vía documentada por Xiaomi; solo hay serie si el fabricante configuró esa estadística para ese modelo, y si no, la ficha dice «sin dato». Cierre local datos 2027-01-02: tensión y corriente declaran `energyHistory` con su magnitud (antes solo potencia y consumo, aunque el actual ya traía las cuatro) y entran en «Historial de energía» con la unidad declarada; en su sitio 3D manda la serie de potencia y las demás magnitudes no la pisan ni gastan cuota, y el actual del enchufe enseña potencia, consumos, tensión, corriente y batería etiquetados (antes tensión/corriente se perdían en esa rama y la unidad salía como palabra declarada). Refresco parcial o fallido: lo legible queda «sin dato», no el valor anterior como actual. Entradas mínimo/máximo (`"[a,b]"`) no se resumen en un número fingido. Potencia ahora y consumo con error de lectura se pintan «sin dato», no cero, y sin unidad declarada se dice «unidad no declarada» | Probar con un enchufe real que declare las cuatro magnitudes y confirmar si su modelo tiene estadística configurada; sin eso, histórico es «sin dato» y no se reconstruye desde lecturas sueltas |
| Cámara: controles | Privacidad/reposo, visión nocturna, detección de movimiento/personas y seguimiento según modelo | Cuenta en la nube vía MIoT | **Parcial, con la visión nocturna según lo declarado cerrada en esta tanda** (sin compilar, no verificado con cuenta real). La cámara se reconoce por su especificación (servicio `camera-control` o propiedades/acciones de cámara), no solo por el modelo. Privacidad, detección y seguimiento solo si se declaran booleanos; si se declaran de otro formato quedan genéricos, no desaparecen ni reciben un booleano inventado. Visión nocturna: el estado sale de la descripción declarada del valor actual y al escribir se manda el valor descrito como apagado o, al encender, el de «auto» si consta y si no el de «encendido» (`estadoNocturna`/`valorNocturna`), porque el dialecto cambia por modelo (0 = encendido/1 = apagado en unas especificaciones y al revés en otras); sin lista identificable queda genérica y no se escribe ningún número fijo. Los demás ajustes que declare (sensibilidad de detección, modo de grabación, intervalo entre avisos, giro de imagen, tapa física, zona de privacidad…) entran genéricos con título en español en iOS y Mac y opciones declaradas sin traducir. Grabación siempre `nil` (no promete última grabación) y reposo solo si coincide con `privacy` | Probar con una cámara real de cada dialecto de `night-shot` qué declara su especificación y que apagar apaga; zonas de detección: solo el interruptor declarado, sin dibujar áreas |
| Cámara: vídeo en directo | Directo, captura y llamada bidireccional en la app oficial | Cuenta en la nube solo si el modelo declara HLS; el resto es P2P cifrado (MISS) | **Parcial.** `videoURL` (`:1024`) pide la acción `start-hls-stream` si la especificación la declara y devuelve su URL; si no, error claro `videoPendienteP2P`. Sin captura/instantánea (`snapshotImage` no implementado, hereda `nil`) y sin audio bidireccional (buscado en `Xiaomi.swift`: ningún símbolo de audio) | Directo P2P MISS es el hueco mayor de la marca; instantánea solo si constara vía en la cuenta |
| Cámara PTZ | Girar/inclinar, seguir movimiento y calibrar | Cuenta en la nube si hay acción MIoT; el movimiento real de muchos modelos va por la sesión de vídeo | **Parcial.** Seguimiento y calibración (`ptz-calibrate`) si se declaran; `ptz-camera` en falso es cámara fija y ya no enseña botones PTZ ni control vacío; mover usa acción MIoT `ptz-move` y afines si existe y, si no, error explícito de que va por MISS (`moverPTZ`, `:1007`). Sin presets salvo «Calibrar» | Va con el directo P2P; presets solo si la especificación los declara |
| Grabaciones y reproducción | Reproducir historial de microSD o nube (Xiaomi Home Secure), eventos y descarga | Nube con suscripción o tarjeta en la cámara; en comunidad consta una lista de eventos de cámara en la nube (`common/app/get/eventlist` sobre el procesador smartcamera, con clips HLS cifrados), pero no constan en las fuentes revisadas sus parámetros ni su firma GET cifrada | **Ausente, sin inventar payload.** `lastRecordingURL` no implementado (hereda `nil`), sin eventos de cámara (`doorEvents` hereda vacío) y ninguna llamada de grabación en `Xiaomi.swift`; la ficha no promete grabaciones ni eventos Xiaomi | Constatar parámetros y firma de `eventlist` con cuenta/cámara real antes de implementarlo; mientras, decir que se ve en Xiaomi Home |
| Aspirador | Iniciar/pausar/base, succión, fregado, mapa con habitaciones/zonas, historial y horarios | Cuenta en la nube para control básico; mapa cifrado sin vía constatada | **Parcial.** Sin capacidad de aspirador emitida (buscado `VacuumState` en `Xiaomi.swift`: no está): estado y ajustes como genéricos MIoT —succión y modos enumerados con valor y etiqueta declarados— y acciones (iniciar/base si se declaran) con botón. Mapa, habitaciones, zonas e historial: ausentes, coincide con `docs/catalogo-ramas-producto.md` («mapa cifrado pendiente») | Sección Aspirador de la familia desde lo declarado; mapa solo con vía constatada y cuenta real |
| Cerradura y acceso | Estado, eventos y gestión de huella/PIN/tarjeta según modelo | Cuenta en la nube para estado; credenciales exigen proximidad/identidad, no consta vía | **Parcial.** Sin capacidad de cerradura emitida (buscado `.lock` en `Xiaomi.swift`: no está): lo que declare la especificación entra genérico —enumerados con valor y etiqueta declarados—, incluidas acciones con botón y confirmación. Credenciales: ausentes | Mapear estado sin tocar credenciales; nunca desbloquear sin confirmación (ya la hay en acciones) |
| Sensores e historial | Temperatura, humedad, movimiento, contacto, fugas y sus gráficas/eventos | Cuenta en la nube para el valor actual | **Parcial, con puerta y termómetro legibles en esta tanda** (sin compilar, no verificado con cuenta real). Termómetro: temperatura/humedad/batería semánticos si se declaran (`capability`, `Xiaomi.swift:1425`), con la unidad declarada `celsius` enseñada como °C en vez de la palabra, y batería enumerada (0 = llena, 1 = baja, como declara `xiaomi.magnet.03`) como dato genérico con su descripción y título «Batería», nunca como porcentaje fingido. Puerta/ventana: `contact-state` booleano del servicio `magnet-sensor` (`:1448`) en solo lectura siempre —aunque la especificación lo declare escribible— y pintado «Puerta / ventana: cerrado» si hay contacto y «abierto» si no, en «Más controles» de iOS (`VistaFamiliaDispositivo.swift:1439`, `:1473`) y Mac gemela; `not-closed-duration` se titula «Tiempo sin cerrar» con su unidad declarada. Presencia semántica; resto genérico. La polaridad sale del nombre declarado, igual que en Aqara: pendiente confirmarla con un sensor real. Fecha: si `prop/get` trae `updateTime` se enseña «Última lectura» con esa fecha; si no, ninguna. Historial: temperatura/humedad por estadísticas documentadas y, si no hay serie, por propiedades reportadas con fecha (`app/user/get_user_device_data`, clave `siid.piid`, tipo `prop`); puerta solo por reportadas (un conteo estadístico no es una apertura), emparejando apertura y cierre en intervalos inicio/fin (`IntervaloApertura`, con extremo `nil` = sin dato si la serie empieza ya abierta o sigue abierta) para el gráfico del día junto a la puerta en el modelo 3D, y termómetro actual+histórico sobre su habitación/objeto al acercarse; en esta tanda eso se enseña en la ficha de familia y el modelo de datos queda preparado para el pintado por proximidad. Sin muestras con fecha de la API no hay intervalos ni gráfica: «sin dato», sin eventos inventados. `presenceEvents()` implementado en local 2027-01-02 sobre las muestras reportadas con fecha (`serieReportada`, la misma vía del contacto), solo si la especificación declara la propiedad de presencia legible, booleana y notificable (`notify` alimenta `hasHistory`); solo 1/0 constan como estado, repetir estado no es evento nuevo y sin esa declaración no se promete historial. En su sitio, presencia lleva medidas y batería del mismo aparato | Confirmar con cuenta real: polaridad, si `updateTime` viene, si el termómetro tiene estadística configurada o serie reportada, y si el sensor de puerta reporta cambios de contacto con fecha (clave y forma de respuesta de `get_user_device_data`); eso es lo que falta de la API para los intervalos en su sitio |
| Automatización y escenas | Tareas inteligentes y escenas entre dispositivos, por hora, ubicación, sensor o estado | Cuenta en la nube en la oficial; vía para terceros no consta en las fuentes revisadas | **Ausente.** `deviceAutomations` no implementado (hereda vacío) y ninguna llamada de escenas/automatización en `Xiaomi.swift` (buscado «scene», «automation»: nada). Las automatizaciones propias de House Control entre marcas son otro sistema y no se cuentan aquí | No inventar el formato: o vía constatada o automatización propia de House Control, diciendo que no es la de Xiaomi |
| Horarios y temporizador | Encender/apagar y tareas a horas fijas por dispositivo | Cuenta en la nube en la oficial; no consta vía | **Ausente.** Buscado «timer», «schedule», «horario» en `Xiaomi.swift`: nada. Si un modelo declara una propiedad de temporizador, entra genérica sin semántica de horario | Igual que automatización: sin formato constatado no se escribe |
| Notificaciones | Avisos de movimiento, puerta, batería y eventos en el teléfono | Push exige registrar el cliente en Xiaomi; no consta vía | **Ausente.** Sin registro push ni eventos sondeados visibles para Xiaomi (buscado «notification» en `Xiaomi.swift`: solo la URL de código de login). El sondeo de estado no genera avisos | Primero avisos dentro de la app desde el sondeo, si se decide; push real sin vía constatada no se promete |
| Compartir dispositivos y hogar | Compartir con familia por cuenta Xiaomi y control multipersona | Cuenta en la nube en la oficial; no consta vía | **Ausente.** Ninguna llamada de compartir en `Xiaomi.swift` (buscado «share»: nada). Lo compartido *con* el usuario puede venir en el listado, sin distinguirlo | Decir que se comparte en Xiaomi Home; invitar desde aquí solo con vía constatada |
| Renombrar, mover y eliminar en la cuenta | Cambiar nombre/habitación del dispositivo y darlo de baja | Cuenta en la nube en la oficial; no consta vía | **Ausente en la cuenta.** Buscado en `Xiaomi.swift`: ninguna escritura de nombre/baja. En House Control sí se puede reorganizar en casas propias sin tocar la cuenta (`Casas.swift`) | No confundir organización propia con la de la cuenta en la interfaz |
| Firmware | Ver versión y actualizar el dispositivo desde la app | Cuenta en la nube en la oficial; no consta vía segura para terceros | **Ausente.** Buscado «firmware» en `Xiaomi.swift`: nada | Guiar a Xiaomi Home; actualizar firmware sin vía constatada sería irresponsable |
| Voz y terceros | Alexa, Google Assistant y otros enlaces desde la cuenta | Acuerdo/identidad de cada tercero | **Ausente y fuera de alcance.** Ningún enlace en el código; House Control no sustituye el enlace de la cuenta Xiaomi con Alexa/Google | Decirlo si se pregunta; no es función cerrable aquí |

### Conteo Xiaomi (26 funciones)

- **Hecho en código (6):** inicio de sesión, entrada por QR en Mac, sesión
  guardada, multirregión simultánea, listado de dispositivos y acciones del
  dispositivo con botón. Todo sin verificar con cuenta real.
- **Parcial (11):** casas/habitaciones, control de propiedades, luz, clima y
  ventilador, enchufe y energía, controles de cámara, vídeo en directo, PTZ,
  aspirador, cerradura y sensores. Dentro de enchufe y energía, la medición
  (potencia, consumo acumulado, tensión, corriente) quedó cerrada en esta
  pasada sin cambiar el conteo: la fila sigue parcial por el histórico y por
  falta de prueba con cuenta real. Dentro de sensores, puerta
  abierto/cerrado y batería enumerada quedaron cerrados en la tanda sobre
  `256a9f8` sin cambiar el conteo: la fila sigue parcial por historial,
  eventos y falta de prueba con cuenta real. En la tanda de historiales
  tampoco cambia el conteo: enchufe y sensores ganan `history()` y
  «sin dato» honesto, pero siguen parciales hasta probarlos con
  cuenta real (estadística configurada por modelo y serie reportada
  de puerta por confirmar). En la tanda de cámara sobre `e9c83bc`
  tampoco cambia el conteo: controles de cámara ganan
  reconocimiento por especificación y visión nocturna según la
  lista declarada, pero la fila sigue parcial por vídeo,
  grabaciones, zonas y falta de cámara real.
- **Cliente sin interfaz (0).**
- **Ausente (9):** añadir dispositivo, grabaciones, automatización/escenas,
  horarios, notificaciones, compartir, renombrar/eliminar en la cuenta,
  firmware y voz/terceros. 6 + 11 + 9 = 26.

### Siguiente paso de mayor valor en Xiaomi

Compilar y probar con cuenta real —idealmente un sensor de puerta y un
termómetro (polaridad de `contact-state`, batería enumerada o
porcentual según modelo, `updateTime`, serie reportada de contacto
con fecha para los intervalos apertura–cierre en su sitio del 3D e
histórico del termómetro en su habitación), dispositivos en dos
regiones, un enchufe que declare las cuatro magnitudes de energía
con su estadística de consumo, una cámara de cada dialecto de
`night-shot` (que apagar apague y que la fija no enseñe PTZ), y un modo enumerado que cambiar y
releer— y mapear a semántica de familia solo lo que la
especificación declare (clima/ventilador, aspirador, cerradura, color).
El directo P2P MISS vale más a la larga, pero es trabajo grande y va
después.

### Fuentes Xiaomi

Ayuda, producto y ficha oficiales (URLs literales de la búsqueda, 2027-01-01):

- Ficha oficial Xiaomi Home (añadir, controlar, compartir, tareas inteligentes, cámara, luz, clima, ventilador, enchufe): https://play.google.com/store/apps/details?id=com.xiaomi.smarthome&hl=es_PR
- Escenas/automatización, compartir y horarios de aire acondicionado: https://www.mi.com/global/support/faq/details/KA-592518/
- Cámara C300: directo, PTZ, reproducción microSD/nube, vigilancia y notificaciones: https://www.mi.com/uk/support/faq/details/KA-130637/
- Xiaomi Home Secure (grabación en la nube con suscripción): https://www.mi.com/global/support/faq/details/KA-535370/
- Cámara C201: directo, seguimiento, línea de tiempo y almacenamiento: https://www.mi.com/uk/product/xiaomi-smart-camera-c201/
- Aspirador H50 Pro: mapa editable, modos y firmware desde la app: https://www.mi.com/my/support/faq/details/KA-673648/
- Aspirador X20 Pro: mapa, zonas, firmware y horarios: https://www.mi.com/pk/support/faq/details/KA-445208/
- Especificaciones MIoT de cámara con `night-shot` 0 = encendido, 1 = apagado, 2 = auto, `recording-mode` y `detection-sensitivity` declarados (p. ej. `chuangmi.camera.039c04`): https://home.miot-spec.com/en/spec/chuangmi.camera.039c04
- Especificación MIoT de cámara con `night-shot` 0 = apagado, 1 = encendido, 2 = auto y más modos (p. ej. `chuangmi.camera.055c02`): https://home.miot-spec.com/en/spec/chuangmi.camera.055c02
- Especificación MIoT de enchufe con `default-power-on-state` y `fault` enumerados declarados (p. ej. `xiaomi.plug.04`): https://home.miot-spec.com/en/spec/xiaomi.plug.04
- Especificación MIoT del sensor de puerta `xiaomi.magnet.03` (servicio `magnet-sensor`, `contact-state` booleano y batería enumerada 0 = llena, 1 = baja): https://home.miot-spec.com/en/spec/xiaomi.magnet.03
- Especificación MIoT del termómetro `miaomiaoce.sensor_ht.t2` (`temperature` en celsius, `relative-humidity` y `battery-level` en porcentaje): https://home.miot-spec.com/en/spec/miaomiaoce.sensor_ht.t2
- Interfaz de estadísticas de dispositivo documentada por Xiaomi (`app/v2/user/statistics`, `data_type` `stat_hour_v3`/`stat_day_v3`/`stat_month_v3`, clave `siid.piid`, respuesta `result` con `time` y `value` `"[valor]"` o `"[mínimo,máximo]"`, y estadística solo si el fabricante la configuró para el modelo): https://iot.mi.com/new/doc/accesses/direct-access/extension-development/extension-functions/statistical-interface
- Historial de propiedades/eventos reportados documentado en el SDK de extensiones de Xiaomi (`/user/get_user_device_data` con `did`, `uid`, `key`, `type` `prop`/`event`, `time_start`, `time_end`, `group`, `limit`): https://miecosystem.github.io/miot-plugin-sdk/module-miot_service_smarthome.html
- Lista de eventos de cámara en la nube en comunidad (`common/app/get/eventlist`, clips HLS cifrados; parámetros y firma no constatados en la fuente): https://ironfeet.me/xiaomi-doorbell-video-archiving-en/

Del repositorio: `docs/matriz-paridad-familias.md` (Xiaomi: cámara PTZ,
cerradura, ventilador, TV, clima, aspirador, sensores y altavoz; vídeo y
multiroom no constan), `docs/catalogo-ramas-producto.md` (10 ramas Xiaomi;
cámara con vídeo P2P pendiente y mapa de aspirador cifrado pendiente),
`docs/plan-espanol-integraciones-directas.md` (usuario/contraseña delante,
QR solo en Mac, sesiones por región, catálogo MIoT, identidad no oficial) y
`docs/connections.md` (sin sección Xiaomi propia; solo menciones en Home
Assistant/Homebridge y la nota de que Mi Home no sirve para Roborock).

---

## 3. Aqara (Aqara Home)

Verificado contra el código en la cabeza `be08bd9b9d89204fabf4734456df3228c40c7927`
(rama `espanol-integraciones-directas`; esta matriz, blob
`78da792795728509deb8a7be3574dfc1b674f977` antes de esta pasada, y
`core/Sources/HouseProviders/Aqara.swift`, blob
`456cb670bbe22dd24b13c2d5071aa12937ad1bb5` en esa cabeza, comprobados con
`git hash-object`). En esa cabeza ya están la confirmación de genéricos
sensibles y la cerradura escribible por desbloqueo remoto; el color por Hue/Saturation de la tanda anterior ya está en `be08bd9` (`parColor` y `setColor` escribiendo ambos traits), como dice su fila; el árbol local de esta pasada traía un `Aqara.swift` anterior y el cierre se fusionó a tres vías sobre la cabeza. Pasada posterior sobre la cabeza remota `256a9f87fc3bbbc36cb33fc40037b82367194040` (2027-01-01, en local y pendiente de integrar): termómetro legible con unidades solo declaradas, como dice la fila de sensores ambientales; sin compilar aquí ni cuenta real. Pasada de actuales/historiales y datos falsos (2027-01-01, en local sobre el subconjunto de la cabeza `c7718b6`, pendiente de integrar): actuales de termómetro, puerta, enchufe y cámara solo con valor/unidad declarados y «sin dato» si no constan, sin fecha de lectura porque ninguna vía la trae en el código, e historial sin emitir porque no consta vía en código ni docs del repo (ver filas de energía, sensores y cámara); auditoría de valores por defecto en las filas citadas. Idea de Andres incorporada en la misma pasada: datos en su sitio del modelo 3D preparados en `DatosEnSuSitio.swift` (puerta con horas e intervalos del día emparejando apertura→cierre, termómetro/sensor con actual e histórico sobre su objeto), solo desde eventos/muestras fechados de la API; como Aqara no da fechas en ninguna vía constatada, hoy solo se enseñaría el actual sin hora y el gráfico/histórico quedan sin datos, no inventados. La vista 3D que lo pinta al acercarse no está en este subconjunto.
Sin cuenta Aqara real: **nada de lo siguiente está verificado contra la
nube de Aqara**, solo contra el código, y sin compilar aquí (no hay
`swiftc`, `xtool` ni `swift`, comprobado con `which`).

Hecho de partida que condiciona toda la tabla: hay **dos clientes Aqara y
ninguno entra solo con la cuenta sin identidad**. La Open API oficial
(`AqaraProvider`, `Aqara.swift:245`) firma cada petición con identidad de
aplicación inyectada (`AqaraAppIdentity`, `:23`; sin valores en el
repositorio) y autoriza por código a la cuenta o por OAuth en la página
oficial. La nube privada (`AqaraCuentaProvider`, `AqaraCuenta.swift:42`)
entra con usuario y contraseña como Aqara Home, pero firmando con identidad
inyectada desde Info.plist (`AqaraIdentidadCuenta.desdeInfoPlist`, `:25`) y
clave RSA opcional; sin identidad, error claro y nada que conseguir por
parte del usuario. Además las dos vías no dan lo mismo: la Open API mapea
traits declarados por cada dispositivo; la privada solo clasifica por
subcadena del modelo (`capacidades(modelo:)`, `AqaraCuenta.swift:160`) y
solo sabe encender/apagar (`perform`, `:275`). La interfaz tampoco es
simétrica: en iOS la vía principal visible es cuenta y contraseña
(`ProveedoresDirectosView.swift:381`, `conectarAqaraCuenta`), en Mac es la
autorización oficial (`ProveedoresDirectosMac.swift:448` y `:850`); el
código de la Open API queda en «Avanzado (opcional)» en ambas.

| Función de la app Aqara Home | Qué hace | ¿Se puede aquí? | Estado verificado contra el código | Qué falta |
|---|---|---|---|---|
| Inicio de sesión con la cuenta | Entrar con correo/teléfono y contraseña y controlar desde cualquier sitio con internet | Identidad necesaria: la puerta oficial exige identidad de aplicación registrada y la privada firma con identidad de la app oficial; sin una de las dos no hay login de terceros solo con la cuenta | **Parcial.** Dos vías en código, ninguna con identidad propia: privada usuario/contraseña `AqaraCuentaProvider.connect()` (`AqaraCuenta.swift:124`, `app/v1.0/lumi/user/login`, MD5 + RSA si hay clave inyectada) orquestada en `GestorProveedores.conectarAqaraCuenta` (`GestorProveedores.swift:766`), que sin identidad devuelve «falta la identidad inyectada y no tienes que conseguir nada»; y OAuth oficial `urlAutorizacionCuenta`/`completarAutorizacionCuenta` (`Aqara.swift:375`, `:393`) vía `iniciarAutorizacionAqara` (`GestorProveedores.swift:855`). Se pide lo mismo que en la oficial, pero hoy no entra sin identidad inyectada fuera del repositorio | Identidad de House Control (acuerdo con Aqara) o asumir la inyectada; unificar la vía principal entre iOS y Mac; probar con cuenta real |
| Código de verificación | Autorizar la cuenta con un código enviado por correo o SMS, sin contraseña | Identidad necesaria: la Open API firma también la petición del código | **Parcial.** `solicitarCodigo()`/`confirmarCodigo()` (`Aqara.swift:332`, `:355`): intents `config.auth.getAuthCode` (token de 30 días) y `config.auth.getToken`, con espera de reenvío; orquestación `conectarAqara`/`confirmarCodigoAqara` (`GestorProveedores.swift:778`, `:818`). En la interfaz está plegado en «Avanzado (opcional)» junto a appId/keyId/appKey, que es justo lo que no se debe pedir por defecto | Que deje de ser vía visible cuando haya identidad propia; probar con cuenta real |
| Sesión guardada y renovación | No volver a entrar en cada arranque | Cuenta en la nube | **Parcial, y roto en la vía privada.** Open API: sesión persistida por callback (`AqaraSession`, `Aqara.swift:103`), renovación anticipada y reintento único tras token rechazado (`refreshSession`, `:449`; `intent`, `:1120`), restaurada por `FabricaProveedores.construirAqara`. Privada: `conectarAqaraCuenta` crea el proveedor sin `onSesion` ni sesión guardada y la fábrica nunca construye `AqaraCuentaProvider` (buscado en `FabricaProveedores.swift`: solo `AqaraProvider`), así que al reiniciar la app esa conexión no se restaura y hay que volver a meter la contraseña. `disconnect()` de la Open API tampoco limpia la sesión guardada (`Aqara.swift:482`) | Persistir y restaurar la sesión privada sin guardar la contraseña, o retirar esa vía si manda la oficial; limpiar sesión al desconectar; probar caducidad real |
| Listado de dispositivos | Ver todos los accesorios de la cuenta y su estado | Cuenta en la nube, con la identidad de arriba | **Parcial.** Open API: `discoverDevices()` (`Aqara.swift:526`) pagina `query.device.info`, carga configuración de traits Matter por did y resto por modelo (`loadConfigurations`, `:581`) y valores en lote (`loadValues`, `:704`, `spec.query.trait` de 50 en 50), con cuota mensual contada (`AqaraQuota`, `:126`) y sondeo espaciado según consumo. Privada: `discoverDevices()` (`AqaraCuenta.swift:179`, `app/v1.0/lumi/app/position/device/query`) lista todo, pero clasifica por subcadena del modelo: una cerradura, cortina o termostato que no case con las subcadenas entra como `unknown` «sin clasificar» (`capacidades`, `:160`) | Que la vía que entre sea la de traits; probar con cuenta real qué devuelve cada listado (hijos de hub, Matter de terceros, compartidos) |
| Casas y habitaciones | Crear hogares y habitaciones y asignar accesorios | Cuenta en la nube para leer la propuesta; escribir en la cuenta no consta vía | **Parcial.** Open API: `homeName` y `roomName` son `nil` (`mapDevice`, `Aqara.swift`); el `positionId` crudo ya no se enseña como nombre de casa (queda en `raw`), así que la casa propuesta no inventa nombre. Privada: sí trae `homeName`/`positionName` si el listado los da (`AqaraCuenta.swift:196`). Ninguna vía escribe casa/habitación en la cuenta (buscado en ambos archivos: ninguna llamada de posiciones); la organización propia multifabricante es de House Control (`Casas.swift`) y no se cuenta como paridad | Resolver nombre de posición en la Open API o decir que no consta; no confundir organización propia con la de la cuenta |
| Añadir un dispositivo nuevo | Alta guiada de hub, sensor, cerradura o cámara, con su red y habitación | No consta vía con la cuenta: exige proximidad y aprovisionamiento de la app oficial | **Ausente.** Ningún flujo de alta en `Aqara.swift`, `AqaraCuenta.swift` ni en las pantallas de conexión; solo se lee la cuenta ya configurada | No prometerlo: guiar a darlo de alta en Aqara Home y que aparezca aquí al refrescar |
| Control de lo que declara cada dispositivo | Ajustar los ajustes propios de cada modelo, no solo encendido | Cuenta en la nube vía traits declarados (Open API); la privada no | **Parcial.** Open API: escritura validada contra el trait declarado (`perform`, `Aqara.swift:769`, `spec.write.trait`; rechaza no escribible y fuera de lista en enumerados) y resto genérico por tipo con rango/valores declarados (`genericCapability`, `:1072`). Rangos solo declarados (pasada de datos falsos): brillo, temperatura de color y cortina sin mínimo/máximo declarado ya no reciben 0–100/2700–6500 de reserva, quedan como dato genérico legible sin deslizador (`rangoDeclarado`); la consigna sin rango queda como dato en Clima sin stepper ni «°C» inventado en Aqara, y el volumen sin rango declarado tampoco desliza 0–100 en la vista (iOS y Mac). Privada: solo `setPower` (`AqaraCuenta.swift:275`, `app/v1.0/lumi/res/write` con `4.1.85`); cualquier otra acción lanza «solo encendido/apagado» | Quitar rangos no declarados (sin rango, sin deslizador); que la vía privada no prometa controles que no tiene |
| Luz: encendido, brillo y temperatura de color | Encender, atenuar y ajustar el blanco de bombillas y tiras | Cuenta en la nube vía traits | **Parcial.** Semántico en Open API: `OnOff` por canal si hay varios endpoints, `CurrentLevel`, `ColorTemperature` (`mapDevice`, `Aqara.swift:927` en adelante) con escritura acotada al rango declarado (`resolve`, `:808`). En la privada una luz o interruptor solo enciende/apaga, ya sin capacidad de energía supuesta ni «W» inventado; la energía sin unidad solo se emite en modelo `plug` (`capacidades`, `AqaraCuenta.swift`). Escenas de luz: no están | Probar con luz real qué traits declara; escenas solo si constara su vía |
| Luz: color | Elegir color en luces RGB | Cuenta en la nube si el modelo declara los traits; el propio código los nombra Hue/Saturation | **Parcial, mejorado en local y pendiente de push y de cuenta real** (2027-01-01). Antes `setColor` lanzaba «color por Hue/Saturation» y los traits entraban como números genéricos. Ahora, si el modelo declara el par Hue/Saturation en el mismo endpoint, numérico, escribible y con rango declarado en los dos (`parColor`, `Aqara.swift`), entra como capacidad `.color` en la sección Luz del supercomponente (selector ya existente en iOS y Mac, sin duplicado genérico) y `setColor` escribe ambos traits en una sola llamada `spec.write.trait`, normalizando por el rango que declare cada trait sin asumir escala (0–360, 0–254, 0–100…); el valor actual se enseña en #RRGGBB a brillo pleno solo si constan tono y saturación. Trait suelto, de solo lectura o sin rango: sigue genérico visible en «Más controles», sin selector que falle. En la vía privada una luz sigue solo encendiendo/apagando. Sigue contradiciendo `docs/catalogo-ramas-producto.md`, que da la iluminación Aqara por «cubierto» incluido color sin matizar identidad ni vía privada | Probar con luz RGB real qué traits y rangos declara (los nombres Hue/Saturation constan solo en el propio código); corregir el catálogo; color también en la vía que quede |
| Interruptores, enchufes y relés | Encender por canal y ver consumo del aparato conectado | Cuenta en la nube | **Parcial.** Open API: canales por endpoint (`OnOff` con canal si hay más de uno) y energía potencia/tensión/corriente/total si se declara (`CurrentPower`/`ActivePower`, `CurrentVoltage`, `CurrentCurrent`, `TotalEnergy` en `mapDevice`), ahora con la unidad solo si el trait la declara y «sin dato» si la medida declarada aún no tiene valor (pasada del termómetro sobre `256a9f8`, en local). Privada: un solo encendido sin canal y, solo en `plug`, potencia sin unidad si responde `load_power`/`0.12.85` (`refresh`, `AqaraCuenta.swift`); encendido solo consta con 1/0 (otro valor, «sin dato», y la fila ya no se ve como interruptor apagado), sin respuesta al refrescar los valores quedan «sin dato» en vez de viejos como actuales, y un interruptor doble se enseña como uno. Un `OnOff` declarado de solo lectura ya no entra como encendido común (la vista lo pintaba como interruptor que fallaba al escribir): queda como dato genérico legible y la escritura se rechaza sin petición (pasada 07:21, en local) | Canales también en la vía que quede; probar con enchufe e interruptor doble reales |
| Energía e histórico de consumo | Consumo actual y estadística en enchufes compatibles | Cuenta en la nube para el valor actual; histórico no consta vía | **Parcial.** Valor actual sí (fila anterior). Histórico: `history()` no está implementado en ninguno de los dos proveedores (hereda el `nil` de `Proveedor.swift`; buscado en ambos archivos y en esta matriz, sin vía constatada), no se emite capacidad `energyHistory` ni fecha de lectura, y un test lo fija (`testSinDatosFalsosNiHistorialInventado`) | Histórico solo si la cuenta lo expone por vía que conste; hoy no consta en el código |
| Cortina, persiana y garaje | Abrir/cerrar por porcentaje y programar horarios | Cuenta en la nube vía trait de posición | **Parcial.** `TargetPositionPercentage`/`CurrentPositionPercentage` a capacidad de cortina (`Aqara.swift:988`) y `setCoverPosition` acotado (`:852`), con deslizador en la familia. Sin rango declarado ya no hay cortina 0–100 inventada: queda dato genérico. Defecto: si el modelo declara ambos traits con rango se emiten dos capacidades de cortina y la vista se queda con la última (`PerfilDispositivo` en `Familias.swift`); inclinación de persiana no se mapea (cae a genérico si se declara); en la privada una cortina entra `unknown` o como encendido si el modelo contiene «switch». Horarios: fila de horarios | Una sola capacidad de cortina (objetivo manda, actual como dato); probar con motor real |
| Termostato y válvula de radiador | Consigna por habitación, modos, horarios, geovalla y pausa por ventana abierta en modelos compatibles | Cuenta en la nube para consigna/modo vía traits; horarios y geovalla no constan vía | **Parcial.** `TargetTemperature` + `ThermostatMode` con valores declarados a sección Clima (`mapDevice`, `Aqara.swift`; escritura en `resolve`), ya emitida aunque consigna o modo aún no tengan valor, con rango y unidad solo si constan (sin 5–35 ni «°C» de reserva en Aqara), modos enseñados con su texto crudo sin traducir. Horarios inteligentes, geovalla, detección de ventana y sensor externo vinculado: buscados en ambos proveedores, no están. En la privada un termostato no casa con ninguna subcadena y entra `unknown` | Traducir modos conocidos sin cambiar el valor enviado; horarios/geovalla solo con vía constatada |
| Aire acondicionado por infrarrojos del hub | Controlar AC y TV por IR del hub, con aprendizaje y termostato de AC con sensor | Cuenta en la nube en la oficial; vía para terceros no consta en las fuentes revisadas | **Ausente.** Ningún símbolo IR en `Aqara.swift` ni `AqaraCuenta.swift` (buscado «infrared», «IR», «learn»: nada); si el hub declara traits de clima pueden entrar genéricos, sin semántica de AC ni aprendizaje de mando | No inventar el formato IR: o vía constatada o decir que se hace en Aqara Home |
| Sensores ambientales | Temperatura, humedad y presión; calidad de aire en modelos compatibles | Cuenta en la nube para el valor actual | **Parcial, mejorado en local y pendiente de integrar y de cuenta real** (2027-01-01, sobre `256a9f8`). Open API: temperatura/humedad/batería semánticos si se declaran (`CurrentTemperature`, `CurrentHumidity`/`Humidity`, `BatteryPercentage`/`RemainingBattery`/`BatteryLevel` en `mapDevice`, `Aqara.swift`), ahora con la unidad solo si el trait la declara (antes reserva inventada «°C», y «W»/«V»/«A»/«kWh» en energía); humedad o batería con unidad declarada distinta de «%» ya no se disfrazan de porcentaje: quedan como dato genérico de solo lectura con su unidad y rango declarados (`medidaGenerica`). Presión, CO2, TVOC, iluminancia y demás medidas sin caso semántico siguen genéricas por tipo, pero «Más controles» en iOS y Mac ya pinta todo número genérico de solo lectura como dato legible con su unidad declarada y título del trait (código Aqara `endpoint:función:trait` reducido al trait, CamelCase separado; título conocido en español para temperatura/humedad/batería/potencia/tensión/corriente/energía total), no como deslizador deshabilitado. Temperatura, humedad, batería y energía declaradas sin valor se enseñan «sin dato» en vez de desaparecer (`humedadDeclarada`/`bateriaDeclarada` en `PerfilDispositivo`, `Familias.swift`). Historial y gráficas: ausentes y sin emitir `sensorHistory`, porque no consta vía en el código ni en los docs revisados; tampoco consta fecha de lectura en ninguna vía, así que no se enseña ninguna. Porcentaje de humedad/batería fuera de 0–100 queda «sin dato» en ambas vías, y al refrescar sin respuesta el valor anterior deja de enseñarse como actual. Cierre local datos 2027-01-02 (0217, sobre `77909d4`): la humedad/batería declarada con unidad distinta de «%» (p. ej. «%RH») ya no queda enterrada en «Más controles»: el perfil la pone con las medidas del termómetro/sensor (`sensores` en `Familias.swift`, solo códigos exactos de humedad/batería y solo lectura), con su unidad declarada, sin convertirla a % y sin duplicarla en genéricos; y la temperatura sin unidad declarada ya no se enseña con «°C» de reserva en la ficha iOS/Mac (número a secas, unidad solo declarada). Aserciones nuevas en `AqaraTests.swift` sobre el termómetro «%RH» ya existente; sin compilar ni cuenta real: no verificado. En la privada la escala /100 de temperatura/humedad cuando el bruto supera 100 sigue siendo suposición del código sin verificar con cuenta real. Cierre local 2027-01-02 (pieza 11 de la cola 0223, sobre el árbol integrado): humedad y batería declaradas dos veces por alias o endpoint (`CurrentHumidity`+`Humidity`, `BatteryPercentage`/`RemainingBattery`/`BatteryLevel`) ya no se pisan en silencio en el perfil unificado (`PerfilDispositivo`, `Familias.swift`): manda la primera con valor, las demás quedan como medida visible con su código en la sección del sensor (iOS y Mac, título legible ya existente), una sin valor no borra la válida y si la primera no trae valor manda la que lo trae dejando la primera «sin dato» visible; prueba `testHumedadYBateriaDuplicadasNoSePisan` en `FamiliasTests.swift`, sin compilar el paquete ni cuenta real: no verificado. Cierre local 2027-01-02 (pieza 22 de la cola 0223, sobre el árbol integrado): la temperatura declarada dos veces (segundo endpoint `CurrentTemperature`) ya no queda tapada por la primera declaración sin valor en el perfil unificado (`PerfilDispositivo`, `Familias.swift`): manda la primera con valor, las demás quedan como medida visible con su código y unidad declarada, una sin valor no borra la válida y la primera sin valor queda «sin dato» visible; en `mapDevice` (`Aqara.swift`) la actual del termostato es igualmente la primera con valor. Prueba `testTemperaturaDuplicadaNoSePisa` en `FamiliasTests.swift`, sin compilar el paquete ni cuenta real: no verificado. En su sitio del modelo 3D (`DatosSensorEnSuSitio`): actual con unidad declarada sobre su objeto/habitación al acercarse e histórico solo si la API da serie fechada; con Aqara hoy, actual sin fecha y sin gráfico. En la privada el termómetro por subcadena de modelo ya no lleva «°C» inventado y contacto/movimiento/vibración/fuga ya no reciben temperatura ni humedad falsas, solo batería (`capacidades`, `AqaraCuenta.swift`); sigue siendo clasificación por modelo, no por declaración | Probar con termómetro real qué traits y unidades declara cada vía; historial solo con vía constatada |
| Sensores de seguridad y presencia | Contacto puerta/ventana, movimiento, ocupación, fuga, humo y CO, con avisos | Cuenta en la nube para el estado actual | **Parcial, mejorado en local y pendiente de push y de cuenta real** (2027-01-01, sobre `be08bd9`). Antes los siete traits quedaban `genericBool` de solo lectura como interruptor deshabilitado con código crudo. Ahora `Occupancy` (primer endpoint; los demás quedan genéricos legibles, sin perderlos) alimenta `.presence` conservando el código nativo completo, y se pinta «hay alguien»/«sin nadie» en la sección de familia iOS y Mac; `ContactSensorState`, `MotionDetected`, `LeakState`, `SmokeDetected`, `CODetected` y `Reachable` siguen `genericBool` de solo lectura siempre (aunque la configuración los declare escribibles), pero «Más controles» en iOS y Mac los pinta como dato legible en español (puerta/ventana con/sin contacto, movimiento detectado/sin movimiento, fuga detectada/sin fuga, humo, CO, alcanzable sí/no; sin valor, «sin dato»), igual que cualquier booleano genérico de solo lectura de otra marca. La polaridad sale del nombre del trait, no de una cuenta real: pendiente confirmar con sensor de puerta real que «con contacto» es puerta cerrada. Booleano estricto (pasada de datos falsos): solo true/false, «true»/«false» o 1/0 constan como contacto/presencia/movimiento; cualquier otro texto o número es «sin dato», nunca «sin contacto» falso, y presencia declarada sin valor se enseña «sin dato» en vez de desaparecer. Sin eventos, historial ni avisos (sin vía constatada, no se inventa payload); en la vía privada un sensor de contacto/movimiento no recibe temperatura/humedad falsas ni estado de puerta, porque no consta el recurso privado que lo da: solo batería por subcadena de modelo, «sin dato» si la cuenta no la devuelve. En su sitio del modelo 3D (`DatosPuertaEnSuSitio`): al acercarse, hora de última apertura/cierre y gráfico del día como intervalos apertura→cierre en una línea, emparejados solo desde eventos fechados y con extremos desconocidos marcados recortados, sin rellenar medianoche; con Aqara hoy no hay eventos fechados, así que solo consta el estado actual sin hora y no se enseña gráfico. Segundo contacto declarado (otro endpoint, pasada 2027-01-02 06:17 CET, pieza 13 en local): ya no se pierde en el perfil unificado; el principal es el primero con estado que conste y los demás quedan visibles en iOS y Mac con su código y su estado («sin dato» si no consta), igual que humedad/batería duplicadas; prueba `testSegundoContactoNoSePierde` en FamiliasTests, sin cuenta real: no verificado | Confirmar polaridad y traits con cuenta real; eventos/avisos solo con vía constatada |
| Botones, mandos y cubo | Pulsación corta/larga/doble, giro y gestos como disparadores | Cuenta en la nube en la oficial para automatizar; como estado consultable no consta | **Ausente.** Ningún mapeo de pulsación/gesto en `mapDevice` (buscado en `Aqara.swift`: solo los traitCode citados en esta sección); si un modelo declara algún trait de evento entrará genérico o `unknown` sin significado. Sin automatización propia de Aqara (fila siguiente) un botón aquí no hace nada | No prometerlo sin vía de eventos constatada; como mucho, enseñar lo que declare sin inventar el gesto |
| Cerradura: estado y desbloqueo a distancia | Ver si está cerrada y abrir/cerrar desde la app | Cuenta en la nube vía traits, con confirmación expresa | **Parcial, en código en `be08bd9` y pendiente de cuenta real.** Ya existía: `LockState` a capacidad de cerradura y `setLock(false)` usando `RemoteUnlock` (`Aqara.swift:843`), con confirmación en la familia y rechazo del proveedor sin ella (`isSensitive`, `:224`; `perform`, `:782`). Defectos ya corregidos en esa cabeza: los genéricos sensibles (`RemoteUnlock` sin estado, `P2PCaptureEnabled`) se pintaban sin confirmación y el proveedor los rechazaba siempre, porque `raw["accionesSensibles"]` (`:1040`) no lo consumía nadie; «Más controles» en iOS y Mac pide confirmación si el código está en esa lista, con título legible. Además la cerradura es escribible si solo declara `RemoteUnlock` escribible, y `CameraActiveStatus`/`RemoteUnlock` no se duplican como genéricos cuando ya están en su sección. En la privada una cerradura entra `unknown` | Compilar y probar con cerradura real; cerrar cuando solo hay desbloqueo puede fallar y debe decirse claro |
| Cerradura: credenciales y usuarios | Huella, PIN, tarjeta NFC, contraseñas temporales y gestión de usuarios con permisos | No consta vía; exige proximidad e identidad, y es lo más sensible de la cuenta | **Ausente.** Ninguna llamada de credenciales en ambos proveedores (buscado «fingerprint», «PIN», «NFC», «password» de cerradura: nada). Coincide con el catálogo: «credenciales fuera» | No tocarlo sin vía constatada y revisión de seguridad; decir que se gestiona en Aqara Home |
| Cámara: controles | Privacidad, captura, visión nocturna, detección y seguimiento según modelo | Cuenta en la nube vía traits para lo declarado | **Parcial, en código en `be08bd9`.** Privacidad: `CameraActiveStatus` a sección Cámara con confirmación (`mapDevice`, `Aqara.swift:994`; `setCameraPrivacy`, `:860`), ya sin duplicado genérico. Captura: `P2PCaptureEnabled` genérico sensible, con confirmación en «Más controles». Visión nocturna y detección de movimiento: `setCameraNightVision`/`setCameraMotionDetection` lanzan «sin trait de cámara equivalente» (`:861`) y la capacidad de cámara los emite siempre `nil`; PTZ y seguimiento sin mapeo (`panTilt: false` fijo, afirmación que el contrato común obliga a dar y que la vista no usa para ofrecer botones; queda anotada como no declarada) aunque haya modelos PTZ; privacidad con valor no booleano queda «sin dato» y sin fila de interruptor apagado; corregido en local el 2027-01-01 sobre `e9c83bce` que esa fila desaparecía de la vista: `CameraActiveStatus` declarado se marca `privacidadCamaraDeclarada` (`Aqara.swift`, perfil en `Familias.swift`) y Cámara en iOS y Mac enseña «Privacidad: sin dato» en vez de ocultarla, sin prometer el control cuando no se declara | Mapear solo traits que un modelo real declare, con su nombre comprobado; no inventar equivalencias |
| Cámara y videoportero: vídeo en directo | Directo, audio bidireccional y llamada al timbre en la app oficial | No consta vía en la nube para terceros: la Open API no da vídeo y la privada tampoco; RTSP/ONVIF de algunos modelos es vía local, descartada por la regla de nada en local | **Ausente, y dicho en la interfaz.** `videoURL` lanza `AqaraError.videoNoDisponible` en ambos proveedores (`Aqara.swift:893`, `AqaraCuenta.swift:286`); el texto de conexión avisa «La API oficial no ofrece vídeo en directo» (`ProveedoresDirectosView.swift:667`). Sin instantánea (`snapshotImage` no implementado, hereda `nil`) ni audio | Es el hueco mayor de la marca junto a la identidad; solo con vía en la nube constatada, sin fingir imagen |
| Grabaciones, eventos e historial de cámara | Reproducir microSD o nube, línea de tiempo y descargar clips | Tarjeta en la cámara o nube con plan; vía para terceros no consta | **Ausente.** `lastRecordingURL` y `doorEvents` no implementados (heredan vacío/`nil` de `Proveedor.swift`); ninguna llamada de grabación en ambos proveedores (buscado «record», «playback», «timeline»: nada) | No prometerlo sin vía constatada; decir que se ve en Aqara Home |
| Sistema de alerta y sirena del hub | Modos 24/7, en casa, fuera y noche, con sensores disparadores y sirena | Cuenta en la nube en la oficial; vía para terceros no consta en las fuentes revisadas | **Ausente.** Sin capacidad de alarma ni sirena emitida por Aqara (buscado «alarm», «siren», «security» en ambos proveedores: nada); si un hub declara algún trait de modo entrará genérico sin semántica, y la familia ya tiene sección Alarma/Sirena que Aqara nunca alimenta | Solo con trait de modo comprobado en cuenta real; armar/desarmar siempre con confirmación |
| Automatización y escenas | Automatizaciones por sensor, hora o estado y escenas de varios accesorios | Cuenta en la nube en la oficial; vía para terceros no consta en las fuentes revisadas | **Ausente.** `deviceAutomations` no implementado (hereda vacío) y ninguna llamada de escenas/automatización en ambos proveedores (buscado «scene», «automation»: nada). Las automatizaciones propias de House Control entre marcas son otro sistema y no se cuentan aquí | No inventar el formato: o vía constatada o automatización propia diciendo que no es la de Aqara |
| Horarios y temporizador | Encender/apagar y tareas a horas fijas por dispositivo | Cuenta en la nube en la oficial; no consta vía | **Ausente.** Buscado «timer», «schedule», «horario» en ambos proveedores: nada. Si un modelo declara un trait de temporizador, entra genérico sin semántica de horario | Igual que automatización: sin formato constatado no se escribe |
| Notificaciones e historial de eventos | Avisos de movimiento, puerta, fuga y batería en el teléfono | Push exige registrar el cliente en Aqara; no consta vía | **Ausente.** Sin registro push ni eventos sondeados visibles (buscado «notification» en ambos proveedores: nada); el sondeo de estado con cuota (`intervaloSondeoRecomendado`, `Aqara.swift:495`) no genera avisos | Primero avisos dentro de la app desde el sondeo, si se decide; push real sin vía constatada no se promete |
| Compartir hogar y miembros | Invitar a familia con rol administrador/miembro y permisos de dispositivos de seguridad | Cuenta en la nube en la oficial; no consta vía | **Ausente.** Ninguna llamada de compartir en ambos proveedores (buscado «share», «invite», «member»: nada). Lo compartido *con* el usuario puede venir en el listado, sin distinguirlo | Decir que se comparte en Aqara Home; invitar desde aquí solo con vía constatada |
| Renombrar, mover y eliminar en la cuenta | Cambiar nombre/habitación y dar de baja el accesorio | Cuenta en la nube en la oficial; no consta vía | **Ausente en la cuenta.** Ninguna escritura de nombre/baja en ambos proveedores. En House Control sí se reorganiza en casas propias sin tocar la cuenta (`Casas.swift`) | No confundir organización propia con la de la cuenta en la interfaz |
| Firmware | Ver versión y actualizar hub y accesorios desde la app | Cuenta en la nube en la oficial; no consta vía segura para terceros | **Parcial, mejorado en local y pendiente de integrar y de cuenta real** (2027-01-01, sobre `e9c83bce`). La versión ya leída del listado Open API (`firmwareVersion` en `parseDevice`, `Aqara.swift`) se conserva normalizada en `raw`, el perfil la expone como `firmware` solo si consta texto no vacío (`Familias.swift`) y Datos del supercomponente la enseña en iOS y Mac (en Mac la sección Datos no existía y se añade sin duplicar batería ni última lectura); vale igual para cámara, enchufe, termómetro y sensor de puerta. Sin declaración no hay fila ni versión inventada, y la vía privada no la enseña porque en el código no consta el campo que la trae. Actualizar sigue sin vía: no se promete ni se inventa payload. Test en `testSinDatosFalsosNiHistorialInventado` (firmware declarado en enchufe/puerta/cámara y ausente sin declaración) | Probar con cuenta real que el listado trae `firmwareVersion` en esos modelos; actualizar, guiar a Aqara Home |
| Hub, hijos y Matter de terceros | El hub enlaza Zigbee/Thread y dispositivos Matter de otras marcas en Aqara Home | Cuenta en la nube para lo que la cuenta liste | **Parcial.** Hijos con `parentDid` (`parseDevice`) y configuración Matter por did (`spec.query.specdevice.config`, `loadConfigurations`) entran como dispositivos con sus traits; no hay vista de hub con sus hijos ni de salud de la malla, y un Matter de terceros solo tendrá los traits que la Open API declare. En la privada todo entra plano por modelo | Agrupar hijos bajo su hub en la interfaz si el listado real lo confirma |
| Voz y terceros | Alexa, Google Home, Apple Home y demás enlaces desde la cuenta | Acuerdo/identidad de cada tercero | **Ausente y fuera de alcance.** Ningún enlace en el código; House Control no sustituye el enlace de la cuenta Aqara con esos ecosistemas | Decirlo si se pregunta; no es función cerrable aquí |

### Conteo Aqara (31 funciones)

- **Hecho en código (0):** ninguna función está completa en las dos vías ni
  sin identidad inyectada; lo más cercano, control por traits de la Open
  API, queda parcial por no ser la vía principal en iOS ni estar
  verificado con cuenta real (los rangos de reserva ya se retiraron
  en local).
- **Parcial (18):** inicio de sesión, código de verificación, sesión
  guardada, listado, casas/habitaciones, control por traits, luz, color,
  interruptores/enchufes, energía, cortina, termostato, sensores
  ambientales, sensores de seguridad, cerradura estado/desbloqueo, cámara
  controles, firmware (versión enseñada, sin actualizar) y
  hub/hijos/Matter. Aparte, **sensores de seguridad y
  presencia legibles hechos en local** el 2027-01-01 sobre `be08bd9` y
  pendientes de push, dentro de la fila de sensores de seguridad, y
  **color de luz por Hue/Saturation ya en `be08bd9`**, dentro de la fila de color, y **termómetro legible con unidades solo
  declaradas hecho en local** el 2027-01-01 sobre `256a9f8` y pendiente de integrar, dentro de la fila de sensores
  ambientales, y **actuales sin datos falsos hechos en local** el
  2027-01-01 sobre `c7718b6` (booleanos estrictos, sin rangos ni
  caducidades inventadas, sin valores viejos tras refrescar, «sin
  dato» visible; historial de termómetro/puerta/enchufe/cámara sigue
  ausente por no constar vía), pendientes de integrar, y **firmware enseñado en Datos y privacidad de
  cámara declarada sin dato visible hechos en local** el 2027-01-01
  sobre `e9c83bce` y pendientes de integrar, dentro de las filas de
  firmware y cámara controles. Los controles sensibles con confirmación ya están
  en `be08bd9`. Todo sin verificar con cuenta real.
- **Cliente sin interfaz (0):** tras el cierre local, lo que el cliente
  sabe escribir ya se puede pedir desde la familia; falta subirlo.
- **Ausente (13):** añadir dispositivo, AC por infrarrojos, botones,
  credenciales de cerradura, vídeo en directo, grabaciones, sistema de
  alerta, automatización/escenas, horarios, notificaciones, compartir,
  renombrar/eliminar en la cuenta y voz/terceros. Dentro de
  filas parciales quedan además ausentes el histórico de energía, el
  historial de sensores y la llamada de videoportero, sin fila propia.
  0 + 18 + 13 = 31 filas contadas mecánicamente.

### Siguiente paso de mayor valor en Aqara

Integrar en commit independiente lo de estas pasadas (color de luz por
Hue/Saturation, sensores de seguridad/presencia legibles y termómetro
legible con unidades solo declaradas, con esta sección de matriz),
compilar en Xcode y probarlo con una cuenta Aqara real con identidad
inyectada, una luz RGB, un sensor de puerta (polaridad de
`ContactSensorState`) y un termómetro (traits y unidades que declara
cada vía). El cierre sin inventar payload de enseñar la versión de firmware ya
leída en Datos quedó hecho en local el 2027-01-01 sobre `e9c83bce`
(junto a la privacidad de cámara declarada sin dato visible); falta
integrarlo, compilar y verlo con cuenta real. Después, el siguiente
cierre sin inventar payload es una sola capacidad de cortina cuando el
modelo declara objetivo y actual (hoy la vista se queda con la última)
y traducir los modos de termostato conocidos sin cambiar el valor
enviado. El bloqueo de fondo sigue siendo la
identidad: sin identidad propia o inyectada, Aqara no entra solo con la
cuenta, y la vía privada además no restaura sesión al reiniciar; decidir
una sola vía principal entre iOS y Mac vale más que cualquier control
suelto. El vídeo en directo no tiene vía en la nube constatada y va
después, si aparece.

### Fuentes Aqara

Ficha, producto y foro oficiales (URLs literales de la búsqueda, 2027-01-01):

- Ficha oficial Aqara Home en Google Play (controlar, hogares/habitaciones, brillo, consumo, temperatura/humedad/presión, fuga, movimiento, automatizaciones con temporizador, escenas): https://play.google.com/store/apps/details?id=com.lumiunited.aqarahome.play&hl=es
- Ficha oficial Aqara Home en App Store (lo anterior y Siri/HomeKit): https://apps.apple.com/pa/app/aqara-home/id1248669703?platform=ipad
- Cámara hub G350 (directo, audio bidireccional, detección, microSD/NAS/nube, hub Zigbee/Matter): https://eu.aqara.com/es-eu/products/camera-hub-g350-paquete-2
- Cámara hub G2H Pro (directo, audio bidireccional, modos de seguridad, microSD/NAS, zonas): https://eu.aqara.com/es-eu/products/camera-hub-g2h-pro
- Videoportero G410 (directo, llamada, microSD, hub Matter/Zigbee, RTSP solo con cable): https://eu.aqara.com/es-eu/products/aqara-timbre-videoportero-g410
- Cerradura U200 (huella, PIN, NFC, contraseñas temporales, usuarios, estado en la app): https://eu.aqara.com/es-eu/products/aqara-smart-lock-u200
- Termostato de radiador W600 (horarios, geovalla, ventana abierta, sensor externo): https://eu.aqara.com/es-eu/products/radiador-termostato-w600
- Hub M3 (IR 360° con aprendizaje, termostato de AC con sensor, sirena/altavoz, Matter de terceros): https://eu.aqara.com/es-eu/products/aqara-smart-hub-m3
- Compartir con familia, roles y permisos de seguridad (foro oficial Aqara): https://forum.aqara.com/t/how-can-i-share-devices-with-other-users-family-members-through-the-aqara-home-app/1007
- Modos del sistema de alerta 24/7, en casa, fuera y noche (foro oficial Aqara): https://forum.aqara.com/t/home-away-night-mode-without-home-guardian/370496

Del repositorio: `docs/catalogo-ramas-producto.md` (10 ramas Aqara; da por
«cubierto» iluminación con color y sensores, que el código no sostiene:
color sin semántica y sensores de seguridad como `genericBool`, como dice
su propio detalle «16 traitCode semánticos; seguridad como genericBool»),
`docs/matriz-paridad-familias.md` (Aqara cámara/PTZ, cerradura, persiana,
sensores y concentrador Matter/Zigbee), `docs/plan-espanol-integraciones-directas.md`
(por qué Aqara aún pide claves: puerta oficial con identidad registrada y
puerta privada con identidad secreta de la app) y
`docs/fuentes-home-assistant.md` (sin integración oficial de nube Aqara en
Home Assistant; las vías abiertas son locales o de proyecto propio, no
contrato nativo).

---

## 4. Roborock (app Roborock)

Verificado contra el código en la cabeza `06cef1e6d536e0eacb9e9ba8e96b427b96a992f4`
(rama `espanol-integraciones-directas`). Descargados en esta pasada, solo
lectura y con blob SHA comprobado local = remoto:
`core/Sources/HouseCore/RoborockService.swift` (941 líneas, blob
`93a8716151dd1af0942ebadd3e5c1a9b0c100c5f`),
`RoborockProtocol.swift` (281, `699ec3513cf40cb418c4e191b48675687eec4bad`),
`RoborockMQTT.swift` (404, `97ccd1c15d6d0af7bac0c8f5d659bd6209b04909`),
`RoborockMapa.swift` (681, `77e8f343f9c7fbdc6c971131463ac362b0dba283`) y
`web/src/ui/vacuum.js` (171, `2d71c12ffd4a34d17b772db20b90d083e2eddc6d`),
además del subconjunto ya descargado para Ring/Xiaomi/Aqara. Sin cuenta
Roborock real: **nada de lo siguiente está verificado contra la nube de
Roborock**, solo contra el código, y sin compilar aquí (no hay `swiftc`,
`xtool` ni `swift`, comprobado con `which`).

Tanda local de datos (2027-01-01, sobre la base de integración local,
sin push): el mapa en solo lectura enseña por fin lo que el analizador
ya leía y nadie pintaba: posición del robot (bloque 8) y de la base
(bloque 1) con la misma conversión mm→celdas ya usada para las zonas,
marcadas en el lienzo y en la leyenda como «Robot al pedir el mapa»
(no es posición en vivo: el mapa se pide bajo demanda y no se sondea;
la orientación no se emite porque su referencia angular no consta
probada), y la superficie de suelo segmentado por estancia en la
leyenda (`areas` en `paraPanel`, m² segmentados, no superficie real
de la habitación). Sin robot real: posición y orientación de ejes
sin verificar.

Tanda local de datos 0202 (2027-01-02, sobre la base de integración
local `f316dd1`, sin push): el mapa deja de salir en blanco cuando el
robot no segmentó. El suelo sin segmentar (byte 255, `*`) y el suelo
sin clasificar (byte 7, `+`) que el analizador ya constataba se
pintan en gris con su superficie de rejilla en la leyenda (`floorAreas`,
m² que marca el mapa, no superficie real de estancia), mandando en
cada bloque reducido la clase con más celdas; y la zona que se estaba
limpiando al pedir el mapa (bloque 6, ya leída y tirada por no ser
restricción) se pinta en solo lectura con esa etiqueta, sin afirmar
que siga limpiándola. Crear una zona sigue ausente: sin payload
constatado no se inventa. Sin robot real: sin verificar.

Tanda local de datos 0217 (2027-01-02, sobre la cabeza `77909d4`,
sin push): los bloques «rr» que el mapa trae y esta versión no
interpreta (camino, obstáculos, alfombras…; el `default` de
`analizar` los descartaba en silencio) quedan contados por tipo
(`bloquesNoLeidos` en `RoborockMapa.swift`), viajan al panel como
`unreadBlocks` y la leyenda de la hoja los anuncia tal cual
(«Partes del mapa que esta versión aún no sabe enseñar (tipos …)»,
con cuántos hay de cada tipo), sin inventar qué son ni pintar una
ruta que no consta probada. El modo «solo fregona / personalizado /
inteligente» y las claves extra de `get_status` siguen siendo el
siguiente cierre de estado: sus archivos (`RoborockProtocol.swift`,
`RoborockService.swift`) no vienen en el árbol local y no se tocan
a ciegas. Sin robot real: sin verificar.

Hecho de partida que condiciona toda la tabla: Roborock **no es un proveedor
de `HouseProviders`** como Ring/Xiaomi/Aqara; es un servicio del panel
(`RoborockService: DeviceService`, `RoborockService.swift:14`) y su
supercomponente de familia es la hoja de aspirador del panel
(`web/src/ui/vacuum.js`, vocabulario común `VacuumVocabulary` en
`DeviceService.swift:253`), no `VistaFamiliaDispositivo`. Entra solo con la
cuenta, sin identidad inyectada: código por correo contra la nube privada de
la app oficial (cabecera de `RoborockService.swift`), sesión guardada en el
llavero y compartida con los dispositivos emparejados. Solo controla robots
del protocolo `1.0` (líneas S, Q y Qrevo según la cabecera); los `A01`/`B01`
se listan sin control (`Robot.supported`, `:84`). Todo lo demás va al robot
como RPC cifrado sobre el broker MQTT de Roborock (`call`, `:678`): sin
servidor local ni Home Assistant, pero tampoco hay API pública de terceros
constatada en las fuentes; es la nube privada de la app con la cuenta del
dueño.

| Función de la app Roborock | Qué hace | ¿Se puede aquí? | Estado verificado contra el código | Qué falta |
|---|---|---|---|---|
| Inicio de sesión con la cuenta | Entrar y controlar desde cualquier sitio con internet | Cuenta en la nube, sin identidad inyectada: código por correo como en la oficial | **Parcial.** `requestCode`/`connect` (`RoborockService.swift:201`, `:234`) buscan la región del correo entre las cuatro bases (`bases`, `:125`), piden código (`/api/v4/email/code/send` o `/api/v1/sendEmailCode`) y entran con él (`/api/v4/auth/email/login/code` o `/api/v1/loginWithCode`); interfaz correo + código en `RoborockView` (`ConnectionViews.swift:731`) y Mac por mensajes `roborock.requestCode`/`roborock.connect` (`AppDelegate.swift:808`). Límites dichos al usuario: cuentas Mi Home/Xiaomi Home no entran, y aceptar el acuerdo o resolver la región exige abrir la oficial una vez (códigos 3009/3006/3039 en `failure`, `:326`) | Probar con cuenta real de cada región; la contraseña como vía alternativa no está (la oficial también ofrece código, según `docs/plan-espanol-integraciones-directas.md`) |
| Sesión guardada y compartida | No volver a entrar en cada arranque; la conexión vale en iPhone y Mac emparejados | Cuenta en la nube | **Hecho en código.** Sesión `UserData` con bloque `rriot` guardada en el llavero (`Config`, `:52`), `shareable`/`adopt` (`:153`, `:158`) la comparten con emparejados, y si Roborock la termina se marca `needsSignIn` y la interfaz pide entrar otra vez (`ConnectionViews.swift:756`) en vez de fallar en silencio | Probar caducidad y adopción real entre dispositivos |
| Listado de robots, casa y habitaciones | Ver los dispositivos de la cuenta, su casa y sus habitaciones | Cuenta en la nube | **Parcial.** `fetchHome` (`:437`) lee `rrHomeId` (`/api/v1/getHomeDetail`) y la casa por API IoT firmada Hawk (`iot`, `:386`, `/v3/user/homes/…`); `home(from:)` (`:455`) recoge productos, dispositivos y compartidos (`receivedDevices`) y habitaciones. Pero `devices()` (`:482`) filtra `isVacuum` (`category == "robot.vacuum.cleaner"`, `:83`): el resto de productos de la app no aparece, y un robot no `1.0` se lista «aún no admitido» y sin conexión. Lectura de casa cacheada media hora por límites de ritmo (`loadHome`, `:412`) | Protocolos `A01`/`B01`; resto de productos (fila propia); probar con cuenta real |
| Añadir un robot nuevo | Alta guiada con su Wi-Fi y habitación | No consta vía con la cuenta: exige proximidad y aprovisionamiento de la app oficial | **Ausente.** Ningún flujo de alta en `RoborockService.swift` ni en `RoborockView`; solo se lee la cuenta ya configurada, y si no hay casa el error manda a añadirlo primero en la oficial (`fetchHome`, `:449`) | No prometerlo: guiar a darlo de alta en la app Roborock y que aparezca aquí al refrescar |
| Estado, batería y progreso | Ver qué hace el robot, batería, superficie y tiempo de la limpieza | Cuenta en la nube | **Hecho en código.** `refresh` (`:534`) pide `get_status` por MQTT y `RoborockStatus.reading` (`RoborockProtocol.swift:261`) traduce estado (tabla `panelStatus`, `:193`), batería, `clean_area` a m² y `clean_time` a minutos; la hoja los enseña (`vacuum.js`, `vacuumStatus` y estadísticas de la hoja) | Probar con robot real los códigos de estado nuevos, que hoy caen a «idle» por defecto (`panelStatus`, `:204`) |
| Errores y «necesita ayuda» | Saber qué le pasa al robot (cepillo atascado, sin depósito, atrapado…) | Cuenta en la nube: el robot ya lo informa en `get_status` | **Parcial, con cierre local el 2027-01-01 pendiente de push.** Había tabla de textos (`errorText`, `RoborockProtocol.swift:243`, códigos 1–41) pero solo se emitía si el estado del panel era «error» (estados 9 y 12); un robot pausado por un fallo no enseñaba el motivo y el error viejo nunca se limpiaba porque la clave faltaba. Los cambios empujados por MQTT ya traían `error_code` (dp 120, `received`, `RoborockService.swift:795`) y se perdían igual. Ahora `reading` emite siempre `error` (texto si `error_code != 0`, vacío si no) y la tarjeta y la hoja lo enseñan en cualquier estado (`vacuum.js`: `vacuumStatus`, clase `alert` y `statusText` con estado · fallo). Sigue parcial: códigos fuera de la tabla salen «Error N» y no hay aviso fuera de la tarjeta | Subir el cierre, compilar y probarlo con un fallo real; ampliar la tabla solo con códigos constatados |
| Limpiar toda la casa | Empezar la limpieza completa con un toque | Cuenta en la nube | **Hecho en código.** Acción `clean` sin habitaciones → `app_start` (`command`, `RoborockService.swift:646`), desde la tarjeta y la hoja (`vacuum.js`, botón principal) vía `store.vacuum` (`web/src/store.js:734`) y `send` (`:616`) | Probar con robot real |
| Pausar y seguir | Pausar la limpieza y continuarla donde iba | Cuenta en la nube | **Hecho en código.** `pause` → `app_pause`; `clean` estando pausado reanuda la de habitaciones o zonas si el robot dice que era esa (`resume_segment_clean`/`resume_zoned_clean` según `in_cleaning`, `command`, `:652`) en vez de empezar la casa entera | Probar reanudación real de zona creada en la oficial |
| Parar | Detener la limpieza sin volver a la base | Cuenta en la nube | **Hecho en código.** `stop` → `app_stop` (`command`, `:657`); botón Parar en la hoja si `features.stop` (`vacuum.js`), y `features` lo declara siempre (`RoborockStatus.features`, `RoborockProtocol.swift:276`) | Probar con robot real; si un modelo no lo admite, el rechazo «unknown_method» ya se dice (`check`, `:665`) |
| Volver a la base y cargar | Mandar el robot a cargar | Cuenta en la nube | **Hecho en código.** `dock` → `app_charge` (`command`, `:658`); botón «Go home» deshabilitado si ya está en base, cargando o volviendo (`vacuum.js`) | Probar con robot real |
| Encontrar el robot | Que pite para localizarlo | Cuenta en la nube | **Hecho en código.** `locate` → `find_me` (`command`, `:659`); botón de localizar en la cabecera de la hoja si `features.locate` (`vacuum.js`) | Probar con robot real |
| Limpiar habitaciones concretas | Elegir una o varias habitaciones y limpiar solo esas | Cuenta en la nube | **Parcial.** Segmentos de `get_room_mapping` con nombres de la cuenta (`rooms`, `RoborockService.swift:555`, refrescados en `refresh`), selección múltiple en la hoja (`vacuum.js`, `drawRooms`) y `clean` con `rooms` → `app_segment_clean` con `segments` (`command`, `:649`). Falta lo que la oficial deja ajustar por tarea: orden de habitaciones, repeticiones y preferencias por estancia (fila de plan por habitación); sin nombre en la cuenta se inventa «Habitación N» (`rooms`, `:560`) | Orden y repeticiones solo con payload constatado; no inventar nombres |
| Limpiar una zona | Dibujar una zona en el mapa y limpiarla | Cuenta en la nube en la oficial; aquí no consta cómo se manda una zona nueva | **Parcial.** Solo se sabe reanudar una limpieza de zona pausada que empezó la oficial (`resume_zoned_clean`, `command`, `:653`); crear la zona y mandarla no está en `RoborockService.swift` ni en la hoja (buscado «zoned»: solo la reanudación) | Dibujo de zona sobre el mapa ya importable y payload constatado antes de ofrecerlo; no inventar coordenadas ni formato |
| Limpieza localizada | Limpiar un punto concreto | Cuenta en la nube en la oficial; vía no constatada en el código | **Ausente.** Ninguna acción de punto en `VacuumVocabulary.actions` (`DeviceService.swift:256`: clean/pause/stop/dock/locate) ni método en `command` | Solo con payload constatado |
| Modos de limpieza | Aspirar, fregar, aspirar y fregar, SmartPlan y personalizado según modelo | Cuenta en la nube para succión y agua por separado; el modo como tal no consta en el código | **Parcial.** No hay modo semántico: hay succión y agua como dos ajustes (filas siguientes). Los códigos de ventilador de solo fregona, personalizado e inteligente (105/106/109/110) se leen como «sin succión» (`fan`, `RoborockProtocol.swift:212`) y la hoja enseña «—» pudiendo aun así elegir una potencia, que cambiaría el modo sin decirlo | Enseñar «solo fregona / personalizado / inteligente» como dato cuando el robot lo informe, sin ofrecer cambiarlo a ciegas; SmartPlan solo si consta su vía |
| Potencia de succión | Ajustar la aspiración | Cuenta en la nube | **Parcial.** Cuatro niveles del panel (quiet/balanced/turbo/max) → `set_custom_mode` con código 101–104 o porcentaje 38/60/75/100 según lo que el robot informe (`fanValue`/`isPercentFan`, `RoborockProtocol.swift:217`; `send`, `RoborockService.swift:622`). `features` ofrece siempre los cuatro (`features`, `:277`) aunque el modelo tenga más o menos niveles, y un nivel intermedio real se redondea al más cercano al leer (`fan`, `:212`) | Ofrecer solo niveles que el modelo declare, cuando conste cómo los declara; probar modelos de porcentaje y de código |
| Caudal de agua de fregado | Ajustar el agua o apagar el fregado | Cuenta en la nube si el robot friega | **Parcial.** `set_water_box_custom_mode` 200–203 (off/low/medium/high, `mopValue`, `RoborockProtocol.swift:237`; `send`, `:627`), y la hoja solo lo ofrece si el robot informa `water_box_mode` (`features`, `:278`). El código 207 se lee como medium y cualquier otro como «—» (`mop`, `:229`); frecuencia de lavado y ruta de fregado de la oficial no están | Probar con modelo que friegue; no ofrecer niveles que el robot no informe |
| Plan por habitación | Succión, agua, frecuencia y ruta distintas por estancia | Cuenta en la nube en la oficial; vía no constatada en el código | **Ausente.** Ningún ajuste por segmento en `RoborockService.swift`, `VacuumVocabulary` ni la hoja; la limpieza por habitaciones manda solo los ids de segmento | Solo con payload constatado; es de lo que más separa de la oficial tras horarios y rutinas |
| Mapa y ruta en tiempo real | Ver el mapa, dónde está el robot y por dónde ha limpiado | Cuenta en la nube: el mapa ya se pide aquí | **Parcial.** `get_map_v1` se pide y se analiza entero (`RoborockMapa.analizar`, con rejilla, segmentos, base, robot y zonas) para importar el plano y, bajo demanda en la hoja del aspirador, pintarlo en solo lectura por habitaciones (`paraPanel` + `drawMap` en `web/src/ui/vacuum.js`, botón «Ver el mapa», nunca en el sondeo), con robot y base al pedir el mapa, superficie segmentada por estancia y, en la tanda 0202, suelo sin segmentar/sin clasificar en gris con su superficie de rejilla y la zona en limpieza al pedir el mapa (bloque 6). Sin ruta recorrida y sin refresco en vivo: la posición es la del mapa pedido, no en vivo | Compilar y probarlo con robot real (orientación, nombres y un mapa sin segmentar); ruta solo con su bloque constatado y probado |
| Editar el mapa | Dividir/fusionar habitaciones, nombrar habitaciones, umbrales, alfombras, muebles y tipos de suelo | Cuenta en la nube en la oficial; vía de escritura no constatada en el código | **Ausente.** Los nombres se leen (`rooms`, `:555`) y los segmentos se importan, pero ninguna escritura de mapa en `RoborockService.swift` (buscado: solo `get_map_v1` y `get_room_mapping` de lectura) | No inventar el formato de escritura; nombrar en House Control no es paridad con la cuenta |
| Paredes virtuales y zonas prohibidas | Ver y poner zonas de no ingreso, paredes y zonas sin fregona | Cuenta en la nube en la oficial; aquí el mapa ya las trae | **Parcial, con cierre local el 2027-01-01 pendiente de push.** El analizador ya recogía las zonas (`Zona`, bloques 9/10/12/19 en `analizar`) y nadie las pintaba. Ahora `paraPanel` las emite en `zones` con la conversión documentada por los proyectos abiertos citados en la cabecera de `RoborockMapa.swift` (mm del robot a celdas de 50 mm restando `izquierda`/`arriba` de la imagen, misma escala reducida que `rows`) y la hoja las pinta en solo lectura sobre el mapa: no ingreso (9, rojo), pared virtual (10, línea), sin fregona (12) y sin alfombra (19), con leyenda solo de los tipos presentes (`ZONE_STYLES`/`drawMap` en `web/src/ui/vacuum.js`). El bloque 6 (zona que se está limpiando) no es restricción y no se enseña. Crearlas o editarlas: ausente, sin payload constatado | Compilar y probarlo con un robot real que tenga zonas puestas en la oficial (posición y orientación); editar solo con payload constatado |
| Varios pisos / varios mapas | Mapas por planta y cambio de mapa | Cuenta en la nube en la oficial; vía no constatada en el código | **Ausente.** `importarMapa` pide el mapa actual del primer robot compatible (`:579`) y `get_room_mapping` el del mapa activo; no hay listado de mapas ni cambio de planta en el código revisado | Solo con vía constatada; mientras, decir que se importa el mapa activo |
| Limpieza programada | Horarios con días, hora, modo y habitaciones | Cuenta en la nube en la oficial; vía no constatada en el código | **Ausente.** Ningún símbolo de horario en `RoborockService.swift`, `RoborockProtocol.swift` ni la hoja (buscado «timer»/«schedule»: solo temporizadores internos de MQTT) | Es función central de la oficial: buscar vía constatada antes que pulido; no inventar el payload de temporizadores |
| Rutinas de un toque | Guardar tareas frecuentes y lanzarlas con un toque | Cuenta en la nube en la oficial; vía no constatada en el código | **Ausente.** Ninguna rutina en el servicio ni en la hoja (buscado «routine»/«scene»: nada) | Igual que horarios: vía constatada primero |
| Carga fuera de horas pico | Cargar en horario valle | Cuenta en la nube en la oficial; vía no constatada en el código | **Ausente.** Nada de carga programada en el código revisado | Solo con vía constatada |
| Estado de accesorios y consumibles | Ver desgaste de cepillos, filtro, mopa y cuándo cambiarlos | Cuenta en la nube en la oficial; vía no constatada en el código | **Ausente.** Ninguna lectura de consumibles en `RoborockService.swift` ni en la hoja (buscado «consumable»: nada); solo se lee `get_status` | Solo lectura si consta el método; no inventar nombres de método ni campos |
| Historial de limpieza | Limpiezas pasadas con mapa, superficie y tiempo | Cuenta en la nube en la oficial; vía no constatada en el código | **Ausente.** Solo superficie y tiempo de la limpieza en curso o la última (`reading`, `RoborockProtocol.swift:261`); ningún historial (buscado «history»/«record»: nada) | Solo con vía constatada |
| Base multifunción | Vaciado, lavado y secado de mopa, rellenado y sus ajustes | Cuenta en la nube en la oficial según modelo; vía no constatada en el código | **Ausente.** Los estados de base 6301–6310 se leen como «cleaning» genérico (`panelStatus`, `RoborockProtocol.swift:196`) y no hay ninguna acción ni ajuste de base en `command` ni en la hoja | Enseñar el estado de base como dato si consta qué significa cada código; acciones solo con payload constatado |
| Vista remota, cámara y mascotas | Ver por la cámara del robot, fotos de obstáculos, instantáneas y búsqueda de mascotas en modelos con cámara | No consta vía con la cuenta en las fuentes revisadas | **Ausente.** Ningún vídeo ni foto en el servicio ni en la hoja; `docs/matriz-paridad-familias.md` ya lo marcaba «◐ modelos concretos» sin vía | No prometerlo sin vía constatada; es además lo más sensible en privacidad |
| Actualización de firmware | Ver versión y actualizar el robot | No consta vía en el código | **Ausente.** Ni versión leída ni actualización (buscado «firmware»/«ota»: nada en los archivos Roborock); el modelo y producto sí se enseñan en el listado (`devices()`, `:482`) | Como mucho, enseñar la versión si consta dónde viene; actualizar, en la oficial |
| Compartir y miembros de la casa | Compartir el robot con otra cuenta y gestionar quién lo usa | Cuenta en la nube en la oficial; gestión no constatada en el código | **Parcial.** Lo compartido con esta cuenta sí entra y se controla igual que lo propio (`receivedDevices` en `home(from:)`, `:463`), pero compartir con otros o revocar no está en el servicio ni en la interfaz | Decir que se gestiona en la oficial; no inventar la invitación |
| Notificaciones | Avisos de fin de limpieza, errores y consumibles | No consta vía con la cuenta en las fuentes revisadas | **Ausente.** Ningún registro de avisos en el servicio; el error solo se ve al abrir la tarjeta u hoja (fila de errores) | Avisos propios solo si el sondeo los sostiene sin gastar batería; no prometer push de Roborock |
| Otros productos de la app | Aspiradoras en seco y húmedo, lavadoras-secadoras y cortacésped de la misma cuenta | Cuenta en la nube en la oficial; aquí ni se listan | **Ausente.** `devices()` filtra solo robot aspirador (`:482`, comentario en `:479`: «el panel no tiene como qué mostrarlos») y `docs/catalogo-ramas-producto.md` los da por parciales/pendientes, que el código no sostiene: no hay familia ni cliente para ellos en lo revisado | Familia y cliente por rama antes de listarlos; corregir el catálogo o anotar que «parcial» es aspiración, no código |

### Conteo Roborock (33 funciones)

- **Hecho en código (7):** sesión guardada y compartida, estado/batería/
  progreso, limpiar toda la casa, pausar y seguir, parar, volver a la base
  y encontrar el robot. Todo sin verificar con cuenta real.
- **Parcial (11):** inicio de sesión, listado, errores, habitaciones,
  zonas (solo reanudar), modos, succión, agua, mapa (solo lectura bajo
  demanda en la hoja), paredes virtuales y zonas prohibidas (solo lectura
  sobre ese mapa, cierre local pendiente de push) y compartir (solo
  recibir).
- **Cliente sin interfaz (0):** las paredes y zonas, que era la única, ya
  se pintan en la hoja.
- **Ausente (15):** añadir robot, limpieza localizada, plan por habitación,
  editar mapa, varios pisos, horarios, rutinas, carga fuera de pico,
  consumibles, historial, base multifunción, vista remota/cámara, firmware,
  notificaciones y otros productos de la app.
  7 + 11 + 0 + 15 = 33 filas contadas mecánicamente.

### Siguiente paso de mayor valor en Roborock

Subir en commit independiente lo de esta pasada (paredes virtuales y zonas
prohibidas en solo lectura sobre el mapa de la hoja, en `RoborockMapa.swift`,
`web/src/ui/vacuum.js`, `web/src/locales/es.json` y esta sección; regenerar
`web/src/locales/en.keys.json` con `tools/l10n/web-keys.mjs`, que ya no
recogía ni «Show the map»), compilar en Xcode y probarlo con una cuenta y un
robot Roborock reales con zonas puestas en la oficial. El siguiente cierre
sin inventar payload es enseñar lo ya leído y hoy tirado: el modo «solo
fregona / personalizado / inteligente» como dato en vez de «—» y las claves
extra de `get_status` como genéricos de solo lectura con aviso. Después, las
funciones centrales que faltan (horarios, rutinas, zona nueva, plan por
habitación, consumibles, historial) exigen vía y payload constatados antes
de tocar la interfaz; y de fondo, los protocolos `A01`/`B01`, que hoy dejan
robots nuevos listados sin control.

### Fuentes Roborock

Fichas y página oficiales (URLs literales de la búsqueda, 2027-01-01):

- Ficha oficial Roborock en Google Play en español (mapas y rutas, habitaciones, zonas, programada, localizada, rutinas, modos Aspirar/Fregar/SmartPlan/Personalizado, succión/caudal/frecuencia/ruta, edición de mapa, paredes virtuales y no ingreso, vista remota y mascotas, cortacésped, húmeda/seca y lavadora): https://play.google.com/store/apps/details?id=com.roborock.smart&hl=es_NI
- Página oficial de la app Roborock en español (limpieza por casa/habitaciones/zonas, rutinas diarias programadas, mapeo rápido, mapas 2D/3D, multipiso hasta cuatro, edición de habitaciones/no ingreso/secuencia, carga fuera de pico): https://ar.roborock.com/pages/roborock-app
- Ficha oficial Roborock en App Store en español (lo mismo que Google Play): https://apps.apple.com/bo/app/roborock/id1462875428
- Página oficial de la app Roborock en inglés (lo anterior y estado de accesorios): https://uk.roborock.com/pages/roborock-app
- Ficha oficial Roborock en Google Play en inglés: https://play.google.com/store/apps/details?id=com.roborock.smart&hl=en

Del repositorio: `docs/catalogo-ramas-producto.md` (7 ramas Roborock; da por
parciales húmeda/seca, lavadora y base, que el código revisado no sostiene),
`docs/matriz-paridad-familias.md` (aspirador: mapa/ruta, habitaciones/zonas/
puntual, no-go, succión, fregado, base, rutinas, vista remota y
consumibles), `docs/connections.md` (cuenta con código por correo, Mi Home
no soportado, protocolos S/Q/Qrevo sí y nuevos no) y
`docs/plan-espanol-integraciones-directas.md` (correo y código, sin datos
extra conocidos).

---

## 5. Philips Hue (app Philips Hue)

Reverificado contra el código en la cabeza
`256a9f87fc3bbbc36cb33fc40037b82367194040` (rama
`espanol-integraciones-directas`), pasada local del 2027-01-01 sin push,
reconciliando el árbol recuperable de la pasada expirada de las 11:33
(base `91e2f4b`): los archivos de código de esa base son idénticos en la
cabeza actual (mismos blobs), así que su cierre de enchufe se reaplica tal
cual y solo la matriz se empalma sobre la actual, sin pisar otras marcas.
Encima, pasada local de las 14:46 (sin push) sobre ese cierre: estado
actual real de enchufe/sensor y auditoría de datos falsos; los conflictos
de fusión que traía la base en esta sección se resolvieron quedándose con
el lado de la cabeza `256a9f8`. Y pasada local de las 15:00 (sin push)
sobre la cabeza `e9c83bce04c520a15b48e9af418bb4ab84778843`, con los
archivos editados descargados de esa cabeza (blobs comprobados local =
remoto: esta matriz `4ec1e5e`, `HueService.swift` `d1596e2`,
`web/src/editor/connections.js` `182e418`, `ios/Sources/DevicesView.swift`
`a0cabed`, `web/src/locales/es.json` `4de9206`; el código Hue de la cabeza
es idéntico al de la base de las 14:46): sensor de contacto Secure en
solo lectura. Hue sigue como bridge local, excepción
anotada frente a la regla de cuenta/nube, cuya decisión de Andres sigue
pendiente y no se resuelve aquí.
Descargado en esta pasada con `get_file_contents`, solo lectura y con blob
SHA comprobado local = remoto: esta matriz (blob
`3e2fed171eeb6460dc5be0457fafe67db85224f3` en la cabeza),
`core/Sources/HouseCore/HueService.swift` (421 líneas, blob
`e9a114ea9b284a684874a30d9790603ece269d8d`), `DeviceService.swift` (blob
`80a23401f31c76c038b76834221e71b5f880dfd4`), `DeviceHub.swift` (blob
`3f84052e1d91e742bbffc36187459edd903a566e`), `PlanEditor.swift` (blob
`dddd53268c3dd7a760bdc5afc795dffd1a2a791c`),
`PropuestaHabitaciones.swift` (blob
`09ef5d811f5f65cbbe63f6ffe676b398a1c05a94`), `web/src/ui/panel.js` (blob
`98f967b925d6731d581a5e1b27e5dc6d132d1cb2`), `web/src/store.js` (blob
`f55c2772e57f6ac730f7a7cdccbd7837f4e739eb`), `web/src/config.js` (blob
`37742a461b2e9ddfe7960f7a9f81cf9f31a0862c`),
`web/src/editor/connections.js` (blob
`f1da3c2d895677fd2955818ea27507b672d708eb`),
`web/src/editor/editor.js` (blob
`fd798b7e12281ddef84af8c8b721b72486682871`),
`ios/Sources/ConnectionViews.swift` (blob
`c413346a88c597dcd548d92e82682b95200a022c`),
`ios/Sources/DevicesView.swift` (blob
`a0cabed3364118d571e959125c73b556093b6ecd`),
`docs/connections.md` (blob
`16584070990cdb538a4f75beb0b773affd6808ab`). Las vistas de familia de
proveedores directos y los catálogos citados en la pasada anterior no se
redescargaron: Hue no pasa por ellas (ver ORM). Sin bridge ni cuenta Hue
reales: **nada de lo siguiente está verificado contra un Hue Bridge real**,
solo contra el código, y sin compilar aquí (no hay `swiftc`, `xtool` ni
`swift`, comprobado con `which`; sí `node`, con el que se validó la sintaxis
del JS tocado).

ORM de la API que el cliente lee hoy (sin lista cerrada de la marca: esto es
lo que el código pide, no el catálogo CLIP v2 entero). Listado en
`devices()` (`HueService.swift:142`): `GET /clip/v2/resource/light`,
`room`, `temperature`, `device` y `zigbee_connectivity` obligatorios, y
`motion`, `light_level`, `device_power` y `contact` con `try?` (si el bridge no los
da, el listado sigue y esa lectura no se enseña); al emparejar se leen además `bridge` y `device` (`pair`, `:96`).
Ramas: cada `light` es una luz o un enchufe (arquetipo «plug» en
`metadata.archetype`), cada `temperature` es un sensor al que se unen por
`owner.rid` su `motion`, su `light_level` y su batería de `device_power`,
cada `contact` es un sensor de contacto (estado en
`contact_report.state`/`changed`, batería por `owner.rid`, capacidad
«contact» para no ofrecerlo como termómetro), y `room` solo da el
nombre de habitación propuesto por `children[].rid`; `device` solo aporta
nombres. Propiedades leídas de la luz: `id`, `owner.rid`,
`metadata.name`/`archetype`, presencia de `dimming`, `color_temperature` y
`color` como capacidades, `on.on`, `dimming.brightness`,
`color_temperature.mirek`/`mirek_valid`/`mirek_schema`
(`mirek_minimum`/`mirek_maximum`) y `color.xy`. Acciones: una sola escritura,
`PUT /clip/v2/resource/light/<id>` (`send`, `:251`; `lightBody`, `:440`) con
`on.on`, `dimming.brightness`, `color_temperature.mirek` y `color.xy`, más
el `POST /api` de emparejamiento y el flujo `GET /eventstream/clip/v2`
(`listen`, `:486`), del que solo se mira si la línea contiene un id vigilado,
sin interpretar el evento. Rangos y enumerados conservados: el blanco
declarado en `mirek_schema` viaja convertido a kelvin (`tempMin`/`tempMax`)
y limita lectura, deslizador y escritura; el arquetipo es texto libre que
solo se enseñaba en el detalle y, desde esta pasada, «plug» además marca
enchufe. No conservados: el mínimo de atenuación declarado (el deslizador
impone 5–100 % del panel, `panel.js:858`), la gama `color.gamut` y cualquier
otra propiedad de la luz (efectos, degradado, comportamiento al encender…)
se descartan en silencio. Lo desconocido no entra genérico ni avisa: un tipo
de recurso no pedido (escena, zona, botón…) es
invisible, un sensor de movimiento sin `temperature` no aparece aunque informe movimiento (ese listado se ancla en ese recurso, que es el que hace de termómetro de un aire; el de contacto entra por su propio recurso),
y una propiedad nueva dentro de una luz conocida se ignora sin aviso de
capacidades extra. El mapeo a la interfaz es el del panel
(`on`/`brightness` 0–1/`temp` kelvin/`color` hex y capacidades
`brightness`/`temp`/`color`), no el de `HouseProviders`: Hue no pasa por
`Familias`/`Capacidades`/`MapeadorFunciones` ni por
`VistaFamiliaDispositivo` (iOS) y su gemela de Mac, que son de los
proveedores directos; su supercomponente es la hoja de luz del panel
(`web/src/ui/panel.js`, `lightSheet`, compartida por iOS y Mac).

Hecho de partida que condiciona toda la tabla y choca con la regla de Andres
de «nada en local, todo en las apps»: Philips Hue **no es un proveedor de
`HouseProviders`** ni entra con la cuenta Hue; es un servicio del panel
(`HueService: DeviceService`, `HueService.swift:11`) que habla CLIP v2 con el
bridge **en la red local** (cabecera, `:4`: «Sin nube y sin cuenta»), y su
supercomponente de familia es la hoja de luz del panel (`web/src/ui/panel.js`,
`lightSheet`), no `VistaFamiliaDispositivo`. La oficial controla desde
cualquier sitio con internet mediante la cuenta Hue; aquí, fuera de la Wi-Fi
de casa solo se llega si un dispositivo emparejado hace de puente
(`shareable`/`adopt`, `:53`/`:57`, y `docs/connections.md`: la conexión viaja
entre Mac e iPhone emparejados). No hay cliente de la nube de Hue ni identidad
de aplicación de terceros constatada en el código: la vía remota oficial exige
la cuenta y su identidad, y eso queda como hueco mayor de la marca, dicho tal
cual y no disfrazado de paridad.

| Función de la app Philips Hue | Qué hace | ¿Se puede aquí? | Estado verificado contra el código | Qué falta |
|---|---|---|---|---|
| Cuenta Hue y control fuera de casa | Controlar las luces desde cualquier sitio con internet con la cuenta Hue | Cuenta en la nube en la oficial; aquí no consta vía de terceros con esa cuenta y exigiría identidad de aplicación | **Ausente.** Ningún login ni cliente de nube en `HueService.swift` (buscado «account»/«login»/«oauth»: nada); todo va a `https://\(config.host)` local (`call`, `:281`) y `docs/connections.md` lo dice: «No interviene ninguna cuenta Hue ni conexión a internet». Fuera de casa solo vía dispositivo emparejado | Decidir con Andres si se busca la vía de cuenta oficial (identidad) o se declara Hue como excepción local; mientras, decirlo en la pantalla de conexión, no prometer control remoto propio |
| Emparejar el bridge | Enlazar la app con el bridge pulsando su botón redondo | En local, sin cuenta: es la vía que la oficial también usa en casa | **Hecho en código.** Descubrimiento en la Wi-Fi o dirección manual y emparejamiento con botón en `HueView` (`ConnectionViews.swift:224`), `pair` (`HueService.swift:87`) pide clave con `devicetype` y `generateclientkey`, certificado autofirmado fijado por huella (`BridgeTrust`, `:337`) y clave guardada en el llavero | Probar con bridge real; un solo bridge por conexión (fila de varios bridges) |
| Luces por Bluetooth sin bridge | Controlar bombillas Bluetooth sin bridge desde la oficial | Exige proximidad Bluetooth y aprovisionamiento de la oficial; no consta vía | **Ausente.** Ningún símbolo Bluetooth en `HueService.swift` ni en `HueView`; sin bridge no hay Hue aquí | No prometerlo: guiar a bridge o a la oficial |
| Añadir luces y accesorios | Alta guiada de bombillas, tiras, interruptores y sensores, con búsqueda y número de serie | No consta vía: aprovisionamiento Zigbee del bridge desde la oficial | **Ausente.** Ningún alta en `HueService.swift` (solo `GET` de recursos y `PUT` de luz); lo añadido en la oficial aparece aquí al refrescar el listado | Guiar a dar de alta en la oficial; no inventar el alta |
| Listado de luces y habitaciones | Ver todas las luces agrupadas por habitación y zona | En local con la clave del bridge | **Parcial.** `devices()` (`:133`) lista luces (`resource/light`) con su habitación como nombre propuesta (`roomIndex`, `:221`, solo `resource/room`) y sensores de temperatura; las zonas no se leen y la habitación no se puede crear ni editar aquí. Cierre 2027-01-02 (pieza 58, sin bridge real, no verificado): un listado ilegible ya no se enseña como «sin dispositivos» —`get` convertía en lista vacía tanto un `errors` con contenido como un `data` que no fuera lista de objetos, borrando los conocidos; ahora `recursos(de:)` lanza en ambos casos y solo un `data: []` sin errores es «no hay ninguno» (los recursos opcionales siguen con `try?`, sin tumbar el listado principal)—. En la misma pieza, brillo/blanco/color solo se ofrecen si su bloque viene como objeto declarado (un `dimming` de otro tipo daba deslizador escribible) y una luz con id vacío ya no crea un fantasma accionable | Zonas en el listado; probar con bridge real |
| Encender y apagar | Encendido/apagado por luz, habitación o zona | En local | **Hecho en código** por luz. `send` (`:209`) escribe `on` en `PUT /clip/v2/resource/light/<id>` y la hoja de luz lo ofrece siempre (`panel.js`, `lightSheet`); por habitación/zona no hay control de conjunto (fila propia) | Probar con bridge real |
| Brillo | Regular la intensidad de cada luz o grupo | En local, solo si la luz declara `dimming` | **Hecho en código.** Capacidad `brightness` solo si el recurso trae `dimming` (`device(fromLight:)`, `:232`), deslizador 5–100 % en la hoja (`panel.js:857`) y escritura `dimming.brightness` (`lightBody`, `:266`). El mínimo que declare la luz (`min_dim_level`) no se lee: el suelo del 5 % es del panel, no de la lámpara | Usar el mínimo declarado cuando se transporte al panel; probar con bridge real |
| Temperatura de blanco | Blanco cálido a frío según la lámpara | En local, solo si declara `color_temperature` | **Hecho en código, cierre local el 2027-01-01 pendiente de push y de bridge real.** Capacidad `temp` si declara `color_temperature`; el `mirek_schema` declarado (`mirek_minimum`/`mirek_maximum`, nombres de campo sin verificar contra un bridge real) ya no se descarta: `HueService.mirekRange`/`kelvinRange` lo convierte a kelvin y viaja como `tempMin`/`tempMax` en las funciones del dispositivo al listar y en el canal nuevo `lightFeatures` de la lectura (`DeviceReading.lightFeatures`, concentrador y `store.js`, mismo patrón que las funciones de aire/cámara/aspiradora/tele, persistido en el panel). La lectura limita el kelvin a ese rango, el deslizador de la hoja de luz va de `tempMin` a `tempMax`, `sanitizeLight` limita a él y la escritura limita el mirek al rango recordado al listar/leer. Sin declaración (o imposible) se mantiene el 2200–6500 K de siempre y no se inventa rango | Compilar y probarlo con bridge real (nombres de campo incluidos); si las funciones llegan con la hoja ya abierta, el deslizador recoge el rango al reabrirla (no consta vía de cambiarlo en caliente en `dom.js`, fuera de este árbol) |
| Color | Elegir color en luces RGB | En local, solo si declara `color` | **Parcial.** Capacidad `color` si declara `color` (`:236`), lectura `xy` → hex y escritura hex → `xy` con conversión «wide gamut» de Philips (`ColorMath`, `DeviceService.swift:211`); la gama real de cada lámpara (`color.gamut`) no se lee, así que un color fuera de gama se manda igual y el bridge lo recorta sin decirlo | Enseñar/limitar a la gama declarada; probar con bridge real |
| Escenas: aplicar | Aplicar escenas de la galería o propias a una habitación/zona con un toque | En local el bridge las guarda; no consta en el código cómo se piden | **Ausente.** Ningún recurso `scene` ni `grouped_light` en `HueService.swift` (buscado «scene»: nada) y la hoja de luz no ofrece escenas de Hue; las escenas propias de House Control no son las del bridge | Es de lo central de la oficial: vía constatada (listar y aplicar) antes de ofrecerlo; no inventar el payload de activación |
| Escenas: crear y editar, desde foto | Crear escenas propias, también desde una foto o paleta | En local en la oficial; vía no constatada en el código | **Ausente.** Ninguna escritura de escenas en el servicio ni editor en la hoja | Solo con vía constatada; crear en la oficial mientras |
| Luz natural y fórmulas | Escena que cambia con el sol y recetas de luz por actividad | En local en la oficial; vía no constatada | **Ausente.** Nada de luz natural ni fórmulas en `HueService.swift` ni en la hoja | Solo con vía constatada |
| Efectos dinámicos | Vela, chimenea, prisma y otros efectos en luces compatibles | En local si la luz los declara; no consta en el código | **Ausente.** El recurso de luz puede declarar efectos y el cliente ni los lee (`device(fromLight:)` solo mira `dimming`/`color_temperature`/`color`, `:234`) | Leer solo los efectos declarados por cada luz y ofrecerlos en la hoja cuando conste la escritura |
| Degradado de color | Varios colores a la vez en tiras y barras compatibles | En local si la luz lo declara; no consta | **Ausente.** Ningún símbolo de degradado en el servicio ni en la hoja | Igual que efectos: solo si lo declara y consta la vía |
| Control de habitación en conjunto | Encender, atenuar y colorear toda la habitación de una vez | En local en la oficial; aquí no consta el recurso de grupo | **Parcial.** La habitación llega solo como nombre para proponer (`roomIndex`, `:221`); no se lee `grouped_light` ni hay control de conjunto Hue: en el plano se controla luz a luz o con los grupos propios de House Control, que no son los del bridge | Control de conjunto solo con vía constatada; no fingirlo con envíos luz a luz sin decirlo |
| Zonas | Agrupar luces de varias habitaciones (planta, salón) y controlarlas juntas | En local en la oficial; no consta en el código | **Ausente.** `resource/zone` ni se pide en `devices()` (`:133` pide light/room/temperature/device/zigbee_connectivity) | Listar zonas como propuesta igual que habitaciones cuando se lea el recurso |
| Automatizaciones y rutinas | Horarios, amanecer/atardecer y rutinas guardadas en el bridge | En local en la oficial; vía no constatada en el código | **Ausente.** Ningún símbolo de automatización en `HueService.swift` (buscado «automation»/«schedule»/«rule»: nada); los temporizadores propios del panel no son rutinas del bridge | Es función central: vía constatada primero; mientras, decir que se programan en la oficial |
| Despertar y dormir | Amanecer simulado y atenuación al acostarse | En local en la oficial; vía no constatada | **Ausente.** Nada en el servicio ni en la hoja | Solo con vía constatada |
| Llegada y salida | Encender al llegar y apagar al salir por ubicación del teléfono | Cuenta/ubicación en la oficial; no consta vía aquí | **Ausente.** Ninguna geolocalización de Hue en el código revisado | No prometerlo sin vía y sin permiso de ubicación claro |
| Sensor de movimiento | Ver movimiento y configurar sensibilidad, horario y qué enciende | En local para leer; configurar no consta en el código | **Parcial, estado actual real en código en esta pasada** (pendiente de push y de sensor real). `devices()` pide `resource/motion` y `resource/device_power` (con `try?`) y une por `owner.rid`; el detalle enseña temperatura, «movimiento»/«sin movimiento» y batería solo si el bridge no los declara inválidos ni desactivados (`temperature_valid`/`motion_valid`/`enabled` en falso → «sin lectura válida», nunca el valor), con la fecha del último informe (`changed` de `temperature_report`/`motion_report`) en hora local cuando el bridge la trae. Se retiró el «movimiento ahora» anterior, que afirmaba presente sin fecha, y la batería fuera de 0–100 ya no se enseña; `battery_state` baja/crítica se dice, un estado desconocido no se traduce. La temperatura inválida tampoco llega al aire (`temperature()` la descarta) y la de un sensor sin conexión Zigbee ya no se usa como actual en el concentrador. Sensibilidad, horario y acciones del sensor: ausentes | Compilar y probarlo con un sensor real (nombres de campo y fechas incluidos); configurar solo con vía constatada |
| Sensor de luz ambiental | Nivel de luz que mide el sensor de movimiento | En local para leer | **Hecho en código en esta pasada, pendiente de push y de sensor real.** `devices()` pide `resource/light_level` (con `try?`), lo une por `owner.rid` y enseña lux convertidos del nivel logarítmico que declara Hue (`10000·log10(lux)+1`; el cero es el «sin luz» del bridge y se enseña 0 lux, no el ~1 que daría la fórmula), solo si `light_level_valid`/`enabled` no están en falso y con la fecha del último informe (`light_level_report.changed`) cuando viene. Nivel fuera de 0–65535: no se enseña | Compilar y probarlo con un sensor real; si el bridge diera otro nombre de bloque que `light`/`light_level_report`, la lectura simplemente no aparecería (no se inventa) |
| Interruptores, botones y dial | Verlos y configurar qué hace cada pulsación o giro | En local para leer; configurar en la oficial | **Parcial, listado como dato en código en la pasada 1540** (pendiente de integrar, compilar y bridge real). `devices()` pide `resource/button` y `resource/relative_rotary` con `try?` y los une por `owner.rid`: cada botón con su `metadata.control_id` si lo declara, su último evento (`button_report.event`: pulsación/larga/manteniendo/suelta) con la fecha `updated` cuando viene —la fecha cero de un botón nunca pulsado no se enseña— y la batería de su dueño; el dial con sentido de giro si lo declara. Grupo propio «Interruptores y botones» en el editor (capacidad `button`) y fuera del selector de termómetro en web e iOS; si el dueño ya salió como sensor, sus botones se añaden a su detalle sin sacarlo de su grupo. Configurar qué hace cada pulsación: ausente, es de la oficial | Compilar y probarlo con interruptor/dial reales (nombres de campo incluidos); configurar solo con vía constatada; las altas, en la oficial |
| Cámaras Secure | Directo, grabaciones y avisos de cámaras y videoportero Hue Secure | Cuenta en la nube en la oficial; no consta vía para terceros | **Ausente.** Ningún símbolo de cámara en `HueService.swift`; la familia cámara del panel no recibe nada de Hue | No prometerlo sin vía constatada; es además lo más sensible en privacidad |
| Sensor de contacto Secure | Apertura de puertas y ventanas con avisos | En local para leer el estado (el bridge lo expone en CLIP v2); los avisos son de la cuenta en la oficial | **Parcial, estado actual real en código en esta pasada** (pendiente de push y de sensor real). `devices()` pide `resource/contact` (con `try?`, `HueService.swift:156`) y lo lista como sensor en solo lectura con capacidad «contact»: «contacto · cerrado» si `contact_report.state` es `contact` y «contacto · abierto» si es `no_contact`, con la fecha del último informe (`contact_report.changed`) en hora local cuando el bridge la trae (`contactText`, `:421`); desactivado (`enabled` en falso) se dice tal cual, sin informe o con estado desconocido no se afirma ni abierto ni cerrado, y la batería se une por `owner.rid` igual que en el sensor de movimiento. En el editor/Mac sale en su grupo «Sensores de contacto» (`connections.js`, `deviceList`), no bajo los de temperatura, y queda fuera del selector de termómetro del editor y de iOS (`DevicesView.swift`) para no fingir que mide la habitación. No se coloca en el plano, no avisa al abrir y en el iPhone no tiene lista propia: su estado se ve al refrescar el listado del editor. La manipulación (tamper) no se lee | Compilar y probarlo con un sensor de contacto real (nombres de campo incluidos); avisos y colocación en el plano, después y solo con vía constatada; el aviso de manipulación, si consta su recurso |
| Centro de seguridad | Armar/desarmar, alarmas de luz y sonido y avisos | Cuenta en la oficial; no consta vía | **Ausente.** Ningún símbolo de seguridad/alarma en el servicio | No prometerlo sin vía constatada |
| Sincronización con TV, música y juegos | Luces al ritmo de pantalla o sonido (HDMI sync box, Spotify) | Exige hardware/servicio de la oficial; no consta vía | **Ausente.** Nada de sincronización ni entretenimiento en el código revisado | No prometerlo: es de la oficial y su hardware |
| Comportamiento al encender | Qué hace la luz al volver la corriente (último estado, encendida, personalizado) | En local en la oficial; no consta en el código | **Ausente.** Ningún ajuste de encendido en `HueService.swift` ni en la hoja | Solo con vía constatada, enseñando solo lo que la luz declare **Parcial en local 2027-01-02 (pasada 0217, sin compilar ni bridge real):** si el recurso de luz/enchufe declara `powerup`, el detalle enseña en solo lectura «al volver la corriente: preset «…»» y el modo declarado (`textoAlEncender`, `HueService.swift`); sin bloque no se afirma nada y configurarlo sigue en la oficial. Nombres de campo sin verificar contra bridge real; decisión cuenta/local intacta. |
| Identificar una luz | Hacer parpadear una luz para saber cuál es | En local en la oficial; no consta en el código | **Ausente.** Ninguna acción de identificar en el servicio ni en la hoja | Útil al colocar luces en el plano; solo con vía constatada |
| Enchufe inteligente Hue | Encender/apagar lo enchufado | En local: entra como recurso de luz y el bridge lo declara con arquetipo «plug» | **Hecho en código, cierre local el 2027-01-01 pendiente de push y de bridge real.** En la cabeza `256a9f8` aún se presentaba como lámpara (el arquetipo solo iba en el detalle y `PlanEditor.add` solo marcaba enchufe si el nombre lo decía), pese a que el índice lo daba por integrado. Ahora `device(fromLight:)` marca `outlet` si `metadata.archetype == "plug"` y el detalle dice el estado actual que declara el bridge («enchufe · encendido»/«apagado», o «estado no informado por el bridge» si `on.on` no viene, sin suponer apagado) y sus capacidades quedan vacías aunque el recurso traiga bloques de atenuación/color; `ServiceDevice.dictionary` lo transporta como `outlet`; `PlanEditor.add` (propuesta de habitaciones incluida, que pasa por él) lo propone como enchufe del plano se llame como se llame, con capacidades vacías; el editor web/Mac (`connections.js`, `deviceSection`) hace lo mismo al enlazarlo a mano; y la hoja del panel (`lightSheet`) lo enseña con icono de enchufe y solo encendido/apagado, sin nota de atenuar y ya sin el 100 %/0 % grande que enseñaba como si atenuara (dato inventado retirado en esta pasada). El recurso de luz no trae fecha de cambio en lo que el cliente lee: no se enseña fecha del enchufe. Sin declaración no se adivina: la heurística por nombre sigue como respaldo. La escritura no cambia: el mismo `PUT …/light/<id>` con `on.on` ya existente, sin payload nuevo. Cierre 2027-01-02 (pieza 53, sin bridge real, no verificado): el listado ya vaciaba sus capacidades, pero la lectura (`lightState`) le seguía devolviendo brillo/blanco/color si el recurso traía esos bloques y el envío (`send`) los aceptaba; ahora `esEnchufe` manda en listado, lectura y envío —estado solo encendido/apagado, sin rango de blanco recordado y con brillo/blanco/color fuera del `PUT` aunque el panel los pida— | Subir el cierre, compilar y probarlo con un enchufe Hue real (que el bridge declare «plug» y que encienda/apague desde la hoja); un enchufe ya colocado como lámpara no se convierte solo: hay que volver a proponerlo o cambiar su aspecto en el editor |
| Estado de conexión de cada luz | Saber qué luces están sin conexión Zigbee | En local | **Parcial.** `resource/zigbee_connectivity` con estado declarado distinto de «connected» marca `online = false` por dueño en el listado y en la lectura (`read()` también lo pide ahora: una luz/enchufe sin conexión no se aplica como estado actual y la temperatura de un sensor sin conexión no se usa en el aire). Sin recurso de conectividad o sin estado en él no se afirma nada en el cliente, pero el modelo común (`ServiceDevice.online`/`DeviceReading.online`) enseña «en línea» por defecto: ese punto verde puede ser defecto, no dato del bridge | Modelo común con «no consta» para la conexión, o probarlo con una luz desenchufada real y decidir; mientras, consta aquí como límite |
| Cambios en vivo desde la oficial | Que un cambio en la app Hue se vea aquí al instante | En local, flujo de eventos del bridge | **Hecho en código.** `listen()` (`:351`) mantiene `/eventstream/clip/v2` y avisa al concentrador cuando cambia algo vigilado, con reintento a los 10 s; solo mira si la línea contiene un id vigilado, sin interpretar el evento | Probar con bridge real y cambios desde la oficial |
| Historial de enchufe y sensor | Ver cómo estuvieron (encendidos, movimiento, luz, batería) en horas/días pasados | No expuesto por el bridge en lo que el cliente lee: CLIP v2 da el estado actual y la fecha del último informe (`changed`), y el flujo de eventos es en vivo, sin serie ni repetición | **Ausente, y dicho como no expuesto.** Ningún recurso de historial en `HueService.swift` y no se guarda serie local propia, que sería un historial incompleto disfrazado de dato del bridge. Lo único temporal que se enseña es la fecha del último informe de temperatura/movimiento/luz cuando el bridge la trae; enchufe y batería van sin fecha porque su recurso no la trae en lo leído | Solo si el bridge (o la cuenta, decisión pendiente) expone historial de verdad; mientras, no prometerlo ni fabricarlo guardando lecturas |
| Firmware de bridge y luces | Ver versiones y actualizar | En la oficial; no consta vía en el código | **Ausente.** Ni versión leída ni actualización (buscado «firmware»/«update»: nada en `HueService.swift`) | Como mucho enseñar la versión si consta dónde viene; actualizar, en la oficial |
| Varios bridges y varias casas | Más de un bridge y casas distintas en la misma cuenta | Cuenta en la oficial; en local, un bridge por conexión aquí | **Parcial.** Una sola `Config` (host+clave) por servicio (`:17`): un segundo bridge sustituye al primero, y la conexión sí viaja entre dispositivos emparejados (`shareable`/`adopt`, `:53`/`:57`), pero no hay invitados ni miembros de la cuenta Hue | Varios bridges exigiría servicio por bridge; decir el límite en la pantalla de conexión |
| Voz y plataformas de terceros | Configurar Alexa, Google y HomeKit desde la oficial | Cuenta/plataformas de terceros; no consta aquí | **Fuera de alcance** (nada de asistentes de voz, Andres 2027-01-01). Ninguna configuración de voz ni de terceros en el servicio; Apple Home es otra conexión propia de House Control, no la de Hue | No prometerlo: se configura en la oficial |

### Conteo Philips Hue (35 funciones)

- **Hecho en código (8):** emparejar el bridge, encender/apagar, brillo,
  temperatura de blanco (con el rango declarado de cada lámpara), enchufe
  inteligente como enchufe por arquetipo declarado con su estado actual,
  sensor de luz ambiental en lux con fecha del último informe, y cambios en
  vivo. Todo en local, pendiente de push y sin verificar con bridge real.
- **Parcial (8):** listado, color (sin gama declarada), control de habitación (solo nombre
  propuesto), sensor de movimiento (estado actual real; configurar, no),
  sensor de contacto Secure (abierto/cerrado con fecha y batería en solo
  lectura; avisos, no), interruptores/botones/dial como dato en solo
  lectura (listado 1540; configurar, no), estado de conexión (el «en línea» por defecto del
  modelo común no es dato del bridge) y varios bridges (uno solo,
  compartido entre dispositivos propios).
- **Cliente sin interfaz (0):** ninguna como fila propia; lo que el cliente
  podría leer y hoy descarta (la gama de color declarada; el rango de blanco
  ya viaja hasta la hoja) está dentro de su fila parcial.
- **Ausente (18):** cuenta y control fuera de casa, Bluetooth sin bridge,
  añadir dispositivos, escenas aplicar, escenas crear, luz natural, efectos,
  degradado, zonas, automatizaciones, despertar/dormir, llegada/salida,
  cámaras Secure, centro de seguridad,
  sincronización, comportamiento al encender, identificar, historial de
  enchufe/sensor (no expuesto por el bridge) y firmware,
  y 1 fuera de alcance (voz/terceros).
  8 + 8 + 0 + 18 + 1 fuera de alcance = 35 filas contadas mecánicamente.

### Siguiente paso de mayor valor en Philips Hue

Subir en commit independiente el cierre local de esta pasada (sensor de
contacto Secure en solo lectura con abierto/cerrado, fecha del último
informe y batería, fuera del selector de termómetro, con esta sección de
matriz), compilar en Xcode y probarlo con un bridge y un sensor de
contacto reales, junto a lo anterior aún sin verificar (enchufe Hue por
arquetipo «plug» y sensor de movimiento con luz en lux). El listado de interruptores/botones/dial como dato con su batería
quedó hecho en código en la pasada 1540, pendiente de integrar,
compilar y probar con accesorios reales; configurarlos sigue sin
vía constatada. Las altas de dispositivos
siguen en la app oficial de Philips Hue; lo dado de alta allí aparece aquí
al refrescar el listado.
Después, lo central que falta (escenas, zonas, control de
conjunto y automatizaciones) exige vía y payload constatados del bridge antes
de tocar la interfaz; y de fondo, la decisión de Andres sobre la cuenta Hue:
sin ella, Hue es la excepción local frente a su regla de «todo en las apps» y
hay que decirlo en la pantalla de conexión.

### Fuentes Philips Hue

Fichas y página oficiales (URLs literales de la búsqueda, 2027-01-01):

- Página oficial de la app Hue en español (escenas, habitaciones y zonas,
  automatizaciones, despertar/dormir, llegada, sincronización con HDMI sync
  box y Spotify, interruptores y sensores, control fuera del hogar con
  bridge): https://www.philips-hue.com/es-mx/explore-hue/apps/bridge
- Ficha oficial Philips Hue en App Store en español (habitaciones/zonas,
  control desde cualquier sitio, galería de escenas y escenas desde foto,
  centro de seguridad con cámaras/contacto/movimiento, luz natural,
  automatizaciones, sincronización, voz y atajos): https://apps.apple.com/es/app/philips-hue/id1055281310
- Ficha oficial Philips Hue en Google Play en español (lo mismo, con brillo,
  temperatura y color por habitación/zona): https://play.google.com/store/apps/details?id=com.philips.lighting.hue2&hl=es_UY
- Página oficial de la app Hue en inglés (centro de seguridad con armar/
  desarmar y alarma de luz/sonido, automatizaciones y sensores): https://acc.philips-hue.com/en-hk/explore-hue/apps/bridge

Vía del sensor de contacto en CLIP v2 (URLs literales de la búsqueda,
2027-01-01; no es documentación oficial de Signify, que exige cuenta de
desarrollador, así que los nombres de campo quedan sin verificar contra un
bridge real): el recurso `GET /clip/v2/resource/contact` y su
`contact_report.state`, constatados en el soporte del sensor en Home
Assistant, https://github.com/home-assistant/core/issues/100470 , y la
forma del recurso (`enabled`, `contact_report` con `changed` y `state`
`contact`/`no_contact`) en
https://docs.rs/crate/hues/0.1.2/source/src/service/sensor.rs .

Del repositorio: `docs/connections.md` (bridge en red local, botón, sin cuenta
ni internet, certificado fijado, sensores de movimiento como termómetro),
`docs/catalogo-ramas-producto.md` y `docs/matriz-paridad-familias.md` (Hue como
iluminación y accesorios), y `docs/plan-espanol-integraciones-directas.md`
(mantener Hue como opción sin que sea necesario para las demás integraciones).

---

## 6. Tapo (app Tapo de TP-Link, con Kasa heredada)

Verificado contra el código en la cabeza
`256a9f87fc3bbbc36cb33fc40037b82367194040` (rama
`espanol-integraciones-directas`; líneas citadas de esa cabeza salvo
las del cierre local de esta pasada, citadas tras aplicarlo).
Descargado en esta pasada con blob SHA comprobado local = remoto:
`core/Sources/HouseProviders/Tapo.swift` (1624 líneas, blob
`520b7b947cc2209bf92195f5443d7561a8660bf6`), esta matriz (blob
`3e2fed171eeb6460dc5be0457fafe67db85224f3`), `Capacidades.swift`,
`CapacidadesAmpliadas.swift`, `MapeadorFunciones.swift`,
`Familias.swift`, `Modelos.swift`, `Casas.swift` y ambas vistas de
familia (iOS y Mac). Ya en la cabeza: color, detección de movimiento
ejecutable, privacidad, PTZ sin botones falsos y extras declarados no
mapeados siempre visibles en solo lectura. Cierre de esta pasada, en
local y pendiente de integrar: medición de enchufe completa (filas de
energía e historial). Pasada 1446 (base local 1330, subconjunto de la
cabeza `c7718b6`, sin push): actuales e historiales de enchufe y
cámara auditados sin datos falsos — potencia ahora y consumo de
hoy/mes/total con «sin dato» si la clave no consta, historial por
periodo «sin dato» por no constar payload ni unidad de serie en este
cliente, y eventos/grabaciones/instantánea/directo de cámara
«sin dato» sin fecha inventada (retirado el botón de directo Tapo en
iOS, que siempre fallaba, y el formato de vídeo genérico para Tapo).
Pasada 1500 (cabeza `e9c83bce04c520a15b48e9af418bb4ab84778843`, sin
push): casas y habitaciones de la cuenta ya llegan por la interfaz —
campo NBU opcional en la identidad avanzada de iOS y Mac, paso a
`conectar()`, relleno desde lo guardado y validación https; la vía del
cliente (`applyHomesAndRooms`) ya existía y ninguna pantalla la
alimentaba. Sin cuenta ni
dispositivo Tapo reales: **nada de lo siguiente está verificado contra
una cuenta TP-Link real**, solo contra el código, y sin compilar aquí
(no hay `swiftc`, `xtool` ni `swift`, comprobado con `which`).

Hecho de partida que condiciona toda la tabla: Tapo sí entra por la nube
como pide Andres («nada en local, todo en las apps»): `TapoProvider` es un
actor en `HouseProviders` que habla con las nubes Tapo y Kasa de TP-Link sin
tocar la red local (cabecera de `Tapo.swift:4`). Pero es compatibilidad **no
oficial**: TP-Link no publica esta API para cuentas de usuario y cada
petición v2 va firmada con una **identidad de aplicación** (clave de acceso,
clave secreta y cadena de identidad, `TapoAppIdentity`, `Tapo.swift:52`) que
no va en el repositorio y que la oficial nunca pide a su usuario. Sin una
identidad válida aportada desde fuera, `FabricaProveedores.construirTapo`
(`FabricaProveedores.swift:133`) ni construye el proveedor y la marca queda
sin conectar, dicho claro en la pantalla de conexión (`notaHonesta` en
`ProveedoresDirectosView.swift:663` y su gemela de Mac). Es decir: la vía es
la cuenta en la nube, pero hoy exige más datos que la app oficial, y eso es
el hueco mayor de la marca, no un detalle.

| Función de la app Tapo | Qué hace | ¿Se puede aquí? | Estado verificado contra el código | Qué falta |
|---|---|---|---|---|
| Cuenta TP-Link y control fuera de casa | Entrar con correo y contraseña y controlar desde cualquier sitio; código MFA por correo si la cuenta lo exige | Cuenta en la nube, pero identidad de aplicación necesaria: TP-Link no la ofrece a terceros | **Parcial.** Login dual Tapo+Kasa en `connect()` (`Tapo.swift:346`), MFA por correo en `completeMFA` (`:392`, `getEmailVC4TerminalMFA`/`checkMFACodeAndLogin`), renovación de sesión y terminal estable; la pantalla pide correo y contraseña como la oficial más la identidad plegada en «avanzado» (`ProveedoresDirectosView.swift:409`), que la oficial no pide. Sin identidad no hay conexión. Pasada 1540 en local: correo o contraseña vacíos conservan los guardados (reconectar para aportar la identidad ya no borra la cuenta), sin correo ni contraseña no se guarda nada ni se llama a TP-Link, un código MFA vacío no sale a la red y la URL base de la identidad solo vale https con host, como la NBU | Identidad propia o acuerdo con TP-Link para entrar solo con la cuenta; mientras, decirlo como se dice y no prometer entrada solo con correo y contraseña |
| Añadir un dispositivo | Alta guiada por Bluetooth/Wi-Fi/QR Matter, con la red de casa y proximidad | Imposible aquí sin aprovisionamiento: exige proximidad física y el flujo de la oficial | **Ausente.** Ningún alta en `Tapo.swift` (buscado «add»/«pair»/«provision»: nada); lo añadido en la oficial aparece aquí al refrescar el listado | Guiar a dar de alta en la oficial; no inventar el alta |
| Listado de dispositivos Tapo y Kasa | Ver todos los dispositivos de la cuenta, también los Kasa sincronizados | Cuenta en la nube, con identidad | **Hecho en código.** `discoverDevices()` (`:580`) une ambas nubes deduplicando por id (gana el registro SMART), `listDevices` (`:626`) pagina Tapo (`getDeviceListByPage`) y lista Kasa (`getDeviceList`), alias base64 decodificado una vez (`displayName`, `:756`) e hijos de regleta/pasarela al refrescar (`refreshRecord`, `:820`). Pasada 2027-01-02 en local (pieza 43 de la cola 0223): un 200 sin array de dispositivos o con entradas y ninguna legible ya no se lee como «sin dispositivos» (`parseDeviceList` lanza `respuestaInvalida`; el array vacío sí es cuenta vacía), una página vacía debiendo dispositivos según el total declarado es listado parcial y no final, y una nube caída o ilegible conserva sus dispositivos conocidos sin cachear el parcial como completo (sin conocidos, lanza). Prueba `testListadoIlegibleNoEsSinDispositivosNiBorraConocidos`. Pasada 2027-01-02 en local (pieza 48 de la cola 0223): en la paginación Tapo solo cuentan hacia el total declarado los identificadores nuevos; una página solapada o repetida ya no corta el listado dejando dispositivos fuera ni se cachea incompleto como completo, y si las páginas se repiten sin completar el total es listado parcial que lanza. Prueba `testPaginacionDuplicadosNoCuentanHaciaElTotal` | Probar con cuenta real con dispositivos en ambas nubes; la caché de 30 min (`listCacheSeconds`, `:314`) retrasa ver un alta reciente |
| Casas y habitaciones | Organizar por casas y habitaciones y ver cada dispositivo en la suya | Cuenta en la nube si la identidad trae la base NBU; no consta sin ella | **Parcial, cerrado el hueco de interfaz en local (pasada 1500).** `applyHomesAndRooms` (`Tapo.swift:700`, `api/v2/nbu/homes`) coloca cada dispositivo en su casa/habitación si la identidad trae `nbuBaseURL`, y ahora la identidad avanzada la pide como campo opcional en iOS (`ProveedoresDirectosView.swift:436`) y Mac (`ProveedoresDirectosMac.swift:491`), `conectar()` la pasa recortada a `IdentidadTapoGuardada.urlNBU`, `resumenConfiguracion` la rellena desde lo guardado (`GestorProveedores.swift:361`) para no pisarla al reconectar, y `estaCompleta` exige https con host si viene (`CredencialesProveedores.swift:79`); el cliente además solo envía el token a dominios TP-Link. Vacía se conecta igual y la organización es la propia de House Control, dicho en la propia pantalla y en la nota honesta. Prueba nueva `testCasasYHabitacionesNBU` (`TapoTests.swift:328`) con el formato que ya espera el cliente. Crear/editar casas Tapo sigue ausente | Probar con identidad y cuenta reales que el formato NBU es el esperado; crear/editar casas Tapo, ausente; la oficial no pide esta URL, así que sigue siendo dato de la identidad avanzada, no de la cuenta |
| Grupos y control en lote | Agrupar dispositivos y controlarlos juntos con un toque | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** Ningún grupo Tapo leído ni escrito en `Tapo.swift` (buscado «group»: nada); los grupos propios de House Control no son los de la cuenta Tapo | Solo con vía constatada; no fingirlo con envíos uno a uno sin decirlo |
| Encender y apagar | Enchufe, interruptor, luz o tira desde cualquier sitio | Cuenta en la nube, con identidad | **Hecho en código.** Capacidad `power` solo si el estado trae `device_on`/`relay_state`/`state` de hijo (`capabilities`, `:908`), interruptor en el supercomponente de familia (`VistaFamiliaDispositivo.swift`, `encendido`, y gemela de Mac) y escritura en ambos dialectos: SMART `set_device_info` (`performSmart`, `:1067`) e IOT `set_relay_state` (`performIOT`, `:1126`). Cierre local 2027-01-02 (pieza 25 de la cola 0223, pendiente de subir, compilar y cuenta real): encendido declarado sin valor válido (`device_on` sin booleano en SMART, `relay_state` sin número en IOT, `state` de hijo sin número) ya no desaparece en silencio —queda «Encendido · sin dato» en solo lectura en «Más controles» (iOS y Mac)— ni se escribe: `setPower` se rechaza sin enviar `set_device_info`/`set_relay_state`; sin declarar (estado aún sin leer) se sigue como antes y con valor válido manda el interruptor tipado sin duplicar. Prueba `testEncendidoSinValorValidoNoSeEscribe` en `TapoTests.swift`. Cierre local 2027-01-02 (pieza 33 de la cola 0223, pendiente de subir, compilar y cuenta real): `relay_state`/`state` de hijo numérico fuera de {0, 1} (p. ej. 2) ya no se pinta encendido por ser distinto de cero ni se escribe; queda «sin dato» en solo lectura y `setPower` se rechaza sin `set_relay_state` (`esReleValido`, único en lectura y escritura). Prueba `testReleFueraDeCeroUnoNoSeEscribe`. Cierre local 2027-01-02 (pieza 41 de la cola 0223, pendiente de subir, compilar y cuenta real): un código de error ilegible ya no se da por éxito —`error_code` de texto caía a 0, el fraccionario se truncaba a 0 y el enorme tumbaba la app en `Int(...)`, en el sobre de la nube y en el interior SMART (`error_code`) e IOT (`err_code`); ahora el código declarado debe ser entero exacto (`codigoErrorDeclarado`) y el sobre sin código entero es respuesta inválida, así que encender/apagar (y cualquier acción) no se confirma sin éxito declarado. Prueba `testCodigoErrorIlegibleNoEsExito` | Probar con enchufe e interruptor reales de ambos dialectos |
| Tomas de regleta por separado | Cada toma de una regleta con su nombre y su interruptor | Cuenta en la nube, con identidad | **Hecho en código.** Hijos SMART por `get_child_device_list` y control con `control_child`; hijos IOT desde `children` de sysinfo y `child_ids` en `set_relay_state` (`refreshRecord`, `:820`; `performSmart`/`performIOT`). Cierre local 2027-01-02 (pieza 34 de la cola 0223, pendiente de subir, compilar y regleta real): hijo con id vacío o duplicado ya no entra en ninguna de las dos ramas —dos tomas con el mismo id compartían registro y tocar una accionaba la otra—; gana la primera declarada y en IOT el id vacío declarado no cae al índice. Prueba `testHijosRegletaIdVacioODuplicadoNoEntran`. Cierre 2027-01-02 (pieza 51, tras subir la cola 0223 entera): la toma que la regleta ya no declara se retira de registros y caché cuando la lista de hijos llega legible (`retirarHijosNoDeclarados`, SMART e IOT) y deja de ser accionable por id; un fallo de lectura no borra conocidos. Prueba `testTomaRetiradaDejaDeSerAccionable`. Sin regleta real: no verificado | Probar con regleta real; el nombre del hijo SMART sale de su `nickname` y el IOT puede salir genérico |
| Brillo | Regular la intensidad de bombillas, tiras y dimmers | Cuenta en la nube, solo si declara `brightness` | **Hecho en código.** Capacidad con rango 1–100 fijo del cliente (`capabilities`, `:908`), deslizador en la hoja de luz del supercomponente y escritura recortada a 1–100 en ambos dialectos | El rango no es el declarado por cada luz (no consta que lo declare); probar con bombilla y dimmer reales |
| Temperatura de blanco | Blanco cálido a frío según la lámpara | Cuenta en la nube, solo si declara `color_temp` | **Hecho en código, cierre local 2027-01-02 (pieza 8 de la cola 0223, pendiente de subir, compilar y lámpara real).** Si el estado trae `color_temp_range` válido, deslizador con exactamente ese rango declarado; si no consta, ya no se impone el suelo fijo 2500–6500 K: el valor queda en solo lectura en «Más controles» como `color_temp` en K, sin rango. Escritura en ambos dialectos solo cuando hay deslizador. Pruebas en `TapoTests` (sin rango: genérico de solo lectura; con rango 2700–6500 declarado: deslizador con ese recorrido) | Compilar y probarlo con lámpara real, con y sin `color_temp_range` en su estado |
| Color | Elegir color en bombillas y tiras RGB | Cuenta en la nube, solo si declara tono/saturación | **Hecho en código.** El cliente escribe color en ambos dialectos (`setColor` → tono/saturación, `hsv(fromHex:)`, `:1201`), la capacidad lleva el color actual si constan tono y saturación (`hex(hue:saturation:)`, `:1177`), el perfil guarda la presencia aparte del valor (`admiteColor` en `Familias.swift:246`) y el supercomponente (iOS y Mac) ofrece selector solo si la capacidad está presente, aplicado con botón para no inundar la nube de llamadas | Compilar y probarlo con bombilla RGB real; si solo consta tono o saturación, el selector arranca en blanco y se dice así en la matriz, no en la pantalla |
| Efectos y escenas de luz | Efectos dinámicos y escenas de tiras y bombillas | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** Ningún símbolo de efecto o escena en `Tapo.swift` (buscado «effect»/«scene»: nada), aunque el catálogo de ramas los da por cubiertos en iluminación | Leer solo los efectos que cada luz declare y ofrecerlos cuando conste la escritura; corregir el catálogo si no consta |
| Energía en tiempo real | Potencia, tensión y corriente de enchufes con medición | Cuenta en la nube, solo si el estado los trae | **Hecho en código, completado en local en esta pasada.** `current_power`/`power_mw`, `voltage_mv` y `current_ma` normalizados a W/V/A (`capabilities`, `Tapo.swift:919`) y filas en el supercomponente (`nombreEnergia`, iOS y Mac). Antes `get_energy_usage` solo se pedía si faltaba la potencia, así que un enchufe que declaraba `current_power` nunca completaba tensión/corriente/consumo; ahora se pide si falta cualquiera de potencia, tensión, corriente o consumo de hoy/del mes (`medicionIncompleta`, `:862`), rellenando solo claves ausentes y sin inventar valores Cierre local 2027-01-02 (pieza 29 de la cola 0223, sobre el árbol integrado): tensión/corriente declaradas sin número (`voltage_mv` nulo, `current_ma` de texto) ya no desaparecen ni bloquean completar la medición —la clave presente contaba como completa y solo se rellenaba lo ausente—: disparan `get_energy_usage`, que rellena solo lo sin número sin pisar valores válidos, y si tampoco trae número quedan «sin dato» en su fila de energía; prueba `testTensionYCorrienteSinNumeroNoBloqueanMedicion`, sin compilar el paquete ni enchufe real: no verificado | Probar con enchufe con medición real (qué claves devuelve `get_energy_usage` en cada modelo); sin refresco continuo, el valor es el de la última lectura; un aparato que nunca declare tensión seguirá pidiendo `get_energy_usage` en cada refresco, como ya hacía sin potencia; en la pasada 1446 ya no se pide a cámaras y la fila se rotula «Potencia ahora» en iOS y Mac. Unidad en el nombre en `power_mw`/`voltage_mv`/`current_ma`; `current_power` en mW es convención de `get_energy_usage`, no verificada con cuenta real. Cierre local 2027-01-02 (pieza 42 de la cola 0223): `camera_id` presente sin identificador (nulo, falso, cero o texto vacío) ya no convierte un enchufe en cámara —antes bastaba que la clave existiera para no pedirle `get_energy_usage` y enseñarle controles de cámara—: cámara solo si el tipo lo dice o `camera_id` trae identificador de verdad (`esCamaraDeclarada`, en refresco y capacidades); prueba `testCameraIdSinValorNoConvierteEnchufeEnCamara`, sin compilar el paquete ni enchufe/cámara reales: no verificado |
| Historial de energía y estimación de factura | Consumo por días/semanas, tarifa eléctrica y coste estimado | Cuenta en la nube en la oficial; aquí constan hoy, mes y acumulado si el estado los declara | **Parcial, mejorado en local en esta pasada.** `today_energy`, `month_energy` y `total_wh` se enseñan en kWh cada uno con magnitud y nombre propios («Consumo de hoy» / «Consumo del mes» / «Consumo total», `EnergyKind.todayConsumption`/`monthConsumption` en `Capacidades.swift:12` y `nombreEnergia` en ambas vistas): antes el de hoy se rotulaba como el total y, si venían hoy y acumulado, el acumulado se perdía por el `else-if`. `month_energy` sigue la convención Wh ya usada para `today_energy`, sin verificar con cuenta real. Tiempos de funcionamiento o coste declarados sin unidad constatada quedan en el volcado genérico de solo lectura. No hay historial por periodos, ni tarifa, ni estimación, ni capacidad de historial alimentada por Tapo: en la pasada 1446 enchufe/regleta Tapo enseña siempre potencia ahora, hoy, mes, total e «Historial por periodo», cada uno con su valor o «sin dato» (kWh con tres decimales, para que 40 Wh no salga «0 kWh»), sin construir serie ni gráfica desde hoy/mes y sin inventar payload de serie. `electricity_charge` y `*_runtime`, sin unidad en el nombre, quedan en el volcado genérico sin unidad supuesta | Historial solo con payload y unidad de serie constatados (y fecha de cada muestra); la tarifa es dato del usuario y no debe pedirse hasta que haya historial que estimar; confirmar con enchufe real que `month_energy` viene en Wh |
| Apagado por umbral y protección | Apagar si el consumo supera un umbral o baja tras cargar | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** Ningún umbral leído ni escrito en `Tapo.swift` | Solo con vía constatada, enseñando el umbral que el enchufe declare |
| Horarios | Encender/apagar a horas y días programados, guardados en el dispositivo | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** Ningún símbolo de horario en `Tapo.swift` (buscado «schedule»: nada); los temporizadores propios de House Control no son los del dispositivo | Es función central del enchufe: vía constatada primero; mientras, decir que se programa en la oficial |
| Temporizador y apagado automático | Cuenta atrás para encender/apagar y auto-apagado tras un tiempo encendido | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** Ningún símbolo de temporizador en `Tapo.swift` (buscado «timer»/«countdown»: nada) | Igual que horarios: solo con vía constatada |
| Modo Ausente | Encendidos aleatorios en una franja para simular presencia | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** Ningún símbolo de modo ausente en `Tapo.swift` (buscado «away»: nada) | Solo con vía constatada |
| Smart Actions: atajos | Ejecutar un conjunto de acciones con un toque (apagar todo, modo noche) | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** Ningún atajo Tapo leído ni ejecutado en `Tapo.swift`; las escenas propias de House Control no son las de la cuenta | Solo con vía constatada; no presentar lo propio como si fuera de Tapo |
| Smart Actions: automatizaciones | Disparadores (hora, geolocalización, sensor, cámara), condiciones y acciones | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** Ninguna automatización Tapo en el cliente (buscado «automation»/«trigger»: nada); la geolocalización además exigiría permiso y presencia del teléfono | Es de lo central de la oficial: vía constatada antes de tocar la interfaz |
| Notificaciones instantáneas | Avisos de detección, sensores y estado en el teléfono | Cuenta en la nube en la oficial; no consta vía para terceros | **Ausente.** Ningún registro de avisos ni flujo de eventos en `Tapo.swift`; House Control solo se entera al refrescar | No prometer avisos Tapo sin vía constatada |
| Cámara en directo | Ver la cámara en vivo desde cualquier sitio, con audio | Cuenta en la nube en la oficial (relay); aquí no consta vía implementada | **Ausente, dicho sin fingir.** `videoURL` (`:1228`), `relayLiveURL` (`:1238`) y `tapoCareHLSURL` (`:1234`) lanzan `videoPendiente` con mensaje explícito; el contrato `TapoCameraVideo` (`:233`) está preparado y el formato esperado se declara MPEG-TS (`VariantesCamara.swift:36`), pero no hay reproducción; en la pasada 1446 iOS ya no enseña el botón «Ver en directo» para Tapo (siempre fallaba): «Directo: sin dato», y la fila «Vídeo» de cámara Tapo sale «sin dato» en iOS y Mac en vez del formato genérico no constatado | Directo por relay solo con flujo constatado y cuenta real; es el hueco mayor de cámaras |
| Tapo Care: grabaciones e IA | Historial en la nube hasta 30 días y detecciones IA con suscripción | Cuenta en la nube con suscripción en la oficial; no consta vía para terceros | **Ausente, etiquetado «sin dato».** Solo el contrato y el error explícito de arriba; ni listado de grabaciones ni eventos. En la pasada 1446 la cámara Tapo enseña en iOS y Mac «Eventos/Grabaciones/Instantánea: sin dato», sin fecha inventada, y remite a la app oficial (donde también se hacen las altas) | No prometerlo sin vía constatada y sin suscripción del usuario; con vía, cada evento/grabación/instantánea con su fecha tal como la dé la cuenta |
| Grabación en microSD y reproducción | Grabar en tarjeta y reproducir lo grabado desde la app | En la oficial; no consta vía en el código | **Ausente, etiquetado «sin dato»** en la fila de grabaciones de la pasada 1446. Ningún símbolo de tarjeta ni reproducción en `Tapo.swift` | Solo con vía constatada |
| Audio bidireccional y disuasión | Hablar por la cámara, sirena y foco disuasorios | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** Ningún símbolo de audio, sirena o foco de cámara en `Tapo.swift` | Solo con vía constatada; la sirena de hub es otra fila |
| Detección de movimiento y ajustes | Activar la detección y sus tipos (persona, mascota, línea, zona) y sensibilidad | Cuenta en la nube, solo dialecto SMART si declara `motion_detection` | **Parcial.** `performSmart` escribe el mismo campo booleano declarado, `motion_detection`, por la escritura `set_device_info` ya existente (la de `privacy_mode`/`device_on`), sin método ni payload nuevos; la capacidad solo se declara en dialecto SMART, porque en IOT no consta esa escritura y el interruptor ya no aparece para fallar. Tipos de detección y sensibilidad: ausentes. Pieza 12 de la cola 0223 (2027-01-02, local): `motion_detection` declarado sin booleano en SMART ya no desaparece —queda «sin dato» en solo lectura en la sección Cámara— y en IOT con booleano se agrupa ahí por su papel (`ControlCamara.Papel.de`), no crudo en «Más controles»; prueba `testCamaraPrivacidadYDeteccionDeclaradas`, sin compilar ni cámara real. Pieza 31 de la cola 0223 (2027-01-02, local): en IOT, `motion_detection` nulo o vacío —que el volcado genérico salta— también queda «sin dato» en solo lectura en la sección Cámara en vez de desaparecer; con booleano/número/texto sigue el volcado sin duplicar. Prueba `testCamaraIOTPrivacidadYDeteccionSinValor`, sin compilar ni cámara real | Probar con cámara Tapo real que el campo acepta la escritura; tipos solo si el estado los declara; escritura IOT solo si consta |
| Privacidad de cámara | Tapar la lente / dejar de grabar y emitir | Cuenta en la nube, solo dialecto SMART si declara `privacy_mode` | **Parcial.** Interruptor con confirmación en el supercomponente y escritura `privacy_mode` en `performSmart`; la capacidad ya solo se declara en SMART con `privacy_mode` presente: en IOT el interruptor ya no aparece para ser rechazado, y `lens_mask` a secas ya no lo enseña porque no consta que sea el campo que se escribe | Probar con cámara Tapo real; constatar la escritura IOT o la de `lens_mask` antes de volver a ofrecerlas Pasada 0217 local: `lens_mask` declarado se agrupa como «Tapa física de la lente» en solo lectura en la especificación de cámara (`ControlCamara.Papel.de`), sin nacer escribible; sin compilar ni cámara real. Pieza 12 de la cola 0223 (2027-01-02, local): `privacy_mode` declarado sin booleano en SMART queda «sin dato» en solo lectura en la sección Cámara en vez de desaparecer, y en IOT con booleano se agrupa ahí por su papel sin nacer escribible; misma prueba que detección, sin compilar ni cámara real. Cierre local 2027-01-02 (pieza 24 de la cola 0223, pendiente de subir, compilar y cámara real): privacidad y detección declaradas sin booleano (o sin declarar) ya tampoco se escriben por la acción tipada —`performSmart` exige el campo booleano en el estado y rechaza sin enviar `set_device_info`, igual que constan «sin dato» en solo lectura—; con booleano la escritura sigue como antes. Prueba `testCamaraSinBooleanoNoSeEscribe` en `TapoTests.swift`. Pieza 31 de la cola 0223 (2027-01-02, local): en IOT, `privacy_mode` nulo o vacío también queda «sin dato» en solo lectura en la sección Cámara (el volcado genérico lo saltaba y la capacidad declarada desaparecía); misma prueba que detección, sin compilar ni cámara real. |
| Visión nocturna | Automática/encendida/apagada según modelo | Cuenta en la nube en la oficial; no consta en el código | **Ausente.** La capacidad de cámara sale siempre con `nightVision: nil` (`capabilities`, `:908`), así que el interruptor del supercomponente nunca aparece para Tapo, y ninguna acción la escribe | Leerla solo si el estado la declara, con sus modos reales, no como interruptor a secas |
| Giro, inclinación, patrulla y seguimiento | Mover la cámara, posiciones marcadas, patrulla y seguimiento de movimiento | Cuenta en la nube en la oficial; aquí no consta la escritura | **Ausente, sin botones que fallen.** En el código no consta método ni payload PTZ ni qué ejes declara un campo `ptz` presente, así que no se marca `panTilt` ni aparecen botones `ptzMove` que el proveedor rechazaría. Si el estado trae `ptz`, se avisa en solo lectura en «Más controles» como «Sin control aquí», sin perder el campo en silencio. Posiciones, patrulla y seguimiento: ausentes | Botones solo con escritura constatada y ejes declarados por cada cámara; mientras, moverla en la oficial |
| Sensores de hub | Movimiento, contacto, fuga de agua, presencia y botón, con sus avisos | Cuenta en la nube si el hub los expone como hijos; campos constatados en listados reales de hub (`open`, `detected`, `in_alarm`, `at_low_battery`, categoría `subg.trigger.*`) | **Parcial.** Los hijos de pasarela se listan (`refreshRecord`) y ahora conservan su categoría declarada (`subg.trigger.contact-sensor` y similares) en vez de heredar el tipo del padre, que los convertía en concentrador. Su estado principal va tipado en solo lectura solo si el campo viene declarado y booleano: contacto `tapo:open` (verdadero = abierta, en su sitio del supercomponente de sensores vía `ContactoPuertaVentana`), movimiento `tapo:detected`, alarma de fuga `tapo:in_alarm` y aviso `tapo:at_low_battery` sin porcentaje inventado, con título y valor legibles en iOS y Mac y sin duplicarse en el volcado genérico; el resto de campos declarados sigue en solo lectura («Más controles» / «Capacidades extra») y nada se ofrece escribible sin payload constatado. Sin compilar ni hub real: no verificado | Avisos/push y fila de notificaciones; botón y presencia solo con campo constatado; probar con hub y sensores reales que la nube devuelve esos campos así |
| Temperatura, humedad y batería | Clima de sensores y batería de dispositivos a pilas | Cuenta en la nube, solo si el estado los trae | **Hecho en código.** `current_temp`/`temperature`, `current_humidity`/`humidity` y `battery_percent`/`battery` se enseñan en el supercomponente (`capabilities`, `:908`; cabecera y datos de `VistaFamiliaDispositivo`) | Probar con sensor real; sin historial de clima |
| Termostato, válvula TRV y mando IR | Consigna y modo de calefacción; emitir infrarrojos aprendidos del hub | Cuenta en la nube en la oficial; mapeo no constatado | **Parcial.** Ningún mapeo de termostato ni IR en `capabilities`: sus campos declarados caen a genérico de solo lectura siempre, y desde la pieza 18 de la cola 0223 (2027-01-02, local) `performSmart` rechaza toda acción genérica sin enviar `set_device_info`: ningún genérico Tapo nace escribible y el proveedor ya no escribe un código arbitrario aunque se le pida; prueba `testGenericosSmartSoloLecturaNoSeEscriben`, sin compilar ni cuenta real | Mapeo por campo con rangos declarados antes que controles genéricos |
| Robot aspirador Tapo | Limpiar, pausar, volver a la base, succión, mapa y zonas | Cuenta en la nube en la oficial; mapeo no constatado | **Parcial.** El robot entra en el listado como dispositivo más, pero `capabilities` no construye capacidad de aspirador para Tapo: encendido si lo declara y el resto de campos en genérico de solo lectura, sin limpieza/base/mapa en el supercomponente | Capacidad de aspirador desde campos presentes, como Roborock, solo con estado constatado |
| Timbre y cerradura | Eventos y vídeo del timbre; abrir/cerrar y credenciales de la cerradura | Cuenta en la nube en la oficial; no consta vía en el código | **Parcial.** Pueden aparecer en el listado y sus campos declarados se enseñan en solo lectura, pero no hay mapeo de cerradura, ni eventos de timbre, ni vídeo (`capabilities` no crea `lock` ni mirilla para Tapo). Las credenciales de cerradura no deben pasar por aquí sin vía y confirmación | Estado de cerradura solo si el campo consta y con confirmación sensible; timbre, con la vía de vídeo |
| Compartir con familia | Invitar a otra cuenta TP-Link con permisos (solo ver, básico, avanzado) | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** Ningún símbolo de compartir en `Tapo.swift` (buscado «share»: nada) | No prometerlo sin vía constatada; compartir la casa propia de House Control es otra cosa y debe decirse |
| Renombrar, icono, ubicación y eliminar | Cambiar nombre/icono/habitación/zona horaria y desvincular el dispositivo | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** El alias solo se lee y decodifica (`displayName`, `:756`); ninguna escritura de nombre ni baja en `Tapo.swift` | Renombrar solo con vía constatada; eliminar/desvincular, en la oficial |
| Firmware | Ver versión y actualizar dispositivos | En la oficial; no consta vía en el código | **Parcial.** Sin campo de versión mapeado ni actualización (buscado «firmware»: nada en `Tapo.swift`), pero si el estado declara la versión como campo de texto, el volcado de no mapeados la enseña en solo lectura en «Más controles» con su código; actualizar sigue sin vía | Título legible si consta qué campo trae la versión; actualizar, en la oficial |
| Voz y plataformas de terceros | Alexa, Google, Siri, Matter/HomeKit y SmartThings desde la oficial | Cuenta/plataformas de terceros; no consta aquí | **Fuera de alcance** (nada de asistentes de voz, Andres 2027-01-01). Ninguna configuración de voz ni de terceros en el cliente; Apple Home o SmartThings son conexiones propias de House Control, no la de Tapo | No prometerlo: se configura en la oficial |
| Estado en tiempo real | Ver cambios al instante y estado de conexión de cada dispositivo | Cuenta en la nube al refrescar; sin flujo de eventos constatado | **Parcial.** Estado en línea desde el listado (`onlineValue`, `:785`) y estado completo al refrescar por passthrough (`refresh`, `:797`), con presupuesto anti-bloqueo (pausa mínima y espera tras `-20004`); pero el listado se reutiliza 30 min y no hay eventos en vivo, así que un cambio en la oficial puede tardar en verse | Refresco al abrir el dispositivo y decir la antigüedad del listado; eventos solo con vía constatada |

### Conteo Tapo (38 funciones)

- **Hecho en código (7):** listado Tapo+Kasa, encender/apagar, tomas de
  regleta, brillo, color, energía en tiempo real y
  temperatura/humedad/batería. Todo por la nube y sin verificar con
  cuenta real; todo exige la identidad de aplicación.
- **Parcial (12):** cuenta y control fuera de casa (identidad
  necesaria), casas/habitaciones (base NBU opcional ya pedida en la
  identidad avanzada de iOS/Mac en la pasada 1500, sin probar con
  cuenta real y sin crear/editar casas Tapo),
  temperatura de blanco (rango fijo si no declara), historial de
  energía (hoy/mes/total si se declaran y «sin dato» si no, historial
  por periodo «sin dato» sin payload de serie constatado, sin tarifa;
  cierres locales 1330 y 1446), detección de movimiento (interruptor SMART
  escribible en la cabeza actual, sin tipos ni sensibilidad y sin
  probar con cuenta real), privacidad (solo SMART con `privacy_mode`
  declarado), sensores de hub, termostato/TRV/IR, robot,
  timbre/cerradura y firmware (versión solo si el estado la declara
  como campo de texto, por el volcado de no mapeados) y estado
  en tiempo real (refresco con caché, sin eventos). En sensores, TRV,
  robot, cerradura y firmware ningún campo declarado se pierde en
  silencio (extras siempre visibles, ya en la cabeza).
- **Cliente sin interfaz (0):** ninguna como fila propia; la escritura
  genérica de `performSmart` ya no existe (pieza 18 de la cola 0223,
  local): todo genérico Tapo es solo lectura también en el proveedor.
- **Ausente (18):** añadir dispositivo (fuera de alcance por
  aprovisionamiento, contado aquí como ausente en la tabla), grupos,
  efectos/escenas de luz, apagado por umbral, horarios, temporizador,
  modo Ausente, atajos, automatizaciones, notificaciones, directo de
  cámara, Tapo Care, microSD, audio/disuasión, visión nocturna,
  giro/inclinación/patrulla/seguimiento (con aviso de solo lectura si
  la cámara declara `ptz`, sin botones que fallen), compartir y
  renombrar/eliminar, y 1 fuera de alcance (voz/terceros).
  7 + 12 + 0 + 18 + 1 fuera de alcance = 38 filas contadas
  mecánicamente sobre la tabla.

### Siguiente paso de mayor valor en Tapo

Auditoría de falsos de la pasada 1446, resto etiquetado sin tocar:
unidades supuestas fuera de enchufe/cámara (temperatura en °C,
humedad y batería sin sufijo en %, brillo 1–100 y blanco 2500–6500 K
si no declara rango) siguen como estaban y constan en sus filas; no
se han retirado controles por esta pasada. Integrar los cierres
locales (medición de enchufe completa y «sin dato» de
enchufe/cámara:
`get_energy_usage` si falta cualquier magnitud y consumo de
hoy/mes/total con nombre propio), compilar en Xcode y probarlo con
enchufe con medición y cámara reales de la cuenta de Andres: sin
identidad de aplicación ni cuenta real, nada de eso está verificado
contra TP-Link, y con cuenta real se verá qué claves devuelve
`get_energy_usage` en cada modelo y si `month_energy` viene en Wh. El
hueco de casas y habitaciones quedó cerrado en la pasada 1500 en
local (campo NBU opcional en iOS/Mac, relleno y validación); falta
integrarlo, compilar y probarlo con identidad y cuenta reales. La temperatura de blanco sin rango declarado quedó cerrada en local
el 2027-01-02 como pieza 8 de la cola 0223: sin `color_temp_range`
el valor va en solo lectura en K y no hay deslizador con rango
inventado; con rango declarado, el deslizador usa ese recorrido.
De fondo quedan la identidad de
aplicación (sin ella no hay entrada solo con la cuenta, contra la
regla de no pedir más que la oficial) y el vídeo de cámaras, ambos sin
vía constatada en el código.

### Fuentes Tapo

Fichas y ayuda oficiales (URLs literales de la búsqueda, 2027-01-01):

- Ficha oficial TP-Link Tapo en App Store en español (control desde
  cualquier sitio, casas y habitaciones, grupos, estado en tiempo real,
  notificaciones, directo y Tapo Care con 30 días e IA, Smart Actions, voz
  Alexa/Google/Siri y color/brillo/temperatura por voz):
  https://apps.apple.com/es/app/tp-link-tapo/id1472718009
- Ayuda oficial TP-Link en español «¿Cómo usar la App Tapo?» (control remoto,
  modo Ausente, temporizador, horarios, invitar a familiares, monitorización
  de energía, cámaras con detección y audio bidireccional, Tapo Care):
  https://www.tp-link.com/es/blog/699/
- Ayuda oficial TP-Link «Tapo Smart Actions» (atajos y automatizaciones con
  disparadores de hora, geolocalización, estado, cámara y sensores,
  condiciones y acciones como privacidad, seguimiento, patrulla y robot):
  https://www.tp-link.com/uk/support/faq/2734/?app=
- Ayuda oficial TP-Link «Share Tapo and Kasa Devices» (compartir casa o
  dispositivos con otra cuenta TP-Link, permisos solo ver/básico/avanzado,
  dejar de compartir): https://www.tp-link.com/us/support/faq/5121/
- Ficha oficial de enchufe Tapo con medición (energía en tiempo real e
  historial, tarifa y estimación, apagado por umbral, horarios, auto-apagado,
  modo Ausente y compartir en familia):
  https://www.tapo.com/en/product/tp11-smart-plug/v1

Del repositorio: `docs/catalogo-ramas-producto.md` (11 ramas Tapo y el hueco
de campos perdidos si algo ya mapeó), `docs/matriz-paridad-familias.md` y
`docs/plan-espanol-integraciones-directas.md` (nube TP-Link con la cuenta,
identidad inyectada sin constantes reales, vídeo de cámaras pendiente).

---

## 7. Tuya (apps Tuya Smart y Smart Life)

Reverificado contra el código en la cabeza
`e9c83bce04c520a15b48e9af418bb4ab84778843`
(rama `espanol-integraciones-directas`). Descargado en esta pasada, solo
lectura y con blob SHA comprobado local = remoto:
`core/Sources/HouseSmartLife/TuyaProveedor.swift` (1037 líneas, blob
`2cd5206535f6bd45be5d469c7c3d96a30a57d32c`), las dos vistas de familia
(blobs `0e8363aaec3f984a16f9627d6e60da733cf7c7c3` y
`701ef03a906c933b564b20364bb8b6c1421cfab1`), `MapeadorFunciones.swift`,
`CapacidadesAmpliadas.swift`, `Familias.swift`, `VariantesCamara.swift` y
esta matriz (blob `4ec1e5e5a8cadf08a91f1011335fb05a0a2c9197`); de la
reverificación anterior constan además `TuyaMovil.swift` (1151),
`SmartLifeService.swift` (535), `SmartLifePlatform.swift` (362) y
`TuyaService.swift` (604), además de las dos vistas de familia
(`VistaFamiliaDispositivo.swift` y `VistaFamiliaDispositivoMac.swift`),
`MapeadorFunciones.swift`, `Capacidades.swift`, `CapacidadesAmpliadas.swift`, `Familias.swift`, `VariantesCamara.swift`, `GestorProveedores.swift` y esta matriz. No existe `core/Sources/HouseProviders/Tuya.swift` en esta cabeza: Tuya vive en `HouseSmartLife`. Sin cuenta ni dispositivo Tuya reales: **nada de lo siguiente
está verificado contra una cuenta Tuya real**, solo contra el código, y sin
compilar aquí (no hay `swiftc`, `xtool` ni `swift`, comprobado con `which`;
sí `node`).

Hecho de partida que condiciona toda la tabla: Tuya vive en su propio módulo
`HouseSmartLife` con tres vías sobre la misma sesión, en este orden
(`SmartLifePlatform.active`): login móvil con usuario y contraseña como la
oficial (`TuyaMovilService`, API privada «atop»), cuenta enlazada por QR
device-sharing (`SmartLifeService`, puerto del SDK abierto que usa Home
Assistant, identificado como tal) y proyecto Tuya Cloud avanzado
(`TuyaService`, access id/secret y región, que la oficial no pide a su
usuario). La vía principal exige una **identidad de aplicación** de Smart
Life o Tuya Smart que no va en el repositorio ni se pide en pantalla: entra
inyectada desde la compilación (`TuyaPerfilApp.desdeInfoPlist`); sin perfil,
el error es honesto («falta identidad de aplicación»). El propio código
advierte que la forma exacta de `dp.publish`, el relleno RSA y la derivación
de `chKey` quedan pendientes de comprobar con cuenta real. El proveedor
común es `ProveedorTuya` (`TuyaProveedor.swift`), que generaliza los tres
backends al modelo de capacidades sin segundo login. Todo es nube: ninguna
vía toca la red local.

ORM de puntos de datos, reverificado en `c7718b6`: la vía móvil lee el
schema completo de cada dispositivo (`TuyaMovilService.registrar`): id de
DP, `code` (o `dp_<id>` si no declara código), tipo
(bool/value/enum/string/bitmap/raw), `property` con `min`/`max`/`step`/
`scale`/`unit` y `range` como enumerado, y modo `rw` como única señal de
escribible; la vía QR lee la especificación (`functions` escribible,
`status` legible, `values` con min/max/step/scale/unit y `range`/`label`
como enumerado o bits). El proyecto cloud no lee especificación: infiere
del estado y solo escribe códigos semánticos conocidos o canales
`switch_n` (`descriptorInferido`, `codigosEscribiblesConocidos`), con
suelos inferidos de rango en brillo, blanco y consigna si la marca no
declara; en energía y clima ya no se infieren escala ni unidad en local
(antes `cur_power`/`add_ele` recibían escala y W/kWh supuestos y el
mapeador común ponía W/V/mA/kWh/°C por defecto: falsos retirados). Lo desconocido no se descarta: bool/número/enum caen
a control genérico con su rango, unidad, valores y escribible declarados
en «Más controles» (título crudo si nadie lo ha nombrado), texto
desconocido queda en solo lectura y fault/raw se enseñan en «Capacidades
extra» con aviso de que aún no se saben manejar, en iOS y Mac. No hay
acciones con argumentos declarados ni eventos en el modelo Tuya del
código: una acción es escribir un DP, y los eventos solo se observan al
sondear. La escritura genérica valida escribible, rango escalado y
pertenencia al enumerado declarado antes de enviar (`comandos`).

| Función de la app Tuya/Smart Life | Qué hace | ¿Se puede aquí? | Estado verificado contra el código | Qué falta |
|---|---|---|---|---|
| Cuenta y control fuera de casa | Entrar con correo o móvil y contraseña en Smart Life o Tuya Smart (cuentas separadas), código si exige verificación, controlar desde cualquier sitio | Cuenta en la nube, pero identidad de aplicación necesaria en la vía principal; la oficial no la pide a su usuario | **Parcial.** Login móvil correo/móvil con MFA como paso guiado (`TuyaMovilService.login`, `ErrorTuyaMovil.necesitaCodigoMFA`), país derivado sin pedirlo (`PaisTuya` en `CredencialesProveedores.swift`), selector de app sin reintentar con la otra tras un fallo, QR device-sharing secundario (`SmartLifeService.beginLogin/finishLogin`) y proyecto cloud avanzado plegado. Sin identidad inyectada no hay login principal; la pantalla lo dice (`ProveedoresDirectosView.swift`, caso `.tuya`) | Identidad propia o acuerdo para entrar solo con la cuenta; verificar `dp.publish`/RSA/`chKey` con cuenta real; captcha o login social no se resuelven aquí y se dicen |
| Añadir un dispositivo | Alta guiada Wi-Fi/Bluetooth/Zigbee con proximidad, red de casa y pasarela si aplica | Imposible aquí sin aprovisionamiento: exige proximidad física y el flujo de la oficial | **Ausente.** Ningún alta en `HouseSmartLife` (buscado emparejar/aprovisionar: nada); lo añadido en la oficial aparece al refrescar el listado | Guiar a dar de alta en la oficial; no inventar el alta |
| Listado de dispositivos | Ver todos los dispositivos de todas las casas, con estado en línea, categoría y producto | Cuenta en la nube, con la identidad o vía activa | **Hecho en código.** Los tres backends listan por casas (`m.location.list` + `m.my.group.device.list` en móvil; `/v1.0/m/life/users/homes` + `ha/home/devices` en QR; `associated-users/devices` paginado en proyecto cloud) y `ProveedorTuya.discoverDevices` une listado y estado, con hijos de pasarela por `parentId` y tipo propio por categoría (`tipoPropio`) | Probar con cuenta real con varias casas y pasarela Zigbee; el detalle por dispositivo en la vía móvil puede hacer el listado lento en cuentas grandes |
| Casas y habitaciones | Crear casas y habitaciones, asignar dispositivos y miembros | Cuenta en la nube para leer; crear/editar no consta vía en el código | **Parcial.** Nombre de casa y habitación se leen en las tres vías (móvil resuelve `roomId` contra las habitaciones de la casa; QR y cloud toman el nombre si viene) y alimentan la propuesta editable de House Control; ninguna escritura de casa/habitación en la cuenta Tuya | Crear/editar solo con vía constatada; la casa propia de House Control no es la de Tuya y debe decirse |
| Grupos de dispositivos | Agrupar dispositivos del mismo tipo y controlarlos juntos | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** Ningún grupo Tuya leído ni escrito en `HouseSmartLife`; los grupos propios de House Control no son los de la cuenta | Solo con vía constatada; no fingirlo con envíos uno a uno sin decirlo |
| Encender y apagar | Enchufe, interruptor, luz o electrodoméstico desde cualquier sitio | Cuenta en la nube, solo si declara interruptor | **Hecho en código.** `switch`/`switch_led`/`switch_power`/`switch_1` a capacidad `power` (`MapeadorFunciones`), interruptor en el supercomponente de familia (iOS y Mac) y escritura en `ProveedorTuya.comandos` (`.setPower`) por el backend activo. Cierre local 2027-01-02 (pieza 15 de la cola 0223, sin subir): si la especificación declara el interruptor o un canal de regleta `writable: false`, ya no se ofrece ni se escribe como control; queda como dato de solo lectura «Encendido» (o «Encendido · canal n») en «Más controles» iOS/Mac, sin hijo de canal accionable, y `.setPower` lo rechaza (un alias escribible del mismo dispositivo sigue valiendo; sin especificación se escribe por código semántico conocido, como antes). Prueba `testInterruptorEnchufeSoloLecturaDeclarada`. Cierre local 2027-01-02 (pieza 59 de la cola 0223): interruptor declarado con otro tipo que booleano (enumerado de modos, entero) ya no se ofrece como encendido «sin dato» ni recibe un booleano al tocarlo; queda genérico con su tipo, valores y rango declarados, `setPower` lo rechaza y un alias booleano escribible del mismo dispositivo sigue valiendo. Prueba `testInterruptorYCanalNoBooleanosNoSonEncendido` | Probar con enchufe e interruptor reales en las tres vías, sobre todo `dp.publish` móvil; sin compilar ni cuenta real: no verificado |
| Canales de regleta e interruptor múltiple | Cada canal con su interruptor | Cuenta en la nube, solo si declara `switch_1…switch_n` | **Hecho en código.** Cada canal es capacidad `power` con canal y, si hay más de uno, hijo propio «padre#switch_n» (`dispositivos` en `TuyaProveedor.swift`); un solo canal no se duplica. La escritura del hijo va a su código de canal (`padreDeCanal`), solo si el padre lo declara: un hijo caducado «padre#switch_9» sobre una regleta de dos canales ya no manda comando a un punto inexistente, y un genérico conocido ausente tampoco se escribe (pieza 56 de la cola 0223, prueba `testCanalYGenericoNoDeclaradosNoSeEscriben`). Cierre local 2027-01-02 (pieza 59 de la cola 0223): un canal `switch_n` declarado no booleano ya no nace como hijo accionable ni recibe un booleano; queda genérico con su tipo declarado en el padre. Prueba `testInterruptorYCanalNoBooleanosNoSonEncendido` | Probar con regleta real; el nombre del canal es genérico («canal n»), no el de la oficial si lo hubiera |
| Brillo | Regular intensidad de bombillas, tiras y dimmers | Cuenta en la nube, solo si declara `bright_value(_v2)` | **Hecho en código.** Capacidad con rango declarado en la especificación o suelo inferido (10–1000 en v2, 10–255 en v1, `descriptorInferido`), deslizador en la hoja de luz y escritura con escala del descriptor (`comandos`, `.setBrightness`) | El rango inferido no es el declarado por cada luz; probar con bombilla v1 y v2 reales |
| Temperatura de blanco | Blanco cálido a frío según la lámpara | Cuenta en la nube, solo si declara `temp_value(_v2)` | **Parcial.** Rango de la especificación si llega; si no, suelo inferido 0–1000/0–255 del cliente (`descriptorInferido`), contra la regla de rangos presentes. La escritura pone `work_mode=white` si el dispositivo lo declara (`comandos`, `.setColorTemperature`) | Sin rango declarado, enseñar solo el valor o acotar con lo constatado; probar con lámpara real |
| Color | Elegir color en bombillas y tiras RGB | Cuenta en la nube, solo si declara `colour_data(_v2)` | **Hecho en código.** Verificado lo anotado en Tapo: el color Tuya llega como JSON `{"h","s","v"}` y `valorJSON`/`hexDesdeColorTuya` lo convierte a `#rrggbb` (escala 255 o 1000 según magnitud), así que el selector del supercomponente arranca en el color actual; la escritura invierte la conversión y pone `work_mode=colour` si consta (`comandos`, `.setColor`). Queda un comentario viejo en ambas vistas que aún habla del JSON sin convertir: el código ya lo convierte | Probar con bombilla RGB v1 y v2 reales; corregir el comentario viejo de las vistas |
| Efectos y escenas de luz | Modos y efectos dinámicos de tiras y bombillas | Cuenta en la nube, solo lo que cada luz declare | **Parcial.** `work_mode` se ofrece como enum genérico con sus valores declarados; `scene_data` y efectos propios caen a genérico de texto/solo lectura en «Más controles», sin editor de efectos ni escritura constatada de la escena | Ofrecer solo modos declarados con nombre legible; efectos solo con escritura constatada por modelo |
| Energía en tiempo real | Potencia, tensión, corriente y consumo acumulado de enchufes con medición | Cuenta en la nube, solo si el estado los trae | **Hecho en código y ya en la cabeza `e9c83bc`.** `cur_power`/`cur_voltage`/`cur_current`/`add_ele` a filas de energía del supercomponente (iOS y Mac) con la escala y la unidad que declare el punto (schema móvil o especificación QR); sin declaración (proyecto cloud) se enseña el valor crudo sin unidad, sin escala ni W/V/mA/kWh supuestos, que antes se inventaban en `descriptorInferido` y en el mapeador común. Lo no declarado no se enseña | Compilar y probar con enchufe con medición real en las tres vías, comprobando que schema/especificación traen escala y unidad; sin eso el número crudo es lo único honesto |
| Historial de energía y coste | Consumo por días/semanas/meses y estimación | Cuenta en la nube en la oficial; aquí solo consta lo local | **Parcial, ya en la cabeza `e9c83bc`.** Histórico local en memoria desde que se abrió la app (`registrarMuestras`, `history` en `ProveedorTuya`), ahora en pantalla en iOS y Mac por periodo (24 horas/7/30 días) solo para magnitudes con histórico y unidad declarados (`PerfilDispositivo.historialEnergia`), con número de muestras, mínimo–máximo con su unidad y fechas primera/última reales de las muestras, diciendo que es local y no el de la cuenta. Sin endpoint histórico de Tuya en el código, sin periodos de la cuenta y sin tarifa ni coste; `raw["historico"]` solo se declara si hay histórico. Cierre local 2027-01-02 (pieza 38 de la cola 0223, pendiente de subir, compilar y enchufe real): un refresco parcial ya no registra muestras de los dispositivos no leídos en esa petición (`soloLeidos` en `refresh`; antes se reconstruían desde el listado guardado y entraban en el histórico local —y en presencia— con la hora actual, fingiendo una lectura que la cuenta no había dado); prueba `testRefrescoParcialSoloRegistraLoLeido` | Historial de la cuenta solo con vía constatada; no presentar el local como el de Tuya; probar con enchufe real que la unidad llega declarada |
| Horarios | Encender/apagar a horas y días, guardados en el dispositivo o la nube | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** Ningún horario leído ni escrito en `HouseSmartLife` (buscado horario/schedule/timer: nada); los temporizadores propios de House Control no son los del dispositivo. La ayuda oficial da límites de horarios locales y en la nube, así que es función central | Vía constatada primero; mientras, decir que se programa en la oficial |
| Temporizador y cuenta atrás | Apagar/encender tras un tiempo | Cuenta en la nube, solo si el dispositivo declara el punto | **Hecho en código y ya en la cabeza `256a9f8`.** Antes un `countdown_1` declarado caía a deslizador genérico sin nombre ni unidad (y con rango inventado 0–100 si no declaraba). Ahora el supercomponente (iOS y Mac) lo ofrece como «Cuenta atrás» (con canal en regletas, y la cuenta atrás de cada canal viaja también con su hijo en `TuyaProveedor.dispositivos`): estado como duración legible y atajos Cancelar/1/5/15/30 min/1/2 h solo si el descriptor lo declara escribible, con rango que los contiene y unidad de segundos declarada (`s` en especificación QR o schema móvil); cada atajo confirma antes de enviarse y `comandos` rechaza valores fuera del rango declarado. Sin rango o unidad declarados (p. ej. proyecto cloud sin especificación) queda en solo lectura con su valor, sin programar nada inventado; `countdown` a secas sigue siendo tiempo restante de electrodoméstico | Compilar y probarlo con enchufe y luz Tuya reales que declaren `countdown_1` (y regleta con varios canales), comprobando que la unidad llega declarada en la vía móvil; sin punto declarado sigue ausente, como debe |
| Al volver la corriente | Qué hace el enchufe/regleta/interruptor tras un corte: encendido, apagado o como estaba | Cuenta en la nube, solo si declara `relay_status` y sus valores | **Hecho en código y ya en la cabeza `e9c83bc`.** En la cabeza `256a9f8` no estaba, pese a que el índice lo daba por integrado: con especificación caía a enum genérico con título y valores crudos (`power_on`/`last`…) y sin confirmación, y sin especificación a texto crudo de solo lectura. Ahora el supercomponente único (iOS y Mac) lo enseña como «Al volver la corriente» con valores legibles en los dos dialectos conocidos (`power_on`/`power_off`/`last` y `on`/`off`/`memory`; un valor no conocido se enseña tal cual), solo ofrece los valores que cada dispositivo declara, confirma antes de cambiarlo por decidir si algo se enciende solo tras un corte, y el valor enviado sigue siendo el declarado sin traducir (`comandos`, `.genericEnum`, que ya rechazaba valores fuera del enumerado). Sin declaración escribible queda en solo lectura legible; en regletas vive en el padre, no en cada canal | Compilar y probarlo con enchufe Tuya real en ambos dialectos; sin cuenta real no está verificado |
| Escenas Tap-to-Run | Ejecutar un conjunto de acciones con un toque | Cuenta en la nube; aquí solo por la vía QR | **Cliente sin interfaz.** `SmartLifeService.scenes` lista las escenas de cada casa y `triggerScene` las ejecuta, pero solo se usan para teclas IR aprendidas (`InfraredTV`, `SceneSwitch`) y para responder al panel web (`smartLifeScenes`); ninguna pantalla propia las ofrece, y la vía móvil principal no las lee: `smartLifeScenes()` exige la sesión QR (`smartLife.isConfigured`) y ni siquiera hay envoltorio público de ejecución en `SmartLifePlatform` (el disparo solo es interno, para IR). `deviceAutomations` devuelve vacío a propósito: no se presentan como automatizaciones del dispositivo | Ofrecerlas en una pantalla propia solo si la vía activa las lee; hoy exigiría envoltorio público, inyección por el puente compartido y pantallas iOS/Mac solo para la vía QR secundaria, así que no es un cierre acotado honesto: con login móvil, antes constatar la lectura o decir que exigen la vía QR |
| Automatizaciones | Si-entonces por hora, clima, ubicación o estado de dispositivo | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** Ninguna automatización Tuya leída, creada ni activada en `HouseSmartLife`; las propias de House Control no son las de la cuenta | Es de lo central de la oficial: vía constatada antes de tocar la interfaz |
| Notificaciones instantáneas | Avisos de sensores, cámaras y estado en el teléfono | Cuenta en la nube en la oficial; no consta vía para terceros | **Ausente.** Ningún registro de avisos ni flujo de eventos en `HouseSmartLife`; House Control solo se entera al sondear | No prometer avisos Tuya sin vía constatada |
| Sensores de clima y aire | Temperatura, humedad, batería, PM2.5/CO2/VOC y similares | Cuenta en la nube, solo si el estado los trae | **Hecho en código.** `temp_current`/`va_temperature`, `humidity_value`/`va_humidity`, batería y sensores de aire del mapeador común, con escala inferida solo si el valor la exige (`descriptorInferido`), enseñados en el supercomponente | Probar con sensor real; la escala inferida por magnitud puede fallar en climas extremos |
| Historial de clima | Gráficas de temperatura/humedad por periodos | Cuenta en la nube en la oficial; aquí solo consta lo local | **Parcial.** Igual que energía: muestras locales en memoria (`capacidadesHistoricoLocal`, `history`), sin histórico de la cuenta | Solo con vía constatada; decir que es local desde que se abrió la app |
| Sensores de seguridad | Contacto de puerta, humo, gas, agua y movimiento/presencia | Cuenta en la nube, solo si el estado los trae | **Hecho en código.** Códigos propios de Tuya mapeados en `capacidadesExtra` (contacto, humo, gas, agua) y presencia en el mapeador común, en solo lectura; los cambios de presencia observados se guardan localmente (`presenceEvents`). Cierre local 2027-01-02 (pieza 39 de la cola 0223, pendiente de subir, compilar y sensores reales): un texto de sensor no reconocido («unknown», un error, un enum nuevo) o un número fuera de 0/1 ya no se lee como el estado seguro (puerta cerrada, sin humo/gas/agua, sin nadie): queda «sin dato» en contacto/humo/gas/agua y en presencia (`valorSensor` con valores falsos conocidos por sensor en `TuyaProveedor.swift` y presencia del mapeador común, donde «pir»/«motion» además ya cuentan como presencia y antes caían a ausente); prueba `testSensorTextoDesconocidoNoEsEstadoSeguro` | Probar con sensores reales y pasarela; sin avisos (fila de notificaciones) el valor es solo al abrir |
| Alarma y sirena | Armar/desarmar modos de alarma y sirena | Cuenta en la nube, solo si lo declara escribible | **Parcial.** `alarm_mode`/`arm_mode` y sirena se mapean en el mapeador común y se ofrecen solo si el descriptor los declara escribibles; sin pantalla de alarma propia ni códigos de armado | Confirmación sensible y modos con nombre legible solo sobre lo declarado; probar con concentrador real |
| Termostato y aire acondicionado | Consigna, modo, ventilador y temperatura actual | Cuenta en la nube, solo si declara consigna/modo | **Hecho en código.** `temp_set` con rango declarado o suelo 16–30, `mode` con traducción de valores solo entre los declarados y ventilador por enum o velocidad (`comandos`, `.setThermostatTarget/Mode`, `.setFanSpeed`); `fan_speed_enum` se ofrece además como enum genérico. El aire por infrarrojos va en su fila | Probar con termostato y aire reales; el suelo de consigna inferido no sustituye al declarado |
| Persiana y cortina | Abrir, cerrar, parar y posición en porcentaje | Cuenta en la nube, solo si declara posición | **Hecho en código.** `percent_control`/`position` a capacidad de persiana con rango declarado y deslizador en el supercomponente (`comandos`, `.setCoverPosition`); abrir/cerrar/parar como enum solo si el dispositivo lo declara como genérico | Probar con motor real y comprobar el sentido del porcentaje por modelo |
| Cerradura | Bloquear/desbloquear y credenciales (huella, código, tarjeta) | Cuenta en la nube solo para el interruptor declarado; credenciales, no consta vía | **Parcial.** `switch_lock` solo escribible si el descriptor lo declara o es código conocido, con confirmación sensible en el supercomponente (`comandos`, `.setLock`); huella/códigos/tarjetas y registro de aperturas: ausentes | Probar con cerradura real; credenciales nunca sin vía y confirmación expresa |
| Robot aspirador | Limpiar, pausar, volver a la base, succión, mapa y habitaciones | Cuenta en la nube, solo códigos declarados escribibles | **Parcial.** Empezar/pausar/base/succión como botones del supercomponente solo si el descriptor declara cada código escribible (mapeador común, `codigoEmpezar` y afines); el panel del hub usa `TuyaMapper.vacuumCommands`. Sin mapa ni limpieza por habitaciones constatados en Tuya | Probar con robot real; mapa solo con vía constatada |
| Cámara en directo | Ver la cámara en vivo desde cualquier sitio | Cuenta en la nube por QR o proyecto cloud; por login móvil no consta | **Parcial.** HLS por `stream/actions/allocate` en QR (`SmartLifeService.streamURL`) y proyecto cloud (`TuyaService.streamURL`), reproducido en el supercomponente; la vía móvil devuelve `nil` sin fingir vídeo (`TuyaMovilService.streamURL`). Es decir: con la vía principal recomendada no hay directo | Constatar el directo por la vía móvil o decir en pantalla que exige QR/proyecto; probar con cámara real |
| Grabaciones en la nube y tarjeta | Historial grabado, eventos con vídeo y reproducción | Cuenta en la nube con suscripción o tarjeta en la oficial; no consta vía en el código | **Ausente, auditado el 2027-01-01.** Ni listado de grabaciones ni eventos con fecha ni reproducción en `HouseSmartLife` (buscado alarm/message/record/playback/cloud/event en los tres backends: solo `record_switch` y el directo HLS); `doorEvents` devuelve vacío, sin instantánea ni última grabación (`snapshotImage`/`lastRecordingURL` heredan `nil`) y ninguna pantalla promete eventos de cámara Tuya. Falsos retirados en local: la fila «Vídeo HLS» salía del formato esperado por marca aunque la vía móvil no dé directo (ahora solo si el proveedor lo declara para ese dispositivo) y «Grabación: sin grabación» salía de `record_switch` apagado, que solo dice que ahora no graba | No prometerlo sin vía constatada y sin suscripción del usuario; eventos/grabaciones solo con endpoint y fecha que consten en la respuesta |
| Privacidad, visión nocturna, movimiento, seguimiento, giro de imagen y LED | Tapar lente, infrarrojos, detección, seguimiento, girar la imagen y LED de estado de la cámara | Cuenta en la nube, solo si declara cada punto | **Hecho en código y ya en la cabeza `e9c83bc`.** `basic_private`, `basic_nightvision` (enum 0/1/2 traducido a interruptor en `valorJSON`), `motion_switch` y `motion_tracking` con interruptores con confirmación en el supercomponente y escritura en `comandos`; a diferencia de Tapo, aquí el proveedor sí trata las acciones que la interfaz envía. `basic_flip` y `basic_indicator` ya llegaban como genéricos escribibles (códigos semánticos conocidos en `codigosEscribiblesConocidos`, escritura `genericBool` ya constatada) pero con título crudo («Basic flip»/«Basic indicator») y sin confirmación: ahora se enseñan como «Girar la imagen de la cámara» y «LED de estado de la cámara» y confirman como el resto de interruptores de cámara, en iOS y Mac, sin cambiar el código enviado; si el descriptor los declara de solo lectura quedan como dato legible, sin interruptor | Probar con cámara real; desde la pasada 1540 la visión nocturna automática (0) ya no se enseña como encendida: queda sin valor («sin dato») porque el modelo común solo sabe encendida/apagada, y el modo automático se elige en la oficial. El histórico local de energía ya no se atribuye a un hijo de canal de regleta ni devuelve serie vacía como si hubiera datos Pasada 0217 local: la visión nocturna automática (0) o desconocida se conserva como dato de solo lectura nombrado «Automática» en iOS/Mac en vez de perderse en «sin dato» (`capacidadesExtra`, `TuyaProveedor.swift`); 1/2 siguen como interruptor sin duplicar. Sin compilar ni cuenta real. Cierre local 2027-01-02 (pieza 10 de la cola 0223, pendiente de subir, compilar y cámara real): si la especificación declara `basic_private`, `basic_nightvision`, `motion_switch` o `motion_tracking` con `writable: false`, ya no se ofrecen ni se escriben como interruptores: quedan como dato de solo lectura con su papel en la sección Cámara (iOS y Mac; la nocturna 1/2 también, nombrada «Apagada»/«Encendida») y `comandos` rechaza las cuatro acciones; sin especificación se sigue escribiendo por código semántico conocido como hasta ahora. Prueba `testCamaraSoloLecturaDeclarada` en `TuyaProveedorTests`. No consta que una cámara real declare estos puntos de solo lectura ni que los backends produzcan ese descriptor: sin verificar con cuenta real. Cierre local 2027-01-02 (pieza 26 de la cola 0223, pendiente de subir, compilar y cámara real): el seguimiento declarado por alias (`human_tracking`/`tracking_switch`/`auto_tracking`) de solo lectura ya no se ofrece como interruptor que `comandos` rechaza siempre: se rescata como dato de solo lectura con papel «Seguimiento» en la sección Cámara (iOS y Mac), igual que `motion_tracking` en la pieza 10; sin especificación los alias constan escribibles por código semántico conocido (como ya escribía `comandos`) sin duplicar genéricos, y si un alias del mismo seguimiento consta escribible manda el interruptor y se escribe ese, sin que el de solo lectura lo tape. Prueba `testSeguimientoAliasSoloLectura` en `TuyaProveedorTests`. No consta que una cámara real declare estos alias de solo lectura: sin verificar con cuenta real. Cierre 2027-01-02 (pieza 63 de la cola 0223): si la especificación declara `basic_private`, `motion_switch`, `record_switch` o un alias de seguimiento con tipo no booleano, ya no se fuerzan a interruptor «sin dato» ni reciben un booleano: quedan genéricos con su tipo, valores y rango declarados (sin duplicar el rescate de solo lectura) y `comandos` rechaza privacidad/movimiento/seguimiento/calibrar/parada no booleanos, eligiendo un alias booleano si lo hay; la nocturna declarada booleana se escribe booleana, enumerada solo si el destino 1/2 consta entre los valores declarados y de otro tipo no se escribe. Prueba `testCamaraNoBooleanaNoRecibeInterruptor`. Sin compilar ni cámara/cuenta Tuya reales: no verificado. |
| Grabación y patrulla de cámara | Activar la grabación y la patrulla PTZ | Cuenta en la nube, solo si declara `record_switch`/`cruise_switch` | **Hecho en código y ya en la cabeza `256a9f8`.** Antes era capacidad presente sin interruptor: el mapeador común resumía `record_switch` en la capacidad de cámara y `cruise_switch` en la presencia de PTZ, y ninguna pantalla los ofrecía. Ahora `capacidadesExtra` los ofrece como controles genéricos escribibles solo si el descriptor los declara escribibles, con título legible y confirmación como el resto de interruptores de cámara en iOS y Mac; la escritura ya constaba (`genericBool` sobre códigos conocidos, sin inventar payload). Si la especificación los declara como enumerado (modos, no sí/no) ya no se fuerzan a interruptor: se ofrecen como selector con los valores declarados en la sección Cámara, otro tipo no booleano queda dato de solo lectura y `comandos` rechaza escribir un booleano en un punto no booleano (pieza 49 de la cola 0223, en local) | Compilar y probarlo con cámara Tuya real con grabación y patrulla; si el descriptor los declara de solo lectura, el interruptor sale deshabilitado y debe verse así |
| Giro, posiciones y calibración PTZ | Mover la cámara, ir a posiciones marcadas y calibrar | Cuenta en la nube, solo si declara PTZ | **Hecho en código.** `ptz_control` en 8 direcciones, `zoom_control`, parada, posiciones declaradas en `ptz_preset` y calibración como posición «Calibrar» (`comandos`, `.ptzMove/.ptzStop/.ptzGoToPreset`), botones solo por ejes declarados en el supercomponente. Crear posiciones nuevas: ausente. Cierre local 2027-01-02 (pieza 17 de la cola 0223, pendiente de subir, compilar y cámara real): los ejes salen de lo declarado —direcciones del enumerado de `ptz_control` (solo 2/6 = solo horizontal), zoom solo con `zoom_control` escribible, patrulla/calibración/parada ya no inventan giro e inclinación— y si la especificación declara `ptz_control`/`zoom_control`/`ptz_preset`/`ptz_calibration`/paradas con `writable: false` quedan como dato de solo lectura con título legible (iOS y Mac) y `comandos` rechaza mover, ir a posición, calibrar y parar; dirección o posición fuera del enumerado declarado tampoco se envía, y pedir zoom sin `zoom_control` ya no gira a la derecha. Sin especificación se mantiene el código semántico conocido de 8 direcciones. Prueba `testPTZPorEjesDeclaradosYSoloLectura` en `TuyaProveedorTests`. No consta que una cámara real declare estos puntos de solo lectura ni un enumerado parcial: sin verificar con cuenta real | Probar con cámara PTZ real y comprobar el sentido de giro por modelo |
| Audio bidireccional | Hablar y escuchar por la cámara o el timbre | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** `intercom` solo se lee como estado en el mapeador común y se enseña como dato; `startIntercom` cae en el defecto de `comandos` y se rechaza con error claro | Solo con sesión de audio constatada; no enseñar un botón que falla |
| Tipos de detección, zonas y sensibilidad | Persona/mascota, zonas de actividad y sensibilidad | Cuenta en la nube, solo si la cámara declara cada punto | **Parcial, con cierre local el 2027-01-01 pendiente de integrar.** Antes `motion_sensitivity`, `decibel_switch` y `decibel_sensitivity` caían a genérico crudo («Motion sensitivity», valores «0»/«1»/«2») sin confirmación, y sin especificación (proyecto cloud) la detección de sonido quedaba en solo lectura. Ahora el supercomponente único (iOS y Mac) los enseña como «Sensibilidad de detección de movimiento», «Detección de sonido de la cámara» y «Sensibilidad de detección de sonido», con valores legibles del conjunto estándar de cámara Tuya (movimiento 0/1/2 = baja/media/alta; sonido 0/1 = baja/alta; un valor no conocido se enseña tal cual) y confirmación como el resto de interruptores de cámara. Solo se ofrecen los valores que cada dispositivo declara (`comandos`, `.genericEnum`, que ya rechazaba valores fuera del enumerado) y el valor enviado sigue siendo el declarado sin traducir; sin valores declarados las sensibilidades quedan en solo lectura legible, sin rango supuesto, y `decibel_switch` entra como código semántico conocido escribible (`codigosEscribiblesConocidos`), como ya lo eran `basic_flip`/`basic_indicator`. Tipos persona/mascota y zonas de actividad siguen sin código constatado en el cliente: ausentes, sin inventar | Integrar, compilar y probar con cámara Tuya real que declare los tres puntos (y en la vía móvil, que el schema traiga los valores del enumerado); tipos/zonas solo con código y valores que consten |
| Mando infrarrojo (aire y TV) | Emitir infrarrojos aprendidos o de base de datos para aire, TV y otros | Cuenta en la nube por el emisor; teclas aprendidas, solo por QR | **Parcial.** Aire IR y TV IR funcionan desde el panel del hub (`InfraredRemote`, `InfraredTV`, `SmartLifePlatform.command`), con teclas aprendidas envueltas en escenas Tap-to-Run que exigen la sesión QR; no están en el supercomponente de familia ni se pueden aprender teclas nuevas aquí | Llevarlo al supercomponente solo con capacidades presentes; aprender teclas, en la oficial |
| Electrodomésticos | Programa, fase, tiempo restante y arranque de lavadora/horno/etc. | Cuenta en la nube, solo lo declarado | **Parcial.** Programa/fase/tiempo se mapean en el mapeador común y los genéricos declarados se ofrecen en «Más controles»; arranque y pausa solo si el código consta escribible, sin pantalla propia por tipo | Confirmación sensible al arrancar y nombres legibles solo sobre lo declarado |
| Controles genéricos declarados | Todo punto de datos que el dispositivo declare y no tenga familia propia | Cuenta en la nube, según la especificación de cada dispositivo | **Hecho en código.** Descriptores de especificación (QR) o schema (móvil) con tipo, rango, escala, unidad, valores y escribible; lo desconocido inferido solo es escribible en códigos semánticos conocidos y RAW/fault quedan en solo lectura (`descriptoresConValor`, `descriptorInferido`, `comandos`). Sin especificación (proyecto cloud) manda la inferencia | Probar con un dispositivo raro real; un genérico con título crudo debe ganar nombre legible sin cambiar el código enviado |
| Compartir y miembros del hogar | Invitar a otra cuenta, roles de administrador/miembro y compartir un dispositivo | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** Ningún símbolo de compartir en `HouseSmartLife`; la ayuda oficial exige misma región y ser propietario/administrador, y excluye Zigbee/IR/Bluetooth de compartir por dispositivo | No prometerlo sin vía constatada; compartir la casa propia de House Control es otra cosa y debe decirse |
| Renombrar, ubicación y eliminar | Cambiar nombre/habitación y desvincular el dispositivo | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** El nombre solo se lee; ninguna escritura de nombre ni baja en `HouseSmartLife` | Renombrar solo con vía constatada; eliminar/desvincular, en la oficial |
| Firmware | Ver versión y actualizar dispositivos | En la oficial; no consta vía en el código | **Ausente.** Ni versión leída ni actualización (buscado firmware/OTA: nada en `HouseSmartLife`) | Como mucho enseñar la versión si consta dónde viene; actualizar, en la oficial |
| Voz y plataformas de terceros | Alexa, Google, SmartThings, IFTTT y Atajos desde la oficial | Cuentas/plataformas de terceros; no consta aquí | **Fuera de alcance** (nada de asistentes de voz, Andres 2027-01-01). Ninguna configuración de voz ni de terceros en el cliente; la ayuda oficial la sitúa en la app y en la plataforma de voz | No prometerlo: se configura en la oficial |
| Estado en tiempo real | Ver cambios al instante y estado de conexión | Cuenta en la nube al sondear; sin flujo de eventos constatado | **Parcial.** Estado en línea del listado y estado completo al refrescar, con sondeo de la marca cada 120 s (`FabricaProveedores.intervaloSondeo`); sin MQTT ni eventos de la sesión, un cambio en la oficial tarda en verse y el histórico/presencia son solo lo observado localmente. Cierre local 2027-01-02 (pieza 66 de la cola 0223): si la cuenta no devuelve el estado de un dispositivo pedido al refrescar (o lo devuelve sin puntos), el refresco ya no reconstruye el valor guardado como si acabara de leerse: lanza `sinLectura` sin tocar el listado guardado, y lo pedido que ya no está en el listado (o un hijo de canal caducado) no vuelve como éxito vacío; prueba `testRefrescoSinLecturaNoEsExito`, sin compilar el paquete ni cuenta real: no verificado | Refresco al abrir el dispositivo y decir la antigüedad; eventos solo con vía constatada |

### Conteo Tuya (42 funciones)

- **Hecho en código (16):** listado, encender/apagar, canales, brillo,
  color (JSON `colour_data` convertido a hex, verificado), energía en tiempo
  real, temporizador/cuenta atrás (ya en `256a9f8`, solo sobre el punto,
  rango y unidad declarados), al volver la corriente, giro de imagen/LED
  de cámara y energía sin unidad inventada (ya en `e9c83bc`), sensores de
  clima/aire, sensores de seguridad, termostato/aire,
  persiana, privacidad/nocturna/movimiento/seguimiento, grabación y patrulla
  (ya en `256a9f8`), PTZ/posiciones/calibración y
  controles genéricos declarados. Todo por la nube y sin verificar con
  cuenta real; la vía principal exige la identidad de aplicación.
- **Parcial (14):** cuenta (identidad necesaria), casas/habitaciones (solo
  lectura), temperatura de blanco (rango inferido si no declara), efectos de
  luz, historial de energía (local, por periodo en pantalla) y de clima (solo
  local), alarma/sirena,
  cerradura, robot, directo de cámara
  (sin vía móvil), sensibilidad y detección de sonido de cámara (cierre
  local pendiente de integrar; tipos/zonas siguen ausentes), mando IR,
  electrodomésticos y estado en tiempo real
  (sondeo sin eventos).
- **Cliente sin interfaz (1):** escenas Tap-to-Run (listadas y ejecutables
  por QR, solo usadas para teclas IR y el panel web; ninguna pantalla propia
  las ofrece y la vía móvil no las lee).
- **Ausente (10):** añadir dispositivo, grupos, horarios, automatizaciones,
  notificaciones, grabaciones, audio bidireccional,
  compartir/miembros, renombrar/eliminar, firmware y 1 fuera de alcance (voz/terceros).
  16 + 14 + 1 + 10 + 1 fuera de alcance = 42 filas contadas mecánicamente.

### Siguiente paso de mayor valor en Tuya

Integrar en commit independiente el cierre local de esta pasada
(detección de sonido y sensibilidades de movimiento/sonido de cámara
legibles y con confirmación en ambas vistas de familia, con esta
sección de matriz), compilar en Xcode y probarlo con la cuenta y una
cámara Tuya real de Andres que declare `motion_sensitivity`,
`decibel_switch` y `decibel_sensitivity`, comprobando que el schema de
la vía móvil trae los valores del enumerado y que el login móvil
completo funciona (`dp.publish`, RSA y `chKey` siguen sin verificar);
de paso, un enchufe con medición que declare `relay_status`,
`countdown_1`, `cur_power` y `add_ele` con unidad, ya en la cabeza
`e9c83bc` sin probar. Eventos y grabaciones de cámara siguen
ausentes: sin endpoint constatado no se inventan, y tipos
persona/mascota y zonas de actividad tampoco tienen código
constatado en el cliente. El siguiente cierre sin inventar payload es
la fila de cliente sin interfaz: ofrecer las escenas Tap-to-Run en
una pantalla propia cuando la vía activa las lee (hoy solo QR
secundario, sin envoltorio público de ejecución), diciendo claro
cuando la vía móvil no puede. De fondo quedan la identidad de
aplicación, el directo por la vía móvil y
horarios/automatizaciones, sin vía constatada en el código.

### Fuentes Tuya

Fichas y ayuda oficiales (URLs literales de la búsqueda, 2027-01-01):

- Ficha oficial Tuya en App Store (control de dispositivos, rutinas por
  hora/clima/estado, seguridad con alertas, energía, planes de
  almacenamiento): https://apps.apple.com/gr/app/tuya-smart-life-smart-living/id1034649547
- Ayuda oficial Tuya «What are the limits on the features and usage of the
  app?» (límites de horarios locales/en la nube, automatizaciones,
  Tap-to-Run, grupos, compartir dispositivos y hogares unidos):
  https://support.tuya.com/en/help/_detail/K9q79msw3accz
- Ayuda oficial Tuya sobre compartir dispositivos y añadir miembros
  (propietario/administrador, misma región, código de invitación, Zigbee/IR/
  Bluetooth no compartibles por dispositivo):
  https://support.tuya.com/en/help/_detail/K9d1qgoqewd27
- Ayuda oficial Tuya «How to connect to Alexa?» y «How to connect to Google
  Assistant?» (voz de terceros desde la app):
  https://support.tuya.com/en/help/_detail/K9psi68xxmmg0 y
  https://support.tuya.com/en/help/_detail/K9psi67it7fog
- Ayuda oficial Tuya sobre descubrimiento y emparejamiento Wi-Fi (alta de
  dispositivos en la oficial):
  https://support.tuya.com/en/help/_detail/Ka9r544lacnk3
- Conjunto estándar de instrucciones de cámara Tuya (códigos y valores de
  `motion_sensitivity` 0/1/2, `decibel_switch` y `decibel_sensitivity`
  0/1), documentación oficial de desarrollador consultada el 2027-01-01:
  https://developer.tuya.com/en/docs/iot/f?id=K9gf47qbzhnj3

Del repositorio: `docs/catalogo-ramas-producto.md`,
`docs/matriz-paridad-familias.md` y
`docs/plan-espanol-integraciones-directas.md` (Tuya en la nube con la cuenta,
sin red local).

---

## 8. SmartThings (Samsung)

Verificado contra el código en la cabeza
`91e2f4bbc2b594e810890e3edb0e2bdc2edfb699` (rama
`espanol-integraciones-directas`). Descargado en esta pasada, solo lectura y
con blob SHA comprobado local = remoto: esta matriz (blob
`949f930ab5a4870beaaaf48d34fda11642ef53c7`),
`core/Sources/HouseProviders/SmartThings.swift` (1443 líneas en esa cabeza;
blob `b5d4dde15ad1c89ffa4b423d70a12b41164cc3d6`), ambas vistas de familia
(iOS blob `6cbd0621825a09fa8fdfc4396e1e562f3d7cb1b0`, Mac blob
`dfc0be169314fddbe079d02c42da0cacdca2041b`), `Familias.swift`,
`Capacidades.swift`, `CapacidadesAmpliadas.swift`, `Modelos.swift` y
`docs/catalogo-ramas-producto.md`. Los cierres de color y persiana que la
versión anterior de esta sección daba como locales pendientes de push ya
están en esta cabeza; el cierre de esta pasada (salidas múltiples de
enchufe/regleta, fila «Encender y apagar») queda local, pendiente de que el
coordinador lo integre.
Sin cuenta ni dispositivo SmartThings reales: **nada de lo siguiente está
verificado contra una cuenta Samsung real**, solo contra el código, y sin
compilar aquí (no hay `swiftc`, `xtool` ni `swift`, comprobado con `which`;
sí `node`). Cierre local del 2027-01-01 sobre el subconjunto de la cabeza
`c7718b6` (definición de capacidad ya en ese árbol, sin subir): enchufes y
cámaras, actuales e históricos, con auditoría de falsos en sus filas;
pendiente de integrar por el coordinador, sin push. Los demás archivos
citados se leyeron de esa cabeza por `get_file_contents`. Cierres locales
posteriores (2027-01-01, sobre la cabeza `e9c83bce04c520a15b48e9af418bb4ab84778843`,
sin subir): pantalla de historial en el supercomponente de familia iOS y
Mac e instantánea de cámara desde `imageCapture` declarado; archivos
descargados de esa cabeza con blob comprobado. Sin compilar aquí ni
cuenta real: no verificado.

Hecho de partida que condiciona toda la tabla: SmartThings sí tiene API
oficial para terceros, pero no es «entrar con la cuenta y ya». La
documentación oficial de registro de una API Access App exige registrar la
aplicación para obtener credenciales OAuth 2.0, un servidor web con URL HTTPS
pública para el callback y un plan Developer o Business de pago; el secreto
de cliente no puede ir incrustado en una app distribuida. En el código eso se
traduce en identidad necesaria: la pantalla dice que SmartThings aún no se
puede conectar sin identidad de aplicación y solo en «Avanzado» acepta el
`clientId`/`clientSecret`/URI de redirección de la aplicación propia de la
persona usuaria (`ProveedoresDirectosView.swift`, caso `.smartThings`, y su
gemela de Mac; `GestorProveedores.conectarSmartThings`). El comentario de
cabecera de `SmartThings.swift` anota además que desde diciembre de 2026 las
llamadas OAuth directas exigen plan de API de pago y que la disponibilidad
por país debe reverificarse (en la investigación inicial España no aparecía
en el plan individual): eso consta en el código, no reverificado en esta
pasada contra la página de planes de Samsung. Todo lo demás es nube
`https://api.smartthings.com/v1`, sin red local ni Home Assistant.

### Cómo se obtiene el listado y qué declara la API (ORM)

- **Listado de productos del usuario.** Con sesión OAuth,
  `SmartThingsProvider.discoverDevices()` pide `GET locations` y
  `GET locations/<id>/rooms` para resolver nombres (de mejor esfuerzo: si
  fallan, quedan los identificadores) y después `GET devices?max=200`
  siguiendo la paginación `_links.next` solo si sigue en el mismo servidor
  HTTPS, para no enviar el token a otro destino. De cada dispositivo se lee
  `deviceId`, `parentDeviceId`, `label`/`name`, `locationId`, `roomId`,
  `deviceTypeName`/`manufacturerName`, salud `health.state` y, lo importante
  para el ORM, sus **componentes** (`components[].id`), cada uno con su
  **categoría** (`categories[].name`, solo se conserva la primera del primer
  componente que la traiga) y sus **capacidades declaradas**
  (`components[].capabilities[].id`). Después, un `GET
  devices/<id>/status` por dispositivo trae el estado por componente →
  capacidad → atributo → `{value, unit}`. No hay lista cerrada de modelos:
  manda lo que la cuenta devuelve, y lo desconocido entra genérico (abajo).
- **Ramas/tipos que devuelve.** La rama no es un modelo: es categoría +
  capacidades por componente. En el repositorio constan 12 ramas agrupando
  142 categorías de dispositivo y 138 capabilities contadas en la
  documentación oficial (`docs/catalogo-ramas-producto.md`): iluminación/
  interruptores/enchufes, sensores y botones, cerraduras/puertas/persianas/
  válvulas, clima, ventilación y aire, cocina, lavandería, robot aspirador,
  TV y audio, cámara/timbre/seguridad, hub/escenas e infraestructura y
  energía/otros (medidores, cargador EV, solar, batería). Un mismo aparato
  Samsung (TV, lavadora, frigorífico, aire) y uno de terceros
  (Matter/Zigbee/Z-Wave vía hub o nube a nube) entran por la misma puerta:
  componentes con capacidades.
- **Qué declara la API de cada tipo.** La unidad de especificación es la
  **capacidad**: atributos con tipo, valores/enumerados y unidades, y
  comandos con argumentos, según la referencia oficial de capacidades. El
  estado de la cuenta declara qué capacidades tiene *este* dispositivo y el
  valor y unidad actuales de cada atributo, pero **no** declara rangos,
  enumerados completos ni comandos: eso vive en la definición de cada
  capacidad, que la API expone aparte (la documentación oficial lista
  `GET /capabilities/{capabilityId}/{capabilityVersion}`; solo existe la
  versión 1). **Cierre ORM local el 2027-01-01, pendiente de push, sobre
  `256a9f8`** (las salidas numeradas de enchufe múltiple del árbol local
  anterior ya entraron en la cabeza `87ffeec`, no se duplican): el listado
  conserva la versión declarada de cada capacidad y, tras el estado, se
  pide la definición oficial de cada capacidad presente no mapeada a mano
  (más las de rango impuesto: temperatura de blanco, ventilador y
  consignas), una vez por sesión y cacheada por id/versión, de mejor
  esfuerzo y sin reintentar en cada refresco lo que ya falló, para no
  quemar cuota del plan. Con la definición, una capacidad desconocida se
  mapea con los valores de su `enum` (los del argumento del `setter` si
  son más estrechos), su rango `minimum`/`maximum` y escritura solo si la
  definición declara un `setter` de un argumento para ese atributo
  —nunca deducido del nombre y nunca en lo sensible
  (cerradura/alarma/seguridad/códigos), que exige confirmación expresa—;
  sin definición sigue genérica de solo lectura según el estado. Lo que
  no trae estado que enseñar cae a `unknown` y el supercomponente iOS/Mac
  ya lo avisa en «Capacidades extra» con el nombre que declara la
  definición; las internas (`healthCheck`, `refresh`, `configuration`,
  `ocf`, `execute`, `custom.error`) ya no contaminan ese aviso y quedan
  solo en el payload crudo. La prueba de fuego —comprar mañana algo nuevo
  y usarlo sin actualización— se cumple para leerlo, avisarlo y
  controlarlo si su definición declara el `setter`; si el control va por
  comandos enumerados sin `setter` (tipo `alarm`) o la definición no se
  puede pedir, queda en solo lectura avisada, sin inventar payload.
- **Correspondencia capacidad nativa → nombre unificado** (tal como está en
  `mapDevice`/`resolve`/`genericCommand` de `SmartThings.swift`; el código
  unificado conserva componente:capacidad:atributo como correspondencia con
  el parámetro nativo):

  | Capacidad SmartThings (atributo/comando) | Nombre unificado | Rango/enumerado |
  |---|---|---|
  | `switch` (`switch`; `on`/`off`) | `power`, con canal numerado si varios componentes declaran `switch` (regleta/enchufe múltiple; cierre local de esta pasada) | `on`/`off` por salida |
  | `switchLevel` (`level`; `setLevel`) | `brightness` | 0–100 |
  | `colorTemperature` (`colorTemperature`; `setColorTemperature`) | `colorTemperature` | Kelvin; rango de la definición oficial si se pudo pedir, 2200–6500 impuesto solo como respaldo |
  | `colorControl` (`hue`/`saturation`/`color`; `setColor`) | `color` (#RRGGBB) | tono y saturación 0–100 % |
  | `temperatureMeasurement` / `relativeHumidityMeasurement` / `battery` | `temperature` / `humidity` / `battery` | unidad del estado o °C/% por defecto |
  | `powerMeter` / `energyMeter` / `voltageMeasurement` / `currentMeasurement` | `energy` (potencia/consumo/tensión/corriente) + `energyHistory` si hay ubicación | unidad del estado o W/kWh/V/A por defecto de la capacidad |
  | `powerConsumptionReport` (`powerConsumption` objeto) | `energy` potencia W (código `…:powerConsumption`) y consumo acumulado kWh (Wh/1000, código propio `…:energy`) si no hay `powerMeter`/`energyMeter` en el componente, cada una con su `energyHistory`; `deltaEnergy` genérico Wh de solo lectura, nunca como total ni como serie | periodo `start`/`end` del informe; sin duplicar magnitud (cierre local 2027-01-02: antes ambas compartían código y el acumulado no tenía serie histórica alcanzable) |
  | histórico `history/devices` (SDK oficial) | `history()` energía y `doorEvents()` cámara | muestras/eventos tal cual, sin agregar; exige `locationId` |
  | `lock` (`lock`; `lock`/`unlock`, con confirmación) | `lock` | `locked`/`unlocked` |
  | `windowShadeLevel` (`shadeLevel`; `setShadeLevel`) y `windowShade` (estado `open`/`closed`…) | `cover` | 0–100 (0 cerrada, 100 abierta); escribible solo si declara `windowShadeLevel`, a la que va la escritura y de la que se relee la confirmación; solo `windowShade` se enseña sin escribir y sin duplicar si el componente declara ambas |
  | `fanSpeed` (`fanSpeed`; `setFanSpeed`) | `fan` | rango de la definición oficial si se pudo pedir, 0–4 impuesto solo como respaldo |
  | `videoCamera`/`videoStream`/`imageCapture` (+ `motionSensor`/`button`) | `camera` (sin ajustes) + `doorViewer` tras ella: `hasSnapshot` si declara `imageCapture`, `hasEventHistory` si declara movimiento/botón y ubicación | directo HTTPS del objeto `stream` (`OutHomeURL`/`InHomeURL`) o tras `startStream`; RTSP no se devuelve como reproducible; instantánea con `imageCapture.take` y la URL HTTPS de su atributo `image` |
  | `thermostat*` (consigna calefacción/refrigeración, modo, estado) | `thermostat` | consigna impuesta 5–35; modos solo si `supportedThermostatModes` viene en el estado |
  | `presenceSensor` (`presence`) | `presence` | `present`/`not present` |
  | `washer/dryer/dishwasher/ovenOperatingState`, `*Mode`, `custom.*Cycle`, `refrigerator` | `appliance` (programa, fase, compartimentos) | texto del estado; sin arranque/pausa mapeados |
  | `motionSensor`/`contactSensor`/`waterSensor`/`smokeDetector`/`carbonMonoxideDetector` | `genericBool` de solo lectura por atributo | `active`/`open`/`wet`/`detected`… |
  | `audioVolume` (`volume`; `setVolume`), `audioMute` (`mute`; `mute`/`unmute`) | `genericNumber`/`genericEnum` escribibles | volumen 0–100; `muted`/`unmuted` |
  | `thermostatFanMode`, `airConditionerMode`, `airConditionerFanMode` | `genericEnum` escribible | valores de `supportedThermostatFanModes`/`supportedAcModes`/`supportedAcFanModes` si vienen |
  | cualquier otra capacidad | `genericBool`/`genericNumber`/`genericEnum` desde su definición oficial (enum, rango y `setter` declarado; sensible nunca escribible), o `unknown` avisado en «Capacidades extra» si no trae estado | sin definición: solo lectura según el estado, sin rango ni comando inventados |
  | `healthCheck`/`refresh`/`configuration`/`ocf`/`execute`/`custom.error` | interna: solo payload crudo, no se pinta ni como capacidad extra | — |

| Función de la app SmartThings | Qué hace | ¿Se puede aquí? | Estado verificado contra el código | Qué falta |
|---|---|---|---|---|
| Cuenta Samsung y conexión de terceros | Entrar con la cuenta Samsung; en la oficial no se pide nada más | Identidad necesaria: API Access App registrada, plan de pago y callback HTTPS según la documentación oficial; sin identidad de House Control no hay entrada solo con la cuenta | **Parcial.** OAuth 2.0 authorization code implementado (`authorizationURL`, `completarAutorizacion`, renovación con refresh token y rotación persistida en llavero, retorno `housecontrol://smartthings` y pegado manual de código/URL con comprobación de estado), ámbitos `r:devices:*`, `x:devices:*`, `r:locations:*`, `r:scenes:*` y `x:scenes:*` (el de lectura de escenas, añadido en la pasada 1540). Pero la pantalla dice que aún no se puede conectar y solo en «Avanzado» pide `clientId`/`clientSecret`/URI propios; la URI por defecto es un esquema propio, no el HTTPS público que la documentación oficial exige para registrar la app | Identidad/plan propios o acuerdo con Samsung y callback HTTPS; mientras, decirlo como se dice y no pedir claves al usuario como vía normal. Reverificar disponibilidad del plan en España |
| Añadir un dispositivo | Alta guiada de TV, electrodoméstico, hub o dispositivo Matter/Zigbee/Z-Wave, con proximidad y red de casa | Imposible aquí sin aprovisionamiento: exige proximidad y el flujo de la oficial | **Ausente.** Ningún alta en `SmartThings.swift` ni en el puente; lo añadido en la oficial aparece al refrescar el listado | Guiar a dar de alta en la oficial; no inventar el alta |
| Listado de productos | Ver todos los dispositivos de la cuenta, de Samsung y de terceros, con estado y ubicación | Cuenta en la nube, con la identidad anterior | **Hecho en código.** `discoverDevices()` paginado con `_links`, componentes/capacidades/categoría por dispositivo y estado por dispositivo; hijos por `parentDeviceId`; familia deducida de categoría/nombre/capacidades sin lista cerrada (`Familias.swift`). Cierre local 2027-01-02 (pieza 57 de la cola 0223): un listado ilegible ya no es una cuenta vacía —antes una página sin `items` legible se trataba como vacía y borraba los dispositivos conocidos devolviendo cero, y un `deviceId` vacío creaba un fantasma accionable; ahora página sin `items` legible o entradas presentes sin ningún dispositivo legible lanzan `respuestaInvalida` sin tocar los conocidos, el id vacío o en blanco no entra y un dispositivo repetido entre páginas entra una sola vez con su lectura más reciente; un `items` vacío legible sí limpia, porque la cuenta está vacía de verdad. Prueba `testListadoIlegibleNoBorraConocidosNiCreaFantasma`, sin compilar el paquete ni cuenta real: no verificado | Probar con cuenta real grande (un `status` por dispositivo gasta cuota); categoría solo de la primera componente que la declara |
| Ubicaciones y habitaciones | Crear/editar ubicaciones y habitaciones, mover dispositivos, modos de ubicación | Cuenta en la nube para leer (`r:locations:*`); escribir exige `w:locations:*`/`x:locations:*`, no pedidos | **Parcial.** Nombres de ubicación y habitación se leen (`locations`, `locations/<id>/rooms`) y alimentan la propuesta editable de House Control, con el identificador crudo como respaldo si la lectura falla. Sin crear/editar/mover en la cuenta ni modos | Solo con ámbitos y vía constatados; la casa propia de House Control no es la ubicación Samsung y debe decirse |
| Favoritos e inicio personalizado | Dispositivos, rutinas, escenas y servicios frecuentes en la pantalla de inicio | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** Ningún favorito SmartThings leído ni escrito (buscado en proveedor y puente: nada) | No fingirlo con el orden propio sin decir que es de House Control |
| Grupos de iluminación | Agrupar bombillas/luces y controlarlas juntas | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** Ningún grupo leído ni escrito en `SmartThings.swift` | Solo con vía constatada; no enviar uno a uno fingiendo grupo |
| Encender y apagar | Luz, enchufe, TV, electrodoméstico o aire desde cualquier sitio | Cuenta en la nube, solo si declara `switch` | **Hecho en código, con cierre local el 2027-01-01 pendiente de integrar.** Capacidad `power` por componente e interruptor en el supercomponente de familia (iOS y Mac); escritura `switch.on/off` con relectura de confirmación (`perform`, `accionPendiente`). Antes, una regleta o enchufe múltiple enseñaba varios «Encendido» sin distinguir y tocar cualquiera escribía siempre en el primer componente `switch` y confirmaba contra cualquier salida. Ahora cada salida declarada es un canal numerado («Canal 1», «Canal 2»… en el supercomponente iOS y Mac, que ya pintaba canales), la escritura va al componente de ese canal, un canal no declarado se rechaza sin tocar otra salida y la confirmación se relee solo de esa salida; con una sola salida, sin canal, como siempre. Sin payload nuevo: es el mismo comando `switch.on/off` en el componente que la cuenta declara | Integrar el cierre, compilar y probar con cuenta y regleta/enchufe múltiple reales; el nombre de cada salida es su número de canal, no una etiqueta de la cuenta Pasada 0217 local: un valor de `switch` que no es «on»/«off» queda sin dato, nunca apagado fingido, y `deltaEnergy` se titula «Consumo del periodo informado» en iOS/Mac. Sin compilar ni cuenta real. Cierre local 2027-01-02 (pieza 44 de la cola 0223, pendiente de subir, compilar y cuenta real): un comando cuya respuesta no trae `results` ya no se da por éxito —antes solo lanzaba «sin confirmación de Samsung» si `results` venía presente y ningún resultado era `COMPLETED`/`ACCEPTED`, así que un 200 sin `results` confirmaba en falso encender/apagar (y cualquier acción, cámara incluida); ahora sin resultado explícito `COMPLETED`/`ACCEPTED` lanza. Prueba `testComandoSinConfirmacionNoEsExito`. Cierre local 2027-01-02 (pieza 60 de la cola 0223): un componente con id vacío o repetido en una regleta ya no cuenta como otra salida —antes desplazaba los canales y tocar el canal 2 escribía en la salida 1—; el repetido fusiona sus capacidades declaradas sin perderlas y un canal fantasma se rechaza. Prueba `testComponenteVacioODuplicadoNoDesplazaCanales` |
| Brillo | Regular intensidad de luces y dimmers | Cuenta en la nube, solo si declara `switchLevel` | **Hecho en código.** `brightness` 0–100 y deslizador en la hoja de luz; escritura `switchLevel.setLevel` acotada a 0–100 | Probar con luz real; transición gradual de la oficial: no está |
| Temperatura de blanco | Blanco cálido a frío según la lámpara | Cuenta en la nube, solo si declara `colorTemperature` | **Parcial.** Deslizador y escritura `setColorTemperature` en Kelvin, y el rango sale de la definición oficial de la capacidad si se pudo pedir (cierre ORM local pendiente de push), con 2200–6500 impuesto solo como respaldo; la definición es genérica de la capacidad, no el rango exacto de cada luz | Probar con luz real si el rango genérico ofrece valores que la luz rechaza; rango por dispositivo solo con vía constatada |
| Color | Elegir color en luces RGB | Cuenta en la nube, solo si declara `colorControl` | **Hecho en código, con cierre local el 2027-01-01 pendiente de push.** Antes el selector del supercomponente enviaba #RRGGBB y el proveedor solo aceptaba «tono,saturación», así que aplicar color fallaba siempre, y el color actual llegaba como «tono,saturación» y el selector no arrancaba en él. Ahora el proveedor convierte #RRGGBB a tono/saturación 0–100 para `colorControl.setColor` (sin inventar payload: es el comando ya existente) y enseña el color actual en #RRGGBB, del atributo `color` si viene en hex o convertido desde tono/saturación | Subir el cierre, compilar y probarlo con una luz RGB real; un color oscuro o gris elegido manda solo tono/saturación: el brillo sigue siendo `switchLevel`, como en Samsung |
| Energía en tiempo real | Potencia, consumo acumulado, tensión y corriente de enchufes y electrodomésticos con medición | Cuenta en la nube, solo si el estado los trae | **Hecho en código, con cierre local el 2027-01-01 pendiente de integrar.** `powerMeter`/`energyMeter`/`voltageMeasurement`/`currentMeasurement` a filas de energía del supercomponente con la unidad del estado (W/kWh/V/A solo como defecto de la capacidad si el estado no trae unidad); lo no declarado no se enseña. Auditoría de falsos de esta pasada: `powerConsumptionReport` caía a `unknown` por ser objeto y la medición de electrodomésticos/TV sin `powerMeter` no se enseñaba; ahora su `power` (W) y su `energy` acumulada (Wh, pasada a kWh) salen como energía actual si el componente no declara ya esas magnitudes, y `deltaEnergy` va genérico en Wh de solo lectura sin presentarlo como consumo total. Histórico: `history()` lee `GET history/devices` (consta en el SDK oficial `SmartThingsCommunity/smartthings-core-sdk`, `src/endpoint/history.ts`: `locationId` obligatorio, `deviceId`, `limit`, `oldestFirst`, paginación `pagingAfterEpoch`/`pagingAfterHash`; no consta en la referencia pública) solo para la magnitud declarada pedida por código, filtrando dispositivo/componente/capacidad/atributo y rango, con tope de 5 páginas de 200 por cuota y sin agregar a la resolución pedida; se emite un `energyHistory` por magnitud declarada sin resoluciones ni rango máximo inventados. **Pantalla cableada en local (2027-01-01, pendiente de integrar):** el corte estaba en `PerfilDispositivo`, que nunca rellenaba `energiaPorCodigo` y dejaba `historialEnergia` siempre vacío, y en el estado compartido de ambas vistas (`cargandoHistorial`/`problemaHistorial` con tipos distintos para energía e historial genérico y `sinDatoHistorial` sin declarar: la cabeza `e9c83bc` no compilaba en esas secciones). Corregido eso, la sección «Historial de energía» del supercomponente iOS y Mac pide la serie por periodo (24 horas/7/30 días) a `gestor.historico` por código de magnitud, enseña número de muestras, mínimo–máximo con unidad, fechas primera/última y las últimas muestras con su fecha real; sin serie o sin muestras en el periodo dice «sin dato», sin serie inventada ni agregación, y la magnitud ya ofrecida por periodo no se repite en el «Historial» genérico | Integrar, compilar y probar con enchufe/electrodoméstico reales: unidades por modelo, que el ámbito OAuth concedido permita `history/devices` con el plan contratado y que `oldestFirst`/paginación respondan así; la pantalla ya está cableada en local; darlo por visible solo tras compilar y verlo con datos reales. Cierre local 2027-01-02 (pieza 19 de la cola 0223): tensión y corriente (`voltageMeasurement`/`currentMeasurement`) ya tienen serie histórica propia en `history()` y `energyHistory` por magnitud en el perfil, con unidad V/A del evento o de la capacidad (antes el actual se enseñaba pero su código devolvía `nil` y no se ofrecían por periodo, pese a que la tabla de mapeo ya les atribuía `energyHistory`); prueba `testHistorialTensionYCorriente`, sin compilar el paquete ni cuenta/enchufe reales: no verificado |
| SmartThings Energy | Historial y coste por periodos, modo ahorro con IA y programación en horas valle | Servicio de la oficial; el histórico de eventos del SDK no es Energy | **Ausente como servicio.** Sin tarifa, coste, ahorro ni programación en horas valle. El histórico de la fila anterior son eventos de potencia/consumo del dispositivo, no los periodos/costes de SmartThings Energy, y no se presenta como tal | No presentar el histórico de eventos como Energy; solo con vía constatada del servicio |
| Sensores de clima y batería | Temperatura, humedad y nivel de batería | Cuenta en la nube, solo si el estado los trae | **Hecho en código.** `temperatureMeasurement`/`relativeHumidityMeasurement`/`battery` en el supercomponente, con unidad del estado | Probar con sensor real; historial/gráficas de la oficial: no están |
| Sensores de seguridad y presencia | Contacto, movimiento, humo, CO, agua y presencia | Cuenta en la nube, solo si el estado los trae | **Hecho en código en local (2027-01-02, sobre `f316dd1`, pendiente de integrar, compilar y cuenta real).** Presencia tipada («hay alguien/sin nadie») y, desde esta pasada, solo el atributo principal de cada capacidad oficial (`motion`/`contact`/`water`/`smoke`/`carbonMonoxide`) con sus dos valores de estado como sí/no; cualquier otro texto («tested» en humo/CO, un valor nuevo) queda sin dato, nunca «no» fingido, y los atributos secundarios ya no entran como booleanos crudos. Título y valor legibles en español en el supercomponente iOS y Mac («Movimiento: detectado/sin movimiento», «Puerta / ventana: abierta/cerrada», «Agua», «Humo», «Monóxido de carbono») sin cambiar el código; el movimiento actual de una cámara se lee así, no como detección activada. La presencia igual de estricta desde la pieza 40: solo `present`/`not present`; otro texto queda sin dato, nunca «sin nadie». Sin avisos (fila de notificaciones) | Compilar y probar con sensores y cámara reales; sin cuenta real no está verificado |
| Cerradura | Bloquear y desbloquear desde cualquier sitio | Cuenta en la nube, solo si declara `lock` | **Hecho en código.** Capacidad `lock` escribible con confirmación sensible en el supercomponente y segunda confirmación en el proveedor (`accionSensibleSinConfirmar` si no viene confirmada); escritura `lock.lock/unlock` y relectura; el estado solo dice algo con `locked`/`unlocked` (pieza 40): un texto desconocido queda sin dato, nunca «desbloqueada» | Probar con cerradura real; el interruptor genérico «Cerrada» es la forma actual de enseñarlo |
| Códigos y usuarios de cerradura | Códigos de acceso, usuarios y registro de aperturas | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** `lockCodes` y afines no se mapean: entrarían como genérico de solo lectura o `unknown` | Nunca sin vía y confirmación expresa; mientras, en la oficial |
| Persiana y cortina | Abrir, cerrar, parar, posición y posición marcada | Cuenta en la nube, solo si declara persiana | **Parcial, con cierre local el 2027-01-01 pendiente de push.** Antes la escritura iba siempre a `windowShade.setShadeLevel`, comando que no vive ahí (`windowShade` solo declara abrir/cerrar/pausar y su estado en texto; `setShadeLevel` y el atributo `shadeLevel` 0–100 son de `windowShadeLevel`, según la referencia oficial), así que el deslizador fallaba también en las que solo declaran el nivel, la confirmación se releía de la capacidad equivocada y declarar ambas duplicaba la persiana. Ahora la posición se escribe y se confirma en `windowShadeLevel` solo si el dispositivo la declara, sin duplicar; solo `windowShade` se enseña sin escribir, con posición únicamente en los extremos que su estado afirma (abierta/cerrada). Abrir/cerrar se ofrece en el supercomponente iOS/Mac como posición a los extremos del rango declarado solo si la persiana es escribible, con estado en palabras (cerrada/abierta al %/sin dato); parar (`windowShade.pause`) y la posición marcada (`windowShadePreset`) siguen sin ofrecerse En su objeto 3D la persiana ya recibe actual y `activo` desde la posición declarada (cierre local 2027-01-02 tipo TV, sin cuenta real). | Ofrecer parar y posición marcada solo si los declara; probar con motor real y sentido del porcentaje |
| Termostato y aire acondicionado | Consigna, modo, ventilador y temperatura actual | Cuenta en la nube, solo si declara termostato/aire | **Parcial.** Consigna con rango de la definición oficial de la consigna si se pudo pedir (cierre ORM local pendiente de push) y 5–35 impuesto solo como respaldo, escritura a calefacción si existe esa capacidad y si no a refrigeración, modos solo si `supportedThermostatModes` viene en el estado y con el valor crudo en el selector; modo de aire y de ventilador agrupados en la sección Clima del supercomponente (cierre local 2027-01-01 tipo TV, sin cuenta real) con nombres legibles sin cambiar el valor enviado y valores de `supported*` si vienen; el modo del termostato también se enseña legible En su objeto 3D el clima ya recibe actual y `activo` encendido desde lo declarado (cierre local 2027-01-02 tipo TV, sin cuenta real). | Rango y modos desde la definición de la capacidad y consigna de aire sin preferir calefacción a ciegas; probar con termostato y aire reales |
| Ventilador | Encender, apagar y velocidad | Cuenta en la nube, solo si declara `fanSpeed` | **Parcial.** Velocidad con rango de la definición oficial si se pudo pedir (cierre ORM local pendiente de push), 0–4 impuesto solo como respaldo, y encendido por `switch` | Probar con ventilador real si su máximo difiere del genérico de la definición |
| Electrodomésticos (lavadora, secadora, lavavajillas, horno) | Programa, fase, tiempo restante, arrancar, pausar y reanudar | Cuenta en la nube, solo lo declarado | **Parcial, con cierre local 2027-01-01 (tipo TV) pendiente de integrar y sin cuenta real: no verificado.** Programa, fase (`*JobState`), estado, tiempo restante desde `completionTime`, puerta, compartimentos y consumo se enseñan en el supercomponente y resumen en la fila. Pausar solo en marcha y reanudar solo en pausa (con confirmación), con `setMachineState` de la capacidad de estado declarada; antes ambos botones salían siempre y la acción no estaba mapeada. Cambiar programa y arrancar desde parado: ausentes En su objeto 3D el electrodoméstico ya recibe actual y `activo` en marcha sin pausa desde lo declarado (cierre local 2027-01-02 tipo TV, sin cuenta real). | Programa/arranque solo con capacidades y confirmación constatadas; probar con electrodoméstico real |
| Frigorífico y compartimentos | Temperatura actual y consigna de frigorífico/congelador | Cuenta en la nube, solo si declara compartimentos | **Parcial.** La temperatura actual por componente se enseña; la consigna declarada se enseña en el supercomponente en solo lectura (cierre local 2027-01-01 tipo TV) porque `setCompartmentTemperature` no está mapeado en el proveedor y no consta rango | Escribir la consigna solo con comando y rango constatados; probar con frigorífico real |
| TV y altavoz: volumen y silencio | Volumen y silencio de TV, barra de sonido y altavoces | Cuenta en la nube, solo si declara `audioVolume`/`audioMute` | **Hecho en código, cierre local 2027-01-01 (tipo TV) pendiente de integrar y sin cuenta real: no verificado.** `audioVolume`/`audioMute` entran en un solo reproductor tipado (`MediaPlayerState`) con la sección Televisión/Altavoz del supercomponente iOS/Mac y resumen en la fila (fuente, canal, reproducción, volumen/silencio); silencio legible sí/no sin cambiar el comando `mute`/`unmute`, volumen 0–100 con `setVolume` y confirmación por relectura. En otras marcas los papeles genéricos conocidos (volumen, silencio «muted», fuente, canal, reproducción) se agrupan igual en el perfil solo en familia televisión/altavoz En su objeto 3D televisión/altavoz ya reciben actual y `activo` reproduciendo/encendido desde lo declarado (cierre local 2027-01-02 tipo TV, sin cuenta real). | Integrar, compilar y probar con TV/altavoz reales |
| TV: fuente, reproducción y entradas | Cambiar fuente/entrada, reproducir/pausar y mando | Cuenta en la nube, solo si declara `mediaInputSource`/`mediaPlayback`/`tvChannel`/`mediaTrackControl` | **Hecho en código, cierre local 2027-01-01 (tipo TV) pendiente de integrar y sin cuenta real: no verificado.** Fuente solo entre `supportedInputSources` declaradas (variante `samsungvd.mediaInputSource` con `supportedInputSourcesMap` solo si la estándar no declara), escritura `setInputSource`; reproducción con estado declarado y botones play/pause/stop/avance/retroceso (`mediaPlayback`), pista anterior/siguiente (`mediaTrackControl`) y canal actual con subir/bajar (`tvChannel.channelUp/channelDown`), todo en la sección Televisión y con relectura de fuente/volumen/silencio/reproducción. Sin mando completo ni teclear canal: `keypadInput` y teclas no declaradas no se ofrecen | Integrar, compilar y probar con TV real qué capacidades declara su cuenta y si acepta los comandos; mando solo con vía constatada |
| Cámara en directo | Ver la cámara o el timbre en vivo | Cuenta en la nube solo si entrega una URL HTTPS reproducible | **Parcial, con cierre local el 2027-01-01 pendiente de integrar.** Auditoría de falsos: la definición de `videoStream` declara `stream` como objeto y el código solo miraba un valor de texto HTTPS, así que el directo de una cámara real no salía; ahora se leen `OutHomeURL`/`InHomeURL` de ese objeto (prefiere `.m3u8`) y, si el estado no trae URL, se manda una vez el comando declarado `startStream` y se relee el estado una vez. Un RTSP no se devuelve como si AVPlayer lo reprodujera; si solo hay RTSP o nada, error claro sin fingir vídeo. Sin `stopStream` al cerrar: ninguna pantalla avisa del cierre. Cierre 2027-01-02: `startStream` exige confirmación explícita `COMPLETED`/`ACCEPTED` como el resto de comandos; una respuesta sin `results`, vacía o ilegible ya no se da por buena ni devuelve la URL anterior como directo recién abierto (prueba `testCamaraSinConfirmacionNoEsExito`) | Integrar, compilar y probar con cámara/timbre reales qué entrega el estado tras `startStream` (HLS HTTPS o solo RTSP) y si el plan/ámbito permite el comando |
| Cámara: grabaciones, eventos y ajustes | Historial grabado, eventos, privacidad, visión nocturna y detección | Eventos de movimiento/botón por el histórico del SDK oficial; grabaciones y ajustes no constan | **Parcial, con cierre local el 2027-01-01 pendiente de integrar.** Si la cámara declara `motionSensor` o `button` y se conoce la ubicación, se emite `doorViewer(hasEventHistory: true)` tras `.camera` (una cámara normal sigue siendo cámara, no mirilla) y la sección «Instantánea y eventos» ya existente en iOS/Mac lista los últimos 30 días desde `doorEvents()`: movimiento activo como «Movimiento detectado» y botón pulsado como «Botón pulsado» (cierre local de pantalla 2027-01-01), sin presentarlo como llamada de timbre si la cuenta no lo declara así; sin eventos en 30 días la sección dice «Sin dato». Fecha solo del `epoch` del evento; evento de otro dispositivo o sin fecha legible se descarta. Instantánea con cierre local el 2027-01-01 pendiente de integrar: si un componente declara `imageCapture` se emite `hasSnapshot: true` (también en cámara normal sin movimiento/botón ni ubicación, tras `.camera` para seguir siendo cámara) y `snapshotImage()` manda una vez su comando declarado `take`, relee el estado una vez y descarga la URL HTTPS del atributo `image` (texto u objeto con `value`) sin enviar el token de la cuenta a ese destino, aceptando solo JPEG/PNG por cabecera y hasta 10 MB; sin `imageCapture` declarado devuelve nil y no se inventa desde el directo. La imagen puede ser la última guardada si la cámara aún no publicó la nueva y la interfaz ya lo dice con la hora de carga. Cierre 2027-01-02: el `take` exige confirmación explícita `COMPLETED`/`ACCEPTED`; sin `results` legible ya no se descarga la foto anterior como si la captura hubiera respondido (prueba `testCamaraSinConfirmacionNoEsExito`). Sin grabación por evento (`hasActiveEvents` a falso, `hasRecording` a falso) y la capacidad de cámara sigue sin ajustes: privacidad/nocturna/detección se rechazan con «ajustes de cámara no expuestos por la cuenta»; el estado actual de movimiento se enseña legible de solo lectura («Movimiento: detectado/sin movimiento», cierre local 2027-01-02), no como «detección activada», y un valor no oficial queda sin dato | Integrar, compilar y probar con cámara/timbre reales que el histórico trae esos eventos con el ámbito/plan contratados; que la instantánea responde así en una cámara que declare `imageCapture` (forma del atributo `image`, si `take` publica la captura nueva o la anterior y si la URL exige algo más); grabaciones y ajustes solo con vía constatada por modelo |
| Escenas: ejecutar | Ejecutar una escena de la ubicación con un toque | Cuenta en la nube (`r:scenes:*` para leerlas y `x:scenes:*` para ejecutarlas) | **Hecho en código en la pasada 1540, pendiente de integrar, compilar y cuenta real.** La configuración pide ya `r:scenes:*` junto a `x:scenes:*`; `listarEscenas()` resuelve el nombre de casa desde el listado de ubicaciones (sin declaración no se enseña el identificador como casa y sin nombre la escena se dice «sin nombre», no se inventa), el gestor las expone en el modelo común (`EscenaDeMarca`, ordenadas por casa y nombre; en Tuya/Tapo el mismo interfaz dice claro que no constan, sin lista vacía engañosa) y la pantalla de la marca en iOS y Mac las lista con su casa y botón Ejecutar, que refresca la marca tras ejecutar. Crear/editar sigue en la oficial | Compilar y probar con cuenta y plan reales que el ámbito concedido lista y ejecuta; una sesión autorizada antes de pedir `r:scenes:*` puede necesitar reautorizar |
| Escenas: crear, editar y borrar | Crear una escena con dispositivos y estados, editarla y borrarla | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** Ninguna escritura de escenas en `SmartThings.swift` | Solo con vía constatada; ejecutar lo creado en la oficial es la fila anterior |
| Rutinas y reglas | Automatizaciones por hora, clima, ubicación o estado, con acciones y avisos | Cuenta en la nube en la oficial; la API de reglas existe pero exige ámbitos `r:rules:*`/`w:rules:*` no pedidos | **Ausente.** Ninguna regla leída, creada ni activada; las automatizaciones propias de House Control no son las de la cuenta | Es de lo central de la oficial: ámbitos y vía constatados antes de tocar la interfaz |
| Servicios Life y SmartApps | Energy, Cooking, Find, Monitor, cuidado de ropa/familia/mascotas y SmartApps preconfiguradas | Servicios de la oficial; no consta vía en el código | **Ausente.** Ningún servicio ni SmartApp leído ni ofrecido | No prometerlos: se usan en la oficial |
| Miembros y compartir | Invitar a otras cuentas a la ubicación y gestionar miembros | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** Ningún símbolo de miembros en proveedor ni puente | No prometerlo sin vía constatada; compartir la casa propia de House Control es otra cosa y debe decirse |
| Historial de actividad | Actividad y eventos recientes de dispositivos y rutinas | Histórico de dispositivos por el SDK oficial; rutinas no constan | **Parcial, con cierre local el 2027-01-01 pendiente de integrar.** Se lee `GET history/devices` solo para energía de enchufe (`history()`, con pantalla por periodo en el supercomponente iOS/Mac en el cierre local 2027-01-01) y eventos de cámara (`doorEvents()`, con pantalla); no hay historial general de actividad ni de rutinas en la interfaz, y el endpoint no consta en la referencia pública de la API, solo en el SDK oficial | Historial general solo si se decide enseñarlo desde ese endpoint con su cuota; probar ámbito/plan con cuenta real |
| Notificaciones | Avisos de dispositivos y rutinas en el teléfono y su ajuste | Cuenta en la nube en la oficial; para terceros exige webhook/eventos con servidor, según la documentación oficial | **Ausente.** Ningún registro de avisos ni flujo de eventos; House Control solo se entera al sondear | No prometer avisos SmartThings sin vía constatada y sin servidor propio |
| Estado en tiempo real | Ver cambios al instante y estado de conexión | Cuenta en la nube al sondear; eventos en tiempo real con plan y webhook/SSE según la documentación oficial | **Parcial.** Estado en línea de `health.state`, estado completo al refrescar y sondeo fijo de la marca cada 300 s (`FabricaProveedores.intervaloSondeo`); el cliente sabe degradar el sondeo según cuota y tiene bandera SSE, pero nadie la activa ni se usa el intervalo recomendado. Un cambio en la oficial tarda en verse. Cierre local 2027-01-02 (pieza 47 de la cola 0223): un refresco con estado sin `components` legible ya no conserva el estado anterior como actual (lanza `respuestaInvalida` sin tocarlo) y una salud distinta de ONLINE/OFFLINE es «sin dato», no «sin conexión»; prueba `testRefrescoIlegibleYSaludDesconocida`, sin compilar el paquete ni cuenta real: no verificado | Usar el intervalo según cuota o decir la antigüedad; eventos solo con vía constatada |
| Renombrar, editar y eliminar dispositivo | Cambiar nombre/habitación y desvincular el dispositivo | Cuenta en la nube; la documentación oficial sitúa renombrar/borrar en `w:devices:*`, no pedido | **Ausente.** El nombre solo se lee; ninguna escritura de nombre ni baja | Renombrar solo con ámbito y vía constatados; eliminar, en la oficial |
| Hub y firmware | Estado del hub, versión y actualización de dispositivos | En la oficial; no consta vía en el código | **Ausente.** El hub, si la cuenta lo lista, entra como dispositivo genérico por sus capacidades; ni versión leída ni actualización (buscado firmware: nada) | Como mucho enseñar lo que la cuenta ya declare; actualizar, en la oficial |
| Modos y seguridad de la ubicación | Modo Casa/Ausente/Noche y armado de seguridad | Cuenta en la nube; exige `x:locations:*` y ámbito de seguridad, no pedidos | **Ausente.** Ningún modo ni estado de armado leído ni cambiado | Solo con ámbitos constatados y confirmación sensible |
| Voz y plataformas de terceros | Bixby, Alexa y Google Assistant desde la oficial | Cuentas/plataformas de terceros; no consta aquí | **Fuera de alcance** (nada de asistentes de voz, Andres 2027-01-01). Ninguna configuración de voz en el cliente | No prometerlo: se configura en la oficial |
| Robot aspirador Samsung | Limpiar, pausar, volver a la base y modos de limpieza | Cuenta en la nube, solo códigos declarados | **Parcial.** No hay mapeo a la capacidad de aspirador del supercomponente: el robot entra por `switch` y genéricos de solo lectura según el estado, sin empezar/pausar/base constatados | Mapear solo capacidades de robot declaradas con comandos constatados; probar con robot real |
| Capacidades nuevas o desconocidas | Un producto nuevo funciona en la oficial sin actualizarla, por sus capacidades declaradas | Cuenta en la nube; la API declara la definición de cada capacidad aparte del estado | **Parcial, con cierre ORM local el 2027-01-01 pendiente de push.** Se pide `GET capabilities/{id}/{version}` de cada capacidad presente no mapeada a mano (versión del listado, caché por sesión, mejor esfuerzo sin quemar cuota) y lo desconocido se mapea desde ella: valores del `enum` —los del argumento del `setter` si son más estrechos—, rango declarado y escritura solo con `setter` de un argumento declarado, nunca en lo sensible; sin definición, genérico de solo lectura. Lo sin estado se avisa en «Capacidades extra» (iOS y Mac) con el nombre de la definición y las internas ya no contaminan el aviso. Rangos de blanco/ventilador/consigna desde la definición con respaldo impuesto | Subir el cierre, compilar y probarlo con un dispositivo de capacidad no mapeada y cuenta real; comandos enumerados sin `setter` y definiciones no pedibles quedan en solo lectura avisada. Identidad/plan siguen bloqueando la prueba |
| Cuota del plan de API | Consumo mensual de llamadas del plan y su límite | Cuenta en la nube con plan de pago | **Cliente sin interfaz.** El cliente cuenta llamadas por mes, corta al llegar al límite configurado (100.000 por defecto) y recomienda intervalo de sondeo según consumo, pero ninguna pantalla enseña la cuota y el sondeo real es fijo cada 300 s sin usar esa recomendación | Enseñar consumo/límite en ajustes y sondear según cuota; el límite real es el del plan contratado, no el valor por defecto |

### Conteo SmartThings (40 funciones)

- **Hecho en código (8):** listado de productos, encender/apagar, brillo,
  color, energía en tiempo real,
  sensores de clima/batería, cerradura con confirmación y escenas
  ejecutables con su pantalla (pasada 1540, sin verificar). Todo por la nube,
  con identidad necesaria y sin verificar con cuenta real.
- **Parcial (16):** cuenta/conexión (identidad y plan necesarios),
  ubicaciones/habitaciones (solo lectura), temperatura de blanco (rango
  impuesto), sensores de seguridad/presencia (títulos crudos), persiana
  (posición ya en la capacidad declarada; sin abrir/cerrar/parar ni posición
  marcada), termostato/aire (rango impuesto y modos
  crudos), ventilador (rango impuesto), electrodomésticos (botones de
  pausa que fallan), frigorífico/compartimentos (consigna sin pantalla),
  TV/altavoz volumen y silencio (silencio crudo), cámara en directo
  (objeto `stream`/`startStream`, solo HTTPS reproducible), instantánea
  y eventos de cámara e historial de actividad (instantánea solo si
  declara `imageCapture`; histórico del SDK oficial, sin grabaciones ni
  rutinas), estado en tiempo real (sondeo fijo sin eventos),
  robot aspirador (sin mapeo de aspirador) y capacidades nuevas o
  desconocidas (definición oficial pedida y aviso de extra en el cierre
  local pendiente de push; sin verificar con cuenta real).
- **Cliente sin interfaz (1):** cuota del
  plan (contada en el cliente, sin pantalla ni sondeo según cuota). El
  histórico de energía ya tiene pantalla en local, dentro de su fila.
- **Ausente (14):** añadir dispositivo, favoritos, grupos de iluminación,
  SmartThings Energy, códigos de cerradura, TV fuente/reproducción,
  crear/editar/borrar escenas, rutinas,
  servicios Life/SmartApps, miembros,
  notificaciones,
  renombrar/eliminar, hub/firmware, modos/seguridad de ubicación y 1 fuera de alcance (voz/terceros).
  8 + 16 + 1 + 14 + 1 fuera de alcance = 40 filas contadas mecánicamente.

### Siguiente paso de mayor valor en SmartThings

Integrar los cierres locales (histórico de energía y eventos de cámara desde
`history/devices` con su pantalla en el supercomponente iOS/Mac,
instantánea de cámara desde `imageCapture` declarado,
`powerConsumptionReport` actual y directo desde el objeto
`stream`/`startStream`), compilar en Xcode y probarlo con la cuenta de
Andres, un enchufe con medición y una cámara/timbre reales que declaren
`imageCapture`, comprobando de paso si su cuenta puede conectar hoy
(identidad y plan) o sigue bloqueada como dice la pantalla y si el ámbito
concedido permite el histórico. Sin cuenta/plan no está verificado.
Las escenas ya tienen ámbito de lectura y pantalla propia en la
pasada 1540, pendientes de integrar, compilar y probar con cuenta
real (una sesión anterior puede necesitar reautorizar). De fondo quedan la
identidad/plan con callback HTTPS y rutinas/notificaciones, sin vía
constatada en el código. Siguiente marca de la matriz: **Ariston NET**.

### Fuentes SmartThings

Fichas, ayuda y documentación oficiales (URLs literales de la búsqueda y de
las páginas abiertas, 2027-01-01):

- Ficha oficial SmartThings en App Store en español (control desde donde
  estés, escenas, rutinas por hora/clima/estado, acceso compartido,
  notificaciones, Google Assistant, SmartThings Energy y Cooking, TV y
  electrodomésticos Samsung y marcas de terceros):
  https://apps.apple.com/es/app/smartthings/id1222822904
- Ayuda oficial Samsung en español sobre la app (dispositivos, salas,
  rutinas, favoritos, grupos de iluminación, Vida con Find/Monitor,
  SmartApps, miembros, historial, notificaciones y asistente de voz; cuenta
  Samsung necesaria):
  https://www.samsung.com/co/support/apps-services/set-up-the-smartthings-app-on-your-galaxy-phone/
  y https://www.samsung.com/cl/support/apps-services/set-up-the-smartthings-app-on-your-phone/
- Documentación oficial de desarrolladores, arquitectura de la plataforma
  (ubicaciones con habitaciones/dispositivos/automatizaciones/escenas,
  miembros, modos, tipos de dispositivo hub/nube/directo/móvil, reglas y
  escenas, API Access Apps OAuth 2.0 y referencia de capacidades):
  https://developer.smartthings.com/docs/
- Documentación oficial de registro de API Access App (registro para
  credenciales OAuth 2.0, servidor web HTTPS público, plan Developer o
  Business de pago, ámbitos `r`/`w`/`x` por recurso incluidos
  `r:scenes:*`, `r:rules:*`/`w:rules:*`, `w:devices:*` para renombrar/borrar
  y ámbito de seguridad de ubicación):
  https://developer.smartthings.com/docs/service-integrations/app-setup
- Referencia oficial de capacidades de producción (la lista de capacidades
  estándar mantenidas por SmartThings; la página carga su contenido con
  JavaScript y en esta pasada solo se comprobó su existencia y título, no el
  detalle de cada capacidad):
  https://developer.smartthings.com/docs/devices/capabilities/capabilities-reference
- Documentación oficial de capacidades, comprobada el 2027-01-01 para el
  cierre ORM (definición = atributos + comandos; solo versión 1; esquema
  del valor con tipo, `enum` y `minimum`/`maximum`; argumentos de comando
  con sus propias restricciones, más estrechas que las del atributo):
  https://developer.smartthings.com/docs/devices/capabilities/
  y capacidades personalizadas (`setter` que modifica el atributo y
  comandos enumerados como alternativa):
  https://developer.smartthings.com/docs/devices/capabilities/custom-capabilities
- Referencia oficial Home API, comprobada el 2027-01-01 para la persiana
  (`windowShade`: comandos abrir/cerrar/pausar y estado en texto;
  `windowShadeLevel`: `setShadeLevel` y `shadeLevel` entero 0–100, 0 cerrada
  y 100 abierta; `windowShadePreset`: posición marcada):
  https://developer.smartthings.com/docs/home-api/home-api-reference

- SDK oficial de SmartThings (histórico de dispositivos
  `history/devices`: `locationId` obligatorio, `deviceId`, `limit`,
  `oldestFirst`, paginación por epoch/hash y forma del evento; no consta
  en la referencia pública de la API):
  https://github.com/SmartThingsCommunity/smartthings-core-sdk
- Definición oficial de la capacidad `imageCapture` v1 (estado «live»:
  atributo `image` con la URL de la captura, `captureTime` y comando
  `take` con `correlationId`/`reason` opcionales), tal como la devuelve
  `GET capabilities/imageCapture/1` de la API oficial y consta citada en
  la comunidad oficial de SmartThings:
  https://community.smartthings.com/t/image-capture-in-new-app/196242
- Apoyo, no contrato oficial: objeto `stream` de `videoStream`
  (`InHomeURL`/`OutHomeURL`, `startStream`/`stopStream`) y unidades del
  informe `powerConsumptionReport` (`power` en W, energías en Wh):
  https://community.smartthings.com/t/capabilities-reference-videostream-no-video-codec-and-audio-codec-information/232325
  y https://community.smartthings.com/t/how-to-properly-read-power-consumption/210602

Del repositorio: `docs/catalogo-ramas-producto.md` (12 ramas, 142 categorías
y 138 capabilities contadas), `docs/matriz-paridad-familias.md` y
`docs/plan-espanol-integraciones-directas.md` (SmartThings en la nube con la
cuenta, sin red local).

---

## 9. Ariston NET

Verificado contra el código en la cabeza
`256a9f87fc3bbbc36cb33fc40037b82367194040` (rama
`espanol-integraciones-directas`). Descargados en esta pasada, solo lectura
con `get_file_contents` en esa cabeza y blob SHA comprobado local = remoto
antes de editar: esta matriz (blob
`3e2fed171eeb6460dc5be0457fafe67db85224f3`),
`core/Sources/HouseProviders/AristonNet.swift` (1111 líneas; blob
`5c3f81bd27bfd546d6aaa16cf209fb6220c1ec90`, el mismo que en `5227e35`),
ambas vistas de familia (iOS blob
`6cbd0621825a09fa8fdfc4396e1e562f3d7cb1b0`, Mac blob
`dfc0be169314fddbe079d02c42da0cacdca2041b`, ya con el stepper de consigna
sin rango declarado integrado), `Familias.swift`, `Capacidades.swift`,
`CapacidadesAmpliadas.swift`, `MapeadorFunciones.swift`, `Modelos.swift` y
`Proveedor.swift`. Corrección de esta pasada: el índice decía
impulsión/reducida/exterior ya integradas, pero en el código de `256a9f8`
`ChFlowTemp` y `ZoneEconomyTemp` se seguían descartando, los títulos
seguían crudos y los duplicados de «Más controles» seguían; eso se cierra
ahora en local (abajo), reutilizando el trabajo recuperable de la tanda
anterior contra esta cabeza y añadiendo las reducidas BSB/VELIS ya leídas
y la confirmación de Boost, pendiente de integración. Pasada de
actuales e historial (2027-01-01, sobre esa misma base local, cabeza
remota `c7718b6` según la tarea): cada temperatura actual dice qué es
(el proveedor declara el título en `raw` porque el perfil unificado no
conserva el código: acumulador de agua caliente, agua caliente BSB,
agua del termo, ambiente de la zona y exterior), la cabecera dice
cuándo se leyeron los datos de la nube (`leidaEl`, hora de lectura, no
de medición, que la nube no declara), las reducidas se titulan
«Consigna reducida» para no pasar por temperatura actual, la planta
desconocida ya no repite gw/nombre/familia/conexión como datos sueltos,
«en línea» ya no se afirma solo porque `isOffline48H` sea falso, y un
termo sin estado leído ya no inventa su termostato. El consumo queda
constatado como expuesto por la nube pero no implementado (fila
propia): sin payload verificado en esta pasada no se inventa. Pasada de
encendido GALEVO (2027-01-01, sobre la cabeza `e9c83bce04c520a15b48e9af418bb4ab84778843`,
archivos descargados de esa cabeza con blob SHA comprobado local =
remoto antes de editar: `AristonNet.swift`, `Familias.swift`, ambas
vistas de familia y esta matriz): la planta GALEVO emite encendido
sobre la escritura `PlantMode` ya constatada, sin payload nuevo y
solo con modo actual conocido y opciones declaradas que admitan
«apagado» y algún modo de encendido conocido; apagar guarda el modo
que había y encender en la misma sesión vuelve a él (verano,
vacaciones… no se pisan forzando invierno), encender una planta ya
apagada va a invierno si las opciones lo admiten y, si no, se dice
y se elige el modo en su selector; pedir el estado que ya tiene no
gasta petición contra el bloqueo 429, la caché registra el valor
aceptado por la nube y el interruptor y el selector de modo
confirman en iOS y Mac con la explicación de a qué modo vuelve.
Toda planta Ariston es familia clima por proveedor (antes una GALEVO
sin ACS caería a «interruptor» por su encendido y una llamada
«Caldera» a la especificación 4HEAT). La consigna de zona se
escribe en el item que se enseña (`ZoneComfortTemp` con valor o, si
no, `ZoneDesiredTemp` con valor), con el mismo criterio en lectura
y escritura. Programación y consumo no se tocan: siguen sin
payload constatado en esta pasada. Sin cuenta ni equipo
Ariston reales: **nada de lo siguiente está verificado contra una cuenta
Ariston NET real**, solo contra el código, y sin compilar aquí (no hay
`swiftc`, `xtool` ni `swift`, comprobado con `which`; sí `node` y `ffmpeg`).

Tanda local de datos (2027-01-01, sobre la base de integración local,
sin push): lo ya leído y descartado deja de perderse. `DhwMode` y
`Holiday` (GALEVO, pedidos en cada lectura) entran como capacidad
extra en solo lectura con el código tal cual y título que dice que
va sin interpretar (su enumerado no consta sin cuenta real: no se
traducen a modo ni a sí/no inventados), y los campos del estado
BSB/VELIS y de zona BSB que la familia aún no sabe interpretar entran
igual como extra con su valor, en vez de ignorarse en silencio. Para
ello el ORM conserva el valor escalar de la capacidad extra
(`CapacidadExtra.valor`, enseñado en iOS y Mac junto a su tipo); lo
compuesto se anuncia sin volcar la estructura. Consumo e historial
siguen ausentes a propósito: sin payload constatado no se inventan.

Tanda local de datos 0202 (2027-01-02, sobre la base de integración
local `f316dd1`, sin push): GALEVO deja de descartar lo que la nube
devuelve fuera de la lista fija de items que se pide. Un item no
conocido entra como capacidad extra en solo lectura con su valor tal
cual, en la planta o en su zona si la zona consta (sin pedir items
nuevos ni gastar peticiones contra el bloqueo 429); un código de
modo de planta o de zona que esta versión no conoce se conserva igual
en vez de salir el selector sin valor y perderse el número, sin
traducirlo a modo ni a encendido inventados; y los valores de ACS
devueltos sin ACS declarado en `features` (o sin consigna) quedan
como extra sin interpretar en vez de inventar un termostato o
tirarlos. Programación y consumo siguen sin payload constatado: no
se tocan. Sin cuenta real: sin verificar.

Tanda local de datos 0217 (2027-01-02, sobre la cabeza `77909d4`,
sin push): el mismo hueco que 0202 cerró en GALEVO quedaba en
BSB/VELIS. Un código de modo de zona BSB o de termo VELIS que esta
versión no conoce (o leído sin termostato que lo enseñe en BSB) ya
no se pierde: queda como capacidad extra en solo lectura con el
código tal cual, sin traducirlo a un modo inventado. Y la lista de
exclusión de las capacidades extra ya solo excluye lo enseñado de
verdad en BSB/VELIS: un campo conocido sin el termostato que lo
enseñaría (reducida/modo de ACS BSB sin consigna) o con un valor
que no se sabe leer (llama/bomba que no son sí/no, eco/boost/
antilegionela/duchas/modo/actual/consigna no legibles) entra como
extra sin interpretar en vez de desaparecer excluido. Sin pedir
nada nuevo a la nube (sin gastar peticiones contra el bloqueo
429); programación y consumo siguen sin payload constatado. Sin
cuenta real: sin verificar.

Hecho de partida que condiciona toda la tabla: Ariston no publica una API
oficial para terceros que conste en las fuentes revisadas. La vía del código
es la nube de la propia app (`https://www.ariston-net.remotethermo.com/api/v2/`,
login `POST accounts/login` con usuario y contraseña y token en la cabecera
`ar.authToken`), reconstruida de proyectos abiertos citados en la cabecera de
`AristonNet.swift`, sin identidad de aplicación que registrar pero también
sin acuerdo con Ariston: es «cuenta en la nube» no oficial, y la nube bloquea
la cuenta entera con HTTP 429 si se le pide demasiado (el cliente serializa,
espacia al menos un segundo, respeta el bloqueo y sondea cada 300 s). La
pantalla de conexión pide solo usuario y contraseña, como la oficial, y dice
lo del bloqueo y que la contraseña se guarda en el llavero para renovar la
sesión (`ProveedoresDirectosView.swift`, caso `.aristonNet`, y su gemela de
Mac; `GestorProveedores.conectarAriston`). Todo es nube, sin red local ni
Home Assistant.

### Cómo se obtiene el listado y qué declara la API (ORM)

- **Listado de productos del usuario.** Con sesión,
  `AristonNetProvider.discoverDevices()` pide `GET remote/plants` (calderas,
  aerotermia e híbridas) y `GET velis/plants` (termos) y une ambas listas por
  `gw` sin duplicar. De cada planta se lee `gw`, `name`, `sys` (familia:
  3 = GALEVO, 4 = VELIS, 5 = BSB), `wheType` en los termos (subfamilia) e
  `isOffline48H` como estado de conexión. Después se lee el estado de cada
  planta según su familia (abajo) y las zonas de calefacción/refrigeración
  entran como dispositivos hijos `planta#zona-N` con `parentID`. No hay lista
  cerrada de modelos: manda lo que la cuenta devuelve, pero el reconocimiento
  es por familia declarada (`sys`/`wheType`), no por capacidades sueltas.
- **Ramas/tipos que devuelve.** En el repositorio constan 8 ramas
  (`docs/catalogo-ramas-producto.md`): GALEVO caldera de gas, GALEVO
  aerotermia e híbrida, BSB (Elco/Remocon), VELIS termo eléctrico/híbrido,
  VELIS Slp termo bomba de calor, zonas como hijos, tanques ACS/inercia como
  capacidad de planta y aire acondicionado split (Midea) pendiente de
  protocolo aparte. Dentro de VELIS, `wheType` 1–8 distingue Velis Evo,
  Lydos Hybrid, Lydos/Andris 2/Velis Evo 2/Lux 2/Lux y Nuos Split, cada uno
  con su ruta de lectura/escritura y sus códigos de modo
  (`AristonVelisKind.from`).
- **Qué declara la API de cada tipo.** No hay catálogo ni especificación
  públicos que leer: la declaración es lo que cada planta devuelve. En
  GALEVO, `GET remote/plants/<gw>/features` declara zonas (número, nombre,
  oculta o no) y si hay ACS (`hasBoiler`/`dhwBoilerPresent`/
  `dhwModeChangeable`/`dhwProgSupported`), y el estado se pide por
  `POST remote/dataItems/<gw>/get?umsys=si` con una **lista fija de
  identificadores** del cliente (planta: `PlantMode`, `IsFlameOn`,
  `IsHeatingPumpOn`, `HeatingCircuitPressure`, `OutsideTemp`, `ChFlowTemp`,
  `DhwTemp`, `DhwStorageTemperature`, `DhwMode`, `Holiday`; zona:
  `ZoneMeasuredTemp`, `ZoneDesiredTemp`, `ZoneComfortTemp`,
  `ZoneEconomyTemp`, `ZoneMode`, `ZoneHeatRequest`). Cada item devuelto trae
  `value` y, cuando la planta los da, `min`/`max` (rango) y `options`
  (enumerado): el código usa esos rangos y opciones declarados para consignas
  y modos. En BSB, `GET remote/bsbPlantData/<gw>` trae objetos
  `{value, min, max}` por magnitud y las zonas en un diccionario `zones`. En
  VELIS, `GET velis/<plantData>/<gw>` trae campos planos (`on`, `mode`/
  `opMode`, `temp`/`waterTemp`, `reqTemp`/`comfortTemp`, `eco`, `boostOn`,
  `antiLeg`, `avShw`) **sin rango ni enumerado declarados**: los modos y sus
  códigos los pone el cliente por `wheType` y la consigna llega sin mínimo ni
  máximo. Consecuencia ORM: un item o campo nuevo de una familia conocida no
  se descubre solo (en GALEVO ni se pide si no está en la lista fija,
  aunque desde la tanda 0202 lo que la respuesta devuelva fuera de esa
  lista se conserva como extra sin interpretar; en BSB y VELIS lo no
  mapeado también entra como extra desde la tanda de datos anterior), y una planta con `sys` o
  `wheType` nuevo entra genérica de solo lectura desde los campos escalares
  del listado (`unknownDevice`), pero sus campos compuestos caen a `unknown`,
  que el perfil de familia descarta en silencio (`Familias.swift`: `unknown`
  no se pinta), sin el aviso de «capacidades extra» que pide Andres. La
  prueba de fuego —comprar mañana algo nuevo y usarlo sin actualización— se
  cumple para verlo en solo lectura si es familia nueva, y para controlarlo
  si es de una familia ya mapeada con las magnitudes ya conocidas; no para
  una capacidad nueva dentro de una familia conocida.
- **Correspondencia capacidad nativa → nombre unificado** (tal como está en
  `galevoDevices`/`bsbDevices`/`velisDevices`/`unknownDevice` de
  `AristonNet.swift`; el código unificado conserva el identificador nativo
  como correspondencia con el parámetro de la marca):

  | Magnitud Ariston NET | Nombre unificado | Rango/enumerado |
  |---|---|---|
  | `PlantMode` (GALEVO) | `genericEnum` escribible «Modo de la instalación» y, en local 2027-01-01, `power` «Encendido» sobre la misma escritura si el modo actual es conocido y las opciones declaradas admiten «apagado» y algún modo de encendido conocido (`raw["encendidoEsModoDePlanta"]` para confirmar y explicar en la vista) | opciones declaradas en el item si vienen; códigos 0–6: verano, invierno, solo calefacción, refrigeración, solo refrigeración, apagado, vacaciones; encendido = código distinto de 5, sin afirmar encendido eléctrico del equipo |
  | `DhwTemp` + `DhwStorageTemperature` (GALEVO) | `thermostat` de ACS; el `genericNumber` duplicado en «Más controles» se quita en local (misma escritura por el termostato) | `min`/`max` del item si vienen |
  | `dhwComfTemp`/`dhwTemp`/`dhwMode` (BSB) | `thermostat` de ACS con modo apagado/encendido | `min`/`max` del objeto si vienen; modo 0/1 |
  | `ZoneMeasuredTemp`/`ZoneComfortTemp`/`ZoneDesiredTemp`/`ZoneMode` (GALEVO) | `thermostat` de la zona hija | `min`/`max` y opciones del item si vienen; modos 0–3: apagado, manual noche, manual, programa |
  | `roomTemp`/`chComfTemp`/`mode` (BSB) | `thermostat` de la zona hija | `min`/`max` si vienen; modos puestos por el cliente: apagado, programa, manual noche, manual |
  | `on` (VELIS) | `power` | encendido/apagado |
  | `temp`/`waterTemp` + `reqTemp`/`comfortTemp` + `mode`/`opMode` (VELIS) | `thermostat` del termo; el `genericEnum` de modo duplicado en «Más controles» se quita en local (misma escritura por el termostato) | sin rango declarado; modos por `wheType` puestos por el cliente (manual, programa, noche, iMemory, green, boost, comfort) |
  | `eco`, `boostOn` (VELIS) | `genericBool` escribible «Eco»/«Boost» (Boost con confirmación en local) | sí/no |
  | `antiLeg` (VELIS) | `genericBool` de solo lectura «Antilegionela» | sí/no, si el estado lo trae |
  | `avShw` (VELIS) | `sensor` «Duchas disponibles» | número de duchas disponibles |
  | `OutsideTemp`/`outTemp` | `temperature` con título declarado en `raw` (`temperaturaSensorTitulo`) | °C; se enseña «Temperatura exterior» (cierre local 2027-01-01; antes «Temperatura» a secas, indistinguible de la del acumulador en la misma pantalla) |
  | `ChFlowTemp` (GALEVO, cierre local 2027-01-01) | `genericNumber` de solo lectura «Temperatura de impulsión» | °C, sin rango: dato, no deslizador; no consta escritura |
  | `ZoneEconomyTemp` (GALEVO), `chRedTemp` (BSB zona), `dhwReduTemp` (BSB ACS), `reducedTemp` (VELIS Nuos) (cierre local 2027-01-01) | `genericNumber` de solo lectura «Consigna reducida» (la de ACS, «…de agua caliente»; título corregido en local el 2027-01-01: es una consigna, no una temperatura actual) | °C, sin rango; ya se leían/conservaban al escribir y se descartaban; no consta escritura propia |
  | `IsFlameOn`/`IsHeatingPumpOn`, `flame`/`hpOn`, `ZoneHeatRequest` | `genericBool` de solo lectura con título legible (llama, bomba, «Pidiendo calor») | sí/no |
  | `HeatingCircuitPressure` | `sensor` «Presión del circuito» | bar |
  | `DhwMode`, `Holiday` (GALEVO) | ninguno: se piden en cada lectura y se descartan | —; no se enseñan sin constatar su significado con cuenta real |
  | planta de familia desconocida | genéricos de solo lectura por campo escalar, sin repetir gw/nombre/familia/conexión (cierre local 2027-01-01); compuesto a `unknown` no pintado | sin rango ni comando: no se inventa |
| hora de lectura (todas las familias) | `raw["leidaEl"]` ISO 8601 y títulos en `raw["temperaturaActualTitulo"]`/`raw["temperaturaSensorTitulo"]` (cierre local 2027-01-01) | la vista enseña «datos de las HH:MM» y qué es cada temperatura; es hora de lectura de la nube, no de medición |

| Función de la app Ariston NET | Qué hace | ¿Se puede aquí? | Estado verificado contra el código | Qué falta |
|---|---|---|---|---|
| Cuenta y conexión | Entrar con usuario y contraseña; crear cuenta con confirmación por correo y recuperar contraseña en la oficial | Cuenta en la nube, sin identidad que registrar, pero por la vía no oficial de la app; crear/recuperar, en la oficial | **Parcial.** Login `accounts/login`, token persistido en llavero, re-login único ante 405 y contraseña guardada en llavero para renovar sin molestar; pantalla iOS/Mac con solo usuario y contraseña y aviso del bloqueo por exceso de peticiones. Sin crear cuenta, sin recuperar contraseña y sin decir en pantalla que la vía es no oficial | Decirlo como es (vía no oficial que Ariston puede bloquear) y guiar a crear/recuperar en la oficial; probar con cuenta real, incluido el 429 |
| Añadir y registrar un producto | Alta guiada con Wi-Fi de 2,4 GHz, red temporal del equipo, dirección de la instalación y nombre | Imposible aquí sin aprovisionamiento: exige proximidad y el flujo de la oficial | **Ausente.** Ningún alta en `AristonNet.swift` ni en el puente; lo registrado en la oficial aparece al refrescar el listado | Guiar a dar de alta en la oficial; no inventar el alta |
| Listado de productos | Ver calderas, aerotermia, híbridas, termos y aire de la cuenta, con zonas | Cuenta en la nube | **Hecho en código.** `remote/plants` + `velis/plants` unidos por `gw`, familia por `sys`/`wheType`, zonas como hijos con nombre de `features` (GALEVO) o «Zona N» (BSB) y estado de conexión de `isOffline48H`; familia deducida sin lista cerrada de modelos | Probar con cuenta real con varias plantas y zonas; el split de aire no entra por esta vía (fila propia) |
| Modo de la instalación y encender/apagar | Verano, invierno, solo calefacción, refrigeración, apagado o vacaciones; encender y apagar la calefacción de una vez | Cuenta en la nube, solo GALEVO con `PlantMode` | **Parcial.** Selector de modo en «Más controles» con título legible «Modo de la instalación» (cierre local 2027-01-01) y valores en español, escritura `dataItems/set` con valor anterior; en local 2027-01-01 la planta emite `power` y el interruptor «Encendido» sale en iOS y Mac con confirmación en ambos sentidos y nota de a qué modo vuelve: apagar escribe «apagado» guardando el modo anterior y encender en la misma sesión vuelve a él, encender una planta ya apagada va a invierno solo si las opciones declaradas lo admiten (si no, error claro y a elegir modo en el selector), un código de modo desconocido no se traduce a encendido/apagado y pedir el estado actual no gasta petición. El selector «Modo de la instalación» también confirma. En BSB no hay modo de planta, solo de ACS y zonas, y no se le pone interruptor de planta que en realidad sería el de ACS | Integrarlo, compilar y probar con caldera/aerotermia real el ciclo verano→apagado→encendido y que vuelve a verano; en lista/plano, si allí se ofrece el interruptor, la misma confirmación que en el detalle |
| Zonas: consigna y modo | Temperatura deseada y modo (apagado, manual, programa) por zona de calefacción/refrigeración | Cuenta en la nube, solo zonas declaradas | **Hecho en código.** Zona hija con termostato en el supercomponente (iOS y Mac): consigna con el rango declarado en el item si viene y modo con las opciones declaradas (GALEVO) o la tabla BSB; escritura a `ZoneComfortTemp`/`ZoneMode` o a `bsbZones/.../temperatures` y `.../mode` con valor anterior | Probar con zonas reales; en local 2027-01-01 la consigna se escribe en el item que se enseña (confort con valor o deseada con valor, mismo criterio en lectura y escritura), así que una zona solo con `ZoneDesiredTemp` ya no falla siempre al escribir |
| Temperatura ambiente y demanda | Temperatura actual de cada zona y si está pidiendo calor | Cuenta en la nube, solo lo declarado | **Parcial.** Actual en la tarjeta de clima de la zona titulada «Temperatura ambiente de la zona» y con la hora de lectura de la nube en la cabecera (cierre local 2027-01-01); demanda `ZoneHeatRequest` como dato de solo lectura «Pidiendo calor» en «Más controles» | Probar con zona real; la nube no declara cuándo midió el sensor, solo consta cuándo se leyó |
| Agua caliente de caldera/aerotermia | Consigna de ACS, temperatura del acumulador y modo de ACS | Cuenta en la nube, solo si `features` declara ACS (GALEVO) o el estado BSB lo trae | **Parcial.** Termostato de ACS en la planta con rango declarado si viene (GALEVO/BSB) y modo apagado/encendido en BSB; la actual se titula «Agua caliente (acumulador)» en GALEVO y «Temperatura del agua caliente» en BSB, con hora de lectura (cierre local 2027-01-01); el deslizador genérico duplicado «DhwTemp» en «Más controles» se quita en local (la escritura sigue por el termostato de ACS) y la reducida BSB `dhwReduTemp` ya leída se enseña de solo lectura como «Consigna reducida de agua caliente»; el `DhwMode` GALEVO que se pide en cada lectura no se enseña ni se escribe | Enseñar el modo de ACS GALEVO solo si su enumerado se constata con cuenta real y probar consigna y acumulador |
| Estado de la instalación | Página de instalación: presión, llama, bomba de calor/circulación, temperatura exterior e impulsión | Cuenta en la nube, solo lo declarado | **Parcial, con cierre local el 2027-01-01 pendiente de integración.** Presión «Presión del circuito», llama y bomba como datos de solo lectura con título legible, impulsión `ChFlowTemp` enseñada como dato de solo lectura en la planta GALEVO, exterior titulada «Temperatura exterior» y reducidas `ZoneEconomyTemp`/`chRedTemp`/`dhwReduTemp`/`reducedTemp` como «Consigna reducida» en zona/ACS/termo (todas se leían ya y se descartaban; sin rango ni escritura inventados), todo con hora de lectura de la nube en la cabecera | Probar con instalación real; si una planta sin sonda exterior devuelve un valor centinela, no consta cuál es y no se filtra a ciegas |
| Termo: encender, consigna y modo | Encender/apagar el termo, temperatura deseada y modo según familia (manual, programa, noche, iMemory, green, boost, comfort) | Cuenta en la nube, solo VELIS con `wheType` conocido | **Parcial.** Encendido por `power`, modo en la tarjeta de clima y consigna con stepper (cierre del stepper ya integrado); antes el stepper imponía 5–35 cuando la marca no declara rango y la consigna típica de un termo quedaba fuera, sin poder subirla. Ahora, sin rango declarado, los límites del stepper se abren alrededor de la consigna actual en iOS y Mac, sin presentarlos como rango del aparato y dejando que la nube rechace lo no admitido. La actual se titula «Temperatura del agua del termo» con hora de lectura y un termo sin estado leído ya no inventa termostato (cierre local 2027-01-01). El modo duplicado como genérico «mode»/«opMode» en «Más controles» se quita en local (la escritura sigue por el termostato) y la reducida `reducedTemp` del Nuos ya leída se enseña de solo lectura como «Consigna reducida»; la consigna sigue sin rango declarado por la nube | Integrar el cierre, compilar y probar con un termo real de cada `wheType` que se tenga |
| Duchas disponibles y aviso de ducha lista | Cuántas duchas hay disponibles, aviso cuando la primera está lista y, en Velis Evo, ajuste por número de duchas | Cuenta en la nube para leer; el ajuste por duchas no consta en el código | **Parcial.** `avShw` se enseña como sensor «Duchas disponibles» (cierre local 2027-01-01); sin aviso de ducha lista y sin ajuste por duchas: en `wheType` 1 la consigna por temperatura se rechaza con error claro («se ajusta por número de duchas») pero no se ofrece el ajuste que lo sustituye | Solo con payload constatado en cuenta real, ajuste por duchas; el aviso exigiría eventos o sondeo pensado para ello, no fingirlo |
| Eco y Boost del termo | Eco/Eco Evo que aprende hábitos y Boost que sube a la temperatura máxima temporalmente | Cuenta en la nube, solo si el estado los trae | **Parcial.** Interruptores escribibles «Eco» y «Boost» en «Más controles» (títulos legibles y confirmación para Boost en iOS y Mac, cierre local 2027-01-01), escritura `switchEco`/`boost` ya constatada | Probar con termo real que la confirmación sale y Boost responde |
| Antilegionela y protecciones | Ciclo antilegionela, antihielo, antiquemaduras y demás protecciones del termo | Cuenta en la nube para ver lo declarado; configurarlas no consta en el código | **Parcial.** `antiLeg` se enseña de solo lectura «Antilegionela» (cierre local 2027-01-01) si el estado lo trae; antihielo y resto de protecciones no se leen ni se enseñan | Enseñar solo lo que el estado declare; nunca desactivar protecciones desde aquí sin vía y confirmación expresas |
| Programación horaria semanal | Horarios por zona, ACS y termo (en el termo, dos consignas por día a dos horas), solo desde la app | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** Se puede poner el modo «programa» donde la familia lo declara, pero ningún horario se lee, crea, edita ni borra (buscado en proveedor y puente: nada) | Es de lo central de la oficial: solo con vía constatada en cuenta real; mientras, decir que el programa se edita en la oficial y aquí solo se activa |
| Programación inteligente y Optimum Start | La app aprende hábitos, optimiza la programación semanal y calcula la antelación de arranque | Servicio de la oficial; no consta vía en el código | **Ausente.** Ningún ajuste inteligente leído ni activado | No prometerlo: se configura en la oficial |
| Geofencing | La calefacción se ajusta al acercarse o alejarse de casa según la ubicación del móvil | Servicio de la oficial con ubicación del teléfono; no consta vía en el código | **Ausente.** Ninguna zona geográfica ni ajuste por ubicación | No prometerlo sin vía constatada; la ubicación es del móvil de cada persona, no de la cuenta |
| Vacaciones | Desactivar la calefacción durante las vacaciones y reanudar al volver en la fecha fijada | Cuenta en la nube para el modo; fechas no constan en el código | **Parcial.** El modo «vacaciones» de planta GALEVO se puede elegir en el selector de modo; sin fecha de vuelta ni reanudación programada, y el item `Holiday` que se pide en cada lectura se descarta sin enseñar si está activo | Enseñar `Holiday` ya leído solo si su significado se constata con cuenta real; fechas solo con vía constatada |
| Consumo energético y consejos | Informes y estadísticas de consumo en kWh o euros por día/mes/año y consejos de ahorro | Cuenta en la nube: la nube sí lo expone según proyectos abiertos (energía por cubos e informe del mes pasado), pero el payload no quedó verificado en esta pasada | **Ausente, a propósito.** Ningún consumo leído ni gráfica de relleno: la biblioteca abierta documenta `update_energy` y, para aerotermia GALEVO con `hasMetering`, totales producidos/consumidos por periodo en la web de la cuenta (estimaciones de Ariston, cubos de 2 h, una petición por hora como mucho); Gladys lee gas y electricidad del mes pasado cada 6 h. Pero esos mismos proyectos discuten totales falsos por cubos de dos horas mal interpretados según modelo, así que sin el payload constatado y sin cuenta real no se implementa: un consumo mal sumado es un dato falso | Implementar solo tras constatar ruta, payload y semántica de cubos con cuenta real (o leyendo el código abierto entero, sin copiarlo); empezar por el informe del mes pasado, que no exige sumar cubos; nunca presentar temperaturas como consumo |
| Notificaciones de avería y código de error | Aviso en tiempo real de fallo con código y descripción para asistencia | Cuenta en la nube en la oficial; para terceros no consta vía de eventos | **Ausente.** Ningún error leído ni aviso: solo `isOffline48H` como «sin conexión» al refrescar, con sondeo cada 300 s | No prometer avisos Ariston sin vía constatada; como mucho, enseñar el error si el estado de una planta real lo declara |
| Servicio técnico y asistencia remota | Centro oficial cercano, contacto, asistencia remota 24/7, Active Care y Ariston NET Pro de pago | Servicio de la oficial y de pago en parte; no consta aquí | **Ausente.** Ningún dato de servicio técnico ni asistencia en el cliente | No prometerlo: se usa en la oficial |
| Invitados | Gestionar huéspedes que controlan la instalación con su propia cuenta | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** Ningún símbolo de invitados en proveedor ni puente | No prometerlo sin vía constatada; compartir la casa propia de House Control es otra cosa y debe decirse |
| Aire acondicionado split | Controlar el split Ariston: temperatura, modos, programación y ajustes | No consta vía en el código: protocolo aparte según el catálogo del repositorio | **Ausente.** El split no entra por `remote/plants` ni `velis/plants` en el código actual y no hay cliente para él | Solo con su protocolo constatado; mientras, decir que el split se usa en la oficial |
| Voz y plataformas de terceros | Alexa, Google Assistant y Apple Home desde la oficial | Cuentas/plataformas de terceros; no consta aquí | **Fuera de alcance** (nada de asistentes de voz, Andres 2027-01-01). Ninguna configuración de voz en el cliente | No se cierra: fuera de alcance |
| Ajustes avanzados de instalación | Ajustes avanzados de calefacción, ACS y termo según producto | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** De `features` solo se usan zonas y presencia de ACS; el resto de lo que la planta declara no se lee ni se enseña | Solo magnitudes declaradas y constatadas una a una; parámetros de instalador, en la oficial o con técnico |
| Renombrar, dirección y eliminar producto | Cambiar nombre del equipo y dirección de la instalación, y darlo de baja | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** El nombre solo se lee del listado; ninguna escritura de nombre, dirección ni baja | Renombrar solo con vía constatada; eliminar, en la oficial |
| Estado en tiempo real | Ver cambios y conexión al momento | Cuenta en la nube al sondear; eventos no constan | **Parcial.** Estado completo al refrescar con sondeo fijo cada 300 s, peticiones serializadas y espaciadas y respeto del bloqueo 429 con un reintento acotado en lecturas; un cambio en la oficial o en el equipo tarda en verse y refrescar más bloquearía la cuenta. Cierre local 2027-01-01: la cabecera dice «datos de las HH:MM» (hora de lectura de la nube, no de medición) y «en línea» ya no se afirma solo porque `isOffline48H` sea falso (solo consta «sin conexión» si lleva 48 h sin verse; si no, «sin dato») | No sondear más rápido contra el bloqueo; probar con cuenta real que la hora enseñada es la de la última lectura |
| Productos nuevos o desconocidos | Un producto nuevo funciona en la oficial sin actualizarla | Cuenta en la nube; sin especificación pública que leer, manda lo que la planta declara | **Parcial.** familia nueva (`sys`/`wheType` desconocido) entra genérica de solo lectura por campos escalares sin repetir gw/nombre/familia/conexión (cierre local 2027-01-01), sin comando inventado; pero lo compuesto cae a `unknown` no pintado, lo nuevo dentro de una familia conocida se ignora en silencio (en GALEVO ni se pide: lista fija de items) y no hay aviso de capacidades extra | Avisar de capacidades extra no manejables en vez de ocultarlas y pedir en GALEVO solo items constatados; es el hueco ORM central de la marca |
| Wi-Fi y firmware del equipo | Reconfigurar la red Wi-Fi del producto y actualizarlo | En la oficial y con proximidad; no consta vía en el código | **Ausente.** Ninguna reconfiguración ni versión de firmware leída | Guiar a la oficial; como mucho enseñar lo que el listado ya declare si se constata |

### Conteo Ariston NET (27 funciones)

- **Hecho en código (2):** listado de productos con zonas como hijos y
  consigna y modo por zona. Todo por la nube no oficial de la app y sin
  verificar con cuenta real.
- **Parcial (12):** cuenta/conexión (vía no oficial, sin crear ni recuperar),
  modo de planta y encendido (interruptor GALEVO en local, sin modo de planta BSB), temperatura
  ambiente y demanda, ACS de caldera/aerotermia (duplicado quitado en
  local y `DhwMode` descartado), estado de la instalación (impulsión, exterior titulada y
  reducidas como consigna en local, con hora de lectura), termo
  encendido/consigna/modo (stepper ya integrado, modo duplicado quitado
  y actual titulada en local), duchas (sin aviso ni ajuste por duchas), Eco/Boost (con
  confirmación de Boost en local), antilegionela/protecciones (solo
  `antiLeg` si viene), vacaciones (modo sin fechas y `Holiday` descartado),
  estado en tiempo real (sondeo de 300 s sin eventos, con hora de
  lectura y sin afirmar «en línea» sin prueba) y productos nuevos o
  desconocidos (genérico de solo lectura sin duplicados ni aviso de
  capacidades extra).
- **Cliente sin interfaz (0):** ninguna función completa está solo en el
  cliente; lo que el cliente lee y no enseña (`DhwMode` y `Holiday`) está contado dentro de
  sus filas parciales; el encendido de planta GALEVO ya tiene
  interruptor en local.
- **Ausente (12):** añadir/registrar producto, programación horaria semanal,
  programación inteligente y Optimum Start, geofencing, consumo y consejos (la nube lo expone según proyectos abiertos, pero sin payload verificado no se implementa),
  notificaciones de avería, servicio técnico y asistencia remota, invitados,
  aire acondicionado split, ajustes avanzados, renombrar/
  dirección/eliminar y Wi-Fi/firmware.
  2 + 12 + 0 + 12 + 1 fuera de alcance (voz) = 27 filas contadas mecánicamente.

### Siguiente paso de mayor valor en Ariston NET

Integrar en commit independiente el cierre local del 2027-01-01
sobre `e9c83bc` (encendido de planta GALEVO como modo `PlantMode`
con confirmación en iOS y Mac, vuelta al modo anterior en la misma
sesión sin forzar invierno, sin petición si ya está en el estado
pedido y sin interruptor si el modo es desconocido o las opciones
declaradas no admiten apagar/encender; familia clima por proveedor
para toda planta Ariston; y consigna de zona escrita en el item que
se enseña), compilar en Xcode y probarlo con la cuenta y los
equipos reales de Andres, en especial el ciclo
verano→apagado→encendido volviendo a verano y una zona solo con
`ZoneDesiredTemp`. De fondo quedan la programación horaria, el
consumo y las notificaciones de avería, sin payload constatado en
esta pasada —no se implementan a ciegas contra el bloqueo 429 ni
con datos falsos—, y el aviso de capacidades extra para lo
desconocido.
Siguiente marca de la matriz: **4HEAT**.

### Fuentes Ariston NET

Ficha, producto y ayuda oficiales en español (URLs literales de la búsqueda
y de las páginas abiertas, 2027-01-01); no se encontró ficha de la app en la
App Store española en esta pasada ni documentación oficial de API para
terceros, y así se dice en la tabla:

- Página oficial Ariston NET en español (gestionar productos desde donde
  estés, programar horarios, modos, calefacción y agua caliente, funciones
  inteligentes, calentador de agua, sistema de calefacción con geofencing y
  Active Care, aire acondicionado, informes de
  consumo y consejos, notificaciones de error con código y centro técnico
  cercano, asistencia remota 24/7):
  https://www.ariston.com/es-es/smart-home/ariston-net
- Funciones inteligentes oficiales en español (programación inteligente que
  aprende hábitos, Optimum Start y geofencing que mantiene el cambio
  3 horas):
  https://www.ariston.com/es-es/smart-home/ariston-net/funciones-inteligentes
- Ficha oficial de la app en Google Play en español (caldera, bomba de calor,
  híbrido, calentador de agua y aire acondicionado, informes de consumo,
  aviso inmediato de avería, Ariston NET Pro de pago para calefacción y
  guías/soporte en discover.ariston-net.remotethermo.com según las respuestas
  del equipo de soporte):
  https://play.google.com/store/apps/details?id=com.remotethermo.aristonnet&hl=es
- Ayuda oficial en español sobre invitados («Gestionar huéspedes», cuentas
  propias confirmadas por correo y solo quien configuró añade o elimina):
  https://www.ariston.com/es-es/faqs/como-puedo-permitir-que-mi-familia-o-mis-amigos-utilicen-la-aplicacion-para-controlar-nuestro-producto
- Guía rápida oficial de conexión Ariston NET (crear cuenta con correo de
  confirmación, Wi-Fi de 2,4 GHz, red temporal del producto, dirección y
  nombre del equipo, consumo por año/mes/día, página de instalación con
  presión y estado, invitados):
  https://www.ariston.com/content/dam/ariston/pt/products/boilers/condensing-boilers/clas-one-wifi/21-guia-r-c3-a1pida-de-conex-c3-a3o-ariston-net-clas-one-wifi.pdf
- Geolocalización como parte de la programación inteligente, oficial en
  español (área en el mapa, hasta tres zonas y dos viviendas, modos
  verano/invierno/vacaciones):
  https://www.ariston.com/es-es/the-comfort-way/hogar-y-bienestar/geolocalizacion-como-parte-de-la-programacion-inteligente

Proyectos abiertos revisados en la pasada de actuales e historial
(2027-01-01; no son fuentes oficiales y no se copió su código): la
biblioteca documenta `update_energy` y los totales de medición por
periodo con cubos de 2 h y aviso de que son estimaciones de Ariston
(https://pypi.org/project/ariston-net-api/0.21.0/); Gladys lee el
consumo del mes pasado cada 6 h y dice que no es un contador en tiempo
real (https://gladysassistant.com/docs/integrations/external/ariston-net/);
y un fallo abierto muestra totales diarios casi dobles por interpretar
mal los cubos de dos horas según modelo, que es el riesgo de dato falso
que frena implementarlo sin payload verificado
(https://github.com/fustom/ariston-remotethermo-home-assistant-v3/issues/601).

Del repositorio: `docs/catalogo-ramas-producto.md` (8 ramas Ariston NET,
familia desconocida en solo lectura y split pendiente de protocolo aparte),
`docs/matriz-paridad-familias.md` y
`docs/plan-espanol-integraciones-directas.md`. La cabecera de
`AristonNet.swift` cita los proyectos abiertos de los que se reconstruyó el
protocolo de la nube; no son fuentes oficiales de Ariston.

---

## 10. 4HEAT (TiEmme)

Reverificado contra la cabeza `256a9f87fc3bbbc36cb33fc40037b82367194040`
(rama `espanol-integraciones-directas`, `get_file_contents` de solo
lectura): el cliente sí consta (`FourHeat.swift`, 802 líneas, blob
`dde943335207cc37259d8aa809e32d9684c87591`), junto a `Familias.swift`,
`Capacidades.swift`, `CapacidadesAmpliadas.swift`,
`MapeadorFunciones.swift`, `Modelos.swift`, el supercomponente iOS/Mac y
esta matriz. Discrepancia encontrada y corregida en local en esta tanda:
la matriz daba por integrada la potencia/alarma con código unificado,
pero en esa cabeza `providerDevice` aún emitía el id numérico del
registro y un rango de potencia impuesto 0…5, y descartaba los valores
de `realTime` no declarados en el filemap. El cierre local reaplica lo
válido de `house-control-1225-4heat-src` contra la cabeza actual y añade
el aviso de solo lectura sin filemap confirmado
(`EstadoCaldera.sinMapaConfirmado`, derivado de `raw["conFilemap"]`,
sección Caldera en iOS y Mac) y el aviso de potencia sin rango, que la
condición anterior ocultaba al quedar no escribible. Chrono/24Heating
sigue sin vía leída: ningún papel ni registro de programación consta en
el cliente, así que no se finge ni en solo lectura.
Sin cuenta ni caldera 4HEAT reales: **nada de lo siguiente está
verificado contra la nube de TiEmme ni contra una placa real**, solo
contra el código de la cabeza y el cierre local, y sin compilar aquí (no hay `swift` ni
`swiftc` en este entorno, comprobado con `which`; sí `node`).

Tanda local de actuales e historial (2027-01-01, sobre la copia que
trae potencia/alarma sin subir, cabeza `c7718b6` según la tanda;
sin push): auditoría de datos falsos del estado actual. Corregido:
la fecha de la última lectura con éxito de `realTime` se conserva
por dispositivo y se enseña en la sección Caldera como «Estado
leído» (fecha de nuestra lectura, no de la placa; un fallo de
refresco conserva la anterior); los campos de `realTime` ajenos a
`Values` ya no se descartan, quedan saneados en `raw["realTime"]`
sin interpretar hasta constatar con cuenta real si declaran fecha,
conexión o series; la unidad de temperatura y de consigna solo se
enseña si el filemap la declara (antes «°C» impuesto en el cliente,
en el perfil y en la pantalla, también en circuitos de caldera);
el valor crudo de alarma distinto de cero se conserva y se enseña
junto al sí/no en una sola fila, sin perder el código de error; la
primera temperatura/consigna/potencia/alarma declarada manda y las
temperaturas extra quedan como medida técnica con su código en vez
de pisar la principal en silencio; potencia sin valor dice «sin
dato»; y Datos ya no dice «en línea» cuando la conexión no consta
(en 4HEAT `isOnline` es siempre `nil`). Historial/gráficos: ningún
endpoint ni formato de series consta en el cliente ni en el
filemap leído, así que no se emite capacidad de histórico ni se
dibuja gráfico alguno; la sección Caldera de 4HEAT (iOS y Mac) lo
dice expresamente y remite a los gráficos de la oficial.

Tanda local de alarma en el listado (2027-01-01, sobre la cabeza
`e9c83bce04c520a15b48e9af418bb4ab84778843`, sin push): Chrono,
24Heating y gráficos se reverificaron primero y siguen sin formato
constatado en el cliente (`FourHeat.swift` en esa cabeza no contiene
ningún papel ni registro de programación ni de series), así que no se
fingen. El cierre cerrable de mayor valor era el que la propia matriz
señalaba: enseñar la alarma detectada en el sondeo sin abrir la
caldera. La fila del listado (iOS `FilaDispositivoProveedor` y Mac
`FilaDispositivoProveedorMac`) enseña ahora en rojo, en línea propia
para que no quede truncada, la alarma solo si la cuenta la declara
afirmativa (`EstadoCaldera.enAlarma`/`textoAlarma`, con el código
crudo tal cual si lo hay); un texto de alarma sin sí/no se enseña
neutro en el resumen, sin afirmar bloqueo. El resumen de la fila de
una caldera sale del perfil caldera (`resumenListado`: estado tal
como lo nombra la cuenta, temperatura y consigna con unidad solo
declarada, potencia declarada y «solo lectura» sin filemap) en vez
del resumen genérico, que duplicaba temperatura/consigna e imponía
«°C» sin declaración. De paso se restaura en `Familias.swift` la
asignación `estado.sinMapaConfirmado` desde `raw["conFilemap"]`, que
la base anterior traía y la fusión a la cabeza perdió (la pantalla ya
la leía y nunca se activaba). Esto no es un aviso push ni correo de
TiEmme, cuya vía sigue sin constar: solo se ve con la app abierta y
el listado actualizado por el sondeo ya existente. Sin caldera real:
no verificado.

Tanda local de datos (2027-01-01, sobre la base de integración local,
sin push), en la familia caldera propia: la segunda consigna
declarada (ambiente y agua/ACS en una hydro) ya no se descarta en el
perfil unificado, queda como circuito adicional en solo lectura
«Otra consigna declarada» (escribirla exigiría saber a qué circuito
de la marca corresponde y eso no consta; el identificador es interno
y nunca se envía); la alarma y el estado como código numérico de la
placa se conservan como «código N» en la sección Caldera sin afirmar
bloqueo (sin filemap real no consta qué código es alarma), una alarma
escribible sigue en genéricos por si fuera el desbloqueo, y la
potencia como texto declarado entra en la especificación caldera.
Chrono/24Heating e historial/gráficos siguen sin formato constatado:
no se fingen. Prueba añadida en `FamiliasTests`
(`testCalderaSegundaConsignaYAlarmaNumerica`), sin compilar aquí.

Tanda local de datos 0202 (2027-01-02, sobre la base de integración
local `f316dd1`, sin push), en la familia caldera propia: una medida
técnica declarada sin valor ya no se omite en silencio en la sección
Caldera de iOS y Mac, se enseña «sin dato» con su código; y la fecha
de lectura por sí sola ya cuenta como contenido de `EstadoCaldera`,
para que una placa leída sin valores enseñables no pierda hasta
cuándo se leyó. Prueba añadida en `FamiliasTests`
(`testCalderaMedidaSinValorYFechaLectura`), sin compilar aquí.
Chrono/24Heating, gráficos y desbloqueo siguen sin vía constatada:
no se fingen. Sin caldera real: sin verificar.

Tanda local de datos 0217 (2027-01-02, sobre la cabeza `77909d4`,
sin push), en la familia caldera propia: una segunda alarma o
estado declarado (enumerado, texto o código numérico) ya no se
descarta en silencio en el perfil unificado (`Familias.swift`):
la primera manda en la sección Caldera y la segunda queda en
«Más controles» en solo lectura con su código tal cual, como ya
pasaba con la segunda consigna y la segunda potencia. Una alarma
o estado declarado sin valor tampoco desaparece ni pisa al que sí
trae dato: queda en genéricos y la vista lo enseña «sin dato»
(el selector genérico sin valor ya no sale en blanco en iOS y
Mac). Una alarma escribible sigue en genéricos por si fuera el
desbloqueo, sin convertirla en dato. Prueba añadida en
`FamiliasTests` (`testCalderaSegundaAlarmaYEstadoNoSePierden`),
sin compilar aquí. Chrono/24Heating, gráficos y desbloqueo siguen
sin vía constatada: no se fingen. Sin caldera real: sin verificar.

Hecho de partida que condiciona toda la tabla: 4HEAT no es una marca de
calderas ni un termostato. Es el módulo Wi-Fi y la app de TiEmme
elettronica para placas de control de estufas y calderas de biomasa de
muchos fabricantes, con variantes de módulo (4HEAT, 4HEAT Lite, WiKEY,
PinKEY) y aplicaciones personalizables por fabricante (marcas blancas).
El aparato real es una caldera/estufa de combustión: ignición y
extinción, estado y bloqueo, consigna de ambiente o de agua, nivel de
potencia de combustión, programación Chrono/24Heating, circuitos de
agua en las hydro y medidas técnicas de la placa. Por eso en House
Control es la **familia caldera como tipo completo**, con especificación
propia, y no una variante del termostato ni del aire acondicionado: un
termostato no tiene ignición, potencia de combustión, bloqueo ni humos.
La vía es la nube de la marca blanca con la cuenta del usuario, como la
app oficial; el TCP local al módulo queda descartado como vía principal
(`docs/plan-espanol-integraciones-directas.md`) y no se usa Home
Assistant para nada de esto.

### Cómo se obtiene el listado y qué declara la API (ORM)

- **Listado de productos del usuario.** La pantalla pide usuario y
  contraseña 4HEAT, como la app oficial, y solo en un desplegable
  opcional («Si no aparece tu estufa») el identificador de la estufa y
  su PIN de emparejamiento (`ios/Sources/ProveedoresDirectosView.swift`,
  caso `.fourHeat`, y su gemela de Mac). El gestor guarda
  `CredencialesCuatroHeat` (usuario, contraseña, `idsDispositivos`,
  `pines`) y construye el proveedor con
  `FourHeatConfiguration(username:password:deviceIDs:pairingPINs:)`
  (`GestorProveedores.conectarCuatroHeat`,
  `FabricaProveedores.construirCuatroHeat`); la sesión se restaura y se
  persiste con `onSessionUpdated` y el sondeo prudente de la marca es
  cada 60 s (`FabricaProveedores.intervaloSondeo`). El listado entra por
  el contrato común `DeviceProvider.discoverDevices()` y se enseña
  agrupado por casa, tocando cada dispositivo para abrir su
  supercomponente. Lo que **no** consta verificado: que el listado
  automático desde la cuenta devuelva siempre todas las estufas sin
  pedir ID/PIN; el propio catálogo lo lista como hueco («listado
  automático 4HEAT», `docs/catalogo-ramas-producto.md`) y el plan dice
  «sin listado automático verificado puede tocar el ID una vez». No se
  pide más que la app oficial: ID/PIN van plegados y opcionales, nunca
  como requisito visible por defecto.
- **Ramas/tipos que devuelve.** No hay catálogo de modelos de TiEmme que
  contar: los modelos son de terceros y son decenas a cientos. La rama
  útil es el tipo de generador y su placa: en el repositorio constan
  3 ramas (estufa pellet de aire; termoestufa/caldera hydro con
  ACS/buffer; quemador/combi multifuel) y 2 familias de filemap en
  código, `syevo` y `2ways` (`docs/catalogo-ramas-producto.md`). El
  reconocimiento es por filemap/mapa de parámetros de la placa, no por
  lista de modelos: «sin filemap, solo lectura» y «familia distinta de
  `syevo`/`2ways` o sin filemap confirmado: solo lectura». En el perfil
  unificado, todo dispositivo 4HEAT es familia `caldera` por proveedor
  (`Familias.swift`: `provider == .fourHeat` gana a cualquier pista de
  nombre), y también lo es cualquier otro aparato que la cuenta declare
  como caldera/boiler/pellet/estufa.
- **Qué declara la API de cada tipo.** No consta en el árbol entregado
  una especificación pública de la nube TiEmme con propiedades,
  acciones y eventos tipados, ni sus endpoints: la unidad de
  especificación conocida es el **registro del filemap** de la placa,
  con papeles semánticos. Los papeles constatados en el repositorio son
  cinco: `power`, `setpoint`, `powerLevel`, `temperature` y `alarm`;
  presión, ACS/buffer, crono, combustible/modo multifuel y demás
  registros quedan genéricos o sin mapear
  (`docs/catalogo-ramas-producto.md`, hueco 9). Rangos, unidades y
  enumerados no son universales: dependen de la placa y de su filemap
  (la potencia consta como 1–5/Auto en la rama de aire y como 0…5 en el
  modelo del panel, `web/src/store.js`; la consigna puede ser de
  ambiente o de agua según sea aire o hydro). Consecuencia ORM: solo se
  ofrece control si la capacidad presente declara rango o valores; sin
  rango declarado se enseña el valor y se dice por qué no hay ajuste,
  nunca un deslizador inventado. Un registro desconocido entra como
  `unknown` de solo lectura y, desde el cierre de esta tanda, se avisa
  en pantalla como capacidad extra con su código y tipo en vez de
  descartarse en silencio (antes el perfil lo tiraba:
  `Familias.swift`, caso `unknown`).
- **Correspondencia capacidad nativa → nombre unificado de la familia
  caldera** (especificación `EstadoCaldera` en
  `CapacidadesAmpliadas.swift`, derivada en `PerfilDispositivo.caldera`
  solo desde capacidades presentes; escribir usa las acciones ya
  existentes, sin payload nuevo de marca):

  | Capacidad 4HEAT / filemap | Nombre unificado (familia caldera) | Rango/enumerado/unidad |
  |---|---|---|
  | papel `power` (ignición/extinción) | `caldera.encendida` + acción `setPower`, con confirmación explícita al encender cualquier caldera | encendida/apagada; no equivale a «en marcha» |
  | estado de funcionamiento (apagada, encendiendo, en marcha, bloqueo, sin conexión, actualización) | `caldera.estado` si llega como genérico de solo lectura con código `state`/`estado`/`status`; en línea/fuera de línea en Datos | texto tal como lo declara la cuenta; «actualización requerida» no consta mapeado |
  | papel `alarm` (bloqueo/error) | `caldera.alarma` / `caldera.alarmaTexto`, solo lectura | sí/no o texto de la cuenta; desbloquear no se deduce de este dato |
  | papel `temperature` (temperatura principal real) | `caldera.temperaturaActual` + `unidadTemperatura` + `fechaLectura` (última lectura con éxito) | unidad solo si el filemap la declara; sin declaración, número sin unidad |
  | papel `setpoint` (consigna ambiente o agua) | `caldera.consigna` + `caldera.rangoConsigna` + `modo`/`modos`; acción `setThermostatTarget`/`setThermostatMode` | ajuste solo si el rango viene declarado; sin rango, solo lectura con aviso |
  | papel `powerLevel` (potencia de combustión/calefacción) | `caldera.potenciaCodigo/Valor/Texto/Rango/Valores/Escribible`; acción genérica con el código declarado | 1–5/Auto consta en la rama de aire; se usa el rango o los valores que declare la cuenta, no uno impuesto |
  | circuitos hydro, ACS/buffer, zona | `caldera.circuitos` (`ClimateCircuitState`); acciones `setCircuitTarget`/`setCircuitMode` | consigna y modo solo si el circuito se declara escribible y con rango/valores |
  | presión, depresión de humos, temperaturas técnicas, ACS/buffer como medida | `caldera.medidasTecnicas` (código, valor, unidad) si llega como sensor declarado | unidad de la cuenta; sin código conocido se enseña el código, no un nombre inventado |
  | Chrono / 24Heating | sin nombre unificado todavía: no hay capacidad de programación en el ORM | diario/semanal/fin de semana, 3 franjas; 24Heating con consigna o potencia por franja |
  | registro desconocido / filemap sin confirmar | `capacidadesExtra` (código y tipo), solo lectura con aviso | sin comando: no se inventa |

| Función de la app 4HEAT | Qué hace | ¿Se puede aquí? | Estado verificado contra el código | Qué falta |
|---|---|---|---|---|
| Cuenta: crear, entrar y salir | Registrarse con correo y contraseña, entrar, cerrar sesión y gestionar la cuenta | Cuenta en la nube para entrar; crear la cuenta no consta vía para terceros | **Parcial.** Entrar con usuario y contraseña como la oficial, en iOS y Mac, con la contraseña guardada en el almacén seguro para renovar sin molestar (`conectarCuatroHeat`, `CredencialesCuatroHeat`); desconectar la marca borra credenciales y sesión de este dispositivo. Crear cuenta, recuperar contraseña y cerrar sesión en la nube: no están y no consta su vía en el árbol | Guiar a crear/recuperar la cuenta en la oficial; no pedir nada más que usuario y contraseña |
| Sesión guardada y estado en tiempo real | No volver a entrar en cada arranque y ver cambios de la estufa | Cuenta en la nube | **Hecho en código.** Sesión restaurada y persistida por la fábrica (`FourHeatSession`, `onSessionUpdated`), autoconexión con las credenciales guardadas y sondeo cada 60 s; refresco manual en la pantalla de la marca. Sin verificar con cuenta real ni con el archivo del cliente en el árbol | Probar con cuenta real que la sesión sobrevive a reinicios y cuánto tarda en verse un cambio (la oficial avisa de retrasos remotos de hasta minutos) |
| Añadir un módulo nuevo | Alta guiada: botón de configuración del módulo, Wi-Fi temporal «4HEAT WI-FI», nombre y PIN, elegir la red de casa (4HEAT, Lite, WiKEY y PinKEY con pasos propios) | Imposible aquí sin aprovisionamiento: exige proximidad, la red temporal del módulo y el flujo de la oficial | **Ausente.** Ningún alta en el puente ni en las pantallas; House Control lee la cuenta ya configurada. El provisioning existente de la rama no se toca en esta tanda | No prometerlo: guiar a dar de alta el módulo en la oficial y que aparezca aquí al refrescar |
| Encontrar un módulo ya configurado | Conectarse a un módulo ya dado de alta, por PIN en la misma Wi-Fi o con las credenciales del dispositivo en remoto | Cuenta en la nube; la vía local por PIN queda descartada como requisito | **Parcial.** ID y PIN plegados opcionales solo si la estufa no aparece al conectar, guardados por dispositivo para descargar su mapa de parámetros; sin vía local y sin listado automático verificado (hueco del catálogo) | Verificar con cuenta real si el listado automático basta siempre y retirar el ID/PIN de la vista si es así |
| Listado de dispositivos | Página principal con cada módulo, su nombre, temperatura principal y estado | Cuenta en la nube | **Parcial, con cierre local 2027-01-01 sobre `e9c83bc`.** Listado unificado agrupado por casa con fila por dispositivo, interruptor si declara encendido y detalle de familia al tocar; la fila de una caldera resume ahora por su perfil (estado declarado, temperatura principal y consigna con unidad solo si se declara, potencia declarada y «solo lectura» sin filemap confirmado) y enseña la alarma afirmativa en rojo sin abrir el detalle, en iOS y Mac. El listado automático sigue sin verificar (fila anterior) | Verificar el listado con una cuenta con varias estufas y que la fila se actualiza con el sondeo cuando entra una alarma |
| Encender y apagar (ignición/extinción) | Encender y apagar la estufa/caldera desde cualquier sitio | Cuenta en la nube, solo con filemap confirmado; sin mapa, solo lectura | **Hecho en código.** Interruptor en la fila y en el supercomponente; encender exige confirmación explícita («¿Encender la caldera?», aparato de combustión) en lista y detalle, iOS y Mac, y el gestor pasa `confirmandoEncendido: true` al proveedor (`GestorProveedores.accion`); desde esta tanda la confirmación es por familia caldera, no solo por marca 4HEAT. Sin verificar con caldera real | Probar ignición y extinción reales y que sin filemap confirmado no se ofrece encendido en ninguna pantalla |
| Desbloquear tras bloqueo o error | Encender, apagar o desbloquear el sistema desde la pantalla de gestión | Cuenta en la nube en la oficial; no consta vía en el código entregado | **Ausente.** La alarma/bloqueo se enseña en la sección Caldera si la cuenta lo declara, pero no hay acción de desbloqueo ni se deduce de la alarma; una alarma escribible se queda en genéricos con confirmación, sin convertirla en dato | Solo con vía constatada y confirmación expresa: desbloquear una combustión a ciegas es justo lo que no hay que inventar |
| Estado de funcionamiento y errores | Ver si está apagada, encendida, bloqueada por error, sin conexión o pendiente de actualización, y el error concreto | Cuenta en la nube | **Parcial.** Encendida/apagada, estado y alarma en la sección Caldera si la cuenta los declara con los códigos conocidos, con el valor crudo de alarma conservado y enseñado junto al sí/no en una sola fila y la fecha de la última lectura con éxito («Estado leído»); en Datos la conexión dice «no consta» si la cuenta no la declara (antes fingía «en línea» con `isOnline` nulo, que en 4HEAT es siempre); «actualización requerida» no consta mapeado y el significado del código de error no se traduce sin filemap real | Mapear estado y error desde el filemap real sin inventar textos; constatar en `raw["realTime"]` si la nube declara conexión o fecha propia |
| Temperatura principal real | Ver la temperatura que mide la estufa (ambiente o agua según el tipo) | Cuenta en la nube | **Hecho en código.** Papel `temperature` del filemap y capacidad de temperatura/termostato entran en `caldera.temperaturaActual` y se enseñan en la sección Caldera del supercomponente (iOS y Mac), sin duplicar la sección Clima, con unidad solo si el filemap la declara (antes «°C» impuesto en cliente, perfil y pantalla) y fecha de lectura junto al estado; la primera temperatura declarada es la principal y las demás quedan como medida técnica con su código. Sin verificar con caldera real | Comprobar con una aire y una hydro qué temperatura es la principal en cada una, su unidad y escala reales, y nombrarla como tal |
| Consigna principal | Modificar y ver el termostato principal: temperatura de aire en estufas de aire y de agua en hydro | Cuenta en la nube, solo con rango declarado | **Parcial.** Consigna en la sección Caldera con ajuste solo si la cuenta declara el rango; sin rango se enseña el valor y se dice que no se ofrece ajuste para no inventarlo (antes la sección Clima imponía 5…35, un rango de termostato que en agua puede quedarse corto). El candado de la oficial para tocar la temperatura no tiene equivalente constatado aquí | Rango real por tipo de generador desde el filemap; comprobar si la consigna de agua y la de ambiente conviven como circuitos en las hydro |
| Potencia de combustión/calefacción | Ajustar la potencia de trabajo (en algún manual de fabricante, solo desde la misma Wi-Fi que el módulo) | Cuenta en la nube solo si el filemap la declara escribible con rango o niveles; la restricción de misma red de la oficial no consta en la nube | **Parcial.** Papel `powerLevel` agrupado en la sección Caldera: selector si declara valores (1–5/Auto) o ajuste por niveles si declara rango, siempre con el código declarado; sin rango ni valores, solo lectura con aviso y sin deslizador inventado. Antes caía como genérico crudo en «Más controles» con deslizador 0…100 impuesto si no traía rango | Verificar con placa real si la potencia se puede escribir en remoto o solo en la misma red, y decirlo en pantalla si es lo segundo |
| ACS, buffer y circuitos hydro | Temperatura de agua, ACS/buffer y zonas en termoestufas y calderas hydro | Cuenta en la nube, según generador | **Parcial.** Los circuitos declarados van dentro de la sección Caldera con tipo, temperatura, consigna solo si es escribible y con rango, y modo solo si declara valores escribibles (acción `setCircuitMode` ya existente, antes sin pantalla); qué emite el cliente para ACS/buffer no consta en el árbol y el catálogo marca la rama hydro como parcial | Verificar con una hydro real qué circuitos declara y si ACS es circuito propio o medida |
| Presión y medidas técnicas | Valores de la placa: presión del circuito, temperaturas de humos/caldera y demás medidas según manuales | Cuenta en la nube solo si el filemap las declara; presión en la app oficial: no consta en las fuentes abiertas revisadas | **Parcial.** Toda medida declarada como sensor entra en `caldera.medidasTecnicas` con código, valor y unidad, sin nombre inventado si el código no se conoce; no hay sensores tipados de presión/depresión/humos porque sus códigos no constan en el árbol | Tipar presión, depresión y humos cuando consten sus códigos en un filemap real; mientras, código y unidad tal cual |
| Menú completo de la placa | Acceso completo al menú del teclado de la placa desde la app, según la ficha de TiEmme | Cuenta en la nube en la oficial; aquí solo acciones ordinarias dentro de los límites declarados | **Ausente, a propósito.** La nota de conexión lo dice: solo acciones ordinarias dentro de los límites del mapa de parámetros; ningún menú técnico ni parámetros de instalador en el supercomponente | No exponer parámetros técnicos sin vía, límites y confirmación constatados; es trabajo de instalador, no de la casa |
| Chrono (programación) | Programar encendido y apagado: diario, semanal o fin de semana, hasta 3 franjas, guardando en el aparato | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** No hay capacidad de programación en el ORM ni pantalla de horarios en ninguna familia; reverificado en `256a9f8`: el cliente no lee ningún papel/registro Chrono (solo `power`, `setpoint`, `powerLevel`, `temperature`, `alarm` y el resto como medida técnica), así que ni siquiera consta una vía de solo lectura que enseñar sin inventar el formato | Capacidad de programación escribible común (sirve también a otras marcas) solo con el formato del filemap constatado |
| 24Heating | Programas semanales guiados por rutina, con franjas de consigna o potencia, copiar franjas y sincronizar | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** Nada de programas 24Heating leídos ni escritos; no se finge con automatizaciones propias de House Control | Igual que Chrono y después de él: sin formato constatado no se promete |
| Gráficos e historial | Gráfica diaria de valores y estados registrados en el servidor y horas de funcionamiento por semana/mes | Cuenta en la nube en la oficial; no consta vía ni formato en el código ni en el filemap leído | **Ausente, dicho en pantalla.** El cliente no emite capacidad de histórico ni pide series a ningún endpoint constatado, y ninguna pantalla de caldera dibuja gráfico alguno; la sección Caldera de 4HEAT (iOS y Mac) dice que no consta vía para leer las series y remite a los gráficos de la oficial, sin repetir el estado actual como si fuera historial. Los metadatos de `realTime` quedan en `raw` sin interpretar por si la nube declara algo ahí | Histórico de sensor/estado de caldera solo cuando conste qué series guarda la nube, su endpoint y su formato/resolución con una cuenta real |
| Pantalla de información | Todos los valores medidos que registra la placa, con los que se quieren ver personalizables | Cuenta en la nube | **Parcial.** Datos (qué es, marca, modelo, categoría, casa, estado, nº de capacidades), sección Caldera y medidas técnicas enseñan lo declarado; no son «todos los valores de la placa» ni se personaliza qué se ve | Completar con lo que el filemap real declare; personalizar la vista es de House Control, no de la cuenta, y debe decirse |
| Notificaciones | Avisos de estado del sistema, por push y correo, también en remoto | Cuenta en la nube en la oficial; para terceros no consta vía | **Parcial, con cierre local 2027-01-01 sobre `e9c83bc`.** Aviso dentro de la app: la alarma afirmativa que declara la cuenta se enseña en rojo en la fila del listado (iOS y Mac) con su código tal cual, actualizada por el sondeo ya existente, sin abrir la caldera; un texto de alarma sin sí/no se enseña neutro y no se afirma bloqueo. Sigue sin haber push ni correo de TiEmme (vía no constatada) ni aviso con la app cerrada | Push/correo solo con vía constatada; probar con caldera real que la alarma del filemap llega así a la fila |
| Compartir la gestión (my4HEAT) | Ver las credenciales de cada dispositivo y enviarlas por correo/mensaje a otro usuario para compartir la gestión | Cuenta en la nube en la oficial | **Ausente, y no se copia tal cual.** House Control no enseña ni envía credenciales del dispositivo; compartir la casa propia es otra cosa y no es compartir la cuenta 4HEAT | Compartir sin enseñar credenciales solo si consta una vía de invitación; mientras, decir que se hace en la oficial |
| Renombrar, icono y complementos | Cambiar nombre e icono del dispositivo y elegir los widgets de su pantalla | Cuenta en la nube en la oficial; no consta vía en el código | **Ausente.** El nombre se lee y se enseña; no se renombra en la cuenta ni se eligen icono o widgets de la oficial. La gráfica propia del plano es otra fila | Renombrar solo con vía constatada; el nombre en la casa propia de House Control no debe fingir que renombra en 4HEAT |
| Eliminar dispositivo | Borrar un módulo configurado de la cuenta | Cuenta en la nube en la oficial | **Ausente.** Desconectar la marca borra credenciales y sesión de este dispositivo, no el módulo de la cuenta; ninguna baja de dispositivo en el puente | No prometerlo sin vía y confirmación; se hace en la oficial |
| Asistencia remota y soporte | Activar la asistencia técnica remota y ver datos del servicio para pedir soporte por correo | Cuenta en la nube en la oficial, según fabricante | **Ausente.** Ni activación de asistencia ni datos de servicio en ninguna pantalla; en algún manual de fabricante la opción ni siquiera está habilitada en su dispositivo | Solo si consta por fabricante; mientras, en la oficial |
| Info de producto, firmware y Wi-Fi | Código de producto de la placa TiEmme, versión de firmware del módulo e información de la red Wi-Fi (esta última solo en la misma red) | Cuenta en la nube para producto/firmware; Wi-Fi solo en local en la oficial | **Parcial.** Modelo y categoría se enseñan en Datos si la cuenta los declara; código de placa, firmware del módulo y red Wi-Fi no constan leídos en el árbol | Enseñar placa y firmware si la cuenta ya los devuelve; la Wi-Fi local no se pide porque la vía es la nube |
| Ajustes de la app oficial | Idioma, tutorial, restaurar la app, versión, descargar el manual, centro de ayuda y termostatos inteligentes vinculados | De la oficial; no consta vía para terceros | **Parcial.** House Control tiene sus propios ajustes y desconexión de la marca, pero no el idioma/tutorial/manual de 4HEAT ni la vinculación de termostatos inteligentes que la oficial enlaza desde su inicio | No copiar ajustes de la oficial; el termostato vinculado, solo si consta qué es y su vía |
| Alexa y Google Home | Encender, apagar y cambiar la consigna por voz y rutinas, vinculando la cuenta 4HEAT | Cuentas de terceros; no consta aquí | **Fuera de alcance** (nada de asistentes de voz, Andres 2027-01-01). Ninguna configuración de voz en el cliente ni en las pantallas; la vinculación se hace en Alexa/Google con la misma cuenta | No prometerlo: se configura en Alexa/Google Home |
| Clima exterior y coordenadas | Widget de tiempo local con coordenadas GPS o manuales del módulo | Cuenta en la nube en la oficial, solo en la misma red según el manual | **Ausente.** Ningún widget de clima ni coordenadas del módulo en el supercomponente | No es función de la caldera: si se enseña clima, que sea el de la casa y dicho como tal |
| Capacidades nuevas o filemap desconocido | Un generador o una placa nueva funciona en la oficial con su mapa de parámetros | Cuenta en la nube; sin filemap confirmado, solo lectura | **Parcial, con cierre local de esta tanda.** Lo desconocido entra genérico de solo lectura o `unknown`; el valor de `realTime` no declarado en el filemap ya no se descarta en silencio (en la cabeza `256a9f8` sí se descartaba): entra `unknown`, el perfil lo conserva en `capacidadesExtra` y el supercomponente (iOS y Mac) lo avisa con código y tipo. Sin filemap confirmado, la sección Caldera avisa expresamente de la solo lectura y de que no se ofrece encendido ni ajustes (`sinMapaConfirmado`). Controlarlo sigue exigiendo su filemap confirmado | Filemaps reales por placa; el aviso sin filemap confirmado queda hecho en local en esta tanda (pendiente de integrar) |
| Elemento gráfico de caldera en el plano | La caldera como elemento gráfico en la habitación, con sus estados y controles al tocarla, y diseño aportado por el usuario para su modelo | De House Control, alimentado por la cuenta | **Parcial.** El panel tiene modelo de caldera (`on`, consigna, temperatura, potencia 0…5, alarma, en línea) y `panel.js` importa `boilerTile`/`boilerSheet`/`boilerStatus`, pero `boiler.js` no viene en el árbol entregado y no se puede verificar la gráfica; en el hub, una caldera directa entra como aire o luz (`ServicioProveedorDirecto`), no como caldera tipada, y el diseño propio del usuario consta como función futura en el plan | Verificar la gráfica con el archivo real, enlazar la familia caldera del proveedor con el elemento del plano sin pasar por aire/luz y guardar el diseño del usuario por modelo o rama |
| Consumo y nivel de pellet | Consumo o nivel de pellet en la app | No consta en las fuentes revisadas | **No consta.** Ni la matriz de familias ni los manuales revisados lo atribuyen a la app; ningún campo de consumo/nivel en el código | No inventarlo: si un filemap lo declara, entrará como medida técnica con su unidad |
| Modo y combustible multifuel | Modo/combustible en quemadores y combis multifuel | Cuenta en la nube según generador; no consta en el código | **No consta.** La rama consta en el catálogo como «pendiente cuenta real» y ningún modo de combustible se mapea en el árbol | Solo con un combi real y su filemap; mientras, genérico o extra con aviso |

### Conteo 4HEAT (31 funciones)

- **Hecho en código (3):** sesión guardada y estado por sondeo,
  encender/apagar con confirmación explícita y temperatura principal
  en la sección Caldera. Todo sin verificar con cuenta ni caldera
  reales y sin el archivo del cliente en el árbol entregado.
- **Parcial (14):** cuenta (entrar sí, crear/recuperar no), encontrar
  módulo ya configurado (ID/PIN opcional, listado automático sin
  verificar), listado de dispositivos, estado y errores, consigna
  (solo con rango declarado), potencia (solo con rango o niveles
  declarados), ACS/buffer y circuitos hydro, presión y medidas
  técnicas, pantalla de información, info de producto/firmware/Wi-Fi,
  ajustes de la app oficial, capacidades nuevas o filemap desconocido
  (aviso de capacidades extra y aviso sin filemap hechos en local en esta tanda, pendientes de integrar) y elemento
  gráfico de caldera en el plano (gráfica no verificable en el árbol) y
  notificaciones (aviso de alarma en la fila del listado en local;
  push/correo de TiEmme sin vía constatada).
- **Cliente sin interfaz (0):** lo que el cliente sabe hacer y no se
  ve no consta en el árbol entregado, porque su archivo no viene en la
  copia; no se cuenta como cliente sin interfaz lo que no se ha podido
  leer.
- **Ausente (11):** añadir un módulo nuevo, desbloquear tras bloqueo,
  menú completo de la placa, Chrono, 24Heating, gráficos e historial,
  compartir la gestión, renombrar/icono/complementos,
  eliminar dispositivo, asistencia remota y soporte y clima exterior/coordenadas.
- **No consta (2):** consumo y nivel de pellet y modo/combustible
  multifuel.
  3 + 14 + 0 + 11 + 2 + 1 fuera de alcance (Alexa/Google) = 31 filas contadas mecánicamente.

### Siguiente paso de mayor valor en 4HEAT

Integrar los cierres locales (potencia/alarma con código unificado
por papel y sin rango inventado, aviso sin filemap, y la tanda de
actuales/historial: fecha de lectura, unidades solo declaradas,
código de alarma conservado, conexión no fingida e historial
declarado ausente sin gráfico), compilar en Xcode y probarlo con
una cuenta y una caldera reales, comprobando el listado automático sin
ID/PIN desde `api/User/Info`, qué papeles, unidades, escalas y rangos
emite un filemap real de aire y otro hydro, qué trae `realTime`
además de `Values` (fecha o conexión propias, si las hay) y la
gráfica `boiler.js` del plano. La alarma en la fila del listado ya
está cerrada en local (tanda sobre `e9c83bc`); el siguiente cierre sin
inventar payload exige cuenta real para constatar formatos:
Chrono/24Heating y gráficos, solo con el formato del filemap y de
las series constatados así. De fondo
quedan el desbloqueo, la asistencia remota y el menú de placa, sin
vía constatada y con confirmación expresa si algún día la hay.

### Fuentes 4HEAT

Manuales y fichas oficiales o de fabricante (URLs literales de la
búsqueda y de las páginas abiertas, 2027-01-01):

- Centro de ayuda oficial de TiEmme, manual 4HEAT (arquitectura
  módulo/nube/app, módulos 4HEAT/Lite/WiKEY/PinKEY, alta con Wi-Fi
  temporal y PIN, encontrar dispositivo, página principal con estados,
  my4HEAT y compartir, ajustes y notificaciones, ajustes del
  dispositivo con asistencia remota/widgets/info/firmware/Wi-Fi,
  Chrono y 24Heating con 3 franjas, gráficos diarios y por periodo,
  pantalla de información, Alexa y Google Home):
  http://www.tiemmeelettronica.com/docs/4heathelpcenter/
- Ficha oficial de TiEmme (app personalizable por fabricante,
  encendido/extinción, temperaturas en tiempo real, Chrono
  diario/semanal/fin de semana y acceso completo al menú del teclado):
  http://www.tiemmeelettronica.com/en/shop/
- Manual de fabricante en español del módulo Wi-Fi para 4HEAT
  (funciones principales, potencia solo en la misma Wi-Fi, consigna de
  agua en hydro y de aire en aire, estados por LED, gestión,
  programación, gráficos, información y menú de potencia/termostato):
  https://www.bronpi.com/downloads/manuales/wifi2.pdf
- Guía Wi-Fi de fabricante en español (encender/apagar, informe de
  errores, potencia, programación diaria/semanal/fin de semana,
  historial gráfico, Alexa y Google):
  https://ecofab.pt/wp-content/uploads/2024/04/WIFI-GUIA-ES-MARIE-ISAAC-ALBERT-NELSON-1524.pdf
- Manual de fabricante que cita encender, apagar o desbloquear el
  sistema desde la gestión 4HEAT:
  https://www.manualslib.es/manual/271767/Grupo-Ignica-Fuoco-Vivo-Teide-9.html?page=33

Del repositorio: `docs/catalogo-ramas-producto.md` (3 ramas, filemaps
`syevo`/`2ways`, 5 papeles semánticos y listado automático como hueco),
`docs/matriz-paridad-familias.md` (sección 11, caldera: combustión,
Chrono, estado/bloqueo, temperaturas técnicas, desbloqueo citado y
presión/consumo de pellet no consta),
`docs/plan-espanol-integraciones-directas.md` (nube de marca blanca en
vez de TCP local, sin mapa confirmado solo lectura, elemento gráfico
de caldera y diseño del usuario como función futura, ID/PIN plegados
opcionales) y `docs/fuentes-home-assistant.md` solo como referencia de
hechos de datapoints locales, sin usar Home Assistant ni la vía local.

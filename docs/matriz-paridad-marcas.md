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
- **Interfaz:** lo que se cierre va en el supercomponente único de su familia
  (`VistaFamiliaDispositivo` en iOS y su gemela de Mac), mostrando solo
  capacidades presentes con sus rangos, sin copiar la interfaz de la marca y
  sin pedir más datos que la app oficial.

### Leyenda de estado

- **Hecho en código**: cliente e interfaz existen; sin verificar con cuenta
  real salvo que se diga lo contrario.
- **Parcial**: existe una parte; la fila dice qué parte falta.
- **Cliente sin interfaz**: el cliente lo sabe hacer pero ninguna pantalla lo
  ofrece; para el usuario es como si no existiera.
- **Ausente**: buscado en el código y no está.
- **No consta**: la función o su vía no consta en las fuentes revisadas.

## Índice de marcas (orden de Andres)

| # | Marca | Estado de su sección |
|---|---|---|
| 1 | Ring | Sección completa abajo, verificada contra la cabeza `06cef1e`; instantánea/historial/última grabación hechos en local el 2027-01-01, pendientes de push y de cuenta real |
| 2 | Xiaomi | Sección completa abajo, verificada contra la cabeza `06cef1e`; acciones MIoT con botón hechas en local el 2027-01-01, pendientes de push y de cuenta real |
| 3 | Aqara | Pendiente |
| 4 | Roborock | Pendiente |
| 5 | Philips Hue | Pendiente |
| 6 | Tapo | Pendiente |
| 7 | Tuya | Pendiente |
| 8 | SmartThings | Pendiente |
| 9 | Ariston NET | Pendiente |
| 10 | 4HEAT | Pendiente |

---

## 1. Ring

Verificado contra el código en la cabeza `06cef1e6d536e0eacb9e9ba8e96b427b96a992f4`
(rama `espanol-integraciones-directas`). Archivos descargados y comprobados
por blob SHA contra el remoto: `core/Sources/HouseProviders/Ring.swift`
(883 líneas), `Familias.swift`, `Capacidades.swift`,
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

| Función de la app Ring | Qué hace | ¿Se puede aquí? | Estado verificado contra el código | Qué falta |
|---|---|---|---|---|
| Inicio de sesión y verificación en dos pasos | Entrar con correo y contraseña; código de seis dígitos por SMS, app de autenticación o WhatsApp al entrar en un dispositivo nuevo | Cuenta en la nube, con identidad de la app oficial; se pide lo mismo que en la app oficial | **Hecho en código.** `RingProvider.login(username:password:code:)` (`Ring.swift:257`): `grant_type=password` contra `https://oauth.ring.com/oauth/token`; HTTP 412 → `RingError.necesitaCodigoVerificacion` y reintento con cabeceras `2fa-support`/`2fa-code`. Interfaz: correo, contraseña y código en `ios/Sources/ProveedoresDirectosView.swift:461` y gemela de Mac `:514`; orquestación en `GestorProveedores.conectarRing` (`GestorProveedores.swift:1083`) | Probar con cuenta real; aprobación por notificación push y clave de acceso de la app oficial: no consta vía y no están |
| Sesión guardada y renovación | No volver a pedir la contraseña en cada arranque | Cuenta en la nube | **Hecho en código.** `connect()`/`refreshAccessToken()` (`Ring.swift:280`, `:312`) con `grant_type=refresh_token`; cada rotación se persiste vía `onSessionUpdated` (`RingSession` con refresh token + `hardwareID`); la contraseña no se guarda (`CredencialesRing` solo guarda el identificador de hardware, `CredencialesProveedores.swift:151`); sesión creada con `POST /clients_api/session` (`Ring.swift:297`) | Probar con cuenta real que la rotación sobrevive a reinicios sin llenar los dispositivos autorizados |
| Listado de dispositivos | Ver todos los dispositivos de la cuenta: videotimbres, cámaras, Chime, Intercom y compartidos | Cuenta en la nube | **Hecho en código.** `discoverDevices()` (`Ring.swift:366`): `GET /clients_api/ring_devices`, itera todas las categorías que devuelva la cuenta sin lista cerrada (`doorbots`, `authorized_doorbots`, `stickup_cams`, `chimes`, `other` y cualquier categoría nueva entra como genérica) y mapea capacidades en `makeRecord` (`:405`) | Probar con cuenta real; las categorías sin mapeo (Alarm, Smart Lighting) entran sin control, ver filas de abajo |
| Ubicaciones | Agrupar dispositivos por ubicación/casa y cambiar entre ubicaciones | Cuenta en la nube | **Parcial.** Solo se guarda el identificador crudo: `homeName` = `location_id` tal cual (`Ring.swift:496`); no hay llamada de ubicaciones en todo `Ring.swift` (buscado «location»: solo esa línea) | Resolver el nombre de la ubicación y agrupar por ella; hoy la casa propuesta puede enseñar un número |
| Vídeo en directo | Ver el directo del videotimbre o la cámara hasta 10 minutos, sin suscripción | Cuenta en la nube, pero es WebRTC con señalización propia de Ring; identidad de la app oficial | **Ausente, y dicho en la interfaz.** `videoURL(for:)` lanza `RingError.videoEnDirectoPendiente` (`Ring.swift:628`); la pantalla de familia pide la URL y enseña el error (`VistaFamiliaDispositivo.swift:107` y `cargarVideo()`), y el texto de conexión avisa «pero no vídeo en directo» (`ProveedoresDirectosView.swift:687`). `FormatoVideo.esperado(marca: .ring)` declara `.webRTC` (`VariantesCamara.swift:35`) | Implementar la señalización WebRTC de Ring y el reproductor; es el hueco mayor de la marca |
| Intercomunicador (hablar y escuchar) | Comunicación bidireccional durante el directo; en Ring Intercom, hablar con la visita | Cuenta en la nube, atado al directo WebRTC | **Ausente.** Sin directo no hay audio; buscado en `Ring.swift` y en las vistas de familia: ningún símbolo de audio/intercomunicación salvo la apertura de puerta (fila siguiente). La variante se declara «por declarar» (`VariantesCamara.swift`, `intercomunicacion`) | Va con el directo WebRTC; en Intercom de audio, su canal propio: no consta vía en las fuentes revisadas |
| Abrir la puerta con Ring Intercom | Abrir la entrada del edificio desde la app | Cuenta en la nube | **Hecho en código.** Capacidad `.lock(code: "ring_intercom_open")` si el dispositivo es intercom (`Ring.swift:476`) y acción `setLock(false)` → `openIntercom` (`:731`): `PUT /commands/v1/devices/<id>/device_rpc` con `unlock_door`, exigiendo código de resultado 0; cerrar se rechaza con error claro. Se ofrece como interruptor de cerradura en la pantalla de familia (`VistaFamiliaDispositivo.swift`, sección `resto`) | Probar con un Intercom real; el interruptor genérico «Cerrada» no es la mejor forma de enseñar «abrir puerta» una sola vez |
| Instantánea | Ver una imagen reciente del dispositivo sin abrir el directo | Cuenta en la nube | **Hecho en código en local, pendiente de push y de cuenta real** (2027-01-01, sobre la cabeza `06cef1e`; aún no subido). `snapshot(deviceID:)` sigue pidiendo `GET https://app-snaps.ring.com/snapshots/next/<id>` con respaldo `GET /clients_api/snapshots/image/<id>`, y ahora entra por la vía genérica `DeviceProvider.snapshotImage(deviceID:)` (default `nil` en `Proveedor.swift`), puente `GestorProveedores.instantanea` y sección «Instantánea y eventos» en `VistaFamiliaDispositivo` (iOS) y `VistaFamiliaDispositivoMac` (Mac), solo si la capacidad `.doorViewer` declara `hasSnapshot`. Se enseña la hora de carga y se avisa de que puede ser la última imagen guardada por la cuenta | Subirlo (push pendiente de aprobación), compilar en Xcode y probarlo con cuenta Ring real; sin eso no está verificado contra la nube |
| Historial de eventos | Lista y cronología de timbres, movimientos y demás eventos, con filtros | Cuenta en la nube; los vídeos grabados exigen suscripción Ring (hasta 180 días) | **Hecho en código en local, pendiente de push y de cuenta real** (2027-01-01, sobre `06cef1e`; aún no subido). Ring emite `.doorViewer(hasEventHistory: true, hasSnapshot: true)` para familias de vídeo (`doorbots`, `authorized_doorbots`, `stickup_cams`) e Intercom con vídeo, e implementa `DeviceProvider.doorEvents(deviceID:query:)` mapeando `history(deviceID:limit:)` (`GET /clients_api/doorbots/<id>/history`) a `DoorEvent` sin inventar campos: la fecha solo se acepta si consta en el payload en formato conocido (ISO 8601 o epoch, claves `created_at` y equivalentes) y un evento sin fecha legible se descarta de la lista. Puente `GestorProveedores.eventosPuerta`; la pantalla de familia (iOS y Mac) lista los últimos 30 días con tipo en español (timbre/movimiento/apertura/otro) y hora, y el vacío avisa de que sin plan de grabación puede no haber historial o de que la fecha no se haya podido leer | Subirlo, compilar y probar con cuenta real qué formato de fecha devuelve hoy Ring (si no es ninguno de los conocidos, la lista saldrá vacía y habrá que ajustar el parseo con evidencia); filtros por tipo como en la app oficial: no están |
| Grabaciones (ver el vídeo de un evento) | Reproducir, compartir y guardar los vídeos de eventos con plan Ring | Cuenta en la nube con suscripción Ring del usuario | **Parcial, en local y pendiente de push y de cuenta real** (2027-01-01, sobre `06cef1e`). `lastRecordingURL(deviceID:)` (solo la última, vía `GET /clients_api/dings/<id>/share/play`) es ahora requisito genérico de `DeviceProvider` con default `nil`, con puente `GestorProveedores.ultimaGrabacionURL` y botón «Ver última grabación» en la pantalla de familia (iOS y Mac) solo si la cuenta declara grabación (`features.show_recordings`); si la cuenta no devuelve URL se dice que puede faltar el plan o no haber eventos grabados. Sin reproducción de eventos concretos del historial | Subirlo, compilar y probar con cuenta real con plan; reproducir la grabación de cada evento cuando conste su vía; compartir/guardar: no consta vía revisada |
| Notificaciones de movimiento y timbre | Avisos en el teléfono cuando llaman o hay movimiento; llamadas de timbre a pantalla completa con plan | Cuenta en la nube; el push exige registrar el cliente en el servicio de notificaciones de Ring | **Ausente.** Hay sondeo interno `pollEvents()` (`Ring.swift:522`, `GET /clients_api/dings/active`, intervalo mínimo 60 s) pero su resultado se descarta en `refresh` (`_ = try? await pollEvents()`, `:394`) y no llega a ninguna pantalla ni notificación. El push es solo contrato: `RingPushEventSource` e `ingestPushEvent` (`:164`, `:536`), sin implementación | Primero enseñar los eventos sondeados dentro de la app; el push real, después y con su registro. Sin esto, House Control no avisa de una llamada |
| Zonas de movimiento | Hasta tres zonas por dispositivo para detectar solo donde importa | Cuenta en la nube | **Ausente.** Buscado «zone» en `Ring.swift`: nada. Tampoco hay editor de zonas en la pantalla de familia | Leer y editar zonas sobre la instantánea; exige conocer el formato de ajustes de la cuenta, hoy no consta en el código |
| Ajustes de movimiento | Activar/desactivar detección, sensibilidad, frecuencia, alertas inteligentes (personas/paquetes/vehículos), horarios de silencio | Cuenta en la nube; alertas inteligentes con plan Ring | **Parcial.** Solo encender/apagar detección: capacidad `.camera(motionDetection:)` desde `settings.motion_detection_enabled` (`Ring.swift:421`) y acción `setCameraMotionDetection` con `PATCH /devices/v1/devices/<id>/settings` (`:666`), con interruptor en la pantalla de familia. Sensibilidad, frecuencia, alertas inteligentes y horarios: buscados en `Ring.swift`, no están | Sensibilidad y demás ajustes cuando conste su formato en la cuenta; no inventar rangos |
| Sirena | Activar la sirena de la cámara desde la app (25 s en el directo oficial) | Cuenta en la nube | **Hecho en código, como genérico.** Capacidad `ring_siren` si la cuenta declara `siren_status` (`Ring.swift:440`) y acción `PUT .../siren_on?duration=30` / `siren_off` (`:647`). En la interfaz cae en «Más controles» con la etiqueta cruda `ring_siren` (`VistaFamiliaDispositivo.swift:585`, `genericos`), no en la sección Sirena de la familia, porque no se emite la capacidad `.siren` tipada | Emitir la capacidad de sirena tipada para que salga en su sección con nombre legible y confirmación; probar duración real con cuenta |
| Luz / foco | Encender el foco de las cámaras Floodlight/Spotlight | Cuenta en la nube | **Hecho en código.** Capacidad `.power(code: "ring_light")` si la cuenta declara `led_status` (`Ring.swift:437`) y acción `PUT .../floodlight_light_on|off` (`:639`); se ofrece como interruptor de encendido de la familia | Probar con cuenta real; ajustes de luz por movimiento de la app oficial: no están y no consta su formato |
| Respuestas rápidas | Contestador del videotimbre/Intercom: mensaje preestablecido y buzón de la visita; también reproducirlas en el directo | Cuenta en la nube; sin suscripción para activarlas, grabación de la visita con plan | **Ausente.** Buscado «quick» en `Ring.swift`: nada; ninguna pantalla las menciona | Activar/desactivar, mensaje y tiempo de respuesta (inmediato o 2–20 s según la ayuda oficial) cuando conste el formato en la cuenta |
| Modos y Ring Alarm | Modos desarmado/en casa/fuera para alarma, cámaras y timbres; armar/desarmar, sensores, retrasos, programaciones | Cuenta en la nube; modos y armado digital con suscripción Ring | **Ausente.** Buscado «alarm» y «mode» en `Ring.swift`: nada. Si la cuenta lista la base o sensores, entran como categoría sin mapeo y capacidad `unknown` (`makeRecord`, `:486`), sin control. Coincide con `docs/catalogo-ramas-producto.md`: Alarm y Smart Lighting pendientes | Familia/capacidad de alarma con modos y sensores; es trabajo grande y exige cuenta con Alarm para verificar |
| Smart Lighting | Luces y sensores exteriores con bridge | Cuenta en la nube | **Ausente.** Sin mapeo en `Ring.swift`; entrarían como `unknown` si la cuenta los lista | Mapear cuando conste cómo los lista la cuenta; hoy no consta en el código |
| Batería y salud del dispositivo | Nivel de batería, fuente de alimentación, intensidad de señal, estado, reinicio, prueba wifi | Cuenta en la nube | **Parcial.** Batería (mínimo de `battery_life`/`battery_life_2`, `Ring.swift:430` y `:507`), señal wifi en dBm desde `health.latest_signal_strength` (`:433`) y en línea/fuera de línea (`:499`), enseñados en «Datos» de la familia. Fuente de alimentación, solar, MAC, reinicio y prueba wifi: no están | Completar la salud con lo que la cuenta ya devuelve en `health`/`raw` sin pedir nada nuevo; aviso de batería baja propio |
| Chime (vincular, tonos, volumen, posponer) | Que suene en casa al llamar o detectar movimiento; tono por evento, volumen y silencio temporal | Cuenta en la nube | **Parcial.** Volumen del Chime 0–11 con rango declarado (`Ring.swift:456`) y escritura validada (`setVolume`, `:701`); prueba de sonido `play_sound?kind=ding|motion` como enum genérico `ring_chime_sound` (`:471`, `:683`), con etiqueta cruda en «Más controles». Vincular Chime a timbres/cámaras, elegir tono por evento y posponer: no están | Vinculación y tonos cuando conste el formato; nombre legible para la prueba de sonido |
| Volumen del timbre y chime interior | Volumen del sonido del timbre en el dispositivo; activar el timbre interior de la casa | Cuenta en la nube | **Parcial.** `ring_volume` desde `settings.doorbell_volume` **sin rango declarado** (`Ring.swift:452`, `range: nil`): la interfaz cae al deslizador por defecto 0–100 (`VistaFamiliaDispositivo.swift:596`), un rango inventado que puede mandar valores fuera de lo que Ring espera; la escritura solo valida que no sea negativo (`:713`). Chime interior `ring_in_home_chime` hecho como genérico (`:462`, `:655`), con etiqueta cruda | Declarar el rango real del volumen del timbre o no enseñar deslizador hasta conocerlo; etiquetas legibles |
| Compartir usuarios y permisos | Invitar a familiares/amigos/instaladores con niveles limitado/estándar/avanzado por ubicación y dispositivo | Cuenta en la nube | **Ausente.** Ninguna llamada de usuarios/permisos en `Ring.swift`. Lo compartido *con* el usuario sí se lista (`authorized_doorbots`), pero no se puede invitar ni cambiar permisos desde aquí | Invitar y gestionar permisos; mientras tanto, decir en la interfaz que se hace en la app de Ring |
| Añadir un dispositivo nuevo | Configurar un timbre/cámara/Chime nuevo guiado por la app, con su wifi y ubicación | No consta vía con la cuenta: exige proximidad y aprovisionamiento de la app oficial | **Ausente.** Ningún flujo de alta en el código descargado; House Control solo lee la cuenta ya configurada | No prometerlo: guiar a darlo de alta en la app de Ring y que aparezca aquí al refrescar |

### Conteo Ring (24 funciones)

- **Hecho en código (9):** inicio de sesión con 2FA, sesión guardada,
  listado de dispositivos, abrir puerta Intercom, sirena, luz/foco, chime
  interior, instantánea e historial de eventos. Las dos últimas, hechas en
  local el 2027-01-01 sobre `06cef1e` y **pendientes de push**. Todo sin
  verificar con cuenta real.
- **Parcial (6):** ubicaciones, ajustes de movimiento, batería/salud, Chime,
  volumen del timbre, grabaciones (solo la última, en local y pendiente de
  push).
- **Cliente sin interfaz (0):** instantánea, historial y última grabación
  ya tienen pantalla en local; falta subirlo y probarlo.
- **Ausente (9):** vídeo en directo, intercomunicador de audio,
  notificaciones, zonas de movimiento, respuestas rápidas, modos/Ring Alarm,
  Smart Lighting, compartir usuarios, añadir dispositivo.

### Siguiente paso de mayor valor en Ring

Instantánea, historial y última grabación ya están cableados **en local**
(2027-01-01, sobre `06cef1e`): falta aprobar el push pendiente de esta
matriz, subir ese cambio en un commit independiente, compilar en Xcode y
probarlo con una cuenta Ring real (en especial el formato de fecha de los
eventos). El siguiente cierre de mayor valor en Ring es enseñar dentro de
la app los eventos sondeados (`pollEvents`, hoy descartados en `refresh`)
para que una llamada se vea sin abrir la app oficial; el vídeo en directo
WebRTC vale más a la larga, pero es trabajo grande y frágil, y va después.
Pendientes menores ya señalados: etiquetas legibles para los genéricos
`ring_*` (hoy se enseña el código crudo en «Más controles», sirena
incluida) y rango real o sin deslizador para `doorbell_volume`.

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

Verificado contra el código en la cabeza `06cef1e6d536e0eacb9e9ba8e96b427b96a992f4`
(rama `espanol-integraciones-directas`). Además del subconjunto ya descargado
para Ring, se descargaron en esta pasada `core/Sources/HouseProviders/Xiaomi.swift`
(1359 líneas, blob `3e167e4ada952a2e9d7bca884c595ae03f3d2dc1`, comprobado
local = remoto) y `Casas.swift` (blob `4ac2450e310c87c720c7ebe4f6931d5080a37cbd`,
comprobado). Sin cuenta Xiaomi real: **nada de lo siguiente está verificado
contra la nube de Xiaomi**, solo contra el código, y sin compilar aquí (no hay
`swiftc` ni `xtool` en esta máquina, comprobado).

Hecho de partida: Xiaomi no ofrece a terceros una API de cuenta de usuario
equivalente a Mi Home en las fuentes revisadas. El cliente habla con la nube
privada de la cuenta (`account.xiaomi.com` y `*.api.io.mi.com` por región,
`Xiaomi.swift:18` y `:1049`) con identidad de cliente inyectada y vacía por
defecto (`XiaomiClientIdentity`, `:45`; `CredencialesXiaomi.idCliente`): es
«cuenta en la nube» con identidad necesaria/no oficial, no con identidad
propia concedida. La especificación MIoT de cada modelo se descarga en tiempo
de ejecución de `miot-spec.org` (`:90`, `loadSpec` `:724`), así que el control
depende de lo que declare esa especificación, no de una lista de modelos.

| Función de la app Xiaomi Home | Qué hace | ¿Se puede aquí? | Estado verificado contra el código | Qué falta |
|---|---|---|---|---|
| Inicio de sesión | Entrar con la cuenta Xiaomi (correo, teléfono o ID) y contraseña; captcha o código solo si Xiaomi lo exige | Cuenta en la nube, identidad necesaria (cliente no oficial inyectado); se pide lo mismo que en la app oficial | **Hecho en código.** `XiaomiProvider.login(username:password:captcha:code:region:)` (`Xiaomi.swift:480`): `pass/serviceLogin` previo + `pass/serviceLoginAuth2`, captcha/código como estados sin bucle; orquestación `GestorProveedores.conectarXiaomi` (`GestorProveedores.swift:1016`) e interfaz usuario/contraseña en iOS (`ProveedoresDirectosView.swift:438`) y Mac. Teléfono español sin prefijo se normaliza a +34 (`normalizarUsuario`, `:587`) | Probar con cuenta real; sin identidad de cliente válida puede fallar el login y hay que decirlo, no fingirlo |
| Entrada por QR | Escanear con Mi Home un QR mostrado en otro dispositivo | Cuenta en la nube; solo tiene sentido con segundo dispositivo | **Hecho en código como alternativa en Mac.** `beginQRLogin`/`completarLoginQR` (`Xiaomi.swift:417`, `:442`), `conectarXiaomiQR`/`completarQRXiaomi` en el gestor (`:1079`, `:1105`) y pantalla QR solo en Mac; en iPhone no se ofrece porque no se puede escanear a sí mismo | Probar con cuenta real |
| Sesión guardada | No volver a pedir la contraseña en cada arranque | Cuenta en la nube | **Hecho en código.** Sesiones persistidas por callback (`XiaomiSession` con token y secreto por región, `:112`), contraseña nunca guardada (`CredencialesXiaomi` solo usuario/regiones/identidad); `connect()` reanuda (`:351`). No hay renovación automática: si caduca, `sesionCaducada` y a reconectar (`cloud`, `:1049`) | Probar caducidad real; renovación sin contraseña si la nube la permite: no consta |
| Multirregión | La app oficial trabaja en una región cada vez; los dispositivos de otra región no aparecen hasta cambiarla | Cuenta en la nube; aquí se puede mejorar: misma cuenta, sesión por región a la vez | **Hecho en código, mejor que la oficial.** Ocho regiones (`XiaomiRegion`, `:18`), una sesión por región (`sessions`, `regionStates`), `anadirRegion` sin reintroducir contraseña (`:363`), clave de dispositivo `región|did` (`XiaomiRawDevice.key`, `:261`), cada acción enruta a la región del dispositivo (`cloud(region:)`) y una región caída no tumba las demás (`discoverDevices`, `:651`). Interfaz: región principal + «buscar en todas» en iOS/Mac | Probar con cuenta con dispositivos en dos regiones; que una región pida captcha/código no debe bloquear las demás (en código no bloquea) |
| Listado de dispositivos | Ver todos los dispositivos de la cuenta y su estado en tiempo real | Cuenta en la nube | **Hecho en código.** `discoverDevices` (`:651`) + `deviceList` (`app/home/device_list`, `:694`) por región, deduplicado por `región|did`; estado por sondeo de propiedades legibles en lote (`refresh`, `app/miotspec/prop/get`, `:804`) con presupuesto de peticiones y backoff por región | Probar con cuenta real qué devuelve el listado (nombres de casa/habitación, en línea); tiempo real es sondeo, no push |
| Casas y habitaciones | Organizar por hogares y habitaciones; varios hogares por cuenta | Cuenta en la nube para leer la propuesta; la organización propia es local a House Control | **Parcial.** Se leen `home_name`/`room_name` si el listado los trae (`:711`) y entran como propuesta editable en las casas propias multifabricante (`Casas.swift`, `importarPropuesta` `:310`); no se escribe casa/habitación en la cuenta Xiaomi (buscado en `Xiaomi.swift`: ninguna llamada de casas) | Confirmar con cuenta real si el listado trae casa/habitación; escribir en la cuenta solo si constara la vía |
| Añadir un dispositivo nuevo | Alta guiada por wifi/Bluetooth/QR, con su red y habitación | No consta vía con la cuenta: exige proximidad y aprovisionamiento de la app oficial | **Ausente.** Ningún flujo de alta en `Xiaomi.swift` ni en las pantallas de conexión; solo se lee la cuenta ya configurada | No prometerlo: guiar a darlo de alta en Xiaomi Home y que aparezca aquí al refrescar |
| Control de propiedades del dispositivo | Ajustar todo lo que el modelo declara: encendido, niveles, modos y ajustes propios | Cuenta en la nube vía MIoT-Spec del modelo | **Parcial.** Escritura validada por rango contra la especificación (`perform` `:877`, `write` `app/miotspec/prop/set` `:940`); mapeo semántico solo para encendido, brillo, temperatura de color, temperatura, humedad, batería, presencia, energía instantánea y algún electrodoméstico (`capability`, `:1239`), el resto genérico en «Más controles» con título ya legible en local (sin prefijo `siid:piid:`). Dos defectos verificados: los modos enumerados guardan la descripción pero no el valor numérico (`parseSpec`, `:774`), así que el selector puede no casar con el valor actual y escribir texto donde MIoT espera número (`perform .genericEnum`, `:925`); y un número genérico sin rango declarado cae al deslizador 0–100 de la vista, un rango no declarado | Arreglar enumerados conservando valor+descripción y escribir el valor; no enseñar deslizador sin rango declarado. Es el siguiente cierre de mayor valor |
| Acciones del dispositivo | Ejecutar acciones propias del modelo: iniciar/pausar limpieza, volver a la base, alimentar, etc. según declare | Cuenta en la nube vía acción MIoT | **Hecho en código en local, pendiente de push y de cuenta real** (2027-01-01, sobre `06cef1e`; aún no subido). El cliente ya sabía ejecutarlas (`runAction`, `app/miotspec/action`, `:973`) y las emitía como texto genérico escribible (`providerDevice`, `:1214`), pero la pantalla solo las pintaba como dato. Ahora «Más controles» en `VistaFamiliaDispositivo` (iOS) y su gemela de Mac muestra un botón por acción declarada, con confirmación previa y título legible; el código `action:siid:aiid:nombre` no cambia | Subirlo, compilar y probar con cuenta real; acciones que exijan argumentos de entrada seguirán fallando con error visible (se envía `in: []`, `:973`), y nombres de acción en inglés de la especificación sin traducir |
| Luz | Encendido, brillo, temperatura de color, color y escenas de luz según modelo | Cuenta en la nube | **Parcial.** Encendido/brillo/temperatura de color semánticos con rango de la especificación (`capability`, `:1243`); si la especificación no da rango se inventa 0–100 / 1700–6500 K por defecto. Color: no hay caso semántico en `capability` (buscado «color» en `Xiaomi.swift`: solo temperatura de color), cae a genérico. Escenas de luz: no están | Color semántico cuando conste su formato MIoT en un modelo real; quitar rangos por defecto no declarados |
| Clima y ventilador | Aire acondicionado (consigna, modo, ventilador), ventilador (velocidad, oscilación), purificador/humidificador | Cuenta en la nube | **Parcial.** Todo llega como propiedades genéricas MIoT: no se emite capacidad de termostato ni de ventilador en `capability`/`providerDevice` (buscado en `Xiaomi.swift`), así que no hay sección Clima/Ventilador de la familia y los modos sufren el defecto de enumerados de arriba | Mapear consigna/modo/velocidad a las capacidades de familia usando solo lo declarado, tras arreglar enumerados |
| Enchufe y energía | Encendido, horarios y estadística de consumo en modelos compatibles | Cuenta en la nube | **Parcial.** Encendido semántico y potencia instantánea si la especificación declara `electric-power`/`power-consumption` (`capability`, `:1277`); consumo acumulado e histórico: `history()` no está implementado en `XiaomiProvider` (hereda el `nil` de `Proveedor.swift`), buscado en `Xiaomi.swift` | Histórico de energía si la cuenta lo expone por una vía que conste; hoy no consta en el código |
| Cámara: controles | Privacidad/reposo, visión nocturna, detección de movimiento/personas y seguimiento según modelo | Cuenta en la nube vía MIoT | **Parcial.** Capacidad de cámara con privacidad, nocturna (`night-shot` 0/2), movimiento y seguimiento humano/movimiento si la especificación los declara (`providerDevice`, `:1185`; `perform`, `:891`); grabación siempre `nil` y reposo solo si coincide con `privacy` | Probar con cámara real qué propiedades declara su especificación; sensibilidad y zonas: no están |
| Cámara: vídeo en directo | Directo, captura y llamada bidireccional en la app oficial | Cuenta en la nube solo si el modelo declara HLS; el resto es P2P cifrado (MISS) | **Parcial.** `videoURL` (`:1024`) pide la acción `start-hls-stream` si la especificación la declara y devuelve su URL; si no, error claro `videoPendienteP2P`. Sin captura/instantánea (`snapshotImage` no implementado, hereda `nil`) y sin audio bidireccional (buscado en `Xiaomi.swift`: ningún símbolo de audio) | Directo P2P MISS es el hueco mayor de la marca; instantánea solo si constara vía en la cuenta |
| Cámara PTZ | Girar/inclinar, seguir movimiento y calibrar | Cuenta en la nube si hay acción MIoT; el movimiento real de muchos modelos va por la sesión de vídeo | **Parcial.** Seguimiento y calibración (`ptz-calibrate`) si se declaran (`providerDevice`, `:1205`); mover usa acción MIoT `ptz-move` y afines si existe y, si no, error explícito de que va por MISS (`moverPTZ`, `:1007`). Sin presets salvo «Calibrar» | Va con el directo P2P; presets solo si la especificación los declara |
| Grabaciones y reproducción | Reproducir historial de microSD o nube (Xiaomi Home Secure), eventos y descarga | Nube con suscripción o tarjeta en la cámara; vía para terceros no consta | **Ausente.** `lastRecordingURL` no implementado (hereda `nil`), sin eventos de cámara (`doorEvents` hereda vacío) y ninguna llamada de grabación en `Xiaomi.swift` (buscado «record», «playback», «cloud» de vídeo: solo el transporte genérico) | No prometerlo sin vía constatada; decir en la interfaz que se ve en Xiaomi Home |
| Aspirador | Iniciar/pausar/base, succión, fregado, mapa con habitaciones/zonas, historial y horarios | Cuenta en la nube para control básico; mapa cifrado sin vía constatada | **Parcial.** Sin capacidad de aspirador emitida (buscado `VacuumState` en `Xiaomi.swift`: no está): estado y ajustes como genéricos MIoT y acciones (iniciar/base si se declaran) ahora con botón en local. Mapa, habitaciones, zonas e historial: ausentes, coincide con `docs/catalogo-ramas-producto.md` («mapa cifrado pendiente») | Sección Aspirador de la familia desde lo declarado; mapa solo con vía constatada y cuenta real |
| Cerradura y acceso | Estado, eventos y gestión de huella/PIN/tarjeta según modelo | Cuenta en la nube para estado; credenciales exigen proximidad/identidad, no consta vía | **Parcial.** Sin capacidad de cerradura emitida (buscado `.lock` en `Xiaomi.swift`: no está): lo que declare la especificación entra genérico, incluidas acciones ahora con botón y confirmación. Credenciales: ausentes | Mapear estado sin tocar credenciales; nunca desbloquear sin confirmación (ya la hay en acciones) |
| Sensores e historial | Temperatura, humedad, movimiento, contacto, fugas y sus gráficas/eventos | Cuenta en la nube para el valor actual | **Parcial.** Temperatura/humedad/presencia/batería semánticos si se declaran (`capability`, `:1255`); resto genérico. Historial y eventos: `history()`/`presenceEvents()` no implementados (heredan vacío), buscado en `Xiaomi.swift` | Historial solo si la cuenta lo expone por vía constatada |
| Automatización y escenas | Tareas inteligentes y escenas entre dispositivos, por hora, ubicación, sensor o estado | Cuenta en la nube en la oficial; vía para terceros no consta en las fuentes revisadas | **Ausente.** `deviceAutomations` no implementado (hereda vacío) y ninguna llamada de escenas/automatización en `Xiaomi.swift` (buscado «scene», «automation»: nada). Las automatizaciones propias de House Control entre marcas son otro sistema y no se cuentan aquí | No inventar el formato: o vía constatada o automatización propia de House Control, diciendo que no es la de Xiaomi |
| Horarios y temporizador | Encender/apagar y tareas a horas fijas por dispositivo | Cuenta en la nube en la oficial; no consta vía | **Ausente.** Buscado «timer», «schedule», «horario» en `Xiaomi.swift`: nada. Si un modelo declara una propiedad de temporizador, entra genérica sin semántica de horario | Igual que automatización: sin formato constatado no se escribe |
| Notificaciones | Avisos de movimiento, puerta, batería y eventos en el teléfono | Push exige registrar el cliente en Xiaomi; no consta vía | **Ausente.** Sin registro push ni eventos sondeados visibles para Xiaomi (buscado «notification» en `Xiaomi.swift`: solo la URL de código de login). El sondeo de estado no genera avisos | Primero avisos dentro de la app desde el sondeo, si se decide; push real sin vía constatada no se promete |
| Compartir dispositivos y hogar | Compartir con familia por cuenta Xiaomi y control multipersona | Cuenta en la nube en la oficial; no consta vía | **Ausente.** Ninguna llamada de compartir en `Xiaomi.swift` (buscado «share»: nada). Lo compartido *con* el usuario puede venir en el listado, sin distinguirlo | Decir que se comparte en Xiaomi Home; invitar desde aquí solo con vía constatada |
| Renombrar, mover y eliminar en la cuenta | Cambiar nombre/habitación del dispositivo y darlo de baja | Cuenta en la nube en la oficial; no consta vía | **Ausente en la cuenta.** Buscado en `Xiaomi.swift`: ninguna escritura de nombre/baja. En House Control sí se puede reorganizar en casas propias sin tocar la cuenta (`Casas.swift`) | No confundir organización propia con la de la cuenta en la interfaz |
| Firmware | Ver versión y actualizar el dispositivo desde la app | Cuenta en la nube en la oficial; no consta vía segura para terceros | **Ausente.** Buscado «firmware» en `Xiaomi.swift`: nada | Guiar a Xiaomi Home; actualizar firmware sin vía constatada sería irresponsable |
| Voz y terceros | Alexa, Google Assistant y otros enlaces desde la cuenta | Acuerdo/identidad de cada tercero | **Ausente y fuera de alcance.** Ningún enlace en el código; House Control no sustituye el enlace de la cuenta Xiaomi con Alexa/Google | Decirlo si se pregunta; no es función cerrable aquí |

### Conteo Xiaomi (26 funciones)

- **Hecho en código (5):** inicio de sesión, entrada por QR en Mac, sesión
  guardada, multirregión simultánea y listado de dispositivos. Aparte,
  **acciones del dispositivo hechas en local** el 2027-01-01 y pendientes de
  push, contadas en su fila. Todo sin verificar con cuenta real.
- **Parcial (11):** casas/habitaciones, control de propiedades, luz, clima y
  ventilador, enchufe y energía, controles de cámara, vídeo en directo, PTZ,
  aspirador, cerradura y sensores.
- **Cliente sin interfaz (0):** las acciones MIoT ya tienen botón en local;
  falta subirlo y probarlo.
- **Ausente (9):** añadir dispositivo, grabaciones, automatización/escenas,
  horarios, notificaciones, compartir, renombrar/eliminar en la cuenta,
  firmware y voz/terceros. La fila de acciones queda entre hecho-en-local y
  parcial hasta probarla: 5 + 1 + 11 + 9 = 26.

### Siguiente paso de mayor valor en Xiaomi

Subir en commit independiente lo de esta pasada (botones de acción MIoT y
títulos legibles, iOS y Mac), compilar en Xcode y probarlo con una cuenta
Xiaomi real, idealmente con dispositivos en dos regiones. El siguiente cierre
es arreglar los modos enumerados MIoT conservando valor y descripción
(`parseSpec`/`capability`/`perform .genericEnum` en `Xiaomi.swift`): sin eso,
modos de clima, ventilador, aspirador y luz pueden no casar ni escribir bien,
y es cerrable sin inventar payload porque el valor ya viene en la
especificación y hoy se descarta. Después, no enseñar deslizador genérico sin
rango declarado. El directo P2P MISS vale más a la larga, pero es trabajo
grande y va después.

### Fuentes Xiaomi

Ayuda, producto y ficha oficiales (URLs literales de la búsqueda, 2027-01-01):

- Ficha oficial Xiaomi Home (añadir, controlar, compartir, tareas inteligentes, cámara, luz, clima, ventilador, enchufe): https://play.google.com/store/apps/details?id=com.xiaomi.smarthome&hl=es_PR
- Escenas/automatización, compartir y horarios de aire acondicionado: https://www.mi.com/global/support/faq/details/KA-592518/
- Cámara C300: directo, PTZ, reproducción microSD/nube, vigilancia y notificaciones: https://www.mi.com/uk/support/faq/details/KA-130637/
- Xiaomi Home Secure (grabación en la nube con suscripción): https://www.mi.com/global/support/faq/details/KA-535370/
- Cámara C201: directo, seguimiento, línea de tiempo y almacenamiento: https://www.mi.com/uk/product/xiaomi-smart-camera-c201/
- Aspirador H50 Pro: mapa editable, modos y firmware desde la app: https://www.mi.com/my/support/faq/details/KA-673648/
- Aspirador X20 Pro: mapa, zonas, firmware y horarios: https://www.mi.com/pk/support/faq/details/KA-445208/

Del repositorio: `docs/matriz-paridad-familias.md` (Xiaomi: cámara PTZ,
cerradura, ventilador, TV, clima, aspirador, sensores y altavoz; vídeo y
multiroom no constan), `docs/catalogo-ramas-producto.md` (10 ramas Xiaomi;
cámara con vídeo P2P pendiente y mapa de aspirador cifrado pendiente),
`docs/plan-espanol-integraciones-directas.md` (usuario/contraseña delante,
QR solo en Mac, sesiones por región, catálogo MIoT, identidad no oficial) y
`docs/connections.md` (sin sección Xiaomi propia; solo menciones en Home
Assistant/Homebridge y la nota de que Mi Home no sirve para Roborock).

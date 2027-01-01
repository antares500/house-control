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
| 3 | Aqara | Sección completa abajo, verificada contra la cabeza `06cef1e`; controles sensibles con confirmación hechos en local el 2027-01-01, pendientes de push, de identidad y de cuenta real |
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

### Conteo Ring (23 funciones)

- **Hecho en código (9):** inicio de sesión con 2FA, sesión guardada,
  listado de dispositivos, abrir puerta Intercom, sirena, luz/foco, chime
  interior, instantánea e historial de eventos. Las dos últimas, hechas en
  local el 2027-01-01 sobre `06cef1e` y **pendientes de push**. Todo sin
  verificar con cuenta real. El chime interior vive dentro de la fila
  Chime, contada parcial abajo: por eso 9 + 6 + 9 suma 24 menciones
  sobre 23 filas (corregido el 2027-01-01 contando filas).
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

---

## 3. Aqara (Aqara Home)

Verificado contra el código en la cabeza `06cef1e6d536e0eacb9e9ba8e96b427b96a992f4`
(rama `espanol-integraciones-directas`). Descargados en esta pasada, solo
lectura y con blob SHA comprobado local = remoto:
`core/Sources/HouseProviders/Aqara.swift` (blob
`885a5ab94c02c90e060f47a0af1340ee4aae893e`) y
`core/Sources/HouseProviders/AqaraCuenta.swift` (blob
`076e6e22da3af83f1f4f3a6c5211ef909fea3e44`), además del subconjunto ya
descargado para Ring/Xiaomi. Sin cuenta Aqara real: **nada de lo siguiente
está verificado contra la nube de Aqara**, solo contra el código, y sin
compilar aquí (no hay `swiftc`, `xtool` ni `swift`, comprobado con `which`).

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
| Casas y habitaciones | Crear hogares y habitaciones y asignar accesorios | Cuenta en la nube para leer la propuesta; escribir en la cuenta no consta vía | **Parcial.** Open API: `homeName` es el `positionId` crudo y `roomName` siempre `nil` (`mapDevice`, `Aqara.swift:899`), así que la casa propuesta puede enseñar un identificador. Privada: sí trae `homeName`/`positionName` si el listado los da (`AqaraCuenta.swift:196`). Ninguna vía escribe casa/habitación en la cuenta (buscado en ambos archivos: ninguna llamada de posiciones); la organización propia multifabricante es de House Control (`Casas.swift`) y no se cuenta como paridad | Resolver nombre de posición en la Open API o decir que no consta; no confundir organización propia con la de la cuenta |
| Añadir un dispositivo nuevo | Alta guiada de hub, sensor, cerradura o cámara, con su red y habitación | No consta vía con la cuenta: exige proximidad y aprovisionamiento de la app oficial | **Ausente.** Ningún flujo de alta en `Aqara.swift`, `AqaraCuenta.swift` ni en las pantallas de conexión; solo se lee la cuenta ya configurada | No prometerlo: guiar a darlo de alta en Aqara Home y que aparezca aquí al refrescar |
| Control de lo que declara cada dispositivo | Ajustar los ajustes propios de cada modelo, no solo encendido | Cuenta en la nube vía traits declarados (Open API); la privada no | **Parcial.** Open API: escritura validada contra el trait declarado (`perform`, `Aqara.swift:769`, `spec.write.trait`; rechaza no escribible y fuera de lista en enumerados) y resto genérico por tipo con rango/valores declarados (`genericCapability`, `:1072`). Dos defectos: rangos de reserva inventados cuando el trait no declara mínimo/máximo (brillo 0–100, temperatura de color 2700–6500 K, consigna 5–35, cortina 0–100, `range(trait:fallback:)`, `:1062`) y deslizador genérico 0–100 de la vista sin rango declarado. Privada: solo `setPower` (`AqaraCuenta.swift:275`, `app/v1.0/lumi/res/write` con `4.1.85`); cualquier otra acción lanza «solo encendido/apagado» | Quitar rangos no declarados (sin rango, sin deslizador); que la vía privada no prometa controles que no tiene |
| Luz: encendido, brillo y temperatura de color | Encender, atenuar y ajustar el blanco de bombillas y tiras | Cuenta en la nube vía traits | **Parcial.** Semántico en Open API: `OnOff` por canal si hay varios endpoints, `CurrentLevel`, `ColorTemperature` (`mapDevice`, `Aqara.swift:927` en adelante) con escritura acotada al rango declarado (`resolve`, `:808`). En la privada una luz solo enciende/apaga y además se le emite capacidad de energía que puede no tener (`capacidades`, `AqaraCuenta.swift:170`). Escenas de luz: no están | Probar con luz real qué traits declara; escenas solo si constara su vía |
| Luz: color | Elegir color en luces RGB | Cuenta en la nube si el modelo declara los traits; el propio código los nombra Hue/Saturation | **Parcial, sin semántica.** `setColor` lanza «color por Hue/Saturation» (`Aqara.swift:836`) y ningún trait de color se mapea a `.color` en `mapDevice`: si el modelo declara Hue/Saturation entran como números genéricos en «Más controles», con el rango que declaren o el 0–100 inventado de la vista. Contradice `docs/catalogo-ramas-producto.md`, que da la iluminación Aqara por «cubierto» incluido color | Selector de color en la sección Luz escribiendo solo los traits declarados con su rango, sin inventar formato; corregir el catálogo |
| Interruptores, enchufes y relés | Encender por canal y ver consumo del aparato conectado | Cuenta en la nube | **Parcial.** Open API: canales por endpoint (`OnOff` con canal si hay más de uno) y energía potencia/tensión/corriente/total si se declara (`CurrentPower`/`ActivePower`, `CurrentVoltage`, `CurrentCurrent`, `TotalEnergy` en `mapDevice`). Privada: un solo encendido sin canal y potencia si responde `load_power`/`0.12.85` (`refresh`, `AqaraCuenta.swift:205`); un interruptor doble se enseña como uno | Canales también en la vía que quede; probar con enchufe e interruptor doble reales |
| Energía e histórico de consumo | Consumo actual y estadística en enchufes compatibles | Cuenta en la nube para el valor actual; histórico no consta vía | **Parcial.** Valor actual sí (fila anterior). Histórico: `history()` no está implementado en ninguno de los dos proveedores (hereda el `nil` de `Proveedor.swift`; buscado en ambos archivos) | Histórico solo si la cuenta lo expone por vía que conste; hoy no consta en el código |
| Cortina, persiana y garaje | Abrir/cerrar por porcentaje y programar horarios | Cuenta en la nube vía trait de posición | **Parcial.** `TargetPositionPercentage`/`CurrentPositionPercentage` a capacidad de cortina (`Aqara.swift:988`) y `setCoverPosition` acotado (`:852`), con deslizador en la familia. Defectos: si el modelo declara ambos traits se emiten dos capacidades de cortina y la vista se queda con la última (`PerfilDispositivo` en `Familias.swift`); inclinación de persiana no se mapea (cae a genérico si se declara); en la privada una cortina entra `unknown` o como encendido si el modelo contiene «switch». Horarios: fila de horarios | Una sola capacidad de cortina (objetivo manda, actual como dato); probar con motor real |
| Termostato y válvula de radiador | Consigna por habitación, modos, horarios, geovalla y pausa por ventana abierta en modelos compatibles | Cuenta en la nube para consigna/modo vía traits; horarios y geovalla no constan vía | **Parcial.** `TargetTemperature` + `ThermostatMode` con valores declarados a sección Clima (`mapDevice`, `Aqara.swift:953`; escritura en `resolve`, `:808`), modos enseñados con su texto crudo sin traducir. Horarios inteligentes, geovalla, detección de ventana y sensor externo vinculado: buscados en ambos proveedores, no están. En la privada un termostato no casa con ninguna subcadena y entra `unknown` | Traducir modos conocidos sin cambiar el valor enviado; horarios/geovalla solo con vía constatada |
| Aire acondicionado por infrarrojos del hub | Controlar AC y TV por IR del hub, con aprendizaje y termostato de AC con sensor | Cuenta en la nube en la oficial; vía para terceros no consta en las fuentes revisadas | **Ausente.** Ningún símbolo IR en `Aqara.swift` ni `AqaraCuenta.swift` (buscado «infrared», «IR», «learn»: nada); si el hub declara traits de clima pueden entrar genéricos, sin semántica de AC ni aprendizaje de mando | No inventar el formato IR: o vía constatada o decir que se hace en Aqara Home |
| Sensores ambientales | Temperatura, humedad y presión; calidad de aire en modelos compatibles | Cuenta en la nube para el valor actual | **Parcial.** Temperatura/humedad/batería semánticos si se declaran (`CurrentTemperature`, `CurrentHumidity`/`Humidity`, batería en `mapDevice`). Presión, CO2, TVOC, iluminancia y demás medidas no tienen caso semántico: caen a genérico por tipo o a `unknown` si el tipo no es Bool/Entero/Float/Enum/String (`genericCapability`, `:1072`), y en «Más controles» un sensor de solo lectura se pinta como deslizador o interruptor deshabilitado, no como dato. Historial y gráficas: ausentes. En la privada todo sensor (también contacto y movimiento) recibe temperatura/humedad/batería aunque no las mida (`capacidades`, `AqaraCuenta.swift:165`) | Medidas conocidas como dato con su unidad declarada; no emitir capacidades que el modelo no declara |
| Sensores de seguridad y presencia | Contacto puerta/ventana, movimiento, ocupación, fuga, humo y CO, con avisos | Cuenta en la nube para el estado actual | **Parcial.** `ContactSensorState`, `Occupancy`, `MotionDetected`, `LeakState`, `SmokeDetected`, `CODetected` y `Reachable` quedan `genericBool` de solo lectura (`Aqara.swift:1008`): se ven como interruptor deshabilitado con el código crudo en «Más controles», sin sección de presencia ni nombre en español, y ocupación no alimenta la capacidad `.presence` que la familia ya sabe pintar. Sin eventos ni historial | Presencia semántica y sensores booleanos como dato legible (abierto/cerrado, fuga sí/no); eventos solo con vía constatada |
| Botones, mandos y cubo | Pulsación corta/larga/doble, giro y gestos como disparadores | Cuenta en la nube en la oficial para automatizar; como estado consultable no consta | **Ausente.** Ningún mapeo de pulsación/gesto en `mapDevice` (buscado en `Aqara.swift`: solo los traitCode citados en esta sección); si un modelo declara algún trait de evento entrará genérico o `unknown` sin significado. Sin automatización propia de Aqara (fila siguiente) un botón aquí no hace nada | No prometerlo sin vía de eventos constatada; como mucho, enseñar lo que declare sin inventar el gesto |
| Cerradura: estado y desbloqueo a distancia | Ver si está cerrada y abrir/cerrar desde la app | Cuenta en la nube vía traits, con confirmación expresa | **Parcial, mejorado en local y pendiente de push y de cuenta real** (2027-01-01, sobre `06cef1e`). Ya existía: `LockState` a capacidad de cerradura y `setLock(false)` usando `RemoteUnlock` (`Aqara.swift:843`), con confirmación en la familia y rechazo del proveedor sin ella (`isSensitive`, `:224`; `perform`, `:782`). Defectos corregidos en local: los genéricos sensibles (`RemoteUnlock` sin estado, `P2PCaptureEnabled`) se pintaban sin confirmación y el proveedor los rechazaba siempre, porque `raw["accionesSensibles"]` (`:1040`) no lo consumía nadie; ahora «Más controles» en iOS y Mac pide confirmación si el código está en esa lista, con título legible. Además la cerradura ya es escribible si solo declara `RemoteUnlock` escribible, y `CameraActiveStatus`/`RemoteUnlock` no se duplican como genéricos cuando ya están en su sección. En la privada una cerradura entra `unknown` | Subirlo, compilar y probar con cerradura real; cerrar cuando solo hay desbloqueo puede fallar y debe decirse claro |
| Cerradura: credenciales y usuarios | Huella, PIN, tarjeta NFC, contraseñas temporales y gestión de usuarios con permisos | No consta vía; exige proximidad e identidad, y es lo más sensible de la cuenta | **Ausente.** Ninguna llamada de credenciales en ambos proveedores (buscado «fingerprint», «PIN», «NFC», «password» de cerradura: nada). Coincide con el catálogo: «credenciales fuera» | No tocarlo sin vía constatada y revisión de seguridad; decir que se gestiona en Aqara Home |
| Cámara: controles | Privacidad, captura, visión nocturna, detección y seguimiento según modelo | Cuenta en la nube vía traits para lo declarado | **Parcial, mejorado en local** (2027-01-01, pendiente de push). Privacidad: `CameraActiveStatus` a sección Cámara con confirmación (`mapDevice`, `Aqara.swift:994`; `setCameraPrivacy`, `:860`), ya sin duplicado genérico. Captura: `P2PCaptureEnabled` genérico sensible, ahora con confirmación en local. Visión nocturna y detección de movimiento: `setCameraNightVision`/`setCameraMotionDetection` lanzan «sin trait de cámara equivalente» (`:861`) y la capacidad de cámara los emite siempre `nil`; PTZ y seguimiento sin mapeo (`panTilt: false` fijo) aunque haya modelos PTZ | Mapear solo traits que un modelo real declare, con su nombre comprobado; no inventar equivalencias |
| Cámara y videoportero: vídeo en directo | Directo, audio bidireccional y llamada al timbre en la app oficial | No consta vía en la nube para terceros: la Open API no da vídeo y la privada tampoco; RTSP/ONVIF de algunos modelos es vía local, descartada por la regla de nada en local | **Ausente, y dicho en la interfaz.** `videoURL` lanza `AqaraError.videoNoDisponible` en ambos proveedores (`Aqara.swift:893`, `AqaraCuenta.swift:286`); el texto de conexión avisa «La API oficial no ofrece vídeo en directo» (`ProveedoresDirectosView.swift:667`). Sin instantánea (`snapshotImage` no implementado, hereda `nil`) ni audio | Es el hueco mayor de la marca junto a la identidad; solo con vía en la nube constatada, sin fingir imagen |
| Grabaciones, eventos e historial de cámara | Reproducir microSD o nube, línea de tiempo y descargar clips | Tarjeta en la cámara o nube con plan; vía para terceros no consta | **Ausente.** `lastRecordingURL` y `doorEvents` no implementados (heredan vacío/`nil` de `Proveedor.swift`); ninguna llamada de grabación en ambos proveedores (buscado «record», «playback», «timeline»: nada) | No prometerlo sin vía constatada; decir que se ve en Aqara Home |
| Sistema de alerta y sirena del hub | Modos 24/7, en casa, fuera y noche, con sensores disparadores y sirena | Cuenta en la nube en la oficial; vía para terceros no consta en las fuentes revisadas | **Ausente.** Sin capacidad de alarma ni sirena emitida por Aqara (buscado «alarm», «siren», «security» en ambos proveedores: nada); si un hub declara algún trait de modo entrará genérico sin semántica, y la familia ya tiene sección Alarma/Sirena que Aqara nunca alimenta | Solo con trait de modo comprobado en cuenta real; armar/desarmar siempre con confirmación |
| Automatización y escenas | Automatizaciones por sensor, hora o estado y escenas de varios accesorios | Cuenta en la nube en la oficial; vía para terceros no consta en las fuentes revisadas | **Ausente.** `deviceAutomations` no implementado (hereda vacío) y ninguna llamada de escenas/automatización en ambos proveedores (buscado «scene», «automation»: nada). Las automatizaciones propias de House Control entre marcas son otro sistema y no se cuentan aquí | No inventar el formato: o vía constatada o automatización propia diciendo que no es la de Aqara |
| Horarios y temporizador | Encender/apagar y tareas a horas fijas por dispositivo | Cuenta en la nube en la oficial; no consta vía | **Ausente.** Buscado «timer», «schedule», «horario» en ambos proveedores: nada. Si un modelo declara un trait de temporizador, entra genérico sin semántica de horario | Igual que automatización: sin formato constatado no se escribe |
| Notificaciones e historial de eventos | Avisos de movimiento, puerta, fuga y batería en el teléfono | Push exige registrar el cliente en Aqara; no consta vía | **Ausente.** Sin registro push ni eventos sondeados visibles (buscado «notification» en ambos proveedores: nada); el sondeo de estado con cuota (`intervaloSondeoRecomendado`, `Aqara.swift:495`) no genera avisos | Primero avisos dentro de la app desde el sondeo, si se decide; push real sin vía constatada no se promete |
| Compartir hogar y miembros | Invitar a familia con rol administrador/miembro y permisos de dispositivos de seguridad | Cuenta en la nube en la oficial; no consta vía | **Ausente.** Ninguna llamada de compartir en ambos proveedores (buscado «share», «invite», «member»: nada). Lo compartido *con* el usuario puede venir en el listado, sin distinguirlo | Decir que se comparte en Aqara Home; invitar desde aquí solo con vía constatada |
| Renombrar, mover y eliminar en la cuenta | Cambiar nombre/habitación y dar de baja el accesorio | Cuenta en la nube en la oficial; no consta vía | **Ausente en la cuenta.** Ninguna escritura de nombre/baja en ambos proveedores. En House Control sí se reorganiza en casas propias sin tocar la cuenta (`Casas.swift`) | No confundir organización propia con la de la cuenta en la interfaz |
| Firmware | Ver versión y actualizar hub y accesorios desde la app | Cuenta en la nube en la oficial; no consta vía segura para terceros | **Ausente.** La versión se lee (`firmwareVersion` en `parseDevice`, `Aqara.swift:561`, y entra en la clave de caché de configuración) pero no se enseña en Datos ni hay actualización (buscado «firmware» en ambos proveedores: solo esa lectura) | Enseñar la versión ya leída es cerrable sin inventar nada; actualizar, guiar a Aqara Home |
| Hub, hijos y Matter de terceros | El hub enlaza Zigbee/Thread y dispositivos Matter de otras marcas en Aqara Home | Cuenta en la nube para lo que la cuenta liste | **Parcial.** Hijos con `parentDid` (`parseDevice`) y configuración Matter por did (`spec.query.specdevice.config`, `loadConfigurations`) entran como dispositivos con sus traits; no hay vista de hub con sus hijos ni de salud de la malla, y un Matter de terceros solo tendrá los traits que la Open API declare. En la privada todo entra plano por modelo | Agrupar hijos bajo su hub en la interfaz si el listado real lo confirma |
| Voz y terceros | Alexa, Google Home, Apple Home y demás enlaces desde la cuenta | Acuerdo/identidad de cada tercero | **Ausente y fuera de alcance.** Ningún enlace en el código; House Control no sustituye el enlace de la cuenta Aqara con esos ecosistemas | Decirlo si se pregunta; no es función cerrable aquí |

### Conteo Aqara (31 funciones)

- **Hecho en código (0):** ninguna función está completa en las dos vías ni
  sin identidad inyectada; lo más cercano, control por traits de la Open
  API, queda parcial por rangos de reserva y por no ser la vía principal
  en iOS.
- **Parcial (17):** inicio de sesión, código de verificación, sesión
  guardada, listado, casas/habitaciones, control por traits, luz, color,
  interruptores/enchufes, energía, cortina, termostato, sensores
  ambientales, sensores de seguridad, cerradura estado/desbloqueo, cámara
  controles y hub/hijos/Matter. Aparte, **controles sensibles con confirmación hechos
  en local** el 2027-01-01 y pendientes de push, dentro de las filas de
  cerradura y cámara. Todo sin verificar con cuenta real.
- **Cliente sin interfaz (0):** tras el cierre local, lo que el cliente
  sabe escribir ya se puede pedir desde la familia; falta subirlo.
- **Ausente (14):** añadir dispositivo, AC por infrarrojos, botones,
  credenciales de cerradura, vídeo en directo, grabaciones, sistema de
  alerta, automatización/escenas, horarios, notificaciones, compartir,
  renombrar/eliminar en la cuenta, firmware y voz/terceros. Dentro de
  filas parciales quedan además ausentes el histórico de energía, el
  historial de sensores y la llamada de videoportero, sin fila propia.
  0 + 17 + 14 = 31 filas contadas mecánicamente.

### Siguiente paso de mayor valor en Aqara

Subir en commit independiente lo de esta pasada (confirmación de genéricos
sensibles en iOS/Mac, cerradura escribible por desbloqueo remoto y sin
duplicados genéricos en `Aqara.swift`, con esta sección de matriz), compilar
en Xcode y probarlo con una cuenta Aqara real con identidad inyectada. El
siguiente cierre sin inventar payload es enseñar como dato legible lo que
hoy se pinta como control deshabilitado o código crudo: sensores booleanos
(contacto, fuga, humo, CO, ocupación como presencia) y la versión de
firmware ya leída, en el supercomponente de familia. Después, quitar los
rangos de reserva no declarados. El bloqueo de fondo sigue siendo la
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

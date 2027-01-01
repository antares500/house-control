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
| 2 | Xiaomi | Pendiente: sin rellenar, no se escribe de memoria |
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

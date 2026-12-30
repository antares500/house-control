# Plan: español e integraciones directas

## Objetivo

Que las aplicaciones de macOS e iOS funcionen sin Home Assistant, conectando directamente con las cuentas y dispositivos de cada marca. Android se abordará después reutilizando las especificaciones de protocolo y la arquitectura, con implementación nativa en Kotlin.

## Alcance

1. Traducir a español la interfaz, la documentación y los comentarios del código.
2. Añadir acceso directo a Aqara, Tuya/Smart Life, Tapo, 4HEAT, SmartThings, Ariston NET, Ring y Xiaomi Mi Home.
3. Mantener Home Assistant, HomeKit, Homebridge y Hue como opciones, sin que sean necesarios para las nuevas integraciones.

No se renombrarán identificadores ni se traducirán cadenas de protocolo, claves de API, nombres de campos JSON ni textos exigidos por servicios externos. Esos elementos forman parte del contrato técnico y cambiarlos rompería la compatibilidad.

## Regla: todo en las aplicaciones, nada «en local»

Ninguna integración dependerá de estar en la misma red que los dispositivos ni de un concentrador en casa. Todo funcionará dentro de las aplicaciones de macOS e iOS —y después Android— conectando con la cuenta de cada proveedor, como las aplicaciones oficiales, desde cualquier sitio. Las vías locales (Tapo por LAN, Aqara por HomeKit/Matter, 4HEAT por TCP local) quedan descartadas como vía principal y solo podrían existir como acelerador opcional invisible para el usuario, nunca como requisito.

Consecuencias por marca:

- Tapo: hay que usar la nube TP-Link de la cuenta, aunque no sea API pública, en vez del descubrimiento local.
- Aqara: hay que usar su nube con la cuenta Aqara, resolviendo las claves de desarrollador dentro de la aplicación o con claves propias del usuario guardadas en el llavero.
- 4HEAT: hay que usar la nube de la marca blanca correspondiente, incluido el mapa de parámetros, en vez del TCP local.
- SmartThings: OAuth en la nube, resolviendo el secreto de aplicación sin servidor propio si es posible o con credenciales propias del usuario.

## Arquitectura común

- Cada marca será un servicio del núcleo compartido por macOS e iOS.
- Todos los servicios expondrán el mismo modelo de dispositivos: luces, interruptores, enchufes, cámaras, sensores, termostatos y estufas, con capacidades explícitas por dispositivo.
- La interfaz no conocerá protocolos de marca; solo pedirá conectar una cuenta, descubrir dispositivos, leer estado, ejecutar acciones y abrir vídeo.
- Las credenciales se guardarán en el llavero del sistema. Cuando la marca permita tokens renovables, se guardará el token y no la contraseña.
- Los flujos con código de verificación, QR u OAuth se tratarán como pasos de conexión guiados, no como errores.
- Cada integración tendrá pruebas de correspondencia de datos y, cuando sea posible, una prueba manual documentada con hardware real.

## Vía prevista por marca

| Marca | Vía prevista | Observaciones |
| --- | --- | --- |
| Tuya / Smart Life | Usuario y contraseña en la propia aplicación (API móvil atop), QR solo secundario en Mac | Identidad de aplicación aislada e inyectada fuera del repo; auditar cámaras, luces, interruptores y escenas con cuenta real. |
| Tapo | Nube TP-Link con la cuenta | Listado y control desde la cuenta, sin red local. API no pública: hay que verificarla y asumir que puede cambiar. |
| Aqara | Nube Aqara con la cuenta | Código de verificación y claves de desarrollador resueltas en la aplicación o con claves propias del usuario en el llavero. Nada de HomeKit como requisito. |
| SmartThings | OAuth oficial de Samsung | Puede requerir plan de API activo en la cuenta. Se informará antes de conectar. |
| Ring | Nube con usuario, contraseña y código 2FA | Se guardará un token renovable. El vídeo en directo y los eventos son la parte más frágil. |
| Ariston NET | Nube con usuario y contraseña | Integración comunitaria de referencia en Home Assistant; hay que verificar modelos y límites de consulta. |
| 4HEAT | Nube de la marca blanca | Listado, mapa de parámetros y control desde la cuenta. Sin mapa confirmado de la placa, solo lectura por seguridad. |
| Xiaomi Mi Home | Nube Mi Home con usuario y contraseña en la propia aplicación (QR solo como alternativa en Mac, donde hay otro dispositivo para escanear) | Octava marca. Catálogo MIoT en tiempo de ejecución: los controles se generan desde la especificación de cada producto, sin lista cerrada de modelos. Identidad de cliente aislada y compatibilidad no oficial documentada; la identidad oficial de Xiaomi para Home Assistant no puede reutilizarse. Vídeo de cámaras P2P como módulo final. |

Home Assistant y sus integraciones comunitarias se usarán como referencia técnica de autenticación y protocolo. Antes de reutilizar código se revisará la licencia de cada proyecto; la implementación en Swift será propia.

## Compatibilidad con el creador original

- Repositorio original: `0xProbabillity/house-control`, rama `main`.
- Base incorporada al crear esta rama: `af1d89cc8f8f1346cf33ea770ed459371ae5e238`. En ese momento, el `main` propio y el original coincidían.
- Cada lunes se comprobará si el original tiene commits o versiones nuevas. Si no hay cambios, no se avisará.
- Cuando haya cambios, se preparará una rama de sincronización separada, se resumirá el impacto en español y se resolverán los conflictos antes de fusionar. No se tocará `main` sin verificación.
- Los cambios propios vivirán, siempre que sea posible, en archivos y módulos separados de los del creador original para reducir conflictos.
- La traducción de comentarios es el mayor riesgo de conflicto: al incorporar código nuevo se reaplicará la traducción sobre ese código, en vez de renunciar a la actualización o a la traducción.
- Las escrituras en GitHub pueden pedir aprobación del usuario; la comprobación y la preparación serán automáticas, pero ningún cambio se dará por subido sin confirmación de GitHub.

## Compatibilidad por catálogo y capacidades, no por modelos

No habrá una lista cerrada de modelos compatibles. Al conectar una cuenta se leerá el listado real de dispositivos que devuelva el proveedor y cada dispositivo se interpretará por su rama de producto, categoría y capacidades declaradas:

- Tuya/Smart Life: categoría del producto y puntos de datos de estado y función.
- Tapo: tipo de dispositivo, funciones anunciadas en local y cuenta de cámara cuando exista.
- Aqara: tipo de concentrador o accesorio y recursos/capacidades expuestos por HomeKit, Matter o su nube.
- SmartThings: capacidades y componentes que Samsung declara para cada dispositivo.
- Ring: tipo de dispositivo y controles que la cuenta expone para cámaras, timbres, luces y alarma.
- Ariston NET: tipo de equipo y parámetros que devuelve la cuenta.
- 4HEAT: familia de placa y mapa de parámetros del módulo; es la excepción donde el modelo puede cambiar los registros.
- Xiaomi: especificación MIoT de cada producto (servicios, propiedades y acciones), descargada y cacheada por modelo.

Un dispositivo desconocido no se descartará: se mostrará con los controles genéricos que sus capacidades permitan (encender, apagar, brillo, temperatura, vídeo o sensores) y quedará registrado para ampliar su correspondencia. Solo se marcará como no compatible cuando el proveedor no exponga ninguna capacidad utilizable o exija un paso que la aplicación no pueda completar.

## Estado de los clientes en la rama

Clientes subidos a `HouseProviders`, todos en la nube y con pruebas simuladas
(transporte y reloj falsos). Ninguno está verificado todavía compilando en
Xcode, ejecutando sus pruebas ni contra una cuenta real; eso queda pendiente
antes de dar cualquier tanda por cerrada.

| Cliente | Estado | Sin verificar |
| --- | --- | --- |
| Ariston NET | Login, listado de plantas GALEVO/BSB/VELIS, zonas, acciones y límite de peticiones | Compilación, cuenta real, campos BSB exactos |
| Ring | Login con 2FA, token renovable, listado completo, acciones, eventos por sondeo e instantáneas | Compilación, cuenta real, vídeo en directo WebRTC (pendiente explícito) |
| Tapo | Sesión dual Kasa/Tapo con MFA, listado deduplicado, control IOT/SMART e hijos de regleta; identidad de aplicación inyectada, sin constantes reales en el repositorio | Compilación, cuenta real, decisión de identidad, vídeo de cámaras |
| Aqara | Open API oficial sin backend, claves propias del usuario, código de verificación, traits en lotes, cuota mensual | Compilación, proyecto y cuenta reales, ruta base de la API |
| 4HEAT | Nube TiEmme, filemap por emparejamiento o modelo, códecs syevo y 2ways, encendido solo con confirmación | Compilación, listado automático de estufas, filemaps reales |
| Xiaomi Mi Home | Usuario y contraseña como vía principal, captcha/código solo si Xiaomi lo exige y sin bucles, QR como alternativa secundaria en Mac, sesiones simultáneas por región de la misma cuenta (Singapur, China y Europa a la vez, token por región), clave did+región, una región caída no tumba las demás, catálogo MIoT, escritura validada por rango | Compilación, login con usuario y contraseña y catálogo contra la nube real, vídeo P2P |
| SmartThings | OAuth con credenciales propias del usuario, listado paginado multicomponente, comandos ACCEPTED como pendientes hasta relectura, escenas, cuota mensual | Compilación, cuenta real, plan de API de pago y disponibilidad por país |

| Tuya / Smart Life | Login con usuario y contraseña como vía principal (correo o teléfono, país prerrellenado, Smart Life o Tuya Smart a elegir, código solo si Tuya exige MFA), sesión persistida sin contraseña y autoconexión, listado/control por schema al modelo común, QR secundario en Mac y proyecto cloud avanzado | Compilación, login y control contra cuenta real, identidad de aplicación inyectada, forma exacta de `dp.publish`, relleno RSA y derivación de `chKey` |

Tuya/Smart Life ya existía en el proyecto; queda generalizado al modelo
común de capacidades con el login de usuario y contraseña delante del QR.

## Casas y habitaciones propias, multifabricante

La casa y la habitación son del usuario, no del fabricante: una cuenta puede
traer varias casas y en una casa de House Control conviven dispositivos de
marcas distintas. Las casas y habitaciones de cada proveedor se importan solo
como propuesta inicial editable; el usuario une, mueve y reasigna dispositivos
entre casas y habitaciones sin tocar la cuenta del proveedor, y lo no asignado
queda en «Sin asignar». Modelo en `HouseProviders/Casas.swift`, persistible y
sin secretos.

## Calderas 4HEAT como elemento gráfico

4HEAT controla cientos de calderas de pellet y otros tipos de caldera, así que
no sirve un diseño fijo único. La caldera existirá como elemento gráfico en el
plano igual que los aires acondicionados: se coloca en la habitación, muestra
sus estados (apagada, encendiendo, en marcha, alarma, sin conexión) y ofrece
sus controles al tocarla. El usuario podrá añadir el elemento gráfico a partir
de su propio diseño, con indicadores ligados a temperatura, potencia y alarma.

## Función futura: compartir imágenes del dispositivo entre usuarios

Guardada sin implementar ahora. Los usuarios podrán aportar la imagen o el
diseño gráfico de su dispositivo —empezando por las calderas 4HEAT— y otros
usuarios adoptarlo para el mismo modelo o rama. Lo compartido nunca llevará
código ejecutable ni secretos.


## Imágenes e IA en iOS (pieza 3)

Hecho en esta rama: el escaneo LiDAR (`ROOM_SCAN`) entra en la edición principal de
iOS, con entrada visible en «conectar primero», en casa nueva y en Ajustes, y mensaje
honesto sin LiDAR. Acceso IA tiene anfitrión en iOS (`AnfitrionIA`): la misma pasarela
del núcleo (`AgentGateway`/`AgentHTTP`) y el mismo puente al panel (`incoming.agent`)
que en el Mac, servidos en la red local solo con consentimiento explícito en pantalla,
apagado por defecto, token en la ruta, parada automática y parada al salir a segundo
plano. La foto→casa sigue siendo del asistente externo: la persona le enseña las fotos
en su app y el asistente edita el plano por MCP/enlace.

Huecos documentados, no fingidos:

- **Foto→plano nativo dentro de la app no existe.** House Control no tiene modelo
  propio ni mira fotos; si algún día se hace, necesitará elegir fotos en la app y un
  modelo (en el aparato o del usuario) que produzca operaciones de `edit_floor_plan`.
  El sitio de enganche es `AnfitrionIA`, que ya sabe guardar y deshacer planos.
- **Sin túnel en iOS.** `cloudflared` solo corre en el Mac; un chat en la nube no puede
  abrir la dirección Wi-Fi del iPhone. Para eso sigue Acceso IA del Mac. Un relevo
  HTTPS propio sería infraestructura nueva (cuenta, servidor) y no se simula.
- **Sin compilar aquí**: no hay Xcode en este entorno; la verificación es contra el
  código y los tests del núcleo quedan para cuando se compile.

## Orden de trabajo

1. Arquitectura común de cuentas y capacidades, con pantallas de conexión en macOS e iOS.
2. Traducción por módulos: núcleo, web, iOS, macOS, widgets, herramientas y documentación.
3. Tuya/Smart Life: auditoría y cierre de huecos.
4. Tapo en la nube: cuenta, listado, luces, enchufes, interruptores y cámaras.
5. Ring y Ariston NET: conexión con cuenta, descubrimiento y acciones básicas.
6. Aqara en la nube, SmartThings OAuth y Xiaomi Mi Home.
7. 4HEAT en la nube, con mapa de parámetros de la cuenta y elemento gráfico de caldera con diseño propio.
8. Especificación de protocolos para Android y portado a Kotlin.

## Verificación

- Cada tanda se entregará en esta rama con commits separados por tema.
- Se comprobará que no quedan comentarios ni textos de interfaz en inglés fuera de las excepciones técnicas documentadas.
- No se afirmará compatibilidad con un dispositivo sin prueba automatizada de su correspondencia de datos o prueba con hardware real.
- La verificación se hará contra listados reales de cuenta y catálogos de capacidades de cada proveedor, no contra una lista cerrada de modelos.

## Método de investigación

1. Documentación oficial de cada proveedor.
2. Home Assistant e integraciones abiertas, revisando la licencia antes de reutilizar cualquier código; la implementación en Swift será propia.
3. Cuentas de prueba cuando el registro del servicio lo permita, para comprobar el listado real de dispositivos y los flujos de conexión. La verificación de correo, teléfono o código la hará el propietario de la cuenta; ninguna contraseña se pedirá por chat.
4. Solo si lo anterior no basta: análisis de la aplicación oficial obtenida legítimamente, para interoperabilidad, sin saltar DRM ni protecciones y sin extraer ni publicar secretos internos de la aplicación.

## Riesgos conocidos

- Algunas marcas no ofrecen API pública para cuentas de usuario; sus servicios pueden cambiar sin aviso.
- Los códigos 2FA, QR y OAuth impiden un único formulario universal de usuario y contraseña.
- Las cámaras pueden exigir protocolos de vídeo distintos por marca y modelo.
- SmartThings puede exigir un plan de API de pago.
- 4HEAT y Aqara dependen especialmente del modelo y del concentrador o placa instalada.


## Regla: ninguna cuenta pide más que su app oficial

Conectar una cuenta pide como mucho lo que pide la aplicación oficial de la
marca: usuario y contraseña, y código solo si la oficial también lo pide.
Nada de claves de desarrollador, identificadores pegados, PIN extra ni QR en
el mismo móvil como vía principal. Lo técnico que aún no se puede evitar va
plegado en «avanzado (opcional)» o documentado como límite, nunca como
requisito visible por defecto.

| Marca | Antes pedía | Ahora pide | Límite que queda |
|---|---|---|---|
| Aqara | appId, keyId, appKey, cuenta, base de API y código | Entrar con la cuenta (usuario y contraseña en la página oficial de Aqara) o código; identidad inyectada y base de API plegada opcional | La firma exige identidad registrada; hoy es el proyecto de cada persona y con acuerdo sería la de House Control, invisible |
| Tuya / Smart Life | Código de usuario y QR escaneado con Smart Life | Usuario y contraseña, país y aplicación; código solo si Tuya exige MFA; QR solo secundario en Mac | Identidad de aplicación inyectada fuera del repo (puede caducar; implicaciones de condiciones de uso/App Store); sin verificar con cuenta real |
| Tapo / TP-Link | Correo, contraseña e identidad de aplicación | Correo y contraseña; identidad plegada avanzada | Sin identidad de aplicación válida (acuerdo TP-Link o compatibilidad no oficial) la nube no acepta el login |
| 4HEAT | Usuario, contraseña, ID de estufa y PIN | Usuario y contraseña; ID/PIN plegados opcionales solo si la estufa no aparece | Sin listado automático verificado puede tocar el ID una vez |
| SmartThings | clientId, clientSecret, URI de redirección y código pegado | clientId y clientSecret; URI plegada opcional | Samsung exige aplicación OAuth registrada; sin acuerdo no hay login solo con cuenta Samsung |
| Ariston NET | Usuario y contraseña | Usuario y contraseña | Ninguno conocido |
| Ring | Correo, contraseña y código 2FA si Ring lo exige | Igual que la app oficial | Ninguno en el login |
| Xiaomi Mi Home | QR con Mi Home | Usuario y contraseña, QR solo alternativa en Mac | Identidad de cliente no oficial o acuerdo con Xiaomi |
| Roborock | Correo y código por correo | Igual; la oficial también ofrece código | Ninguno conocido |

### Aqara y SmartThings: por qué aún piden claves (investigado el 2026-12-30)

- **Aqara, puerta oficial:** la Open API exige en cada petición las
  cabeceras `Appid`, `Keyid` y `Sign` (firma con la `appKey` del proyecto
  de desarrollador), también para pedir el código de autorización y en el
  OAuth 2.0 de navegador, donde el `client_id` es ese mismo `AppID`. Sin
  proyecto registrado el servidor no acepta ni el primer paso: no hay
  login de terceros solo con usuario y contraseña por esta puerta.
- **Aqara, puerta privada de su app:** proyectos abiertos (Aqara-LANLink,
  MIT; aqara-ble) confirman que la app entra con correo y contraseña y
  obtiene token, listado y valores, pero firmando con la identidad global
  de la aplicación oficial (`appid`/`appkey` incrustados en esos
  proyectos). Esa identidad es un secreto de Aqara: no va en este
  repositorio. Sin ella el servidor rechaza la firma («invalid sign»).
  Además el token privado no sirve en la Open API de traits actual:
  haría falta reimplementar listado, estado y control sobre la API
  privada completa, no solo el login. LANLink, además, controla en local,
  contra la regla de «nada en local».
- **SmartThings:** Samsung exige aplicación OAuth registrada con
  `clientId` y `clientSecret` (la documentación actual pide además plan
  de pago y servidor HTTPS público para registrarla). PKCE existe en
  clientes comunitarios, pero sigue necesitando crear antes esa
  aplicación y pegar sus credenciales; no elimina el paso extra. La
  puerta privada de las apps Samsung (proyectos tipo SmartThings Find)
  usa identidad de cliente de Samsung, flujo frágil con redirecciones
  `ms-app://` y copiar/pegar URL: pide más que la oficial, no menos.
  Los PAT caducan a las 24 horas desde finales de 2024, así que tampoco
  son login permanente.
- **Qué haría falta para cumplir la regla en ambas:** acuerdo de socio
  con Aqara y Samsung (identidad propia de House Control registrada por
  nosotros, invisible para la persona usuaria, que solo vería usuario y
  contraseña o la autorización en navegador), o asumir compatibilidad
  no oficial inyectando la identidad de la app oficial fuera del
  repositorio, como ya se hace con Tapo/Xiaomi. El código ya está
  preparado para identidad inyectada en ambas (`AqaraAppIdentity`,
  `SmartThingsAppIdentity`) y Aqara suma «Entrar con mi cuenta Aqara»:
  usuario y contraseña en su página oficial y la misma sesión de siempre.
  Mapa completo de endpoints y firma en
  `docs/aqara-smartthings-endpoints.md`. No hizo falta APK/IPA ni Ghidra:
  los endpoints están documentados en abierto y lo único que el binario
  añadiría es el secreto de firma de la app oficial, que no se extrae.

### Tuya / Smart Life: usuario y contraseña como vía principal

- **Vía principal:** login con usuario y contraseña en la propia
  aplicación, como en la oficial (correo o teléfono, prefijo de país
  prerrellenado desde el locale y editable, Smart Life o Tuya Smart a
  elegir explícitamente y nunca probar ambas tras un fallo). Código
  solo si Tuya exige MFA (`MFA_NEED_SEND_CODE`, con ticket nuevo);
  captcha o cuenta social dan error claro sin bucle. Sin QR en iPhone;
  el QR de device-sharing queda secundario en Mac y el proyecto Tuya
  Cloud como opción avanzada. Precedencia: sesión móvil, luego QR,
  luego proyecto cloud. Desconectar cierra sesión móvil y QR; el
  proyecto cloud queda como estaba y se documenta en pantalla.
- **Cómo:** API móvil privada atop con sobre firmado (HMAC-SHA256,
  postData sustituido por su MD5 reordenado), cifrado et=3
  (AES-128-GCM con clave de petición derivada) y ticket RSA de un solo
  uso para la contraseña. Hosts bootstrap por país (EU/US/CN/IN) y
  después el `mobileApiUrl` del login. Listado por casas y dispositivos
  con schema -> códigos/estado/descriptores del modelo común; control
  por `dp.publish`. Nada de control local LAN como requisito.
- **Identidad aislada:** presentarse como la app oficial exige su
  identidad (clientId, appSecret, certificado, clave embebida, paquete,
  versiones, ttid, chKey, et, prefijo de acciones). Vive en un único
  tipo inyectado (`TuyaPerfilApp`) desde Info.plist/xcconfig fuera del
  repositorio, como Tapo/Xiaomi: sin secretos en el repo y sin pedir
  nada extra a la persona. Sin perfil, error honesto «falta identidad
  de aplicación».
- **Persistencia:** sesión (sid/ecode/uid/mobileApiUrl/deviceId/app/
  país/usuario) en el llavero de iOS o el archivo privado 0600 de Mac,
  nunca la contraseña; autoconexión al arrancar. Sin refresco en atop:
  si la sesión muere, estado honesto y volver a entrar. Aviso en
  pantalla: entrar aquí puede cerrar la sesión en la app oficial por
  límite de sesiones.
- **Límites sin verificar:** sin cuenta real no se afirma login
  verificado ni compilación. Pendientes de cuenta real: forma exacta
  de `dp.publish`, relleno RSA PKCS#1 v1.5 sobre el MD5 de la
  contraseña, derivación de `chKey`, respuesta gzip y vídeo de cámaras
  por esta vía. El perfil de identidad puede caducar cuando Tuya rote
  su aplicación, y suplantar la identidad oficial tiene implicaciones
  de condiciones de uso y de revisión de la App Store: la edición App
  Store de iOS sigue sin enlazar HouseSmartLife.

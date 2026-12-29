# Plan: español e integraciones directas

## Objetivo

Que las aplicaciones de macOS e iOS funcionen sin Home Assistant, conectando directamente con las cuentas y dispositivos de cada marca. Android se abordará después reutilizando las especificaciones de protocolo y la arquitectura, con implementación nativa en Kotlin.

## Alcance

1. Traducir a español la interfaz, la documentación y los comentarios del código.
2. Añadir acceso directo a Aqara, Tuya/Smart Life, Tapo, 4HEAT, SmartThings, Ariston NET y Ring.
3. Mantener Home Assistant, HomeKit, Homebridge y Hue como opciones, sin que sean necesarios para las nuevas integraciones.

No se renombrarán identificadores ni se traducirán cadenas de protocolo, claves de API, nombres de campos JSON ni textos exigidos por servicios externos. Esos elementos forman parte del contrato técnico y cambiarlos rompería la compatibilidad.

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
| Tuya / Smart Life | Completar el servicio existente | Home Assistant usa código de usuario y QR de la aplicación oficial. Hay que auditar cámaras, luces, interruptores y escenas. |
| Tapo | Local, con cuenta TP-Link | La cuenta desbloquea el dispositivo en la red local. Las cámaras necesitan además su cuenta de cámara para el vídeo. |
| Aqara | HomeKit/Matter local primero | La nube oficial exige claves de desarrollador y código de verificación. No se prometerá acceso solo con usuario y contraseña hasta verificarlo. |
| SmartThings | OAuth oficial de Samsung | Puede requerir plan de API activo en la cuenta. Se informará antes de conectar. |
| Ring | Nube con usuario, contraseña y código 2FA | Se guardará un token renovable. El vídeo en directo y los eventos son la parte más frágil. |
| Ariston NET | Nube con usuario y contraseña | Integración comunitaria de referencia en Home Assistant; hay que verificar modelos y límites de consulta. |
| 4HEAT | Local por TCP primero | La nube puede ser necesaria solo al principio en algunos módulos. Depende del modelo de estufa y de su placa. |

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

Un dispositivo desconocido no se descartará: se mostrará con los controles genéricos que sus capacidades permitan (encender, apagar, brillo, temperatura, vídeo o sensores) y quedará registrado para ampliar su correspondencia. Solo se marcará como no compatible cuando el proveedor no exponga ninguna capacidad utilizable o exija un paso que la aplicación no pueda completar.

## Orden de trabajo

1. Arquitectura común de cuentas y capacidades, con pantallas de conexión en macOS e iOS.
2. Traducción por módulos: núcleo, web, iOS, macOS, widgets, herramientas y documentación.
3. Tuya/Smart Life: auditoría y cierre de huecos.
4. Tapo local: descubrimiento, luces, enchufes, interruptores y cámaras.
5. Ring y Ariston NET: conexión con cuenta, descubrimiento y acciones básicas.
6. Aqara local y SmartThings OAuth.
7. 4HEAT según modelo concreto de estufa.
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

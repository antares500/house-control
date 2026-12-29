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
- Para priorizar y verificar hacen falta los modelos concretos disponibles de cada marca.

## Riesgos conocidos

- Algunas marcas no ofrecen API pública para cuentas de usuario; sus servicios pueden cambiar sin aviso.
- Los códigos 2FA, QR y OAuth impiden un único formulario universal de usuario y contraseña.
- Las cámaras pueden exigir protocolos de vídeo distintos por marca y modelo.
- SmartThings puede exigir un plan de API de pago.
- 4HEAT y Aqara dependen especialmente del modelo y del concentrador o placa instalada.

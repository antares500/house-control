# Conectar dispositivos reales

House Control enlaza las lámparas, enchufes y aires acondicionados de tu plano a dispositivos reales en cinco plataformas.
Una casa puede mezclarlas: lámparas Hue, un aire acondicionado de Home Assistant, un enchufe Smart Life y un accesorio Homebridge lado
a lado.
Todo lo que no enlazas sigue simulado.

| Plataforma | Mac | iPhone | Cómo se conecta | Qué necesitas |
| --- | --- | --- | --- | --- |
| **Smart Life / Tuya** | ✓ | ✓ | La nube de Tuya, con inicio de sesión mediante código QR | La app Smart Life o Tuya Smart — ver [smart-life.md](smart-life.md) |
| **Home Assistant** | ✓ | ✓ (desde el Mac) | La API de tu servidor, en tu red | Un token de acceso de larga duración |
| **Philips Hue** | ✓ | ✓ (desde el Mac) | La propia API del Hue Bridge, en tu red | Pulsar el botón del bridge una vez |
| **Homebridge** | ✓ | ✓ (desde el Mac) | La API de la interfaz de Homebridge, en tu red | El usuario y la contraseña de su página web |
| **Roborock** | ✓ | ✓ | La nube de Roborock, como la app Roborock | El correo de la cuenta de la app Roborock, y un código que recibe |
| **Apple Home** | Solo enlazar | ✓ | HomeKit, en el iPhone | Permitir el acceso a los datos de tu casa |

En el Mac las cinco se configuran en el editor: clic derecho en el icono de la barra de menús → **Editar casa… → Conexiones**. Luego
selecciona una lámpara o un aire acondicionado en el plano, elige su dispositivo en **Dispositivo real** y pulsa **Guardar y aplicar**. Al elegir una
lámpara se rellena lo que puede hacer (regulación, temperatura de blanco, color); al elegir un aire acondicionado se toma su rango de temperatura.

En el iPhone están en **Ajustes**: Smart Life, Home Assistant, Philips Hue y Homebridge tienen cada uno su pantalla, y
**Ajustes → Dispositivos** enlaza las lámparas y aires acondicionados del plano (o añade tus dispositivos a una habitación, ya enlazados). No hace falta
Mac. Cuando un Mac está emparejado, las conexiones de Home Assistant, Hue y Homebridge viajan entre ambos por su enlace
cifrado, en la dirección en que se configuraron, así que no hay nada que configurar dos veces. Smart Life inicia sesión en cada
dispositivo por separado: su sesión no se puede compartir; Tuya la renueva según se usa.

## Home Assistant

[Home Assistant](https://www.home-assistant.io) maneja tu casa localmente y habla con miles de marcas —
sticks Zigbee y Z-Wave, Matter, Google Nest, Xiaomi, Aqara, IKEA, Sonoff, SmartThings, Daikin, Mitsubishi,
Tuya — así que conectarlo los trae todos a la vez.

1. En Home Assistant, abre tu perfil (tu nombre abajo a la izquierda) → **Seguridad** → **Tokens de acceso de larga
   duración** → **Crear token**. Llámalo «House Control» y cópialo.
2. En House Control: **Conexiones → Home Assistant**. Los servidores de tu red se encuentran solos — pulsa
   **Usar**, o escribe la dirección (`http://homeassistant.local:8123`). Pega el token y pulsa **Conectar**.

| Home Assistant | En House Control |
| --- | --- |
| `light.*` | Una lámpara: encendido/apagado, brillo, temperatura de blanco y color según permitan sus modos de color |
| `switch.*` | Una lámpara en un enchufe: encendido/apagado |
| `climate.*` | Un aire acondicionado: encendido, objetivo, los modos que tenga (`cool`, `heat`, `dry`, `fan_only`, `auto`/`heat_cool`), sus velocidades de ventilador, oscilación, presets `eco` y `sleep` |
| `sensor.*` con `device_class: temperature` | Un termómetro para la habitación de un aire acondicionado |

Las áreas se convierten en la habitación mostrada junto a cada dispositivo. House Control se suscribe a los eventos de Home Assistant, así que una
lámpara conmutada desde un interruptor de pared o una automatización aparece en el panel en menos de un segundo.

**Trae tus dispositivos Tuya sin cuenta de desarrollador:** en Home Assistant, **Ajustes → Dispositivos y servicios →
Añadir integración → Tuya**, e inicia sesión con el código de usuario y el código QR de la app Smart Life — el mismo inicio de sesión
que usa House Control.

## Philips Hue

1. En House Control: **Conexiones → Philips Hue**. Los bridges de tu red se encuentran solos (o escribe la
   dirección mostrada en la app Hue en **Ajustes → Mi sistema Hue**).
2. Pulsa **Emparejar**, luego el botón redondo de encima del bridge en menos de un minuto.

Lámparas, barras Hue Play, tiras de luz y enchufes inteligentes aparecen con lo que cada uno puede hacer; los termómetros dentro de los
sensores de movimiento Hue pueden servir como temperatura de la habitación de un aire acondicionado. El flujo de eventos del bridge hace que los cambios desde la app Hue
aparezcan al instante. No interviene ninguna cuenta Hue ni conexión a internet.

El certificado del bridge es autofirmado. House Control confía en él la primera vez y recuerda su huella,
así que un dispositivo distinto que responda luego en esa dirección es rechazado.

## Homebridge

[Homebridge](https://homebridge.io) trae a HomeKit dispositivos que no tienen soporte HomeKit propio, a través de
cientos de plugins — Govee, Xiaomi, Nest, Sonoff, TP-Link, Tuya, Ring, Broadlink y muchos más. House Control
habla con la **interfaz de Homebridge** (la página web con la que gestionas Homebridge), así que cada accesorio que traen tus plugins
se puede enlazar, sin añadirlo antes a Apple Home, y el Mac también los conmuta.

1. En House Control: **Conexiones → Homebridge**. Los servidores Homebridge de tu red se encuentran solos
   (su bridge HomeKit los anuncia) — pulsa **Usar**, o escribe la dirección de su página web
   (`homebridge.local:8581`; el puerto es 8581 salvo que lo cambiaras).
2. Introduce el usuario y la contraseña con los que inicias sesión en esa página web y pulsa **Conectar**. Si la cuenta tiene
   inicio de sesión en dos pasos, House Control pide el código.

Homebridge tiene que permitir controlar accesorios desde su interfaz. Las instalaciones hechas con `hb-service` (la imagen de
Raspberry Pi, los instaladores de macOS y Linux, Docker) lo hacen por defecto; si se desactivó, House Control lo dice: en la
interfaz de Homebridge abre **Ajustes → Arranque y entorno**, activa **Enable UI Accessory Control (-I)** y reinicia
Homebridge.

| Servicio HomeKit en Homebridge | En House Control |
| --- | --- |
| Lightbulb | Una lámpara: encendido/apagado, brillo, temperatura de color, tono y saturación |
| Outlet, Switch | Una lámpara en un enchufe (muéstrala como enchufe si quieres, ver abajo) |
| Heater Cooler | Un aire acondicionado: activo, frío / calor / auto, el umbral correspondiente, velocidad de rotación como baja / media / alta, oscilación |
| Thermostat | Un aire acondicionado: apagado / calor / frío / auto, temperatura objetivo |
| Temperature Sensor | Un termómetro para la habitación de un aire acondicionado |

Las sesiones de Homebridge duran ocho horas por defecto, así que House Control guarda el usuario y la contraseña e inicia sesión
de nuevo cuando una se agota. Una cuenta con inicio de sesión en dos pasos no se puede renovar sin ti: Ajustes y el editor
dicen entonces **Iniciar sesión de nuevo**. Un usuario de Homebridge aparte, sin dos pasos, para House Control lo evita.
Los cambios hechos en la interfaz de Homebridge, en Apple Home o por una automatización llegan al instante por el canal en vivo de la interfaz.

## Roborock

Los robots aspiradores Roborock se conectan a través de la misma cuenta y nube que usa la app Roborock. Cada robot aparece entonces
entre los dispositivos de tipo *aspirador*: enlázalo a un robot aspirador del plano como una lámpara a una lámpara.

1. En House Control: **Conexiones → Roborock** (en el iPhone: **Ajustes → Roborock**).
2. Escribe la dirección de correo de la cuenta que usas en la **app Roborock** y pulsa **Enviar código**.
3. Roborock envía por correo un código de 6 dígitos (mira en la carpeta de spam si no llega en un minuto). Escríbelo y
   pulsa **Conectar**.

No interviene ninguna contraseña, y la sesión no se agota por sí sola; si Roborock la termina de todos modos, Ajustes y el
editor dicen **Iniciar sesión de nuevo**. Como Home Assistant, Hue y Homebridge, la conexión viaja entre un Mac y
sus iPhone emparejados, así que se configura una vez.

Conviene saber:

- **Las cuentas Mi Home / Xiaomi Home no están soportadas**, solo las cuentas de la app Roborock.
- Cuando Roborock te pida **aceptar su acuerdo de usuario**, o diga que la cuenta vive en **otra región**,
  abre la app Roborock una vez, acepta o inicia sesión allí, e inténtalo de nuevo.
- Roborock envía solo unos pocos códigos a una dirección; cuando diga que ha enviado demasiados, espera una hora.
- Los robots que hablan el protocolo original de Roborock (las líneas S, Q y Qrevo) están soportados. Los robots con los protocolos
  más nuevos — el **Q10**, el **nuevo Q7 («B01»)**, y los **Dyad** y **Zeo** («A01») — aparecen con
  *aún no soportado* y no se pueden controlar por ahora.

## Televisores

Los televisores se emparejan directamente por tu Wi-Fi, cada uno una vez: sin cuenta y sin nube. Abre **Conexiones → Televisores** en el
editor (en el iPhone: **Ajustes → Televisores**). Los televisores encendidos y en la misma red se listan solos;
pulsa **Emparejar**. Uno que no aparezca se puede emparejar por su dirección (**Ajustes → Red** del televisor).

| Televisor | Emparejamiento | Qué funciona |
| --- | --- | --- |
| **Android TV y Google TV** (TCL, Xiaomi Mi TV y TV Stick, Sony, Philips, Hisense, Sharp, Chromecast con Google TV, Nvidia Shield…) | El televisor muestra un código de seis caracteres; escríbelo en House Control | Encendido (encender y apagar), volumen y silencio, la app en pantalla, todas las teclas del mando (flechas, OK, atrás, inicio, menú, multimedia, canales, números), abrir una app, escribir en un campo de búsqueda |
| **Samsung** (Tizen, 2016 y posteriores) | El televisor pide permitir House Control: di que sí con su mando | Encendido (encender por Wake-on-LAN), volumen y silencio, teclas del mando, abrir apps |
| **LG** (webOS) | El televisor pide permitir House Control: di que sí con su mando | Encendido (encender por Wake-on-LAN), volumen y silencio, la app en pantalla, teclas del mando, apps, entradas, escribir |
| **Roku** y televisores Roku | Nada que confirmar | Encendido, teclas del mando, la app en pantalla, apps, entradas, subir y bajar el volumen |
| **Google Cast** (Chromecast, televisores con Chromecast integrado) | Nada que confirmar | Qué se está reproduciendo y en qué app, volumen y silencio, reproducir / pausar / detener |

Un Android TV que también tiene Chromecast integrado (la mayoría) se empareja una vez: House Control usa el lado Cast para mostrar
el título de lo que se reproduce. Como Home Assistant, Hue y Homebridge, los televisores emparejados viajan entre un Mac y sus
iPhone emparejados, así que cada televisor se empareja una vez.

Los televisores que ya controlan Home Assistant (`media_player.*`, con las teclas de un `remote.*` coincidente) o Homebridge (cualquier plugin que
publique un *Television* de HomeKit: LG, Samsung, Sony, Android TV y muchos más) también aparecen bajo
esas conexiones, y se pueden enlazar igual.

### Televisores a través de un emisor IR Smart Life

Un televisor sin red (o uno que prefieras no emparejar) aún se puede conmutar desde House Control cuando un emisor IR Smart Life
(«Smart IR», «mando universal») lo ve. Conecta Smart Life primero, luego:

- **Un mando de la biblioteca de Smart Life.** En la app Smart Life, abre el emisor, **Añadir mando → TV** (o decodificador,
  TV box, proyector), elige la marca y prueba una tecla. Aparece en **Dispositivo real** de un televisor en el editor.
  Encendido, subir y bajar volumen, silencio, canales, el número de canal (escrito en el teclado **123** del mando y enviado como un solo
  número), flechas, OK, atrás, inicio, menú, entrada e info funcionan según los tenga el mando de la biblioteca.
- **Un mando cuyas teclas aprendió el emisor (DIY).** Las teclas aprendidas no son comandos que Smart Life deje enviar a otras apps,
  pero un Tap-to-Run puede enviar una. En Smart Life crea un Tap-to-Run por tecla («TV Power», «TV Volume Up»…) cuya acción
  sea esa tecla aprendida, luego enlaza el mando DIY al televisor y elige el Tap-to-Run de cada tecla en **Teclas aprendidas**. Las
  escenas que envían teclas de este mando se listan primero. Un mando de biblioteca también puede tomar teclas aprendidas, para las que
  le falten.

El infrarrojo va en una dirección: el televisor nunca dice si está encendido ni a qué volumen. El panel mantiene su propia estimación y
lo dice en el mando. Un mando con una sola tecla de encendido conmuta, así que si la estimación es errónea (alguien usó el mando
real), pulsa encendido dos veces. Los comandos van por la nube de Smart Life, con un tercio de segundo de diferencia.

Para poner un televisor en el plano, selecciona el televisor apoyado en su mueble (si tu plano tiene uno) y pulsa **Convertirlo en televisor
inteligente**, o añade uno con **+ TV**, luego elígelo en **Dispositivo real**.

Conviene saber:

- Un televisor apagado puede dormir demasiado profundo para despertarlo por la red. Android TV y Google TV suelen despertar (activa
  **Ajustes → Sistema → Encendido → Espera de red** o similar si no lo hace); Samsung y LG despiertan por Wake-on-LAN,
  que en algunos modelos necesita el televisor conectado por cable.
- Un Android TV conserva el certificado que House Control creó al emparejarlo. Si deja de responder tras un restablecimiento,
  **Olvídalo** y emparéjalo de nuevo.
- Android TV dice qué app hay en pantalla pero no tiene lista de sus apps, así que el panel ofrece las comunes (YouTube,
  Netflix, Prime Video, Disney+…); una que no esté instalada abre su página en la tienda.

## Lámparas y enchufes

La mayoría de los enchufes inteligentes alimentan una lámpara, así que un enchufe se enlaza como una lámpara que se enciende y apaga, y se ve como tal. Cuando
alimenta otra cosa — una tetera, un ventilador, un calefactor — selecciónalo en el editor y pon **Mostrado como** en **Enchufe**: entonces
muestra una toma en el panel, los widgets y la isla, y se sienta en la pared más cercana de su habitación en el modelo 3D,
con un anillo que brilla mientras está encendido. **+ Enchufe** en la barra de herramientas del editor añade uno directamente. Los dispositivos cuyo
nombre dice que son una toma («Kettle plug», «Розетка») se añaden a una habitación como enchufes por sí solos.

## Apple Home

Apple ofrece HomeKit a las apps de iPhone y iPad, y a las de Mac solo a través de la Mac App Store. House Control es una
descarga, así que en el Mac puede listar dispositivos de Apple Home pero no conmutarlos:

1. Empareja tu iPhone con el Mac (clic derecho en el icono de la barra de menús → **Emparejar teléfono…**).
2. En el iPhone: **Ajustes → Más conexiones → Apple Home → Conectar**, y permite el acceso a los datos de tu casa.
3. El iPhone envía al Mac la lista de tus lámparas, enchufes, aires acondicionados (heater-coolers y termostatos) y
   termómetros. Enlázalos en el editor como cualquier otro dispositivo.

La app de iPhone los conmuta entonces, incluidos los accesorios Matter añadidos a Apple Home. En el Mac muestran lo que
pones pero siguen simulados.

| Servicio HomeKit | En House Control |
| --- | --- |
| Lightbulb | Una lámpara: encendido/apagado, brillo, temperatura de color, tono y saturación |
| Outlet, Switch | Una lámpara en un enchufe |
| Heater Cooler | Un aire acondicionado: activo, frío / calor / auto, el umbral correspondiente, velocidad de rotación como baja / media / alta, oscilación |
| Thermostat | Un aire acondicionado: apagado / calor / frío / auto, temperatura objetivo |
| Temperature Sensor | Un termómetro para la habitación de un aire acondicionado |

### Tus dispositivos Tuya en Apple Home

Los dispositivos Smart Life no son accesorios HomeKit, pero hay tres formas gratuitas de ponerlos ahí:

- **HomeKit Bridge de Home Assistant** (recomendado): añade la integración Tuya como arriba, luego
  **Añadir integración → HomeKit Bridge**, elige los dominios (luces, interruptores, clima) y escanea el código que
  muestra con la app Casa. Cada dispositivo Tuya aparece en Apple Home — y en la app de iPhone de House Control.
- **Homebridge** con un plugin Tuya, si ya ejecutas Homebridge (House Control también puede enlazar esos dispositivos
  directamente desde Homebridge, ver arriba).
- **Matter**: los dispositivos y hubs Tuya más nuevos que soportan Matter se pueden añadir a Apple Home directamente
  (**+ → Añadir accesorio** y escanear su código Matter), y compartirse con otras apps a la vez.

## Por qué no Google Home, Amazon Alexa o SmartThings — todavía

- **Amazon Alexa** no tiene interfaz que deje a otra app conmutar los dispositivos de tu cuenta de Alexa; solo va
  en la otra dirección (dispositivos expuestos *a* Alexa).
- **Google Home** ofrece sus Home APIs solo a apps de iPhone y Android, tras un proyecto de Google Cloud, un inicio de sesión de
  Google y App Attest (que no puede correr en el simulador de iOS), y un SDK que se descarga tras iniciar sesión en el
  sitio de desarrolladores de Google. Su nuevo servidor Home MCP necesita Google Home Premium Advanced y por ahora es solo para EE. UU.
- **Samsung SmartThings** necesita una app OAuth registrada con Samsung; sus tokens personales caducan a las 24 horas.

Hasta entonces, la vía práctica para cualquiera de ellos es Home Assistant: tiene integraciones para SmartThings y Google
Nest, y los dispositivos Matter de un ecosistema Google o Amazon se pueden compartir con Home Assistant o Apple Home
(«multi-admin» de Matter: en la app Google Home o Alexa, abre el dispositivo → **Apps y servicios Matter enlazados**).

## Probarlo sin hardware

`tools/lab` tiene versiones de mentira de las plataformas — un Home Assistant lleno de dispositivos de demostración, un emulador de Hue Bridge,
un Homebridge real con lámparas, enchufes y aires acondicionados de mentira, y un bridge HomeKit que puedes añadir a la app Casa.
Ver [tools/lab/README.md](../tools/lab/README.md).

## Privacidad

Las credenciales se quedan en tus dispositivos. En el Mac están en `~/Library/Application Support/HouseControl/` (legibles solo por ti):
`homeassistant.json` (dirección y token), `hue.json` (dirección del bridge, clave y huella del certificado), `homebridge.json` (la dirección de la interfaz de Homebridge, usuario,
contraseña y token de sesión), `roborock.json` (el correo y la sesión de la cuenta Roborock), `tvs.json` (la dirección de cada televisor emparejado y lo que
dio el emparejamiento: el certificado de cliente de un Android TV, un token Samsung, una clave LG) y
`homekit-devices.json` (la lista de dispositivos que envió tu iPhone: nombres e ids HomeKit, sin credenciales).
En el iPhone están en el llavero. **Desconectar** las borra, en ambos cuando están emparejados. Un Mac y sus
iPhone emparejados intercambian las conexiones de Home Assistant, Hue, Homebridge, Roborock y televisores por su enlace cifrado. Nada pasa por un servidor nuestro — no hay ninguno.

Cuando algo no reacciona, **Mostrar registro de dispositivos** en el menú del icono de la barra de menús muestra cada comando y la respuesta.

# Dispositivos Smart Life / Tuya

House Control controla los dispositivos de una cuenta de **Smart Life** o **Tuya Smart**. Hasta que conectes una,
todos los dispositivos del plano están simulados.

## Iniciar sesión

Necesitas la app del teléfono con tus dispositivos ya añadidos. No hace falta cuenta de desarrollador de Tuya.

1. En la app del teléfono: **Yo → ⚙ Ajustes → Cuenta y seguridad**. Copia el **código de usuario** al final de la pantalla.
2. En House Control: clic derecho en el icono de la barra de menús → **Editar casa… → Conexiones → Smart Life**. Introduce el código de usuario y pulsa **Mostrar código QR**.
3. Escanea el código con la app del teléfono (el icono del escáner en su pestaña de inicio) y confirma.
4. El editor lista los dispositivos de la cuenta.

Es el inicio de sesión que usa la integración de Tuya de Home Assistant. `SmartLifeService.swift` es un port a Swift del
[`tuya-device-sharing-sdk`](https://github.com/tuya/tuya-device-sharing-sdk) de código abierto de Tuya y presenta
el mismo identificador de cliente a Tuya. Las peticiones van cifradas con AES-GCM y firmadas con HMAC-SHA256.

La sesión se guarda en `~/Library/Application Support/HouseControl/smartlife.json`, legible solo por tu
usuario, y se refresca automáticamente. **Cerrar sesión** en el editor la borra.

## Enlazar dispositivos al plano

Selecciona una lámpara o un aire acondicionado en el editor, elige su dispositivo en **Dispositivo real** y pulsa **Guardar y aplicar**.

- Los controles deslizantes de una lámpara siguen el plano: al elegir un dispositivo se ponen las capacidades que reporta (`brightness`, `temp`,
  `color`); ajústalas en **Qué puede hacer** si el dispositivo reporta menos de lo que puede hacer. Un enchufe inteligente no tiene
  ninguna y solo conmuta.
- Para un aire acondicionado también puedes elegir un **termómetro** en la misma habitación. La ficha muestra entonces la temperatura
  medida de la habitación en vez de una estimación.

Mientras el panel está abierto, la app lee el estado de todos los dispositivos enlazados cada 12 segundos, así que se ven los cambios hechos en
la app del teléfono o en un interruptor de pared.

## Qué está soportado

| Dispositivo | Funciona | Cómo |
| --- | --- | --- |
| Enchufes inteligentes, interruptores | Encendido / apagado | `switch_1`, `switch`, o el código nombrado en `codes.switch` |
| Bombillas, tiras LED | Encendido / apagado, brillo, temperatura de blanco, color | `switch_led`, `bright_value(_v2)`, `temp_value(_v2)`, `colour_data(_v2)` |
| Aires acondicionados Wi-Fi | Encendido, temperatura, modo, velocidad del ventilador, sueño, eco | `switch`, `temp_set`, `mode`, `fan_speed_enum` / `windspeed`, `sleep`, `eco` |
| Aires acondicionados por infrarrojos | Encendido, temperatura, modo, velocidad del ventilador | `PowerOn`, `PowerOff`, `T`, `M`, `F` — ver abajo |
| Sensores de temperatura | Temperatura de la habitación para un aire acondicionado | `temp_current`, `va_temperature` |

Los rangos de valores vienen de la especificación de cada dispositivo, así que las bombillas con escala 0–255 y las de
10–1000 se comportan igual.

Un aire acondicionado solo muestra los controles para los que su dispositivo tiene función. La dirección del flujo de aire, el sueño y el eco son extras
simulados de la demostración; en un aire real solo aparecen cuando el dispositivo los ofrece.

## Aires acondicionados por infrarrojos

Un aire acondicionado controlado por un emisor de infrarrojos («mando universal») no es un dispositivo con estado propio. Tuya guarda
un *mando virtual* en la nube; cada cambio es una pulsación de tecla que el emisor transmite, y la nube calcula
el código infrarrojo a partir del estado que recuerda para ese mando. Eso condiciona cómo se comporta la app:

- **Una tecla cada vez.** Un cambio de modo y temperatura son dos transmisiones, con un segundo de diferencia. Espera un
  pitido por tecla.
- **No se envía nada con el aire apagado.** Cambia la velocidad del ventilador de un aire apagado y se enviará
  cuando lo enciendas.
- **El estado se supone.** El infrarrojo es unidireccional. El panel muestra lo último enviado desde esta app; no
  se entera del mando físico, ni ve los cambios hechos en la app del teléfono.
- **Una tecla rechazada se repite.** Si la nube responde `2008` («command or value not support») el estado que
  recuerda suele diferir del de la app — por ejemplo está en modo Auto o Dry, donde muchas unidades tienen una
  temperatura fija. La app reenvía entonces todo su estado (encendido, modo, temperatura, ventilador) y lo intenta una vez
  más. Si la tecla se rechaza de nuevo, ese mando realmente no tiene código infrarrojo para ese ajuste; el panel
  lo dice y vuelve al valor anterior.
- **La numeración es la común:** modos `0` frío, `1` calor, `2` auto, `3` ventilador, `4` seco; velocidades de ventilador
  `0` auto, `1` baja, `2` media, `3` alta. Una unidad a la que le falte una la rechaza.
- **Sin flujo de aire, sueño ni eco.** El juego de teclas infrarrojas de Tuya no tiene esas teclas, así que la ficha no las muestra.

## Cuando un dispositivo no reacciona

**Mostrar registro de dispositivos** en el menú de clic derecho del icono de la barra de menús abre `events.log`: cada comando enviado a un
dispositivo real y lo que respondió la nube. Es el primer sitio donde mirar.

```
2026-01-12T21:14:03+02:00 kitchen.ac T=25 → command or value not support (code 2008)
2026-01-12T21:14:03+02:00 kitchen.ac target refused (2008): replaying fan, mode, on
2026-01-12T21:14:04+02:00 kitchen.ac PowerOn=PowerOn → ok
2026-01-12T21:14:05+02:00 kitchen.ac M=0 → ok
2026-01-12T21:14:06+02:00 kitchen.ac F=0 → ok
2026-01-12T21:14:07+02:00 kitchen.ac T=25 → ok
```

| Código | Significado | Qué hacer |
| --- | --- | --- |
| `2001` | El dispositivo está sin conexión | Comprueba su alimentación y Wi-Fi en la app del teléfono. Un dispositivo emparejado solo por Bluetooth no se puede alcanzar a través de la nube |
| `2008` | El dispositivo no acepta ese comando o valor | Para una lámpara: quita la capacidad que no tiene. Para un aire por infrarrojos: ver arriba |
| `1109` | Parámetro no válido | Normalmente varias teclas infrarrojas en una petición; no debería pasar con esta app |

Para ver exactamente qué sabe la nube de un dispositivo — su categoría, sus funciones y sus rangos, su
estado actual — ejecuta el diagnóstico de solo lectura con su ID de dispositivo (mostrado en el editor):

```bash
build/HouseControl.app/Contents/MacOS/HouseControl --diagnose <device id>
```

No envía nada al dispositivo.

## Alternativa: un proyecto Tuya Cloud

Si tienes un proyecto en la nube en [platform.tuya.com](https://platform.tuya.com) con tu cuenta de la app enlazada
a él (**Devices → Link App Account**), puedes usar sus credenciales en su lugar: **Editar casa… → Smart Life →
Avanzado**. Introduce el Access ID, el Access Secret y el centro de datos del proyecto.

El inicio de sesión con QR tiene precedencia cuando ambos están puestos. El cliente del proyecto en la nube (`TuyaService.swift`) cubre los
mismos dispositivos pero ha tenido mucho menos uso real que la vía del QR.

## Cómo está montado

| Archivo | Papel |
| --- | --- |
| `SmartLifeService.swift` | Inicio de sesión con QR, refresco de token, la envoltura cifrada de peticiones, lista / estado / especificación / comandos de dispositivos |
| `TuyaService.swift` | El cliente del proyecto Tuya Cloud, y `TuyaMapper`, que traduce entre el estado de la app y los puntos de datos de Tuya |
| `InfraredRemote.swift` | Secuenciación de teclas para aires por infrarrojos |
| `AppDelegate.swift` | Encola comandos por dispositivo, sondea el estado, reporta resultados al panel |
| `web/src/store.js` | Fusiona cambios en pocos comandos y revierte los que un dispositivo rechaza |

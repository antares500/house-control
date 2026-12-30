# El lab: casas inteligentes contra las que probar

Versiones de mentira de las plataformas a las que se conecta House Control, para poder compilarlo y probarlo sin tener el
hardware. Cada una corre en tu Mac y se comporta como la de verdad en la red: la encuentra el descubrimiento de la app,
habla el protocolo real e imprime cada comando que recibe.

| Comando | Qué es |
| --- | --- |
| `./tools/lab/homeassistant.sh` | Un Home Assistant real (se instala en `tools/lab/.ha` la primera vez, unos 1 GB) con sus dispositivos de demostración: luces con todos los modos de color, tres dispositivos de clima, ventiladores, un termómetro. Imprime la dirección y un token de acceso |
| `cd tools/lab && npm install && npm run hue` | Un emulador de Philips Hue Bridge: cinco lámparas (color, blanco ambiente, regulable, un enchufe) en tres habitaciones, un sensor de movimiento con termómetro. Pulsa Intro para «pulsar» el botón de enlace, o arráncalo con `npm run hue -- --auto` |
| `./tools/lab/homebridge.sh` | Un Homebridge real con su interfaz web (se instala en `tools/lab/.homebridge` la primera vez, unos 150 MB) y un plugin de dispositivos de mentira (`tools/lab/homebridge`): lámparas con todo tipo de control, un enchufe, un interruptor, un aire acondicionado, un termostato y un termómetro. Inicia sesión como **lab** / **lab-lab-lab** en el puerto 8581. `HB_INSECURE=0` lo arranca con el control de accesorios desactivado, `HB_AUTH=none` sin inicio de sesión |
| `cd tools/lab && npm run homekit` | Un bridge HomeKit con lámparas, un enchufe, dos aires acondicionados y un termómetro, construido sobre [HAP-NodeJS](https://github.com/homebridge/HAP-NodeJS). Añádelo en la app Casa de tu iPhone con **+ → Añadir accesorio → Más opciones… → House Control Lab**, código de configuración **031-45-154** |

Necesita [uv](https://github.com/astral-sh/uv) para Home Assistant (`brew install uv`) y Node.js para los otros dos.

## Una pasada completa

1. Arranca el Home Assistant del lab y el emulador de Hue (`npm run hue -- --auto`).
2. Arranca un House Control desechable, para que tu plano y tus sesiones queden intactos:

   ```bash
   HOUSE_DATA_DIR=/tmp/house-lab HOUSE_OPEN_EDITOR=connections build/HouseControl.app/Contents/MacOS/HouseControl
   ```

3. **Conexiones → Home Assistant**: el servidor del lab aparece en la lista; pulsa **Usar**, pega el token, **Conectar**.
   **Conexiones → Philips Hue**: pulsa **Emparejar**. **Conexiones → Homebridge**: pulsa **Usar**, inicia sesión como lab /
   lab-lab-lab.
4. Enlaza unas lámparas y un aire acondicionado en **Dispositivo real**, **Guardar y aplicar**, y usa el panel. Los emuladores imprimen cada
   comando; cambia algo en la interfaz web de Home Assistant y mira cómo el panel lo sigue.
5. Para probar la app de iPhone, ejecútala en el simulador y emparéjala con esa instancia (`scripts/ios-sim.sh`; ver
   la sección de desarrollo del README). Home Assistant y Hue vienen con el plano.

Apple Home necesita un iPhone real: el simulador de iOS concede acceso a HomeKit pero no puede crear una casa sin una
cuenta de iCloud. Añade el bridge HomeKit del lab a tu app Casa, y luego **Ajustes → Más conexiones → Apple Home**
en House Control en el teléfono.

## Pruebas automatizadas

Las pruebas unitarias cubren la traducción hacia y desde cada plataforma y el enrutado del hub. Dos más corren contra el lab:

```bash
cd core
HOUSE_TEST_HA_URL=http://127.0.0.1:8123 HOUSE_TEST_HA_TOKEN=$(cat ../tools/lab/.ha/token) \
HOUSE_TEST_HUE_HOST=localhost:8443 swift test --filter ServiceTests
HOUSE_TEST_HOMEBRIDGE_URL=http://127.0.0.1:8581 swift test --filter HomebridgeTests
```

La prueba de Hue espera el emulador arrancado con `--auto`. La de Homebridge inicia sesión, enlaza, conmuta y espera la
actualización en vivo; `HOUSE_TEST_HOMEBRIDGE_NO_CONTROL=…` (con `HB_INSECURE=0`) comprueba el mensaje que se muestra cuando Homebridge
no permite el control de accesorios.

## Tus dispositivos Tuya reales, a través del lab

El Home Assistant del lab es uno real: **Ajustes → Dispositivos y servicios → Añadir integración → Tuya** inicia sesión con
tu código de usuario de Smart Life, y tus propias lámparas y aires acondicionados aparecen junto a los dispositivos de demostración — y en
la lista de Home Assistant de House Control. (Para meterlos también en Apple Home, usa **HomeKit Bridge** en un Home
Assistant que corra en su propia caja — una Raspberry Pi, un Home Assistant Green, una máquina Linux: el del lab no puede
anunciar un bridge HomeKit en macOS, ver abajo.)

Ejecutado como un proceso normal en macOS, Home Assistant no puede usar Bluetooth (macOS lo detendría), así que el lab sustituye
esa integración por un stub en `homeassistant/custom_components/bluetooth`. Sus propios anuncios Bonjour tampoco
llegan a la red; `homeassistant.sh` anuncia el servidor con `dns-sd`, en el mismo formato (que
basta para House Control, pero no para un HomeKit Bridge).

Borra `tools/lab/.ha`, `.hue`, `.homebridge` o `.homekit` para empezar cualquiera de ellos desde cero.

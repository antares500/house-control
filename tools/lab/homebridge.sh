#!/bin/bash
# Ejecuta en este Mac un Homebridge real con su interfaz web, con lámparas de mentira, un enchufe, un interruptor, un
# aire acondicionado, un termostato y un termómetro (el plugin de tools/lab/homebridge), para probar la conexión
# de House Control con Homebridge sin hardware. La primera vez instala Homebridge y la
# interfaz de Homebridge en tools/lab/.homebridge (unos 150 MB, necesita Node.js).
#
#   ./tools/lab/homebridge.sh                 → http://<este Mac>:8581, usuario lab / lab-lab-lab
#   HB_INSECURE=0 ./tools/lab/homebridge.sh   → control de accesorios desactivado, como lo tienen algunas instalaciones
#   HB_AUTH=none ./tools/lab/homebridge.sh    → la interfaz sin inicio de sesión
#
# Borra tools/lab/.homebridge para empezar de cero.
set -euo pipefail
LAB="$(cd "$(dirname "$0")" && pwd)"
HB="${HB_HOME:-$LAB/.homebridge}"
PORT="${HB_PORT:-8581}"
command -v node >/dev/null || { echo "Instala Node.js primero: brew install node"; exit 1; }

if [ ! -x "$HB/app/node_modules/.bin/hb-service" ]; then
  echo "▸ Instalando Homebridge y su interfaz en $HB (solo la primera vez)"
  mkdir -p "$HB/app"
  (cd "$HB/app" && npm init -y >/dev/null && npm install --no-fund --no-audit homebridge homebridge-config-ui-x)
fi

STORAGE="$HB/storage"
mkdir -p "$STORAGE"
cat >"$STORAGE/config.json" <<EOF
{
  "bridge": { "name": "Homebridge Lab", "username": "0E:5C:A1:AB:00:02", "port": 51827, "pin": "031-45-155", "advertiser": "ciao" },
  "platforms": [
    { "platform": "config", "name": "Config", "port": $PORT, "auth": "${HB_AUTH:-form}" },
    { "platform": "HouseLab", "name": "House Lab" }
  ]
}
EOF

# El inicio de sesión de la interfaz: lab / lab-lab-lab, con hash como lo hace la interfaz de Homebridge.
if [ ! -f "$STORAGE/auth.json" ]; then
  node -e '
    const { pbkdf2Sync, randomBytes } = require("node:crypto");
    const salt = randomBytes(32).toString("hex");
    const hashedPassword = pbkdf2Sync("lab-lab-lab", salt, 210000, 64, "sha512").toString("hex");
    process.stdout.write(JSON.stringify([{ id: 1, username: "lab", name: "Lab", hashedPassword, salt,
      passwordIterations: 210000, sessionVersion: 0, admin: true }], null, 4));
  ' >"$STORAGE/auth.json"
fi

# hb-service arranca Homebridge con -I (control de accesorios) salvo que se le diga lo contrario, como una instalación real.
if [ "${HB_INSECURE:-1}" = "0" ]; then
  echo '{ "insecureMode": false }' >"$STORAGE/.uix-hb-service-homebridge-startup.json"
else
  rm -f "$STORAGE/.uix-hb-service-homebridge-startup.json"
fi

HOST="$(scutil --get LocalHostName 2>/dev/null || echo localhost).local"
echo "▸ Interfaz de Homebridge: http://$HOST:$PORT  (usuario lab, contraseña lab-lab-lab)"
echo "  En House Control: Conexiones → Homebridge, dirección $HOST:$PORT"
exec "$HB/app/node_modules/.bin/hb-service" run -U "$STORAGE" -P "$LAB/homebridge" --stdout

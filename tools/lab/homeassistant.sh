#!/bin/bash
# Ejecuta en este Mac un Home Assistant lleno de dispositivos de mentira, para probar la conexión
# de House Control con Home Assistant sin hardware. La primera vez instala Home Assistant en
# tools/lab/.ha (unos 1 GB, unos minutos; necesita uv: brew install uv).
#
#   ./tools/lab/homeassistant.sh        → http://<este Mac>:8123, imprime un token para House Control
#
# Inicia sesión en la interfaz web como lab / lab-lab-lab. Borra tools/lab/.ha para empezar de cero.
# Para probar también tus dispositivos reales, añade su integración en la interfaz web (Ajustes → Dispositivos y
# servicios): «Tuya» inicia sesión en Smart Life con el mismo código QR que House Control.
set -euo pipefail
LAB="$(cd "$(dirname "$0")" && pwd)"
HA="${HA_HOME:-$LAB/.ha}"
PORT=8123
command -v uv >/dev/null || { echo "Instala uv primero: brew install uv"; exit 1; }

if [ ! -x "$HA/venv/bin/hass" ]; then
  echo "▸ Instalando Home Assistant en $HA (solo la primera vez)"
  uv venv --quiet --python 3.13 "$HA/venv"
  VIRTUAL_ENV="$HA/venv" uv pip install --quiet homeassistant numpy av PyTurboJPEG
fi

mkdir -p "$HA/config"
cp "$LAB/homeassistant/configuration.yaml" "$HA/config/"
rm -rf "$HA/config/custom_components"
cp -R "$LAB/homeassistant/custom_components" "$HA/config/"

echo "▸ Arrancando Home Assistant (registro: $HA/hass.log)"
"$HA/venv/bin/hass" -c "$HA/config" >"$HA/hass.log" 2>&1 &
HASS=$!
trap 'kill $HASS 2>/dev/null' EXIT
until curl -fs "http://127.0.0.1:$PORT/api/onboarding" >/dev/null 2>&1; do
  kill -0 $HASS 2>/dev/null || { echo "Home Assistant se ha detenido; mira $HA/hass.log"; exit 1; }
  sleep 1
done
TOKEN="$("$HA/venv/bin/python" "$LAB/homeassistant/onboard.py" --url "http://127.0.0.1:$PORT" --out "$HA/token")"

HOST="$(scutil --get LocalHostName 2>/dev/null || echo localhost).local"
# Home Assistant se anuncia con Bonjour, pero ejecutado como proceso normal en macOS su propio
# anunciador no puede compartir el puerto con el del sistema: se anuncia igual a través de dns-sd.
VERSION="$("$HA/venv/bin/python" -c 'from homeassistant.const import __version__; print(__version__)')"
dns-sd -R "House Control Lab" _home-assistant._tcp local $PORT location_name="House Control Lab" \
  internal_url="http://$HOST:$PORT" base_url="http://$HOST:$PORT" version="$VERSION" requires_api_password=True >/dev/null &
ANNOUNCE=$!
trap 'kill $HASS $ANNOUNCE 2>/dev/null' EXIT
cat <<EOF

Home Assistant está en marcha con luces, bombas de calor y sensores de mentira.
  Web      http://$HOST:$PORT   (lab / lab-lab-lab)

En House Control: Editar casa… → Conexiones → Home Assistant
  Dirección  http://$HOST:$PORT
  Token      $TOKEN

Ctrl-C lo detiene.
EOF
wait $HASS

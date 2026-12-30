#!/bin/zsh
# Capturas de una pantalla de la app de iPhone/iPad en cada idioma, para revisar traducciones.
#
#   tools/l10n/shots.sh <udid-dispositivo> <dir-salida> <nombre> [pantalla]
#
# Lanza House Control en el simulador (arrancado) una vez por idioma, con una carpeta de datos desechable
# para no usar nada de una casa real, abierto en `screen` (HOUSE_SCREEN: settings, pairing,
# smartlife, quickactions, homeassistant, hue, devices, language, editor, welcome, newhome, scan),
# espera, y guarda <dir-salida>/<nombre>-<idioma>.png. Usa un simulador propio: otras sesiones prueban
# en los arrancados. La app tiene que estar instalada en él (scripts/ios-sim.sh).
# BUNDLE_ID sustituye la app (por defecto: la de la edición Smart Life, como en ios/project-smartlife.yml);
# LANGS los idiomas ("en ja fr es de it el tr zh-Hant ru"); WAIT los segundos de espera (por defecto 6).
# Tomado de GlassDash.
set -e
U=$1; OUT=$2; NAME=$3; SCREEN=${4:-home}
APP=${BUNDLE_ID:-io.github.0xprobabillity.HouseControl}
mkdir -p "$OUT"
DATA=$(mktemp -d)
typeset -A LOCALE=(en en_GB ja ja_JP fr fr_FR es es_ES de de_DE it it_IT el el_GR tr tr_TR zh-Hant zh_TW ru ru_RU)
for lang in ${=LANGS:-en ja fr es de it el tr zh-Hant ru}; do
  xcrun simctl terminate "$U" "$APP" 2>/dev/null || true
  SIMCTL_CHILD_HOUSE_DATA_DIR="$DATA" SIMCTL_CHILD_HOUSE_SCREEN="$SCREEN" \
    xcrun simctl launch "$U" "$APP" -AppleLanguages "($lang)" -AppleLocale "${LOCALE[$lang]}" >/dev/null
  sleep ${WAIT:-6}
  xcrun simctl io "$U" screenshot "$OUT/$NAME-$lang.png" >/dev/null 2>&1
done
xcrun simctl terminate "$U" "$APP" 2>/dev/null || true
rm -rf "$DATA"

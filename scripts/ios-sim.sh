#!/bin/bash
# Compila la app de iPhone para el simulador y la lanza ahí.
#   ./scripts/ios-sim.sh                 compila + instala + lanza en el simulador arrancado
#   HOUSE_SCREEN=settings ./scripts/ios-sim.sh   …abriendo en una pantalla dada (settings, pairing, smartlife, welcome, home)
#   EDITION=appstore ./scripts/ios-sim.sh        …la edición App Store, sin Smart Life
# Cualquier variable HOUSE_* puesta aquí se pasa a la app.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEVICE="${DEVICE:-iPhone 17 Pro}"   # nombre o UDID de un simulador
[[ "$DEVICE" =~ ^[0-9A-F-]{36}$ ]] && DEST="id=$DEVICE" || DEST="name=$DEVICE"

if [ -z "${SKIP_WEB:-}" ]; then
  cd "$ROOT/web"
  [ -d node_modules ] || npm install
  npm run build --silent
fi

cd "$ROOT/ios"
[ "${EDITION:-smartlife}" = appstore ] && SPEC=project.yml || SPEC=project-smartlife.yml
xcodegen generate --spec "$SPEC" --quiet
xcodebuild -project HouseControl.xcodeproj -scheme HouseControl -configuration Debug \
  -destination "platform=iOS Simulator,$DEST" -derivedDataPath build/DerivedData \
  CODE_SIGN_IDENTITY=- build 2>&1 | grep -E "error|warning: |BUILD" | grep -v appintentsmetadataprocessor || true
APP="build/DerivedData/Build/Products/Debug-iphonesimulator/HouseControl.app"
[ -d "$APP" ] || { echo "La compilación ha fallado"; exit 1; }
# Elegir una lámpara, habitación o aire acondicionado para un widget necesita una firma con equipo: el servicio
# App Intents del simulador ignora las entidades de una app firmada ad hoc. Usa tu certificado
# Apple Development si lo hay (CODESIGN_IDENTITY=… elige otro).
SIGN="${CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')}"
if [ -n "$SIGN" ]; then
  for bundle in "$APP"/PlugIns/*.appex "$APP"; do
    codesign --force --sign "$SIGN" --preserve-metadata=entitlements "$bundle" >/dev/null 2>&1 || true
  done
fi

xcrun simctl bootstatus "$DEVICE" -b >/dev/null
xcrun simctl install "$DEVICE" "$APP"
for name in $(compgen -v | grep '^HOUSE_' || true); do export "SIMCTL_CHILD_$name=${!name}"; done
xcrun simctl launch --terminate-running-process "$DEVICE" "$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$APP/Info.plist")"

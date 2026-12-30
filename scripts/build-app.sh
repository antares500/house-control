#!/bin/bash
# Compila HouseControl.app: interfaz web (Vite) + carcasa nativa (SwiftPM), montada en build/.
#   UNIVERSAL=1          un binario para Mac con Apple silicon e Intel (lo que distribuye scripts/release-mac.sh)
#   CODESIGN_IDENTITY=…  firma con tu certificado en vez de ad hoc (ver el final de este archivo)
#   APP_PATH=…           dónde poner la app (por defecto build/HouseControl.app)
#   SKIP_WIDGETS=1       deja fuera los widgets de escritorio y del Centro de control (necesitan Xcode y xcodegen)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="${APP_PATH:-$ROOT/build/HouseControl.app}"
# Una versión para ambas apps: MARKETING_VERSION / CURRENT_PROJECT_VERSION de la app de iPhone.
VERSION="${VERSION:-$(sed -n 's/^MARKETING_VERSION *= *//p' "$ROOT/ios/Config/Base.xcconfig")}"
BUILD="${BUILD:-$(sed -n 's/^CURRENT_PROJECT_VERSION *= *//p' "$ROOT/ios/Config/Base.xcconfig")}"

echo "▸ Compilando la interfaz web"
cd "$ROOT/web"
[ -d node_modules ] || npm install
npm run build --silent

echo "▸ Compilando la carcasa nativa"
cd "$ROOT/macos"
ARCH_FLAGS=()
[ -n "${UNIVERSAL:-}" ] && ARCH_FLAGS=(--arch arm64 --arch x86_64)
# Una compilación fallida se detiene aquí: el binario de la última buena sigue en .build.
SWIFT_LOG="$(mktemp)"
if ! swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} >"$SWIFT_LOG" 2>&1; then
  grep -E "error" "$SWIFT_LOG" || tail -20 "$SWIFT_LOG"; rm -f "$SWIFT_LOG"; echo "La compilación de Swift ha fallado"; exit 1
fi
grep -E "warning: unused|Build complete" "$SWIFT_LOG" || true
rm -f "$SWIFT_LOG"
BIN="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)/HouseControl"
[ -x "$BIN" ] || { echo "La compilación de Swift ha fallado"; exit 1; }

# Los widgets comparten un App Group con la app. En el Mac su id lleva el equipo de firma,
# sacado del certificado; una compilación ad hoc no tiene equipo (ver docs/widgets.md).
TEAM=""
if [ -n "${CODESIGN_IDENTITY:-}" ]; then
  # CODESIGN_IDENTITY puede ser el nombre del certificado o su SHA-1.
  NAME="$(security find-identity -v -p codesigning | grep -F "$CODESIGN_IDENTITY" | sed -n 's/.*"\(.*\)"/\1/p' | head -1)" || true
  TEAM="$(security find-certificate -c "${NAME:-$CODESIGN_IDENTITY}" -p 2>/dev/null | openssl x509 -noout -subject 2>/dev/null \
    | sed -n 's/.*OU *= *\([A-Z0-9]\{10\}\).*/\1/p')" || true
fi
GROUP="${TEAM:+$TEAM.}io.github.0xprobabillity.HouseControl"

if [ -z "${SKIP_WIDGETS:-}" ]; then
  echo "▸ Compilando los widgets"
  cd "$ROOT/widgets"
  xcodegen generate --quiet
  WIDGET_ARCHS=()
  [ -n "${UNIVERSAL:-}" ] && WIDGET_ARCHS=(ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO)
  xcodebuild -project HouseWidgetsMac.xcodeproj -scheme HouseWidgets -configuration Release \
    -derivedDataPath build/DerivedData -destination 'generic/platform=macOS' \
    CODE_SIGN_IDENTITY="${CODESIGN_IDENTITY:--}" DEVELOPMENT_TEAM="$TEAM" ${WIDGET_ARCHS[@]+"${WIDGET_ARCHS[@]}"} \
    build 2>&1 | grep -E "error:|BUILD FAILED" || true
  APPEX="$ROOT/widgets/build/DerivedData/Build/Products/Release/HouseWidgets.appex"
  [ -d "$APPEX" ] || { echo "La compilación de los widgets ha fallado"; exit 1; }
fi

echo "▸ Montando $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/HouseControl"
# El texto de menús y ventanas en los diez idiomas: SwiftPM compila los String Catalogs
# (macos/Sources/HouseControl/Resources/*.xcstrings) en un bundle de recursos junto al binario.
# Sus carpetas .lproj van a los Resources de la propia app, donde Bundle.main (String(localized:),
# el Text de SwiftUI, los textos del Info.plist) los encuentra y elige el idioma.
BUNDLE="$(dirname "$BIN")/HouseControl_HouseControl.bundle"
ls -d "$BUNDLE"/Contents/Resources/*.lproj >/dev/null 2>&1 || { echo "Sin traducciones en $BUNDLE"; exit 1; }
cp -R "$BUNDLE"/Contents/Resources/*.lproj "$APP/Contents/Resources/"
cp -R "$ROOT/web/dist" "$APP/Contents/Resources/web"
[ -f "$ROOT/macos/AppIcon.icns" ] && cp "$ROOT/macos/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
if [ -n "${APPEX:-}" ]; then
  mkdir -p "$APP/Contents/PlugIns"
  cp -R "$APPEX" "$APP/Contents/PlugIns/"
fi
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleName</key><string>House Control</string>
  <key>CFBundleDisplayName</key><string>House Control</string>
  <key>CFBundleIdentifier</key><string>io.github.0xprobabillity.HouseControl</string>
  <key>CFBundleExecutable</key><string>HouseControl</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHumanReadableCopyright</key><string>© 0xProbability. MIT License.</string>
  <key>LSUIElement</key><true/>
  <key>NSLocalNetworkUsageDescription</key><string>House Control finds your Home Assistant, Hue Bridge and Homebridge on this network, and lets the iPhones you paired find this Mac to receive your floor plan.</string>
  <key>NSBonjourServices</key><array><string>_housecontrol._tcp</string><string>_hue._tcp</string><string>_home-assistant._tcp</string><string>_hap._tcp</string></array>
  <key>NSHighResolutionCapable</key><true/>
  <key>HouseAppGroup</key><string>$GROUP</string>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>io.github.0xprobabillity.HouseControl.open</string>
    <key>CFBundleURLSchemes</key><array><string>housecontrol</string></array>
  </dict></array>
</dict>
</plist>
PLIST
# Ad hoc por defecto. macOS ata los permisos (el de Red local que necesita la sincronización con iPhone)
# a la firma, y una ad hoc cambia con cada compilación, así que lo pide cada vez.
# CODESIGN_IDENTITY="Apple Development: …" (ver `security find-identity -v -p codesigning`)
# firma con tu propio certificado y el permiso se mantiene.
# Una identidad real también obtiene el hardened runtime y una marca de tiempo segura, que exige la notarización.
# La extensión de widgets de dentro la firmó xcodebuild con sus propios entitlements (sandbox);
# la app recibe el App Group que comparte con ella.
ENTITLEMENTS="$(mktemp -d)/HouseControl.entitlements"
cat > "$ENTITLEMENTS" <<ENT
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>com.apple.security.application-groups</key><array><string>$GROUP</string></array>
</dict></plist>
ENT
if [ -n "${CODESIGN_IDENTITY:-}" ]; then
  codesign --force --options runtime --timestamp --entitlements "$ENTITLEMENTS" --sign "$CODESIGN_IDENTITY" "$APP" \
    || { echo "La firma ha fallado"; exit 1; }
else
  codesign --force --entitlements "$ENTITLEMENTS" --sign - "$APP" >/dev/null 2>&1 || echo "  (firma omitida)"
fi
rm -rf "$(dirname "$ENTITLEMENTS")"
echo "✓ Listo: $APP"

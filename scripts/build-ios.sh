#!/bin/bash
# Archiva la app de iPhone para TestFlight / la App Store.
#   ./scripts/build-ios.sh            archiva + exporta un .ipa firmado a ios/build/export
#   ./scripts/build-ios.sh --upload   …y lo sube a App Store Connect
#
# Necesita: Xcode, xcodegen (brew install xcodegen), tu equipo en ios/Config/Local.xcconfig
# (DEVELOPMENT_TEAM = …) y una clave de API de App Store Connect:
#   ASC_KEY_ID      el ID de la clave; su archivo AuthKey_<id>.p8 vive en ~/.appstoreconnect/private_keys
#   ASC_ISSUER_ID   el ID de emisor que se muestra sobre la lista de claves en App Store Connect
# El número de compilación es CURRENT_PROJECT_VERSION en ios/Config/Base.xcconfig: súbelo en cada subida.
#   EDITION=…       smartlife (por defecto): con Smart Life, para TestFlight y uso propio (ios/project-smartlife.yml)
#                   appstore: sin ella, la app que va a App Review (ios/project.yml,
#                   io.github.0xprobabillity.HouseControl3D)
#   BUNDLE_ID=…     el bundle id de la edición Smart Life (y <id>.Widgets para los widgets): aquel con el que
#                   se creó tu propio registro en App Store Connect; los archivos de proyecto no se
#                   cambian. Obligatorio para subir esa edición, que nunca va a la app de la App Store.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
EDITION="${EDITION:-smartlife}"
case "$EDITION" in
  appstore) SPEC=project.yml ;;
  smartlife) SPEC=project-smartlife.yml ;;
  *) echo "EDITION es appstore o smartlife"; exit 1 ;;
esac
if [ "$EDITION" = smartlife ] && [ "${1:-}" = "--upload" ] && [ -z "${BUNDLE_ID:-}" ]; then
  echo "La edición Smart Life va a tu propia app de TestFlight: pon BUNDLE_ID con su bundle id,"
  echo "o EDITION=appstore para la app de la App Store."
  exit 1
fi
if [ "$EDITION" = appstore ] && [ -n "${BUNDLE_ID:-}" ]; then
  echo "La edición App Store mantiene el bundle id de ios/project.yml; quita BUNDLE_ID."
  exit 1
fi
: "${ASC_KEY_ID:?Pon ASC_KEY_ID con el ID de tu clave de API de App Store Connect}"
: "${ASC_ISSUER_ID:?Pon ASC_ISSUER_ID con tu ID de emisor de App Store Connect}"
KEY_FILE="${ASC_KEY_FILE:-$HOME/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8}"
[ -f "$KEY_FILE" ] || { echo "No hay archivo de clave de API en $KEY_FILE"; exit 1; }
AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$KEY_FILE"
      -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")

echo "▸ Compilando la interfaz web"
cd "$ROOT/web"
[ -d node_modules ] || npm install
npm run build --silent

echo "▸ Archivando la edición $EDITION"
cd "$ROOT/ios"
[ -f Config/Local.xcconfig ] || { echo "Crea ios/Config/Local.xcconfig con: DEVELOPMENT_TEAM = <id de tu equipo>"; exit 1; }
xcodegen generate --spec "$SPEC" --quiet
if [ -n "${BUNDLE_ID:-}" ]; then
  sed -i '' "s/PRODUCT_BUNDLE_IDENTIFIER = io\.github\.0xprobabillity\.HouseControl\([.;]\)/PRODUCT_BUNDLE_IDENTIFIER = $BUNDLE_ID\1/" \
    HouseControl.xcodeproj/project.pbxproj
fi
rm -rf build/HouseControl.xcarchive build/export
xcodebuild archive -project HouseControl.xcodeproj -scheme HouseControl -configuration Release \
  -destination 'generic/platform=iOS' -archivePath build/HouseControl.xcarchive \
  -derivedDataPath build/DerivedData "${AUTH[@]}" 2>&1 | grep -E "error|ARCHIVE" || true
[ -d build/HouseControl.xcarchive ] || { echo "El archivo ha fallado"; exit 1; }
# La edición App Store no debe contener el cliente de Smart Life en absoluto, ni sin usar.
APP_DIR=build/HouseControl.xcarchive/Products/Applications/HouseControl.app
if grep -rlq -e "iotbing" -e "SmartLifePlatform" "$APP_DIR"; then
  [ "$EDITION" = smartlife ] || { echo "Código de Smart Life encontrado en la edición App Store"; exit 1; }
else
  [ "$EDITION" = appstore ] || { echo "Falta Smart Life en la edición Smart Life"; exit 1; }
fi

echo "▸ Exportando"
xcodebuild -exportArchive -archivePath build/HouseControl.xcarchive -exportPath build/export \
  -exportOptionsPlist Config/ExportOptions.plist "${AUTH[@]}" 2>&1 | grep -E "error|EXPORT" || true
[ -f build/export/HouseControl.ipa ] || { echo "La exportación ha fallado"; exit 1; }
echo "✓ ios/build/export/HouseControl.ipa"

if [ "${1:-}" = "--upload" ]; then
  echo "▸ Subiendo a App Store Connect"
  xcrun altool --upload-app -f build/export/HouseControl.ipa -t ios \
    --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID" 2>&1 | grep -E "UPLOAD|ERROR|error" || true
fi

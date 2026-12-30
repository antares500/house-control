#!/bin/bash
# Compila la app de Mac que descarga la gente: universal, firmada con un Developer ID, notarizada por
# Apple y empaquetada en una imagen de disco, para que se abra en cualquier Mac sin avisos.
#   ./scripts/release-mac.sh             build/HouseControl-<version>.dmg
#   ./scripts/release-mac.sh --publish   …y la adjunta a una release de GitHub v<version> (necesita `gh`)
#
# Necesita:
#   un certificado «Developer ID Application» en tu llavero (Xcode → Settings → Accounts →
#     Manage Certificates → + → Developer ID Application). Se detecta solo, o pon CODESIGN_IDENTITY.
#   para la notarización, una clave de API de App Store Connect
#     ASC_KEY_ID, ASC_ISSUER_ID (archivo AuthKey_<id>.p8 en ~/.appstoreconnect/private_keys)
#   o un perfil guardado con `xcrun notarytool store-credentials`: NOTARY_PROFILE=<nombre>.
#   uv (brew install uv), que ejecuta dmgbuild para componer la imagen de disco.
# UNSIGNED=1 se salta el certificado y la notarización: la app queda firmada ad hoc. Es la imagen que
# publica .github/workflows/release.yml; macOS pide permitirla una vez (ver README → Descargar).
# La versión es MARKETING_VERSION en ios/Config/Base.xcconfig, compartida con la app de iPhone.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(sed -n 's/^MARKETING_VERSION *= *//p' "$ROOT/ios/Config/Base.xcconfig")"
# Su propia carpeta, para que una compilación de release nunca sustituya la app que ejecutas desde build/.
# Aquí el bundle lleva un espacio en el nombre, que es lo que se ve en Aplicaciones.
APP="$ROOT/build/release/House Control.app"
DMG="$ROOT/build/HouseControl-$VERSION.dmg"
command -v uvx >/dev/null || { echo "Instala uv primero: brew install uv"; exit 1; }

if [ -z "${UNSIGNED:-}" ]; then
  if [ -z "${CODESIGN_IDENTITY:-}" ]; then
    CODESIGN_IDENTITY="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)"
  fi
  [ -n "$CODESIGN_IDENTITY" ] || {
    echo "No hay certificado Developer ID Application en el llavero."
    echo "Crea uno en Xcode → Settings → Accounts → Manage Certificates → + → Developer ID Application,"
    echo "o ejecútalo con UNSIGNED=1 para una imagen de prueba."
    exit 1
  }
  if [ -n "${NOTARY_PROFILE:-}" ]; then
    NOTARY=(--keychain-profile "$NOTARY_PROFILE")
  else
    : "${ASC_KEY_ID:?Pon ASC_KEY_ID y ASC_ISSUER_ID (o NOTARY_PROFILE) para la notarización}"
    : "${ASC_ISSUER_ID:?Pon ASC_ISSUER_ID con tu ID de emisor de App Store Connect}"
    KEY_FILE="${ASC_KEY_FILE:-$HOME/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8}"
    [ -f "$KEY_FILE" ] || { echo "No hay archivo de clave de API en $KEY_FILE"; exit 1; }
    NOTARY=(--key "$KEY_FILE" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID")
  fi
  echo "▸ Firmando como $CODESIGN_IDENTITY"
  export CODESIGN_IDENTITY
fi

UNIVERSAL=1 APP_PATH="$APP" "$ROOT/scripts/build-app.sh"
lipo -archs "$APP/Contents/MacOS/HouseControl"

[ -f "$ROOT/macos/dmg-background.tiff" ] || "$ROOT/scripts/make-dmg-background.swift"
echo "▸ Empaquetando $DMG"
rm -f "$DMG"
uvx --quiet dmgbuild -s "$ROOT/scripts/dmg-settings.py" -D app="$APP" -D root="$ROOT" "House Control $VERSION" "$DMG"

if [ -z "${UNSIGNED:-}" ]; then
  codesign --force --timestamp --sign "$CODESIGN_IDENTITY" "$DMG"
  echo "▸ Notarizando (suele tardar unos minutos)"
  xcrun notarytool submit "$DMG" "${NOTARY[@]}" --wait --timeout 30m | tee "$ROOT/build/notary.log"
  grep -q "status: Accepted" "$ROOT/build/notary.log" || {
    id="$(sed -n 's/^ *id: //p' "$ROOT/build/notary.log" | head -1)"
    echo "La notarización ha fallado. Detalles: xcrun notarytool log $id ${NOTARY[*]}"
    exit 1
  }
  xcrun stapler staple "$DMG"
  echo "▸ Comprobándola como lo hará Gatekeeper"
  spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
fi
(cd "$(dirname "$DMG")" && shasum -a 256 "$(basename "$DMG")") | tee "$DMG.sha256"
echo "✓ $DMG"

if [ "${1:-}" = "--publish" ]; then
  [ -z "${UNSIGNED:-}" ] || { echo "No se publica una imagen sin firmar"; exit 1; }
  echo "▸ Publicando la release v$VERSION"
  cd "$ROOT"
  gh release create "v$VERSION" "$DMG" "$DMG.sha256" --title "House Control $VERSION" --generate-notes
fi

#!/bin/zsh
# Actualiza los String Catalogs de la app de iPhone/iPad y sus widgets desde el código.
#
#   tools/l10n/export.sh
#
# Xcode rellena los catálogos con lo que compila, y las dos ediciones compilan código distinto
# (Smart Life y el escaneo LiDAR solo en project-smartlife.yml), así que se exportan ambas, una tras
# otra, y normalize.py junta sus claves en el formato del repositorio. Cada edición
# escribe su propio catálogo InfoPlist (Resources/AppStore, Resources/SmartLife). Compila en
# ios/build/DerivedData-l10n; termina con la edición Smart Life generada, como la deja scripts/build-ios.sh.
# Necesita web/dist (npm --prefix web run build).
set -e
ROOT=${0:A:h:h:h}
TMP=$(mktemp -d)
cd "$ROOT/ios"
for spec in project.yml project-smartlife.yml; do
  echo "▸ Exportando las cadenas de $spec"
  xcodegen generate --spec $spec -q
  xcodebuild -exportLocalizations -project HouseControl.xcodeproj -scheme HouseControl \
    -localizationPath "$TMP/loc-$spec" -exportLanguage en -sdk iphonesimulator \
    -derivedDataPath build/DerivedData-l10n CODE_SIGN_IDENTITY=- -quiet
  mkdir -p "$TMP/$spec"
  cp Resources/Localizable.xcstrings "$TMP/$spec/app.xcstrings"
  cp ../widgets/Resources/Localizable.xcstrings "$TMP/$spec/widgets.xcstrings"
done
python3 "$ROOT/tools/l10n/normalize.py" "$TMP/project.yml" "$TMP/project-smartlife.yml"
rm -rf "$TMP"

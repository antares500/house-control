#!/bin/bash
# Actualiza tu copia a la última tanda subida y regenera el proyecto de Xcode.
#   ./scripts/actualizar.sh              baja la tanda, regenera y abre Xcode
#   ./scripts/actualizar.sh --sin-abrir  lo mismo sin abrir Xcode
#   EDITION=appstore ./scripts/actualizar.sh   fuerza la edición App Store
#                                              (por defecto se detecta de tu proyecto actual;
#                                               si no hay proyecto, la de uso propio con Smart Life)
#
# Por qué existe: ios/HouseControl.xcodeproj se genera con XcodeGen y está en
# .gitignore, así que `git pull` baja los archivos nuevos pero NO los mete en
# tu proyecto. Sin regenerar, Xcode dice «Cannot find … in scope» de vistas
# que sí están en el repositorio. Este script hace las dos cosas y comprueba
# que ningún .swift de Sources queda fuera del proyecto generado.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

ABRIR=1
[ "${1:-}" = "--sin-abrir" ] && ABRIR=0

# El bit ejecutable de este script no es trabajo local: la subida por API no
# lo conserva, hay que darlo con chmod +x, y eso no debe bloquear la bajada.
git config core.fileMode false

# No pisar trabajo local: si hay cambios sin guardar en git, parar antes de
# bajar nada. Excepciones que no son trabajo: el modo de este script y el
# Localizable.xcstrings reescrito por Xcode con el mismo contenido JSON
# (solo formato); esos se descartan para poder bajar la tanda.
BLOQUEAN=""
while IFS= read -r linea; do
  [ -n "$linea" ] || continue
  f="${linea:3}"
  if [ "$f" = "scripts/actualizar.sh" ] \
     && [ -z "$(git diff --numstat -- "$f")" ]; then
    continue # solo cambió el modo (chmod +x)
  fi
  if [ "$f" = "ios/Resources/Localizable.xcstrings" ] \
     && python3 -c '
import json, subprocess, sys
try:
    antes = json.loads(subprocess.check_output(
        ["git", "show", "HEAD:ios/Resources/Localizable.xcstrings"]))
    ahora = json.load(open("ios/Resources/Localizable.xcstrings"))
except Exception:
    sys.exit(1)
sys.exit(0 if antes == ahora else 1)
' 2>/dev/null; then
    git checkout -- "$f" # mismo contenido, solo formato de Xcode
    continue
  fi
  BLOQUEAN="${BLOQUEAN}${linea}
"
done <<EOF
$(git status --porcelain --untracked-files=no)
EOF
if [ -n "$BLOQUEAN" ]; then
  echo "✗ Tienes cambios locales sin commitear; no bajo nada para no pisarlos:"
  printf '%s' "$BLOQUEAN"
  echo "Guárdalos (commit o stash) y vuelve a ejecutar ./scripts/actualizar.sh"
  exit 1
fi

command -v xcodegen >/dev/null || { echo "✗ Falta XcodeGen: brew install xcodegen"; exit 1; }

echo "▸ Bajando la última tanda (rama $(git branch --show-current))"
git pull --ff-only
chmod +x scripts/actualizar.sh # para la próxima vez; fileMode ya lo ignora

# Edición: la que ya tenías generada, para no cambiártela al regenerar.
if [ -z "${EDITION:-}" ]; then
  if [ -f ios/HouseControl.xcodeproj/project.pbxproj ] \
     && grep -q HouseSmartLife ios/HouseControl.xcodeproj/project.pbxproj; then
    EDITION=smartlife
  elif [ -f ios/HouseControl.xcodeproj/project.pbxproj ]; then
    EDITION=appstore
  else
    EDITION=smartlife
  fi
fi
case "$EDITION" in
  smartlife) SPEC=project-smartlife.yml ;;
  appstore)  SPEC=project.yml ;;
  *) echo "✗ EDITION es smartlife o appstore"; exit 1 ;;
esac

echo "▸ Regenerando el proyecto de Xcode (edición $EDITION)"
cd ios
rm -rf HouseControl.xcodeproj
xcodegen generate --spec "$SPEC" --quiet

# Comprobación: todo .swift de Sources tiene que estar dentro del proyecto.
FUERA=0
while IFS= read -r f; do
  grep -q "$(basename "$f")" HouseControl.xcodeproj/project.pbxproj || { echo "✗ Fuera del proyecto: $f"; FUERA=1; }
done <<EOF
$(find Sources -name '*.swift' | sort)
EOF
[ "$FUERA" = 0 ] || { echo "✗ Hay archivos fuera del proyecto generado; no abras Xcode todavía."; exit 1; }

echo "✓ Actualizado a $(git -C "$ROOT" log -1 --format='%h %s')"
echo "✓ Proyecto regenerado: $(find Sources -name '*.swift' | wc -l | tr -d ' ') archivos Swift, ninguno fuera"
if [ "$ABRIR" = 1 ]; then open HouseControl.xcodeproj; fi

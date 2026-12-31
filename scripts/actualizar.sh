#!/bin/bash
# Actualiza tu copia a la última tanda subida y regenera el proyecto de Xcode.
#   ./scripts/actualizar.sh              baja la tanda, regenera y abre Xcode
#   ./scripts/actualizar.sh --sin-abrir  lo mismo sin abrir Xcode
#   ./scripts/actualizar.sh --vigilar    se queda vigilando la rama: cada
#                                        commit nuevo lo baja, regenera,
#                                        compila para simulador sin firmar,
#                                        abre Xcode y avisa. Ctrl-C para.
#   ./scripts/actualizar.sh --vigilar --sin-compilar --sin-abrir
#   ./scripts/actualizar.sh --vigilar --intervalo 30
#   EDITION=appstore ./scripts/actualizar.sh   fuerza la edición App Store
#                                              (por defecto se detecta de tu proyecto actual;
#                                               si no hay proyecto, la de uso propio con Smart Life)
#
# Por qué existe: ios/HouseControl.xcodeproj se genera con XcodeGen y está en
# .gitignore, así que `git pull` baja los archivos nuevos pero NO los mete en
# tu proyecto. Sin regenerar, Xcode dice «Cannot find … in scope» de vistas
# que sí están en el repositorio. Este script hace las dos cosas y comprueba
# que ningún .swift de Sources queda fuera del proyecto generado.
set -uo pipefail

# En modo vigilante, una tanda puede sustituir este mismo script mientras se
# ejecuta y bash lee los scripts poco a poco. Por eso el vigilante se relanza
# desde una copia temporal: la bajada nunca le cambia el suelo bajo los pies.
if [ "${HC_ACTUALIZAR_COPIA:-0}" != 1 ]; then
  for arg in "$@"; do
    if [ "$arg" = "--vigilar" ]; then
      COPIA="$(mktemp "${TMPDIR:-/tmp}/actualizar-vigilante.XXXXXX.sh")"
      cp "$0" "$COPIA"
      HC_ACTUALIZAR_COPIA=1 HC_ACTUALIZAR_RAIZ="$(cd "$(dirname "$0")/.." && pwd)" \
        exec bash "$COPIA" "$@"
    fi
  done
fi
ROOT="${HC_ACTUALIZAR_RAIZ:-$(cd "$(dirname "$0")/.." && pwd)}"
cd "$ROOT" || exit 1

# Node/npm para la fase web de Xcode: rutas comunes además del PATH heredado,
# incluida la instalación local en ~/.local/lib/node-arm64.
export PATH="$HOME/.local/lib/node-arm64/bin:$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
for d in "$HOME"/.nvm/versions/node/*/bin "$HOME"/.volta/bin "$HOME"/.fnm/aliases/default/bin; do
  [ -d "$d" ] && PATH="$d:$PATH"
done
export PATH

ABRIR=1
COMPILAR=0
VIGILAR=0
INTERVALO=20
while [ $# -gt 0 ]; do
  case "$1" in
    --sin-abrir) ABRIR=0 ;;
    --compilar) COMPILAR=1 ;;
    --sin-compilar) COMPILAR=0 ;;
    --vigilar) VIGILAR=1; COMPILAR=1 ;;
    --intervalo)
      shift
      case "${1:-}" in
        ''|*[!0-9]*) echo "✗ --intervalo necesita segundos, por ejemplo --intervalo 30"; exit 1 ;;
      esac
      INTERVALO="$1"
      [ "$INTERVALO" -ge 5 ] || INTERVALO=5
      ;;
    *) echo "✗ No conozco «$1». Uso: ./scripts/actualizar.sh [--vigilar] [--sin-abrir] [--sin-compilar] [--intervalo N]"; exit 1 ;;
  esac
  shift
done

avisar() {
  printf '\a'
  if command -v osascript >/dev/null 2>&1; then
    osascript -e "display notification \"$1\" with title \"House Control\"" >/dev/null 2>&1 || true
  fi
}

cambios_que_bloquean() {
  git config core.fileMode false
  local linea f
  while IFS= read -r linea; do
    [ -n "$linea" ] || continue
    f="${linea:3}"
    if [ "$f" = "scripts/actualizar.sh" ] \
       && [ -z "$(git diff --numstat -- "$f")" ]; then
      continue
    fi
    if [ "$f" = "ios/Resources/Localizable.xcstrings" ]; then
      # Xcode reescribe este catálogo al compilar: lo reformatea y reextrae
      # claves (añade unas, marca otras), así que casi nunca es el mismo JSON
      # que el de HEAD y el pull se bloquea («would be overwritten»). La
      # fuente de verdad es el repositorio, no esa reescritura local: se
      # guarda una copia por si hubiera una traducción editada a mano y se
      # restaura la versión de HEAD entera, también del índice (si el cambio
      # estaba staged, `git checkout --` solo tocaba el árbol de trabajo y
      # el pull seguía bloqueado).
      if [ -f "$f" ]; then
        copia="${TMPDIR:-/tmp}/Localizable.xcstrings.antes-de-actualizar.$(date +%Y%m%d%H%M%S)"
        cp "$f" "$copia" 2>/dev/null \
          && echo "▸ Localizable.xcstrings reescrito por Xcode: descartado (copia en $copia)" >&2
      fi
      git restore --source=HEAD --staged --worktree -- "$f" 2>/dev/null \
        || git checkout HEAD -- "$f"
      continue
    fi
    printf '%s\n' "$linea"
  done <<EOF
$(git status --porcelain --untracked-files=no)
EOF
}

# El equipo de firma elegido en Xcode vive solo en el .xcodeproj generado
# (en .gitignore): al regenerar se pierde y HouseControl y HouseWidgets
# piden equipo otra vez. Antes de regenerar, si ios/Config/Local.xcconfig
# no tiene un Team ID real, se rescata del proyecto actual y se guarda ahí
# (también en .gitignore: el Team ID nunca entra en el repositorio).
# Base.xcconfig lo incluye y vale para los dos targets en cada regeneración.
preservar_equipo() {
  local local_xc="ios/Config/Local.xcconfig" equipo=""
  if [ -f "$local_xc" ]; then
    equipo="$(sed -n 's/^[[:space:]]*DEVELOPMENT_TEAM[[:space:]]*=[[:space:]]*\([A-Za-z0-9]*\).*/\1/p' "$local_xc" | head -1)"
    [ "$equipo" = "TU_TEAM_ID" ] && equipo=""
  fi
  if [ -z "$equipo" ] && [ -f ios/HouseControl.xcodeproj/project.pbxproj ]; then
    equipo="$(grep -o 'DEVELOPMENT_TEAM = [A-Za-z0-9]*' ios/HouseControl.xcodeproj/project.pbxproj | head -1 | awk '{print $3}')"
    if [ -z "$equipo" ]; then
      equipo="$(grep -o 'DevelopmentTeam = [A-Za-z0-9]*' ios/HouseControl.xcodeproj/project.pbxproj | head -1 | awk '{print $3}')"
    fi
  fi
  if [ -n "$equipo" ]; then
    if [ ! -f "$local_xc" ] || ! grep -q "DEVELOPMENT_TEAM[[:space:]]*=[[:space:]]*$equipo" "$local_xc"; then
      printf '// Equipo de firma rescatado de tu proyecto de Xcode. Local: no se sube.\nDEVELOPMENT_TEAM = %s\n' "$equipo" > "$local_xc"
      echo "✓ Equipo de firma preservado en ios/Config/Local.xcconfig (no se sube al repositorio)"
    fi
    return 0
  fi
  echo "⚠ Sin equipo de firma: elige tu equipo una vez en Xcode (Signing & Capabilities,"
  echo "  targets HouseControl y HouseWidgets) o crea ios/Config/Local.xcconfig desde"
  echo "  Local.xcconfig.example con tu Team ID. A partir de ahí este script lo preserva"
  echo "  en cada regeneración y no tendrás que repetirlo."
  return 0
}

actualizar() {
  local bloquean
  bloquean="$(cambios_que_bloquean)"
  if [ -n "$bloquean" ]; then
    echo "✗ Tienes cambios locales sin commitear; no bajo nada para no pisarlos:"
    printf '%s\n' "$bloquean"
    echo "Guárdalos (commit o stash) y vuelve a ejecutar ./scripts/actualizar.sh"
    return 1
  fi

  command -v xcodegen >/dev/null || { echo "✗ Falta XcodeGen: brew install xcodegen"; return 1; }

  echo "▸ Bajando la última tanda (rama $(git branch --show-current))"
  git pull --ff-only || return 1
  chmod +x scripts/actualizar.sh 2>/dev/null || true

  local edicion="${EDITION:-}"
  if [ -z "$edicion" ]; then
    if [ -f ios/HouseControl.xcodeproj/project.pbxproj ] \
       && grep -q HouseSmartLife ios/HouseControl.xcodeproj/project.pbxproj; then
      edicion=smartlife
    elif [ -f ios/HouseControl.xcodeproj/project.pbxproj ]; then
      edicion=appstore
    else
      edicion=smartlife
    fi
  fi
  local spec
  case "$edicion" in
    smartlife) spec=project-smartlife.yml ;;
    appstore)  spec=project.yml ;;
    *) echo "✗ EDITION es smartlife o appstore"; return 1 ;;
  esac

  preservar_equipo

  echo "▸ Regenerando el proyecto de Xcode (edición $edicion)"
  ( cd ios && rm -rf HouseControl.xcodeproj && xcodegen generate --spec "$spec" --quiet ) || return 1

  local fuera=0 f
  while IFS= read -r f; do
    grep -q "$(basename "$f")" ios/HouseControl.xcodeproj/project.pbxproj \
      || { echo "✗ Fuera del proyecto: $f"; fuera=1; }
  done <<EOF
$(cd ios && find Sources -name '*.swift' | sort)
EOF
  [ "$fuera" = 0 ] || { echo "✗ Hay archivos fuera del proyecto generado; no abras Xcode todavía."; return 1; }

  echo "✓ Actualizado a $(git log -1 --format='%h %s')"
  echo "✓ Proyecto regenerado: $(cd ios && find Sources -name '*.swift' | wc -l | tr -d ' ') archivos Swift, ninguno fuera"

  if [ "$COMPILAR" = 1 ]; then
    echo "▸ Compilando para simulador (sin firmar; tu equipo no se toca)"
    if xcodebuild -project ios/HouseControl.xcodeproj -scheme HouseControl \
         -destination 'generic/platform=iOS Simulator' \
         CODE_SIGNING_ALLOWED=NO build; then
      echo "✓ Compila"
    else
      echo "✗ No compila: mira el primer error rojo de arriba"
      avisar "La tanda nueva no compila"
      [ "$ABRIR" = 1 ] && open ios/HouseControl.xcodeproj
      return 2
    fi
  fi
  if [ "$ABRIR" = 1 ]; then open ios/HouseControl.xcodeproj; fi
  return 0
}

if [ "$VIGILAR" = 0 ]; then
  actualizar
  exit $?
fi

rama="$(git branch --show-current)"
[ -n "$rama" ] || { echo "✗ No estás en una rama; el vigilante necesita una"; exit 1; }
git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1 \
  || { echo "✗ La rama $rama no sigue a ninguna remota; nada que vigilar"; exit 1; }

trap 'echo; echo "Vigilante parado."; exit 0' INT TERM
echo "▸ Vigilando $rama cada ${INTERVALO}s. Ctrl-C para parar."
echo "  Commit nuevo → baja, regenera, compila y abre Xcode. Con cambios locales, espera sin tocar nada."

ultimo_avisado=""
while true; do
  if git fetch --quiet 2>/dev/null; then
    local_sha="$(git rev-parse HEAD)"
    remoto_sha="$(git rev-parse '@{u}')"
    if [ "$local_sha" != "$remoto_sha" ]; then
      if git merge-base --is-ancestor HEAD '@{u}'; then
        echo "▸ Tanda nueva: $(git log -1 --format='%h %s' '@{u}')"
        actualizar
        estado=$?
        if [ "$estado" = 0 ]; then
          avisar "Tanda nueva bajada y compilada: $(git log -1 --format='%h')"
          ultimo_avisado=""
        elif [ "$estado" = 2 ]; then
          ultimo_avisado="$remoto_sha"
        elif [ "$ultimo_avisado" != "$remoto_sha" ]; then
          avisar "Hay tanda nueva pero no la bajo: cambios locales o error"
          ultimo_avisado="$remoto_sha"
        fi
      elif [ "$ultimo_avisado" != "$remoto_sha" ]; then
        echo "✗ Tu rama y la remota divergen; no toco nada. Resuélvelo a mano."
        avisar "Tu rama diverge de la remota"
        ultimo_avisado="$remoto_sha"
      fi
    fi
  else
    echo "… Sin red o sin acceso al remoto; reintento en ${INTERVALO}s"
  fi
  sleep "$INTERVALO" &
  wait $! 2>/dev/null
done

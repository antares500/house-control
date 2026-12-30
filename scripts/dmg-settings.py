# Composición de la imagen de disco de House Control, para dmgbuild (lo ejecuta scripts/release-mac.sh).
# Las posiciones coinciden con la flecha que dibuja scripts/make-dmg-background.swift.
import os

app = defines["app"]  # noqa: F821 (dmgbuild pasa -D app=… -D root=…)
root = defines["root"]  # noqa: F821

format = "ULFO"  # LZFSE: el más pequeño, se abre en macOS 10.11 y posteriores
files = [app]
symlinks = {"Applications": "/Applications"}
icon = os.path.join(root, "macos", "AppIcon.icns")
background = os.path.join(root, "macos", "dmg-background.tiff")

window_rect = ((200, 160), (640, 400))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
icon_size = 112
text_size = 13
icon_locations = {
    os.path.basename(app): (170, 200),
    "Applications": (470, 200),
}

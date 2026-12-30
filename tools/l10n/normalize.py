#!/usr/bin/env python3
"""Pone los String Catalogs de la app de iPhone/iPad y sus widgets en el formato del repositorio
después de que Xcode los actualice desde el código (lo ejecuta tools/l10n/export.sh).

    tools/l10n/normalize.py [dir-instantánea-edición …]

Cada carpeta de instantánea contiene `app.xcstrings` y `widgets.xcstrings` tal como los dejó la exportación de una edición.
Una exportación descarta las claves sin traducir que el código de esa edición no usa (las pantallas de Smart Life
no están en la edición App Store), así que las claves de todas las ediciones se vuelven a juntar:
una clave que use cualquier edición se conserva, sin marca "stale". Después:

- formas plurales en inglés para los recuentos de PLURALS (la clave es la forma "other"),
- comentarios para las claves que llegan al código por el argumento de un helper (COMMENTS), donde Xcode
  no encuentra ninguno,
- shouldTranslate false para la marca y para las claves que son solo marcadores,

y cada catálogo se escribe como lo escribe merge.py (sangría 2, claves ordenadas, " : ").
"""
import json
import os
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
APP = "ios/Resources/Localizable.xcstrings"
WIDGETS = "widgets/Resources/Localizable.xcstrings"
INFOPLISTS = ["ios/Resources/AppStore/InfoPlist.xcstrings", "ios/Resources/SmartLife/InfoPlist.xcstrings"]

# Formas "one" en inglés de las claves que cuentan algo.
PLURALS = {
    APP: {
        "%lld rooms": "%lld room",
        "%lld devices": "%lld device",
        "%lld real devices linked": "%lld real device linked",
        "Controlling %lld devices": "Controlling %lld device",
        "%lld accessories": "%lld accessory",
        "%lld devices in your floor plan are now the real thing.": "%lld device in your floor plan is now the real thing.",
        "%lld pieces of furniture": "%lld piece of furniture",
        "%lld devices pinned": "%lld device pinned",
    },
    WIDGETS: {
        "%lld lights on": "%lld light on",
    },
}

# Claves pasadas a un helper que toma un LocalizedStringKey: Xcode las extrae sin comentario.
COMMENTS = {
    APP: {
        "Choose **Pair Phone…** (**Pair iPhone…** in older versions) — a code appears.":
            "Paso 2 del emparejamiento. Pair Phone… y Pair iPhone… son elementos de menú de House Control en el ordenador; "
            "déjalos como están allí (en inglés hasta que se traduzca la app del ordenador)",
        "On your computer, right-click the House Control icon: in the menu bar on a Mac, in the taskbar's tray on a PC.":
            "Paso 1 del emparejamiento",
        "Point this iPhone at the code. Both devices need to be on the same Wi-Fi.": "Pairing step 3",
        "Point this iPad at the code. Both devices need to be on the same Wi-Fi.": "Paso 3 del emparejamiento",
        "Save the code to Photos (below).": "Inicio de sesión en Smart Life, paso 1",
        "In Smart Life tap **+** → **Scan**, then the **photo** icon, and pick the code.":
            "Inicio de sesión en Smart Life, paso 2; + y Scan son los botones de la app Smart Life",
        "Confirm the login and come back here.": "Inicio de sesión en Smart Life, paso 3",
        "Next room": "Escaneo: botón bajo la cámara que termina esta habitación y empieza la siguiente; corto",
        "Done": "Botón que termina la pantalla o el escaneo",
        "Version": "Ajustes › Acerca de: la versión de la app",
        "Privacy": "Ajustes › Acerca de: junto a ello, lo que recopila la app",
        "Room": "Añadir dispositivos: selector de la habitación a la que van los dispositivos",
        "Kind": "Escaneo: etiqueta del selector, si el dispositivo fijado es una lámpara o un aire acondicionado",
        "Bridge": "Hue: título de sección sobre el Hue Bridge emparejado",
        "Server": "Home Assistant: título de sección sobre el servidor conectado",
        "Pair": "Hue: botón que inicia el emparejamiento con un bridge",
        "Connect": "Botón que conecta House Control a un servicio (Home Assistant, Apple Home)",
        "Allow": "Ajustes › Apple Home: botón pequeño que abre Ajustes de iOS para permitir HomeKit",
        "Turn off": "Ajustes › Apple Home: botón pequeño; deja de usar HomeKit",
        "Shortcuts": "Ajustes: título de sección sobre Acciones rápidas (el menú del icono de la app), no la app Atajos",
        "Name": "Título de sección sobre el campo del nombre de la casa",
        "Start from": "Casa nueva: título de sección sobre las distribuciones de partida",
        "Save as": "Revisión del escaneo: título de sección; guardar el escaneo como casa nueva o como otra planta",
        "Close": "Botón (y etiqueta de VoiceOver del botón ×) que cierra el escaneo",
        "Discard": "Revisión del escaneo: botón que descarta el escaneo",
        "Replace": "Botón de confirmación: la casa nueva sustituye a la que hay ahora",
        "Bring back": "Casas anteriores: botón que vuelve a poner la casa guardada como casa",
        "Beta": "VoiceOver: la insignia BETA",
        "Decide later": "Botón de alerta: dejar ambos planos como están por ahora",
        "Remove %@": "VoiceOver: quita un dispositivo fijado del escaneo; el marcador es su nombre",
        "Add %@": "VoiceOver: añade una acción rápida al icono de la app; el marcador es su nombre",
        "Preview: %@": "VoiceOver: el menú del icono de la app tal como se verá; el marcador lista sus elementos",
        "Floor name": "Revisión del escaneo: etiqueta del nombre de la planta que se añade",
        "Rooms": "Título de sección sobre las habitaciones del escaneo",
        "Developer": "Ajustes: título de sección sobre los enlaces del desarrollador",
        "Earlier homes": "Ajustes: menú de las casas guardadas antes de que algo las sustituyera",
        "Screen": "Shortcuts: the screen House Control opens on",
        "Home": "Atajos: House Control se abre en la casa en 3D",
        "Floor Plan": "Atajos: House Control se abre en el editor de planos",
        "Settings": "House Control's own settings",
        "Opens in Safari": "Pista de VoiceOver de un enlace",
        "Unpair": "Botón que termina el enlace con el ordenador emparejado",
    },
    WIDGETS: {
        "Scenes": "Widget: rótulo en versalitas sobre los botones de escena; también el nombre del widget",
        "Rooms": "Widget: rótulo en versalitas sobre las habitaciones",
        "No lamps in this home yet": "Widget without anything to show",
        "No room with lamps yet": "Widget without anything to show",
        "No air conditioner in this home": "Widget sin nada que mostrar",
        "On": "Atajos: nombre del parámetro encendido/apagado de una acción (si encender)",
        "Open": "Centro de control: estado del control antes de que la app se haya ejecutado (abre la app); también el nombre de su ajuste, qué pantalla abre",
        "Step": "Atajos: grados en que una acción cambia la consigna del aire acondicionado",
        "Room": "Una habitación de la casa (widget y Atajos)",
        "Light": "Una lámpara (sustantivo): nombre del widget, Atajos",
        "Home": "La casa en 3D (donde se abre la app); también el nombre de una casa que no tiene ninguno",
        "Screen": "Atajos: la pantalla en la que se abre House Control",
        "Floor Plan": "El editor de planos (donde se abre la app)",
        "Settings": "Los ajustes propios de House Control",
        "Climate": "Nombre del widget para un aire acondicionado",
        "All Lights": "Nombre del control del Centro de control que enciende/apaga todas las lámparas",
    },
}

# Nunca se traducen: el nombre de la app, y las claves que son solo un marcador.
KEEP = {"", "House Control", "%@", "%lld", "%@ %@", "%lld%%",
        "Home Assistant", "Philips Hue", "Apple Home", "Smart Life", "Hue Bridge"}
INFOPLIST_KEEP = {"CFBundleDisplayName", "CFBundleName"}


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def save(path, data):
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2, sort_keys=True, separators=(",", " : "))
        f.write("\n")


def unit(value):
    return {"stringUnit": {"state": "translated", "value": value}}


def united(cat, snapshots):
    """El catálogo con las claves de la exportación de cada edición."""
    data = load(os.path.join(ROOT, cat))
    strings = data["strings"]
    live = set()
    for snap in snapshots:
        for key, entry in snap["strings"].items():
            if entry.get("extractionState") != "stale":
                live.add(key)
            if key not in strings:
                strings[key] = entry
            else:
                # Conserva lo que tiene el catálogo; toma el comentario de una edición cuando no tiene ninguno.
                if "comment" not in strings[key] and "comment" in entry:
                    strings[key]["comment"] = entry["comment"]
    for key in live:
        if strings[key].get("extractionState") == "stale":
            del strings[key]["extractionState"]
    return data


def fix(cat, data):
    strings = data["strings"]
    for key, one in PLURALS.get(cat, {}).items():
        if key not in strings:
            print(f"  {cat}: sin clave {key!r} para su plural en inglés")
            continue
        strings[key].setdefault("localizations", {})["en"] = {
            "variations": {"plural": {"one": unit(one), "other": unit(key)}}}
    for key, comment in COMMENTS.get(cat, {}).items():
        if key in strings and not strings[key].get("comment"):
            strings[key]["comment"] = comment
    for key in KEEP:
        if key in strings:
            strings[key]["shouldTranslate"] = False


def main():
    snaps = sys.argv[1:]
    for cat, name in ((APP, "app.xcstrings"), (WIDGETS, "widgets.xcstrings")):
        found = [load(os.path.join(d, name)) for d in snaps if os.path.exists(os.path.join(d, name))]
        data = united(cat, found)
        fix(cat, data)
        save(os.path.join(ROOT, cat), data)
        print(f"{cat}: {len(data['strings'])} claves")
    for cat in INFOPLISTS:
        path = os.path.join(ROOT, cat)
        data = load(path)
        for key in INFOPLIST_KEEP & set(data["strings"]):
            data["strings"][key]["shouldTranslate"] = False
        save(path, data)
        print(f"{cat}: {len(data['strings'])} claves")


if __name__ == "__main__":
    main()

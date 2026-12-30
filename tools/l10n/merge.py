#!/usr/bin/env python3
"""Fusiona traducciones en los String Catalogs.

    tools/l10n/merge.py <idioma> translations.json

translations.json: [{"catalog": …, "key": …, "value": "…"}] o, para un recuento, un plural:
{"catalog": …, "key": …, "plural": {"one": "…", "other": "…"}} (decide el único número de la clave).
"catalog" es la ruta desde la raíz del repositorio (ios/Resources/Localizable.xcstrings…); un
texto de permiso que comparten ambas ediciones va a los dos catálogos InfoPlist. Las claves que ya no están en el
catálogo se avisan y se saltan. Tomado de GlassDash.
"""
import json
import os
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))


def unit(value):
    return {"stringUnit": {"state": "translated", "value": value}}


def main():
    lang, path = sys.argv[1], sys.argv[2]
    items = json.load(open(path, encoding="utf-8"))
    by_cat = {}
    for it in items:
        by_cat.setdefault(it["catalog"], []).append(it)
    for cat, its in by_cat.items():
        file = os.path.join(ROOT, cat)
        data = json.load(open(file, encoding="utf-8"))
        missing = 0
        for it in its:
            entry = data["strings"].get(it["key"])
            if entry is None:
                missing += 1
                print(f"  no está en {cat}: {it['key']!r}")
                continue
            locs = entry.setdefault("localizations", {})
            if it.get("plural"):
                locs[lang] = {"variations": {"plural": {k: unit(v) for k, v in it["plural"].items()}}}
            else:
                locs[lang] = unit(it["value"])
        with open(file, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=2, sort_keys=True, separators=(",", " : "))
            f.write("\n")
        print(f"{cat}: {len(its) - missing} fusionadas para {lang}, {missing} ausentes")


if __name__ == "__main__":
    main()

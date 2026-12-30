#!/usr/bin/env python3
# XcodeGen genera las dependencias de producto de un paquete local sin el
# enlace «package = …» a su XCLocalSwiftPackageReference, y Xcode (no
# xcodebuild) deja esos productos sin resolver: «Unable to resolve module
# dependency». Este paso posterior a la generación inserta el enlace que
# falta en cada XCSwiftPackageProductDependency cuyo producto sea de uno
# de los paquetes locales del proyecto. Es idempotente: si el enlace ya
# está, no toca nada.
import pathlib
import re
import sys

def main() -> int:
    # El proyecto generado vive junto a este script (ios/), se invoque
    # xcodegen desde donde se invoque.
    pbxproj = pathlib.Path(__file__).resolve().parent / "HouseControl.xcodeproj" / "project.pbxproj"
    if len(sys.argv) > 1:
        pbxproj = pathlib.Path(sys.argv[1])
    if not pbxproj.exists():
        print(f"corregir-enlaces: no existe {pbxproj}", file=sys.stderr)
        return 1
    texto = pbxproj.read_text(encoding="utf-8")

    # Referencias a paquetes locales: id -> ruta relativa declarada.
    locales = {}
    for m in re.finditer(
        r"([0-9A-F]{24}) /\* [^*]* \*/ = \{\s*isa = XCLocalSwiftPackageReference;\s*relativePath = ([^;]+);",
        texto,
    ):
        locales[m.group(1)] = m.group(2).strip().strip('"')
    if not locales:
        return 0
    # Hay un solo paquete local (../core, con todos los productos House*);
    # si algún día hay varios, cada producto se enlaza al único cuyo
    # nombre de carpeta o de paquete coincida, y si no hay coincidencia
    # clara no se adivina.
    def referencia_para(producto: str):
        if len(locales) == 1:
            return next(iter(locales))
        for ref, ruta in locales.items():
            if pathlib.PurePosixPath(ruta).name.lower() in producto.lower():
                return ref
        return None

    def corregir(bloque: re.Match) -> str:
        cuerpo = bloque.group(0)
        if "package = " in cuerpo:
            return cuerpo
        m = re.search(r"productName = ([^;]+);", cuerpo)
        if not m:
            return cuerpo
        ref = referencia_para(m.group(1).strip().strip('"'))
        if ref is None:
            return cuerpo
        # Insertar el enlace tras la línea isa, con la misma sangría.
        return re.sub(
            r"(isa = XCSwiftPackageProductDependency;\n)(\s*)",
            lambda x: x.group(1) + x.group(2) + f"package = {ref} /* XCLocalSwiftPackageReference \"{locales[ref]}\" */;\n" + x.group(2),
            cuerpo,
            count=1,
        )

    nuevo = re.sub(
        r"[0-9A-F]{24} /\* [^*]* \*/ = \{\s*isa = XCSwiftPackageProductDependency;.*?\n\s*\};",
        corregir,
        texto,
        flags=re.S,
    )
    if nuevo != texto:
        pbxproj.write_text(nuevo, encoding="utf-8")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())

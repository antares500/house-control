#!/usr/bin/swift
// Dibuja el fondo de la ventana de la imagen de disco (la app a la izquierda, Aplicaciones a la
// derecha, una flecha entre ambas) y escribe macos/dmg-background.tiff con imágenes 1x y 2x.
// Uso: ./scripts/make-dmg-background.swift   (scripts/release-mac.sh usa el resultado)
import AppKit

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
// Debe coincidir con la ventana y las posiciones de iconos de scripts/dmg-settings.py.
let size = CGSize(width: 640, height: 400)
let appCenter = CGPoint(x: 170, y: 200)
let applicationsCenter = CGPoint(x: 470, y: 200)

func render(scale: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    // El contexto ya viene escalado de puntos a los píxeles del rep (rep.size está en puntos).
    let ctx = NSGraphicsContext.current!.cgContext
    // El origen de AppKit es abajo a la izquierda; la composición de arriba está escrita de arriba abajo.
    ctx.translateBy(x: 0, y: size.height)
    ctx.scaleBy(x: 1, y: -1)

    // Un cielo claro de amanecer: Finder dibuja las etiquetas de los iconos en negro sobre una imagen de fondo,
    // incluso en modo oscuro, así que la ventana tiene que seguir clara.
    let space = CGColorSpaceCreateDeviceRGB()
    let sky = CGGradient(colorsSpace: space, colors: [
        NSColor(red: 0.93, green: 0.94, blue: 0.98, alpha: 1).cgColor,
        NSColor(red: 0.98, green: 0.95, blue: 0.91, alpha: 1).cgColor,
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])

    // Un resplandor cálido bajo la app, como si sus ventanas estuvieran encendidas.
    let glow = CGGradient(colorsSpace: space, colors: [
        NSColor(red: 1.0, green: 0.66, blue: 0.30, alpha: 0.28).cgColor,
        NSColor(red: 1.0, green: 0.72, blue: 0.36, alpha: 0).cgColor,
    ] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: appCenter, startRadius: 0, endCenter: appCenter, endRadius: 150, options: [])

    // La flecha de la app a Aplicaciones.
    let from = CGPoint(x: appCenter.x + 78, y: appCenter.y)
    let to = CGPoint(x: applicationsCenter.x - 78, y: appCenter.y)
    ctx.setStrokeColor(NSColor(red: 0.16, green: 0.18, blue: 0.26, alpha: 0.45).cgColor)
    ctx.setLineWidth(3)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.setLineDash(phase: 0, lengths: [1, 9])
    ctx.move(to: from)
    ctx.addLine(to: CGPoint(x: to.x - 6, y: to.y))
    ctx.strokePath()
    ctx.setLineDash(phase: 0, lengths: [])
    ctx.move(to: CGPoint(x: to.x - 12, y: to.y - 10))
    ctx.addLine(to: to)
    ctx.addLine(to: CGPoint(x: to.x - 12, y: to.y + 10))
    ctx.strokePath()

    // El texto, dibujado del derecho.
    ctx.saveGState()
    ctx.translateBy(x: 0, y: size.height)
    ctx.scaleBy(x: 1, y: -1)
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    let caption = NSAttributedString(string: "Arrastra House Control a Aplicaciones", attributes: [
        .font: NSFont.systemFont(ofSize: 15, weight: .semibold),
        .foregroundColor: NSColor(red: 0.10, green: 0.11, blue: 0.16, alpha: 0.9),
        .paragraphStyle: style,
    ])
    caption.draw(in: CGRect(x: 0, y: 84, width: size.width, height: 22))
    let hint = NSAttributedString(string: "Luego ábrela desde Aplicaciones y busca la casa en la barra de menús.", attributes: [
        .font: NSFont.systemFont(ofSize: 12),
        .foregroundColor: NSColor(red: 0.10, green: 0.11, blue: 0.16, alpha: 0.5),
        .paragraphStyle: style,
    ])
    hint.draw(in: CGRect(x: 0, y: 62, width: size.width, height: 18))
    // La app no está notarizada (sin Developer ID), así que macOS detiene su primer arranque una vez.
    let firstRun = NSAttributedString(string: "Primer arranque: Ajustes del Sistema → Privacidad y seguridad → Abrir igualmente.", attributes: [
        .font: NSFont.systemFont(ofSize: 12, weight: .medium),
        .foregroundColor: NSColor(red: 0.62, green: 0.36, blue: 0.08, alpha: 0.85),
        .paragraphStyle: style,
    ])
    firstRun.draw(in: CGRect(x: 0, y: 40, width: size.width, height: 18))
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let image = NSImage(size: size)
image.addRepresentation(render(scale: 1))
image.addRepresentation(render(scale: 2))
let out = root.appendingPathComponent("macos/dmg-background.tiff")
try! image.tiffRepresentation(using: .lzw, factor: 0)!.write(to: out)
print("✓ \(out.path)")

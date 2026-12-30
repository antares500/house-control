// swift-tools-version:5.9
import PackageDescription

// Dibuja los widgets como imágenes fijas, fuera de WidgetKit: `swift run render-widgets`
// (imágenes del README, el vídeo promocional). Las extensiones de widget mismas las compilan el proyecto Xcode de la
// app de iPhone y scripts/build-app.sh para el Mac.
let package = Package(
    name: "HouseWidgets",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../core")],
    targets: [
        .target(name: "WidgetViews", dependencies: [.product(name: "HouseCore", package: "core")],
                path: "Sources", exclude: ["HouseWidgets.swift"]),
        .executableTarget(name: "render-widgets", dependencies: ["WidgetViews", .product(name: "HouseCore", package: "core")],
                          path: "Render"),
    ]
)

// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "HouseControl",
    defaultLocalization: "en",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(path: "../core")
    ],
    targets: [
        .executableTarget(name: "HouseControl",
                          dependencies: [.product(name: "HouseCore", package: "core"),
                                         .product(name: "HouseSmartLife", package: "core"),
                                         .product(name: "HouseProviders", package: "core"),
                                         .product(name: "HouseProvidersBridge", package: "core")],
                          path: "Sources/HouseControl",
                          // El texto de menús y ventanas en los diez idiomas de la app de
                          // iPhone (scripts/build-app.sh copia las carpetas .lproj
                          // compiladas dentro de la app).
                          resources: [.process("Resources/Localizable.xcstrings"),
                                      .process("Resources/InfoPlist.xcstrings")])
    ]
)

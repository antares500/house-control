// swift-tools-version:5.9
import PackageDescription

// Lo que comparten las aplicaciones de macOS e iOS: el almacén de planos, las
// plataformas de dispositivos y la sincronización entre Mac e iPhone. Smart Life /
// Tuya es un módulo separado (HouseSmartLife), de modo que una compilación puede
// dejarlo fuera: la edición de la App Store para iPhone lo hace. HouseProviders es
// la capa común de proveedores directos, separada del código original para que las
// actualizaciones futuras entren con el mínimo conflicto. HouseProvidersBridge es
// el único módulo donde HouseProviders se encuentra con HouseCore y con las
// aplicaciones: fábrica de marcas, gestor de autoconexión y servicios del hub.
let package = Package(
    name: "HouseCore",
    platforms: [.macOS(.v13), .iOS(.v17)],
    products: [
        .library(name: "HouseCore", targets: ["HouseCore"]),
        .library(name: "HouseSmartLife", targets: ["HouseSmartLife"]),
        .library(name: "HouseProviders", targets: ["HouseProviders"]),
        .library(name: "HouseProvidersBridge", targets: ["HouseProvidersBridge"]),
    ],
    targets: [
        .target(name: "HouseCore", path: "Sources/HouseCore"),
        .target(name: "HouseSmartLife", dependencies: ["HouseCore", "HouseProviders"], path: "Sources/HouseSmartLife"),
        .target(name: "HouseProviders", path: "Sources/HouseProviders"),
        .target(name: "HouseProvidersBridge", dependencies: ["HouseCore", "HouseProviders"], path: "Sources/HouseProvidersBridge"),
        .testTarget(name: "HouseCoreTests", dependencies: ["HouseCore"], path: "Tests/HouseCoreTests"),
        .testTarget(name: "HouseSmartLifeTests", dependencies: ["HouseSmartLife", "HouseProviders"], path: "Tests/HouseSmartLifeTests"),
        .testTarget(name: "HouseProvidersTests", dependencies: ["HouseProviders"], path: "Tests/HouseProvidersTests"),
        .testTarget(name: "HouseProvidersBridgeTests", dependencies: ["HouseProvidersBridge"], path: "Tests/HouseProvidersBridgeTests"),
    ]
)

// swift-tools-version:5.9
import PackageDescription

// Lo que comparten las aplicaciones de macOS e iOS: el almacén de planos, las
// plataformas de dispositivos y la sincronización entre Mac e iPhone. Smart Life /
// Tuya es un módulo separado (HouseSmartLife), de modo que una compilación puede
// dejarlo fuera: la edición de la App Store para iPhone lo hace. HouseProviders es
// la capa común de proveedores directos, separada del código original para que las
// actualizaciones futuras entren con el mínimo conflicto.
let package = Package(
    name: "HouseCore",
    platforms: [.macOS(.v13), .iOS(.v17)],
    products: [
        .library(name: "HouseCore", targets: ["HouseCore"]),
        .library(name: "HouseSmartLife", targets: ["HouseSmartLife"]),
        .library(name: "HouseProviders", targets: ["HouseProviders"]),
    ],
    targets: [
        .target(name: "HouseCore", path: "Sources/HouseCore"),
        .target(name: "HouseSmartLife", dependencies: ["HouseCore"], path: "Sources/HouseSmartLife"),
        .target(name: "HouseProviders", path: "Sources/HouseProviders"),
        .testTarget(name: "HouseCoreTests", dependencies: ["HouseCore"], path: "Tests/HouseCoreTests"),
        .testTarget(name: "HouseSmartLifeTests", dependencies: ["HouseSmartLife"], path: "Tests/HouseSmartLifeTests"),
        .testTarget(name: "HouseProvidersTests", dependencies: ["HouseProviders"], path: "Tests/HouseProvidersTests"),
    ]
)

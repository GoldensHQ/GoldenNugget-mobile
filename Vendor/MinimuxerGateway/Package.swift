// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MinimuxerGateway",
    platforms: [
        .iOS(.v14),
    ],
    products: [
        .library(
            name: "DeviceGatewayAPI",
            targets: ["DeviceGatewayAPI"]
        ),
        .library(
            name: "SimpleIDeviceGateway",
            targets: ["SimpleIDeviceGateway"]
        ),
        .library(
            name: "SimpleIDeviceGateway-Dynamic",
            type: .dynamic,
            targets: ["SimpleIDeviceGateway"]
        )
    ],
    dependencies: [
        .package(path: "../MinimuxerCommon"),
        .package(name: "SimpleIDevice", path: "../../../simpleidevice/swift")
    ],
    targets: [
        .target(
            name: "DeviceGatewayAPI",
            dependencies: [
                .product(name: "MinimuxerCommon", package: "MinimuxerCommon")
            ],
            path: ".",
            exclude: [
                "simpleidevice"
            ],
            sources: [
                "BaseDeviceGateway.swift",
                "DeviceGatewayAPI.swift",
                "DeviceGatewayError.swift",
                "DeviceGatewayLogging.swift"
            ]
        ),

        .target(
            name: "SimpleIDeviceGateway",
            dependencies: [
                "DeviceGatewayAPI",
                .product(name: "MinimuxerCommon", package: "MinimuxerCommon"),
                .product(name: "SimpleIDevice", package: "SimpleIDevice")
            ],
            path: "simpleidevice"
        )
    ]
)

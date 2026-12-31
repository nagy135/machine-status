// swift-tools-version: 5.10
import PackageDescription

let package = Package(
  name: "machine-status",
  platforms: [.macOS(.v14)],
  products: [.executable(name: "machine-status", targets: ["MachineStatus"])],
  targets: [
    .executableTarget(name: "MachineStatus"),
    .testTarget(name: "MachineStatusTests", dependencies: ["MachineStatus"]),
  ]
)

// swift-tools-version: 5.9
import PackageDescription

let package = Package(
  name: "OrbitTrace",
  platforms: [.macOS(.v14)],
  products: [
    .library(name: "OrbitTrace", targets: ["OrbitTrace"]),
    .executable(name: "trace-bench", targets: ["TraceBench"]),
  ],
  targets: [
    .target(
      name: "COrbit",
      exclude: ["ThirdParty/SGP4/LICENSE"],
      publicHeadersPath: "include"
    ),
    .target(name: "OrbitTrace", dependencies: ["COrbit"]),
    .executableTarget(
      name: "TraceBench", dependencies: ["OrbitTrace"],
      resources: [
        .copy("Fixtures/FirstLight.json"), .copy("Fixtures/HoldoutGP.json"),
        .copy("Fixtures/HoldoutLines.json"),
      ]
    ),
    .testTarget(
      name: "OrbitTraceTests", dependencies: ["OrbitTrace"],
      resources: [.copy("Fixtures/Elements.json")]
    ),
  ],
  cxxLanguageStandard: .cxx17
)

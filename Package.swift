// swift-tools-version:5.9
import PackageDescription
// Sparkle 2.11.1(업데이트)은 vendor/에 넣어 둔다. 공식 배포 파일의 sha256 d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98
let vendor = Context.packageDirectory + "/vendor"
let package = Package(
  name: "Jaso", platforms: [.macOS(.v13)],
  targets: [
    .target(name: "JasoCore"),
    .executableTarget(name: "Jaso", dependencies: ["JasoCore"],
      swiftSettings: [.unsafeFlags(["-F", vendor])],
      linkerSettings: [.unsafeFlags(["-F", vendor, "-Xlinker", "-weak_framework", "-Xlinker", "Sparkle", "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
    .testTarget(name: "JasoCoreTests", dependencies: ["JasoCore"]),
  ])

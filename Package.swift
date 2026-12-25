// swift-tools-version: 6.0
import Foundation
import PackageDescription

let cltFrameworks = "/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
let cltUsrLib = "/Library/Developer/CommandLineTools/Library/Developer/usr/lib"
// Xcode ships its own Testing library. The standalone tools can coexist with it.
func usingStandaloneTools() -> Bool {
    let tools = "/Library/Developer/CommandLineTools"
    if let path = ProcessInfo.processInfo.environment["DEVELOPER_DIR"], !path.isEmpty {
        return URL(fileURLWithPath: path).standardizedFileURL.path == tools
    }
    let selector = Process()
    let output = Pipe()
    selector.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
    selector.arguments = ["-p"]
    selector.standardOutput = output
    do { try selector.run() } catch { return false }
    selector.waitUntilExit()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    return selector.terminationStatus == 0 &&
        String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == tools
}
let hasCLTTesting = usingStandaloneTools() &&
    FileManager.default.fileExists(atPath: cltFrameworks + "/Testing.framework")

let testSwiftSettings: [SwiftSetting] = hasCLTTesting
    ? [.unsafeFlags(["-F", cltFrameworks])]
    : []
let testLinkerSettings: [LinkerSetting] = hasCLTTesting
    ? [.unsafeFlags([
        "-F", cltFrameworks,
        "-Xlinker", "-rpath", "-Xlinker", cltFrameworks,
        "-Xlinker", "-rpath", "-Xlinker", cltUsrLib
    ])]
    : []

let package = Package(
    name: "MaskBar",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "MaskBar", targets: ["MaskBar"])],
    targets: [
        .target(name: "MaskBarCore", resources: [.process("Resources")]),
        .executableTarget(name: "MaskBar", dependencies: ["MaskBarCore"]),
        .testTarget(
            name: "MaskBarCoreTests",
            dependencies: ["MaskBarCore"],
            swiftSettings: testSwiftSettings,
            linkerSettings: testLinkerSettings
        )
    ]
)

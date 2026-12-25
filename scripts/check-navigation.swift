// Run with the path to a built app from an Accessibility-enabled terminal.
// Test only a disposable copy. Never send input to the user's running instance.
import AppKit
import ApplicationServices

enum CheckError: Error { case missing(String), command(String), unexpectedPage(String, [String]) }

func run(_ path: String, _ arguments: String...) throws {
    let command = Process()
    command.executableURL = URL(fileURLWithPath: path)
    command.arguments = arguments
    try command.run()
    command.waitUntilExit()
    if command.terminationStatus != 0 { throw CheckError.command(path) }
}

func value(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var raw: CFTypeRef?
    AXUIElementCopyAttributeValue(element, key as CFString, &raw)
    return raw
}

func labels(_ root: AXUIElement, _ role: String) -> [(String, AXUIElement)] {
    let kind = value(root, "AXRole") as? String
    if kind == role, let title = value(root, "AXDescription") as? String { return [(title, root)] }
    if kind == "AXTable" { return [] }
    let children = value(root, "AXChildren") as? [AXUIElement] ?? []
    return children.flatMap { labels($0, role) }
}

func test() throws {
    guard CommandLine.arguments.count == 2, AXIsProcessTrusted() else {
        throw CheckError.missing("Expected Accessibility access and a MaskBar.app path")
    }
    let id = "local.maskbar.check.\(UUID())"
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent(id)
    let app = dir.appendingPathComponent("MaskBar.app")
    try fm.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: dir) }
    try fm.copyItem(at: URL(fileURLWithPath: CommandLine.arguments[1]), to: app)
    try run("/usr/libexec/PlistBuddy", "-c", "Set :CFBundleIdentifier \(id)", app.path + "/Contents/Info.plist")
    try run("/usr/bin/codesign", "--force", "--sign", "-", app.path)
    let prefs = UserDefaults.standard
    let rules = (0..<300).map { ["bundleIdentifier":"example.\($0)", "applicationName":"App \($0)", "alias":"Notes"] }
    let data = try JSONSerialization.data(withJSONObject: ["rules":rules, "enabled":false, "hotkeyEnabled":false,
        "hideMenuBarIcon":true, "hideDockIcon":false, "positionMode":"manual", "theme":"system"])
    prefs.setPersistentDomain(["maskbar.settings.v1":data, "ui.language.v1":"en"], forName:id)
    prefs.synchronize()
    defer { prefs.removePersistentDomain(forName:id) }
    let process = Process()
    process.executableURL = app.appendingPathComponent("Contents/MacOS/MaskBar")
    process.arguments = ["--show-settings"]
    try process.run()
    defer {
        if process.isRunning { process.terminate() }
        process.waitUntilExit()
    }

    let target = AXUIElementCreateApplication(process.processIdentifier)
    var window: AXUIElement?
    for _ in 0..<80 {
        if let w = (value(target,"AXWindows") as? [AXUIElement])?.first,
           !labels(w, "AXHeading").isEmpty { window = w; break }
        usleep(100_000)
    }
    guard let window else { throw CheckError.missing("Settings") }
    let pages = ["Mask & Style", "App Rules", "Permissions", "General"]
    let buttons = labels(window, "AXButton")
    // Exercise every transition, including A → B → A and repeated presses.
    for a in pages {
        for b in pages {
            for title in [a,b,a] {
                guard let button = buttons.first(where: { $0.0 == title })?.1,
                      AXUIElementPerformAction(button,"AXPress" as CFString) == .success else {
                    throw CheckError.missing(title)
                }
                var visible = [String]()
                for _ in 0..<30 {
                    visible = labels(window, "AXHeading").map(\.0).filter(pages.contains)
                    if visible == [title] { break }
                    usleep(20_000)
                }
                guard visible == [title] else { throw CheckError.unexpectedPage(title, visible) }
            }
        }
    }
    print("Navigation checks passed: 300 rules, 16 ordered page pairs, 48 actions")
}

do { try test() } catch {
    print("Navigation checks failed: \(error)")
    exit(1)
}

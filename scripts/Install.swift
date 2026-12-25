// Only invoked after staging, signature checks and both app checks have passed.
import AppKit

enum InstallError: Error { case wrongTarget, anotherInstance, quitFailed, launchFailed }

let args = CommandLine.arguments
guard args.count == 5, ["temporary", "trash"].contains(args[4]) else { exit(2) }
let stage = URL(fileURLWithPath: args[1], isDirectory: true).resolvingSymlinksInPath()
// Resolve the parent for first installs too. A missing final path can keep /private/var.
let requested = URL(fileURLWithPath: args[2], isDirectory: true)
let target = requested.deletingLastPathComponent().resolvingSymlinksInPath()
    .appendingPathComponent(requested.lastPathComponent, isDirectory: true)
let identifier = args[3]
let candidate = stage.appendingPathComponent("MaskBar.app", isDirectory: true)
let previous = stage.appendingPathComponent("previous/MaskBar.app", isDirectory: true)
let fm = FileManager.default

func matching(_ app: NSRunningApplication) -> Bool {
    app.bundleIdentifier == identifier && app.bundleURL?.resolvingSymlinksInPath().path == target.path
}

func waitFor(_ condition: () -> Bool) -> Bool {
    let deadline = ContinuousClock.now + .seconds(8)
    while !condition() && ContinuousClock.now < deadline {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
    }
    return condition()
}

func quit(_ app: NSRunningApplication) throws {
    guard matching(app), app.isTerminated || (app.terminate() && waitFor({ app.isTerminated })) else {
        throw InstallError.quitFailed
    }
}

@MainActor final class LaunchState {
    var result: NSRunningApplication?
    var finished = false
}

@MainActor func launch() throws {
    let config = NSWorkspace.OpenConfiguration()
    config.arguments = ["--show-settings"]
    config.createsNewApplicationInstance = true
    let state = LaunchState()
    NSWorkspace.shared.openApplication(at: target, configuration: config) { app, error in
        DispatchQueue.main.async {
            state.result = error == nil ? app : nil
            state.finished = true
        }
    }
    guard waitFor({ state.finished }), let app = state.result, matching(app),
          waitFor({ app.isFinishedLaunching || app.isTerminated }) else { throw InstallError.launchFailed }
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.7))
    guard !app.isTerminated else { throw InstallError.launchFailed }
    print("Running MaskBar PID \(app.processIdentifier)")
}

@MainActor func install() throws {
    let existing = fm.fileExists(atPath: target.path)
    guard (try? fm.destinationOfSymbolicLink(atPath: target.path)) == nil,
          stage.deletingLastPathComponent().path == target.deletingLastPathComponent().path,
          stage.lastPathComponent.hasPrefix(".maskbar-install."), target.lastPathComponent == "MaskBar.app",
          Bundle(url: candidate)?.bundleIdentifier == identifier,
          !existing || Bundle(url: target)?.bundleIdentifier == identifier else { throw InstallError.wrongTarget }
    let running = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
    guard running.count <= 1, running.allSatisfy(matching) else { throw InstallError.anotherInstance }
    if existing {
        try fm.createDirectory(at: previous.deletingLastPathComponent(), withIntermediateDirectories: false)
    }
    if let app = running.first { try quit(app) }

    try replaceAndStart(existing: existing, wasRunning: !running.isEmpty,
                        start: launch, stopCandidate: {
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: identifier) where matching(app) {
            try quit(app)
        }
    })
}

@MainActor func replaceAndStart(existing: Bool, wasRunning: Bool,
                                start: () throws -> Void, stopCandidate: () throws -> Void) throws {
    var movedOld = false
    var movedNew = false
    do {
        if existing {
            try fm.moveItem(at: target, to: previous)
            movedOld = true
        }
        try fm.moveItem(at: candidate, to: target)
        movedNew = true
        try start()
    } catch {
        if movedNew {
            try stopCandidate()
            try fm.moveItem(at: target, to: candidate)
        }
        if movedOld { try fm.moveItem(at: previous, to: target) }
        if wasRunning { try start() }
        throw error
    }
    if movedOld {
        if args[4] == "trash" {
            var location: NSURL?
            try fm.trashItem(at: previous, resultingItemURL: &location)
            print("Previous copy moved to Trash as " + (location?.lastPathComponent ?? "MaskBar.app"))
        } else {
            try fm.removeItem(at: previous)
        }
    }
}

#if MASKBAR_TEST_ROLLBACK
// No Launch Services calls, even on a login session with a real MaskBar running.
MainActor.assumeIsolated {
    var attempts = 0
    do {
        try replaceAndStart(existing: true, wasRunning: true, start: {
            attempts += 1
            if attempts == 1 { throw InstallError.launchFailed }
        }, stopCandidate: {})
        exit(1)
    } catch InstallError.launchFailed where attempts == 2 {
        print("Simulated launch failure and recovery passed")
    } catch { exit(1) }
}
#else
do { try MainActor.assumeIsolated { try install() } } catch {
    print("Installation failed: \(error)")
    exit(1)
}
#endif

import AppKit
import ScreenCaptureKit
import MaskBarCore

struct MatchedBackground {
    let image: CGImage
    let lightText: Bool
    var signature: [UInt8] = []

    func differs(from other: Self) -> Bool {
        lightText != other.lightText || zip(signature, other.signature).contains { abs(Int($0) - Int($1)) > 4 }
    }
}

enum BackgroundSamplingError: Error {
    case permission, inspectionOutsideMenu, invalidRegion, unavailableDisplay, unavailableApplication, invalidImage
}

/// All capture is cropped by ScreenCaptureKit before being delivered to us.
/// Captures and reconstructed images are transient; this class never writes them.
@MainActor
final class BackgroundSampler {
    private var sources = CaptureSources<SCDisplay, SCRunningApplication>()

    struct Prepared {
        let background: MatchedBackground
        fileprivate let cache: BackgroundReconstruction.Cache
    }

    private var frame: BackgroundReconstruction.Cache?

    func clearFrame() { frame = nil }

    /// Only the controller can accept a result after revalidating its target.
    /// Publish the cache and paint in the same main-actor turn, with no await.
    func accept(_ result: Prepared) -> MatchedBackground {
        frame = result.cache
        return result.background
    }

    func invalidate() {
        clearFrame()
        sources.invalidate()
    }

    func sample(rect: CGRect, screen: NSScreen, isCurrent: @MainActor () -> Bool) async throws -> Prepared {
        guard OverlayGeometry.isNameRegion(rect, on: screen.frame) else { throw BackgroundSamplingError.invalidRegion }
        let image = try await capture(rect: rect, screen: screen, excludingOverlay: true, isCurrent: isCurrent)
        guard isCurrent() else { throw CancellationError() }
        let scale = screen.backingScaleFactor
        let priority: TaskPriority = frame == nil ? .userInitiated : .utility
        return try await Task.detached(priority: priority) { [frame] in
            var cached = frame ?? .init()
            let result = try Self.reconstruct(image: image, scale: scale, cache: &cached)
            return Prepared(background: result, cache: cached)
        }.value
    }

    /// Invoked only by the explicit menu-bar inspection action. No images persist.
    func inspect(rect: CGRect, screen: NSScreen, isCurrent: @MainActor () -> Bool) async throws
        -> (original: CGImage, actual: CGImage, nameInStrip: CGRect) {
        guard let bar = OverlayGeometry.inspectionStrip(for: rect, screen: screen.frame, visibleFrame: screen.visibleFrame) else {
            throw BackgroundSamplingError.inspectionOutsideMenu
        }
        func canInspect() -> Bool {
            isCurrent() && OverlayGeometry.inspectionStrip(for: rect, screen: screen.frame, visibleFrame: screen.visibleFrame) == bar
        }
        let original = try await capture(rect: bar, screen: screen, excludingOverlay: true, isCurrent: canInspect)
        let actual = try await capture(rect: bar, screen: screen, excludingOverlay: false, isCurrent: canInspect)
        let nameInStrip = CGRect(x: rect.minX - bar.minX, y: bar.maxY - rect.maxY, width: rect.width, height: rect.height)
        return (original, actual, nameInStrip)
    }

    private func capture(rect: CGRect, screen: NSScreen, excludingOverlay: Bool,
                         isCurrent: @MainActor () -> Bool) async throws -> CGImage {
        guard CGPreflightScreenCaptureAccess() else { throw BackgroundSamplingError.permission }
        guard isCurrent() else { throw CancellationError() }
        guard screen.frame.contains(rect),
              let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value else {
            throw BackgroundSamplingError.invalidRegion
        }
        if sources.current(at: .now) == nil {
            let requestGeneration = sources.generation
            // The overlay is intentionally hidden during app switches. Asking
            // for only on-screen windows can omit OUR app at precisely that time.
            let refreshed = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            guard requestGeneration == sources.generation else { throw CancellationError() }
            guard CGPreflightScreenCaptureAccess() else { throw BackgroundSamplingError.permission }
            guard isCurrent() else { throw CancellationError() }
            let own = refreshed.applications.first { $0.processID == ProcessInfo.processInfo.processIdentifier }
            sources.replace(requestGeneration, displays: refreshed.displays, overlay: own, at: .now)
        }
        guard let content = sources.current(at: .now) else {
            invalidate()
            throw BackgroundSamplingError.unavailableApplication
        }
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            invalidate()
            throw BackgroundSamplingError.unavailableDisplay
        }
        let filter = SCContentFilter(display: display, excludingApplications: excludingOverlay ? [content.overlay] : [], exceptingWindows: [])
        if #available(macOS 14.2, *) { filter.includeMenuBar = true }
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = CGRect(x: rect.minX - screen.frame.minX,
                                          y: screen.frame.maxY - rect.maxY,
                                          width: rect.width, height: rect.height)
        let scale = screen.backingScaleFactor
        configuration.width = max(12, Int((rect.width * scale).rounded()))
        configuration.height = max(12, Int((rect.height * scale).rounded()))
        configuration.showsCursor = false
        configuration.capturesAudio = false
        configuration.scalesToFit = true
        configuration.colorSpaceName = CGColorSpace.sRGB
        // Both paths above validate after their last suspension.
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        guard CGPreflightScreenCaptureAccess() else { throw BackgroundSamplingError.permission }
        return image
    }

    nonisolated static func reconstruct(image: CGImage, scale: CGFloat) throws -> MatchedBackground {
        var cache = BackgroundReconstruction.Cache()
        return try reconstruct(image: image, scale: scale, cache: &cache)
    }

    nonisolated private static func reconstruct(image: CGImage, scale: CGFloat,
                                               cache: inout BackgroundReconstruction.Cache) throws -> MatchedBackground {
        let width = image.width, height = image.height
        guard width >= 12, width <= 3000, height >= 12, height <= 256 else { throw BackgroundSamplingError.invalidImage }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let flags = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4, space: colorSpace, bitmapInfo: flags) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn, let result = cache.reconstruct(rgba: bytes, width: width, height: height, scale: scale),
              let provider = CGDataProvider(data: Data(result.rgba) as CFData),
              let background = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                       bytesPerRow: width * 4, space: colorSpace, bitmapInfo: CGBitmapInfo(rawValue: flags),
                                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
            throw BackgroundSamplingError.invalidImage
        }
        var signature: [UInt8] = []
        for y in [height / 6, height / 2, height * 5 / 6] {
            for column in 0..<8 {
                let offset = (y * width + (2 * column + 1) * width / 16) * 4
                signature.append(contentsOf: result.rgba[offset..<offset + 3])
            }
        }
        return MatchedBackground(image: background, lightText: result.lightText, signature: signature)
    }
}

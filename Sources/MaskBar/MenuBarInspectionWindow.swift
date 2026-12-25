import AppKit
import SwiftUI
import Combine
import MaskBarCore

@MainActor
final class MenuBarInspectionWindow: NSObject {
    private var window: NSWindow?
    private var languageSubscription: AnyCancellable?
    private var appearanceSubscription: AnyCancellable?

    override init() {
        super.init()
        languageSubscription = NotificationCenter.default.publisher(for: AppLocalization.didChange)
            .sink { [weak self] _ in
                self?.window?.title = AppLocalization.shared.text(.inspectionWindow, AppBranding.name)
            }
        appearanceSubscription = AppAppearance.shared.$preference
            .sink { [weak self] preference in
                AppAppearance.shared.apply(preference, to: self?.window)
            }
    }

    func show(original: CGImage, actual: CGImage, nameRect: CGRect, scale: CGFloat,
              application: String, diagnostics: LocalizedText) {
        let pixelRect = CGRect(x: nameRect.minX * scale, y: nameRect.minY * scale,
                               width: nameRect.width * scale, height: nameRect.height * scale)
        let detailWidth = min(original.width, Int(max(380, nameRect.maxX + 60) * scale))
        let crop = CGRect(x: 0, y: 0, width: detailWidth, height: original.height)
        let metrics = Self.edgeDifference(original: original, actual: actual, rect: pixelRect)
        let view = InspectionView(original: original, actual: actual, nameRect: nameRect,
                                  scale: scale, crop: crop, application: application,
                                  metrics: metrics, diagnostics: diagnostics)
        let window = self.window ?? NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1128, height: 600),
                                             styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = AppLocalization.shared.text(.inspectionWindow, AppBranding.name)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.contentMinSize = NSSize(width: 600, height: 360)
        AppAppearance.shared.apply(to: window)
        if self.window == nil { window.fitContentSize(NSSize(width: 1128, height: 600)) }
        window.center()
        self.window = window
        window.delegate = self
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    static func edgeDifference(original: CGImage, actual: CGImage, rect: CGRect) -> LocalizedText {
        func pixels(_ image: CGImage) -> [UInt8]? {
            var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
            return bytes.withUnsafeMutableBytes { ptr -> Bool in
                guard let context = CGContext(data: ptr.baseAddress, width: image.width, height: image.height,
                    bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                return true
            } ? bytes : nil
        }
        guard original.width == actual.width, original.height == actual.height,
              let a = pixels(original), let b = pixels(actual) else { return LocalizedText(.cannotCompare) }
        guard [rect.minX, rect.maxX, rect.minY, rect.maxY].allSatisfy(\.isFinite),
              rect.size.width > 0, rect.size.height > 0 else { return LocalizedText(.noBoundary) }
        let region = rect.intersection(CGRect(x: 0, y: 0, width: original.width, height: original.height))
        guard !region.isEmpty else { return LocalizedText(.noBoundary) }
        let x0 = Int(region.minX), x1 = Int(region.maxX) - 1
        let y0 = Int(region.minY), y1 = Int(region.maxY) - 1
        guard x1 >= x0, y1 >= y0 else { return LocalizedText(.noBoundary) }
        let w = original.width
        let edges: [[(Int, Int)]] = [
            (y0...y1).map { (x0, $0) }, (y0...y1).map { (x1, $0) },
            (x0...x1).map { ($0, y0) }, (x0...x1).map { ($0, y1) }
        ]
        let values = edges.map { points -> LocalizedText in
            let sum = points.reduce(0.0) { total, point in
                let index = (point.1 * w + point.0) * 4
                return total + (0..<3).reduce(0.0) { $0 + Double(abs(Int(a[index + $1]) - Int(b[index + $1]))) }
            }
            return .literal(String(format: "%.2f", sum / Double(points.count * 3)))
        }
        return .localized(.edgeErrors, values)
    }
}

extension MenuBarInspectionWindow: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        window?.contentView = nil
        window = nil
    }
}

private struct InspectionView: View {
    @ObservedObject var localization = AppLocalization.shared
    let original: CGImage
    let actual: CGImage
    let nameRect: CGRect
    let scale: CGFloat
    let crop: CGRect
    let application: String
    let metrics: LocalizedText
    let diagnostics: LocalizedText

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(localization.text(.inspectionTitle, application)).font(.title2.bold())
                Text(localization.text(.inspectionOriginal)).font(.headline)
                Image(decorative: original, scale: scale).resizable().scaledToFit()
                Text(localization.text(.inspectionActual)).font(.headline)
                Image(decorative: actual, scale: scale).resizable().scaledToFit()
                Text(localization.text(.inspectionZoom)).font(.headline)
                if let before = original.cropping(to: crop), let after = actual.cropping(to: crop) {
                    Image(decorative: before, scale: 1).resizable().interpolation(.none).scaledToFit().frame(maxWidth: 1000)
                    Image(decorative: after, scale: 1).resizable().interpolation(.none).scaledToFit().frame(maxWidth: 1000)
                }
                Text(localization.text(.inspectionRegion, String(Int(nameRect.minX)), String(Int(nameRect.width)), String(Int(nameRect.height))))
                Text(localization.text(metrics)).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                Text(localization.text(diagnostics)).font(.caption).textSelection(.enabled)
                Text(localization.text(.inspectionNote)).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 600, minHeight: 360)
        .background(Palette.content)
        .tint(Palette.accent)
        .environment(\.locale, Locale(identifier: localization.language.rawValue))
    }
}

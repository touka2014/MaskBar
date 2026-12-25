import AppKit

@MainActor
enum AppBranding {
    static let name = "MaskBar"

    static let appIcon: NSImage = {
        if let url = Bundle.main.url(forResource: "MaskBarIcon", withExtension: "png"),
           let image = NSImage(contentsOf: url) { return image }
        #if !MASKBAR_DISTRIBUTION
        // SwiftPM development runs do not have the packaged app resources.
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/MaskBarIcon.png")
        if let image = NSImage(contentsOf: source) { return image }
        #endif
        return NSImage(named: NSImage.applicationIconName) ?? NSImage()
    }()

    // Prism Veil monochrome template mark: a rounded prism mask framing the left
    // application title pill, followed by two compact menu segments on the right.
    static var menuBarIcon: NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()

            // Outer frosted-prism veil frame over the leading app name slot.
            let prismFrame = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 5.0, width: 8.2, height: 8.0),
                                          xRadius: 2.3, yRadius: 2.3)
            prismFrame.lineWidth = 1.4
            prismFrame.stroke()

            // Masked app-title capsule glowing inside the prism.
            let maskedSlot = NSBezierPath(roundedRect: NSRect(x: 3.4, y: 7.4, width: 4.4, height: 3.2),
                                          xRadius: 1.6, yRadius: 1.6)
            maskedSlot.fill()

            // Adjacent native menu items (e.g. File, Edit) left uncovered.
            let secondItem = NSBezierPath(roundedRect: NSRect(x: 11.0, y: 7.0, width: 2.5, height: 4.0),
                                          xRadius: 1.0, yRadius: 1.0)
            secondItem.fill()

            let thirdItem = NSBezierPath(roundedRect: NSRect(x: 14.4, y: 7.0, width: 2.3, height: 4.0),
                                         xRadius: 1.1, yRadius: 1.1)
            thirdItem.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = name
        return image
    }
}

import AppKit

extension NSWindow {
    /// AppKit constrains height for resizable windows, but does not constrain
    /// width. Bound both dimensions before initially centering a utility window.
    func fitContentSize(_ preferred: NSSize) {
        guard let visible = (screen ?? NSScreen.main)?.visibleFrame else {
            setContentSize(preferred)
            return
        }
        let chrome = frameRect(forContentRect: NSRect(origin: .zero, size: preferred)).height - preferred.height
        setContentSize(NSSize(width: min(preferred.width, max(contentMinSize.width, visible.width - 32)),
                              height: min(preferred.height, max(contentMinSize.height, visible.height - chrome - 32))))
    }
}

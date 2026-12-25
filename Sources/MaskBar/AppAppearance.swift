import AppKit
import Combine
import MaskBarCore

/// Persists the interface appearance preference and applies it per window.
/// Only MaskBar's own windows are themed, never `NSApp.appearance`, so the
/// overlay panel and status menu keep following the real system appearance.
@MainActor
final class AppAppearance: ObservableObject {
    static let shared = AppAppearance()

    @Published var preference: InterfaceAppearance {
        didSet {
            guard preference != oldValue else { return }
            defaults.set(preference.rawValue, forKey: InterfaceAppearance.preferenceKey)
        }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        preference = InterfaceAppearance(savedValue: defaults.string(forKey: InterfaceAppearance.preferenceKey))
    }

    static func nsAppearance(for preference: InterfaceAppearance) -> NSAppearance? {
        switch preference {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }

    var nsAppearance: NSAppearance? { Self.nsAppearance(for: preference) }

    func apply(_ preference: InterfaceAppearance? = nil, to window: NSWindow?) {
        window?.appearance = Self.nsAppearance(for: preference ?? self.preference)
    }
}

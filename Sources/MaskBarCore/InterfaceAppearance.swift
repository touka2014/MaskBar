import Foundation

/// Appearance of MaskBar's own windows (Settings and inspection).
/// The menu-bar overlay never follows this preference; it always matches the
/// real system menu bar.
public enum InterfaceAppearance: String, CaseIterable, Sendable {
    case system, light, dark

    public static let preferenceKey = "ui.appearance.v1"

    public init(savedValue: String?) {
        self = savedValue.flatMap(Self.init(rawValue:)) ?? .system
    }
}

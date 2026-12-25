import Foundation

public struct AliasRule: Codable, Identifiable, Equatable, Sendable {
    public var id: String { bundleIdentifier }
    public var bundleIdentifier: String
    public var applicationName: String
    public var alias: String
    public var isExcluded: Bool

    public init(bundleIdentifier: String, applicationName: String, alias: String, isExcluded: Bool = false) {
        self.bundleIdentifier = bundleIdentifier
        self.applicationName = applicationName
        self.alias = alias
        self.isExcluded = isExcluded
    }

    private enum CodingKeys: String, CodingKey {
        case bundleIdentifier, applicationName, alias, isExcluded
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        bundleIdentifier = try values.decode(String.self, forKey: .bundleIdentifier)
        applicationName = try values.decode(String.self, forKey: .applicationName)
        alias = try values.decode(String.self, forKey: .alias)
        isExcluded = try values.decodeIfPresent(Bool.self, forKey: .isExcluded) ?? false
    }
}

public enum MaskResolution: Equatable, Sendable {
    /// Cover the menu bar app title with `text`. An empty string hides the title cleanly.
    case masked(String)
    /// Leave the original application name visible.
    case excluded
}

public struct HotkeyShortcut: Codable, Equatable, Sendable {
    public var keyCode: UInt32
    public var command: Bool
    public var option: Bool
    public var control: Bool
    public var shift: Bool

    /// Default global toggle shortcut: ⌃⌥⌘M
    public static let defaultToggle = HotkeyShortcut(keyCode: 46, command: true, option: true, control: true, shift: false)
    /// Default global open-settings shortcut: ⌃⌥⌘,
    public static let defaultSettings = HotkeyShortcut(keyCode: 43, command: true, option: true, control: true, shift: false)

    public init(keyCode: UInt32, command: Bool, option: Bool, control: Bool, shift: Bool) {
        self.keyCode = keyCode
        self.command = command
        self.option = option
        self.control = control
        self.shift = shift
    }

    public var hasModifier: Bool { command || option || control || shift }

    public var isValid: Bool { hasModifier && Self.keyLabels[keyCode] != nil }

    public var displayString: String {
        var prefix = ""
        if control { prefix += "⌃" }
        if option { prefix += "⌥" }
        if shift { prefix += "⇧" }
        if command { prefix += "⌘" }
        return prefix + (Self.keyLabels[keyCode] ?? "#\(keyCode)")
    }

    public static let keyLabels: [UInt32: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
        27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
        37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N",
        46: "M", 47: ".", 49: "Space", 50: "`",
        96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9", 103: "F11",
        109: "F10", 111: "F12", 118: "F4", 120: "F2", 122: "F1"
    ]
}

public enum PositionMode: String, Codable, CaseIterable, Sendable {
    case automatic, manual
}

public enum OverlayTheme: String, Codable, CaseIterable, Sendable {
    case matched, system, light, dark, custom
}

public struct OverlaySettings: Codable, Equatable, Sendable {
    public var enabled = true
    public var defaultAlias = "Finder"
    public var onlyMappedApplications = false
    // Keep display order and first-match semantics, even before normalization.
    // Rebuild the index from the ordered rules when decoding.
    private var firstByID: [String: Int] = [:]
    private var orderedRules: [AliasRule] = []
    public var rules: [AliasRule] {
        get { orderedRules }
        set {
            orderedRules = newValue
            firstByID = Dictionary(newValue.indices.map { (newValue[$0].id, $0) },
                                   uniquingKeysWith: { first, _ in first })
        }
    }

    // Edits cannot change a key. A recycled editor cannot modify a deleted row.
    public mutating func editRule(_ id: String, alias: String? = nil, excluded: Bool? = nil) {
        guard let index = ruleIndex(id) else { return }
        if let alias { orderedRules[index].alias = alias }
        if let excluded { orderedRules[index].isExcluded = excluded }
    }

    public func ruleIndex(_ id: String) -> Int? { firstByID[id] }
    public var positionMode: PositionMode = .automatic
    public var theme: OverlayTheme = .matched
    public var backgroundHex = "202124"
    public var foregroundHex = "FFFFFF"
    public var fontSize: Double = 13
    public var manualX: Double = 52
    public var manualTop: Double = 0
    public var manualWidth: Double = 100
    public var manualHeight: Double = 24
    public var hideDockIcon = true
    public var hideMenuBarIcon = false
    public var hotkeyEnabled = true
    public var toggleHotkey: HotkeyShortcut = .defaultToggle
    public var settingsHotkey: HotkeyShortcut = .defaultSettings

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case enabled, defaultAlias, onlyMappedApplications, positionMode, theme
        case orderedRules = "rules"
        case backgroundHex, foregroundHex, fontSize, manualX, manualTop, manualWidth, manualHeight
        case hideDockIcon, hideMenuBarIcon, hotkeyEnabled, toggleHotkey, settingsHotkey
    }

    public init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let recovering = decoder.userInfo[SettingsDecoding.recoverFields] as? Bool == true
        func read<T: Decodable>(_ key: CodingKeys, default fallback: T) throws -> T {
            do { return try values.decodeIfPresent(T.self, forKey: key) ?? fallback }
            catch {
                guard recovering else { throw error }
                return fallback
            }
        }
        enabled = try read(.enabled, default: enabled)
        defaultAlias = try read(.defaultAlias, default: decoder.userInfo[SettingsDecoding.defaultAlias] as? String ?? defaultAlias)
        onlyMappedApplications = try read(.onlyMappedApplications, default: onlyMappedApplications)
        var decoded: [AliasRule] = []
        if recovering {
            if var entries = try? values.nestedUnkeyedContainer(forKey: .orderedRules) {
                while !entries.isAtEnd {
                    let entry = try entries.superDecoder()
                    if let rule = try? AliasRule(from: entry) { decoded.append(rule) }
                }
            }
        } else {
            decoded = try read(.orderedRules, default: [])
        }
        rules = decoded
        positionMode = PositionMode(rawValue: try read(.positionMode, default: positionMode.rawValue)) ?? positionMode
        theme = OverlayTheme(rawValue: try read(.theme, default: theme.rawValue)) ?? theme
        backgroundHex = try read(.backgroundHex, default: backgroundHex)
        foregroundHex = try read(.foregroundHex, default: foregroundHex)
        fontSize = try read(.fontSize, default: fontSize)
        manualX = try read(.manualX, default: manualX)
        manualTop = try read(.manualTop, default: manualTop)
        manualWidth = try read(.manualWidth, default: manualWidth)
        manualHeight = try read(.manualHeight, default: manualHeight)
        hideDockIcon = try read(.hideDockIcon, default: hideDockIcon)
        hideMenuBarIcon = try read(.hideMenuBarIcon, default: hideMenuBarIcon)
        hotkeyEnabled = try read(.hotkeyEnabled, default: hotkeyEnabled)
        toggleHotkey = try read(.toggleHotkey, default: toggleHotkey)
        settingsHotkey = try read(.settingsHotkey, default: settingsHotkey)
        self = normalized()
    }

    /// Keep text-field edits and stored numbers safe for AppKit and Int conversion.
    /// The same ranges are used by the sliders; aliases are never rewritten.
    public func normalized(previous _: Self? = nil) -> Self {
        var result = self
        func bounded(_ value: Double, _ range: ClosedRange<Double>, _ fallback: Double) -> Double {
            value.isFinite ? min(range.upperBound, max(range.lowerBound, value)) : fallback
        }
        result.fontSize = bounded(fontSize, 10...18, 13)
        result.manualX = bounded(manualX, 0...300, 52)
        result.manualTop = bounded(manualTop, 0...16, 0)
        result.manualWidth = bounded(manualWidth, 8...500, 100)
        result.manualHeight = bounded(manualHeight, 16...48, 24)
        if !result.toggleHotkey.isValid { result.toggleHotkey = .defaultToggle }
        if !result.settingsHotkey.isValid { result.settingsHotkey = .defaultSettings }
        if firstByID.count != rules.count || firstByID[""] != nil {
            result.rules = rules.indices.compactMap { i in
                let id = rules[i].id
                return !id.isEmpty && firstByID[id] == i ? rules[i] : nil
            }
        }
        return result
    }

    /// Resolve whether and how an application should be masked.
    /// An empty alias masks the original title with a clean blank surface;
    /// `isExcluded` explicitly leaves the native title visible.
    public func mask(for bundleIdentifier: String?) -> MaskResolution {
        if let bundleIdentifier, let index = ruleIndex(bundleIdentifier) {
            let rule = rules[index]
            return rule.isExcluded ? .excluded : .masked(Self.trimmed(rule.alias))
        }
        if onlyMappedApplications { return .excluded }
        return .masked(Self.trimmed(defaultAlias))
    }

    private static func trimmed(_ value: String) -> String {
        if let first = value.utf8.first, let last = value.utf8.last,
           (33...126).contains(first), (33...126).contains(last) { return value }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

import Foundation

public enum InterfaceLanguage: String, CaseIterable, Sendable {
    case chinese = "zh-Hans", english = "en", japanese = "ja", korean = "ko"

    public var nativeName: String {
        switch self {
        case .chinese: return "简体中文"
        case .english: return "English"
        case .japanese: return "日本語"
        case .korean: return "한국어"
        }
    }

    public static func matching(_ preferences: [String]) -> Self {
        for preference in preferences {
            switch preference.replacingOccurrences(of: "_", with: "-").lowercased().split(separator: "-").first {
            case "zh": return .chinese
            case "en": return .english
            case "ja": return .japanese
            case "ko": return .korean
            default: continue
            }
        }
        return .english
    }
}

public enum LanguagePreference: String, CaseIterable, Sendable {
    case system, chinese = "zh-Hans", english = "en", japanese = "ja", korean = "ko"

    public init(savedValue: String?) { self = savedValue.flatMap(Self.init(rawValue:)) ?? .system }

    public func resolved(preferredLanguages: [String]) -> InterfaceLanguage {
        InterfaceLanguage(rawValue: rawValue) ?? .matching(preferredLanguages)
    }
}

/// Store semantic messages instead of already-translated text, so existing
/// statuses, nested errors and inspection snapshots can change language live.
public indirect enum LocalizedText: Equatable, Sendable {
    case localized(LocalizationKey, [LocalizedText])
    case literal(String)

    public init(_ key: LocalizationKey, _ arguments: String...) {
        self = .localized(key, arguments.map(Self.literal))
    }
}

public enum LocalizationCatalog {
    private static let resources: Bundle = {
        // Packaged apps load their signed localization resources from the bundle.
        if let url = Bundle.main.resourceURL?.appendingPathComponent("MaskBar_MaskBarCore.bundle"),
           let bundle = Bundle(url: url) { return bundle }
        #if MASKBAR_DISTRIBUTION
        preconditionFailure("Missing packaged localization resources")
        #else
        return Bundle.module
        #endif
    }()

    public static var resourceBundleURL: URL { resources.bundleURL }

    private static let bundles: [InterfaceLanguage: Bundle] = Dictionary(uniqueKeysWithValues:
        InterfaceLanguage.allCases.map { language in
            // SwiftPM normalizes localization directory names to lowercase.
            let url = resources.bundleURL.appendingPathComponent(language.rawValue.lowercased() + ".lproj")
            guard let bundle = Bundle(url: url) else {
                preconditionFailure("Missing localization bundle: \(language.rawValue)")
            }
            return (language, bundle)
        })

    public static func text(_ message: LocalizedText, language: InterfaceLanguage) -> String {
        switch message {
        case .literal(let value): return value
        case .localized(let key, let arguments):
            let fallback = bundles[.english]!.localizedString(forKey: key.rawValue, value: key.rawValue, table: nil)
            let template = bundles[language]!.localizedString(forKey: key.rawValue, value: fallback, table: nil)
            return format(template, arguments: arguments.map { text($0, language: language) })
        }
    }

    // Replace matches from the original template in reverse order. User-supplied
    // names containing braces or percent signs must never be interpreted again.
    private static let placeholderPattern = try! NSRegularExpression(pattern: #"\{(\d+)\}"#)

    public static func format(_ template: String, arguments: [String]) -> String {
        guard !arguments.isEmpty else { return template }
        let source = template as NSString
        let result = NSMutableString(string: template)
        for match in placeholderPattern.matches(in: template, range: NSRange(location: 0, length: source.length)).reversed() {
            guard let index = Int(source.substring(with: match.range(at: 1))), arguments.indices.contains(index) else { continue }
            result.replaceCharacters(in: match.range, with: arguments[index])
        }
        return result as String
    }

    /// Read each table directly for coverage checks, without fallback hiding gaps.
    public static func translations(for language: InterfaceLanguage) throws -> [String: String] {
        let url = bundles[language]!.url(forResource: "Localizable", withExtension: "strings")!
        let data = try Data(contentsOf: url)
        return try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as! [String: String]
    }
}

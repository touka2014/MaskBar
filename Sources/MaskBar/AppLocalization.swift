import AppKit
import Combine
import MaskBarCore

@MainActor
final class AppLocalization: ObservableObject {
    static let shared = AppLocalization()
    static let didChange = Notification.Name("MaskBarInterfaceLanguageDidChange")
    static let preferenceKey = "ui.language.v1"

    @Published var preference: LanguagePreference {
        didSet {
            defaults.set(preference.rawValue, forKey: Self.preferenceKey)
            updateLanguage()
        }
    }
    @Published private(set) var language: InterfaceLanguage
    @Published private(set) var systemLanguage: InterfaceLanguage
    private let defaults: UserDefaults
    private let preferredLanguages: () -> [String]
    private var observer: AnyCancellable?

    init(defaults: UserDefaults = .standard, preferredLanguages: @escaping () -> [String] = { Locale.preferredLanguages }) {
        self.defaults = defaults
        self.preferredLanguages = preferredLanguages
        let saved = LanguagePreference(savedValue: defaults.string(forKey: Self.preferenceKey))
        preference = saved
        language = saved.resolved(preferredLanguages: preferredLanguages())
        systemLanguage = .matching(preferredLanguages())
        observer = NotificationCenter.default.publisher(for: NSLocale.currentLocaleDidChangeNotification)
            .sink { [weak self] _ in
                if Thread.isMainThread {
                    MainActor.assumeIsolated { self?.updateLanguage() }
                } else {
                    Task { @MainActor [weak self] in self?.updateLanguage() }
                }
            }
    }

    private func updateLanguage() {
        systemLanguage = .matching(preferredLanguages())
        language = preference.resolved(preferredLanguages: preferredLanguages())
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    func text(_ message: LocalizedText) -> String { LocalizationCatalog.text(message, language: language) }
    func text(_ key: LocalizationKey, _ arguments: String...) -> String {
        text(.localized(key, arguments.map(LocalizedText.literal)))
    }
}

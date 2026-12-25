import AppKit
import MaskBarCore

enum LocalizationSmokeChecks {
    @MainActor static func run() {
        if Bundle.main.bundlePath.hasSuffix(".app") {
            let bundledResources = Bundle.main.resourceURL?.appendingPathComponent("MaskBar_MaskBarCore.bundle")
            let actualResources = LocalizationCatalog.resourceBundleURL
            precondition(actualResources.resolvingSymlinksInPath().path == bundledResources?.resolvingSymlinksInPath().path,
                         "Packaged apps must not depend on resources in the source checkout")
        }
        let suite = "io.github.touka2014.MaskBar.LocalizationChecks.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let originalSettings = Data(#"{"defaultAlias":"My original alias","rules":[]}"#.utf8)
        defaults.set(originalSettings, forKey: SettingsStore.key)
        var systemLanguages = ["en-GB"]
        let localization = AppLocalization(defaults: defaults, preferredLanguages: { systemLanguages })
        precondition(localization.preference == .system && localization.language == .english)
        for language in InterfaceLanguage.allCases {
            localization.preference = LanguagePreference(rawValue: language.rawValue)!
            let restored = AppLocalization(defaults: defaults, preferredLanguages: { systemLanguages })
            precondition(restored.language == language && restored.preference == localization.preference)
            precondition(localization.text(.menuSettings) != "menuSettings")
            precondition(localization.text(.appName) == "MaskBar")
        }
        systemLanguages = ["ja-JP"]
        NotificationCenter.default.post(name: NSLocale.currentLocaleDidChangeNotification, object: nil)
        precondition(localization.language == .korean, "Manual override must survive system language changes")
        localization.preference = .system
        precondition(localization.language == .japanese)
        systemLanguages = ["de-DE", "ko-KR"]
        NotificationCenter.default.post(name: NSLocale.currentLocaleDidChangeNotification, object: nil)
        precondition(localization.language == .korean && localization.systemLanguage == .korean)
        precondition(defaults.data(forKey: SettingsStore.key) == originalSettings, "Language changes must preserve aliases")
        for language in InterfaceLanguage.allCases {
            precondition((try! LocalizationCatalog.translations(for: language)).count == LocalizationKey.allCases.count)
        }
        print("Localization checks passed: default/system matching, all four manual choices, preference persistence, live system updates, alias preservation and bundled resources.")
    }
}

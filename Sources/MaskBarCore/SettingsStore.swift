import Foundation

enum SettingsDecoding {
    static let defaultAlias = CodingUserInfoKey(rawValue: "MaskBar.initialAlias")!
    static let recoverFields = CodingUserInfoKey(rawValue: "MaskBar.recoverFields")!
}

public enum SettingsStore {
    public static let key = "maskbar.settings.v1"
    public static let recoveryKey = "maskbar.settings.unreadableBackup.v1"
    public static let initialLaunchKey = "maskbar.hasLaunched.v1"

    public static func load(from defaults: UserDefaults, defaultAlias: String) -> OverlaySettings {
        var settings = OverlaySettings()
        settings.defaultAlias = defaultAlias
        // Only MaskBar's own preferences participate in loading and recovery.
        if let original = defaults.object(forKey: key) {
            if let data = original as? Data {
                let decoder = JSONDecoder()
                decoder.userInfo[SettingsDecoding.defaultAlias] = defaultAlias
                do {
                    settings = try decoder.decode(OverlaySettings.self, from: data)
                } catch {
                    defaults.set(original, forKey: recoveryKey)
                    decoder.userInfo[SettingsDecoding.recoverFields] = true
                    if let repaired = try? decoder.decode(OverlaySettings.self, from: data) { settings = repaired }
                }
            } else {
                defaults.set(original, forKey: recoveryKey)
            }
        }
        save(settings, to: defaults)
        return settings
    }

    public static func save(_ settings: OverlaySettings, to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(settings.normalized()) { defaults.set(data, forKey: key) }
    }

    public static func consumeFirstLaunch(in defaults: UserDefaults) -> Bool {
        if defaults.bool(forKey: initialLaunchKey) { return false }
        defaults.set(true, forKey: initialLaunchKey)
        return true
    }
}

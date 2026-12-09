import Foundation

struct KeyboardHapticsSettingsStore {
    /// Read at every key press, so kept for a moment (`KeyboardHotDefaults`).
    private let defaults: KeyboardHotDefaults

    init(defaults: UserDefaults = UserDefaults(suiteName: KeyVoxIPCBridge.appGroupID) ?? .standard) {
        self.defaults = KeyboardHotDefaults(defaults)
    }

    var isKeypressHapticsEnabled: Bool {
        defaults.object(forKey: UserDefaultsKeys.keyboardHapticsEnabled) as? Bool ?? true
    }
}

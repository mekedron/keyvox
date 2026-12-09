import Foundation
import KeyVoxKeyboardThemes
import KeyVoxStyleRewrite
import KeyVoxTypingLanguageCatalog

final class KeyboardAppSettingsStore {
    private enum EnvironmentKeys {
        static let bypassVibesTrial = "KEYVOX_BYPASS_VIBES_TRIAL"
    }

    private let defaults: UserDefaults?
    private let isVibesAIInstalledProvider: () -> Bool

    /// The settings each key press reads, kept for a moment (`KeyboardHotDefaults`).
    private let hotDefaults: KeyboardHotDefaults

    init(
        defaults: UserDefaults? = UserDefaults(suiteName: KeyVoxIPCBridge.appGroupID),
        isVibesAIInstalledProvider: @escaping () -> Bool = {
            KeyboardModelAvailability.isVibesAIInstalled()
        }
    ) {
        self.defaults = defaults
        self.isVibesAIInstalledProvider = isVibesAIInstalledProvider
        hotDefaults = KeyboardHotDefaults(defaults)
    }

    /// Reads every setting afresh from now on, as when the keyboard appears.
    func reloadSettings() {
        hotDefaults.reload()
    }

    var hasCompletedOnboarding: Bool {
        defaults?.bool(forKey: UserDefaultsKeys.App.hasCompletedOnboarding) == true
    }

    var selectedVibeTitle: String {
        selectedVibe.displayName
    }

    var selectedVibeStyle: StyleRewriteStyle {
        selectedVibe
    }

    var isVibesAvailable: Bool {
        true
    }

    /// Whether Vibes' model is installed. Checking reads the disk, and a key press or an update
    /// asks several times, so the answer is kept until the main thread's current turn ends.
    var isVibesAIInstalled: Bool {
        if let isInstalled = vibesAIInstalledThisTurn {
            return isInstalled
        }
        let isInstalled = isVibesAIInstalledProvider()
        vibesAIInstalledThisTurn = isInstalled
        DispatchQueue.main.async { [weak self] in
            self?.vibesAIInstalledThisTurn = nil
        }
        return isInstalled
    }

    private var vibesAIInstalledThisTurn: Bool?

    var canUseVibes: Bool {
        guard isVibesAvailable else { return false }
        if isVibesTrialBypassedForCurrentBuild {
            return true
        }

        if hotDefaults.bool(forKey: UserDefaultsKeys.App.isVibesUnlocked) {
            return true
        }

        guard let trialStartedAt = hotDefaults.object(forKey: UserDefaultsKeys.App.vibesTrialStartedAt) as? Date else {
            return false
        }

        return Date().timeIntervalSince(trialStartedAt) < effectiveVibesTrialDuration
    }

    private var effectiveVibesTrialDuration: TimeInterval {
        #if DEBUG
        let storedDebugDuration = defaults?.double(forKey: UserDefaultsKeys.App.debugVibesTrialDuration) ?? 0
        if storedDebugDuration > 0 {
            return storedDebugDuration
        }
        #endif

        return KeyVoxVibesTrialPolicy.duration
    }

    private var isVibesTrialBypassedForCurrentBuild: Bool {
        #if DEBUG
        let value = ProcessInfo.processInfo.environment[EnvironmentKeys.bypassVibesTrial]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return value == "1" || value == "true" || value == "yes"
        #else
        return false
        #endif
    }

    var selectedVibe: StyleRewriteStyle {
        guard canUseVibes, isVibesAIInstalled else {
            return .none
        }

        guard let rawValue = hotDefaults.object(forKey: UserDefaultsKeys.selectedVibe) as? String,
              let style = StyleRewriteStyle(rawValue: rawValue) else {
            return .none
        }

        return style.resolvedForModelAvailability(isVibesAvailable)
    }

    func normalizeSelectedVibeIfNeeded() {
        guard let rawValue = defaults?.string(forKey: UserDefaultsKeys.selectedVibe),
              let style = StyleRewriteStyle(rawValue: rawValue) else {
            return
        }

        let resolvedStyle = canUseVibes && isVibesAIInstalled ? style : .none
        guard resolvedStyle != style else { return }
        defaults?.set(resolvedStyle.rawValue, forKey: UserDefaultsKeys.selectedVibe)
        KeyVoxIPCBridge.publishVibeSelectionChanged()
    }

    @discardableResult
    func advanceSelectedVibe() -> String {
        guard canUseVibes, isVibesAIInstalled else {
            defaults?.set(StyleRewriteStyle.none.rawValue, forKey: UserDefaultsKeys.selectedVibe)
            KeyVoxIPCBridge.publishVibeSelectionChanged()
            return StyleRewriteStyle.none.displayName
        }

        let styles = StyleRewriteStyle.allCases
        guard styles.isEmpty == false else { return selectedVibe.displayName }
        let currentStyle = selectedVibe
        let currentIndex = styles.firstIndex(of: currentStyle) ?? 0
        let nextIndex = (currentIndex + 1) % styles.count
        let nextStyle = styles[nextIndex]
        defaults?.set(nextStyle.rawValue, forKey: UserDefaultsKeys.selectedVibe)
        KeyVoxIPCBridge.publishVibeSelectionChanged()
        return nextStyle.displayName
    }

    var isListFormattingEnabled: Bool {
        hotDefaults.object(forKey: UserDefaultsKeys.listFormattingEnabled) as? Bool ?? true
    }

    var isAutoParagraphsEnabled: Bool {
        hotDefaults.object(forKey: UserDefaultsKeys.autoParagraphsEnabled) as? Bool ?? true
    }

    var isLeftHandedKeyboardLayoutEnabled: Bool {
        defaults?.object(forKey: UserDefaultsKeys.leftHandedKeyboardLayoutEnabled) as? Bool ?? false
    }

    /// Which buttons the user's toolbar shows and where, as saved in the KeyVox app.
    var toolbarLayout: KeyboardToolbarLayout {
        let rawValue = defaults?.string(forKey: UserDefaultsKeys.keyboardToolbarLayout)
        let isLeftHanded = isLeftHandedKeyboardLayoutEnabled
        // The keyboard reads the layout on every update; it is decoded again only once it changed.
        if let decoded = decodedToolbarLayout, decoded.rawValue == rawValue, decoded.isLeftHanded == isLeftHanded {
            return decoded.layout
        }
        let layout = KeyboardToolbarLayoutStorage.layout(fromRawValue: rawValue, isLeftHanded: isLeftHanded)
        decodedToolbarLayout = (rawValue, isLeftHanded, layout)
        return layout
    }

    private var decodedToolbarLayout: (rawValue: String?, isLeftHanded: Bool, layout: KeyboardToolbarLayout)?

    var keyboardTheme: KeyboardThemeID {
        KeyboardThemeID.resolved(rawValue: defaults?.string(forKey: UserDefaultsKeys.keyboardTheme))
    }

    var isCompactKeysEnabled: Bool {
        defaults?.object(forKey: UserDefaultsKeys.compactKeysEnabled) as? Bool ?? true
    }

    var isCompactKeysActive: Bool {
        defaults?.object(forKey: UserDefaultsKeys.compactKeysActive) as? Bool ?? false
    }

    func setCompactKeysActive(_ active: Bool) {
        defaults?.set(active, forKey: UserDefaultsKeys.compactKeysActive)
    }

    var isSplitKeyboardEnabled: Bool {
        defaults?.object(forKey: UserDefaultsKeys.splitKeyboardEnabled) as? Bool ?? true
    }

    /// Whether the keyboard is split where it may split; split until the user pinches it together.
    var isSplitKeyboardActive: Bool {
        defaults?.object(forKey: UserDefaultsKeys.splitKeyboardActive) as? Bool ?? true
    }

    func setSplitKeyboardActive(_ active: Bool) {
        defaults?.set(active, forKey: UserDefaultsKeys.splitKeyboardActive)
    }

    var isAutoCapitalizationEnabled: Bool {
        hotDefaults.object(forKey: UserDefaultsKeys.autoCapitalizationEnabled) as? Bool ?? true
    }

    var isAutoCorrectionEnabled: Bool {
        hotDefaults.object(forKey: UserDefaultsKeys.autoCorrectionEnabled) as? Bool ?? true
    }

    var isShiftCapsLockEnabled: Bool {
        hotDefaults.object(forKey: UserDefaultsKeys.shiftCapsLockEnabled) as? Bool ?? true
    }

    var isPredictiveTextEnabled: Bool {
        hotDefaults.object(forKey: UserDefaultsKeys.predictiveTextEnabled) as? Bool ?? true
    }

    var isSwipeTypingEnabled: Bool {
        hotDefaults.object(forKey: UserDefaultsKeys.swipeTypingEnabled) as? Bool ?? true
    }

    /// Whether the letter keys take touches near their edges for the letter the typing most likely
    /// wants next; read each time the keyboard resolves a field's typing traits.
    var isAdaptiveKeyTargetsEnabled: Bool {
        hotDefaults.object(forKey: UserDefaultsKeys.adaptiveKeyTargetsEnabled) as? Bool ?? true
    }

    /// Whether a finger sliding left from delete deletes whole words; read as each finger lands on
    /// delete, so a change in the KeyVox app applies to the next one.
    var isDeleteSwipeEnabled: Bool {
        defaults?.object(forKey: UserDefaultsKeys.deleteSwipeEnabled) as? Bool ?? true
    }

    /// How far a finger slides left from delete before it deletes words; read as each finger lands
    /// on delete, as `isDeleteSwipeEnabled` is.
    var deleteSwipeDistances: KeyboardDeleteSwipeDistances {
        KeyboardDeleteSwipeDistances(defaults: defaults)
    }

    /// Whether a finger sliding right from Shift puts back the words delete just deleted; read as a
    /// finger lands on Shift while there are words to put back, so a change in the KeyVox app
    /// applies to the next one.
    var isRestoreSwipeEnabled: Bool {
        defaults?.object(forKey: UserDefaultsKeys.restoreSwipeEnabled) as? Bool ?? true
    }

    /// Whether 123 works like Shift: a tap opens the symbol pages for one symbol, a quick double tap
    /// locks them until ABC; off unless the user turns it on. Read at each tap on the page key, so a
    /// change in the KeyVox app applies to the next one.
    var isPageKeyShiftEnabled: Bool {
        defaults?.object(forKey: UserDefaultsKeys.pageKeyShiftEnabled) as? Bool ?? false
    }

    /// Whether the bottom row shows the emoji key; the emoji keyboard itself is always there, a hold
    /// on the page key away.
    var isEmojiKeyEnabled: Bool {
        defaults?.object(forKey: UserDefaultsKeys.emojiKeyEnabled) as? Bool ?? true
    }

    var isPeriodShortcutEnabled: Bool {
        hotDefaults.object(forKey: UserDefaultsKeys.periodShortcutEnabled) as? Bool ?? true
    }

    var prefersBuiltInMicrophone: Bool {
        defaults?.object(forKey: UserDefaultsKeys.preferBuiltInMicrophone) as? Bool ?? true
    }

    /// The typing languages the user saved in the KeyVox app, kept to those in `catalog`, with the
    /// layout chosen for each.
    func typingLanguageSelection(catalog: TypingLanguageCatalog) -> KeyboardTypingLanguageSelection {
        KeyboardTypingLanguageSelection(
            savedLanguages: defaults?.stringArray(forKey: UserDefaultsKeys.keyboardTypingLanguages) ?? [],
            savedLetterLayouts: defaults?.dictionary(forKey: UserDefaultsKeys.keyboardLetterLayouts) as? [String: String] ?? [:],
            catalog: catalog,
            fallbackLanguage: KeyboardTypingLanguageSelection.systemFallbackLanguage
        )
    }

    /// Whether the user keeps the language key beside the space bar on; read with the typing
    /// languages, each time the keyboard shows.
    var isLanguageKeyEnabled: Bool {
        defaults?.object(forKey: UserDefaultsKeys.keyboardLanguageKeyEnabled) as? Bool ?? true
    }

    /// What the user chose for a slide along the space bar; read with the typing languages, each
    /// time the keyboard shows.
    var spaceBarSlide: KeyboardSpaceBarSlide {
        defaults?.string(forKey: UserDefaultsKeys.keyboardSpaceBarSlide)
            .flatMap(KeyboardSpaceBarSlide.init(rawValue:)) ?? .default
    }

    /// How the space bar moves the cursor; read as each finger lands on the space bar, so a change
    /// in the KeyVox app applies to the next one.
    var spaceCursorDistances: KeyboardSpaceCursorDistances {
        KeyboardSpaceCursorDistances(defaults: defaults)
    }

    /// The typing language the keyboard last typed in.
    var lastTypingLanguage: String? {
        get { defaults?.string(forKey: UserDefaultsKeys.keyboardActiveTypingLanguage) }
        set { defaults?.set(newValue, forKey: UserDefaultsKeys.keyboardActiveTypingLanguage) }
    }

    var opensOnNumberPage: Bool {
        hotDefaults.object(forKey: UserDefaultsKeys.opensOnNumberPage) as? Bool ?? false
    }

    @discardableResult
    func toggleListFormatting() -> Bool {
        let updatedValue = !isListFormattingEnabled
        defaults?.set(updatedValue, forKey: UserDefaultsKeys.listFormattingEnabled)
        KeyVoxIPCBridge.publishListFormattingChanged()
        return updatedValue
    }

    @discardableResult
    func toggleAutoParagraphs() -> Bool {
        let updatedValue = !isAutoParagraphsEnabled
        defaults?.set(updatedValue, forKey: UserDefaultsKeys.autoParagraphsEnabled)
        KeyVoxIPCBridge.publishAutoParagraphsChanged()
        return updatedValue
    }

    @discardableResult
    func toggleAutoCapitalization() -> Bool {
        let updatedValue = !isAutoCapitalizationEnabled
        defaults?.set(updatedValue, forKey: UserDefaultsKeys.autoCapitalizationEnabled)
        KeyVoxIPCBridge.publishAutoCapitalizationChanged()
        return updatedValue
    }

    @discardableResult
    func toggleAutoCorrection() -> Bool {
        let updatedValue = !isAutoCorrectionEnabled
        defaults?.set(updatedValue, forKey: UserDefaultsKeys.autoCorrectionEnabled)
        KeyVoxIPCBridge.publishAutoCorrectionChanged()
        return updatedValue
    }
}

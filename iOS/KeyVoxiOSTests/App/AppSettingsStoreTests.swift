import Foundation
import KeyVoxKeyboardThemes
import KeyVoxStyleRewrite
import Testing
@testable import KeyVox_iOS

@MainActor
struct AppSettingsStoreTests {
    @Test func keyboardTypingLanguagesAndLayoutsPersistInOrder() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        let store = AppSettingsStore(defaults: defaults)
        #expect(store.keyboardTypingLanguages.isEmpty)
        #expect(store.keyboardLetterLayouts.isEmpty)

        store.keyboardTypingLanguages = ["fr", "en", "de"]
        store.keyboardLetterLayouts["en"] = "AZERTY"
        store.keyboardTypingLanguages = ["en", "fr", "de"]

        let restored = AppSettingsStore(defaults: defaults)
        #expect(restored.keyboardTypingLanguages == ["en", "fr", "de"])
        #expect(restored.keyboardLetterLayouts == ["en": "AZERTY"])
    }

    @Test func activeDictationProviderDefaultsToWhisper() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)

        let store = AppSettingsStore(defaults: defaults)

        #expect(store.activeDictationProvider == .whisper)
    }

    @Test func activeDictationProviderRestoresPersistedValue() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        defaults.set(
            AppSettingsStore.ActiveDictationProvider.parakeet.rawValue,
            forKey: UserDefaultsKeys.App.activeDictationProvider
        )

        let store = AppSettingsStore(defaults: defaults)

        #expect(store.activeDictationProvider == .parakeet)
    }

    @Test func activeDictationProviderWritesToDefaults() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        let store = AppSettingsStore(defaults: defaults)

        store.activeDictationProvider = .parakeet

        let persistedValue = defaults.string(forKey: UserDefaultsKeys.App.activeDictationProvider)
        #expect(persistedValue == AppSettingsStore.ActiveDictationProvider.parakeet.rawValue)
    }

    @Test func liveActivitiesEnabledDefaultsToTrue() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)

        let store = AppSettingsStore(defaults: defaults)

        #expect(store.liveActivitiesEnabled)
    }

    @Test func liveActivitiesEnabledWritesToDefaults() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        let store = AppSettingsStore(defaults: defaults)

        store.liveActivitiesEnabled = false

        let persistedValue = defaults.object(forKey: UserDefaultsKeys.liveActivitiesEnabled) as? Bool
        #expect(persistedValue == false)
    }

    @Test func liveActivitiesEnabledRestoresPersistedFalseValue() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        defaults.set(false, forKey: UserDefaultsKeys.liveActivitiesEnabled)

        let store = AppSettingsStore(defaults: defaults)

        #expect(store.liveActivitiesEnabled == false)
    }

    @Test func compactKeysEnabledDefaultsToTrue() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)

        let store = AppSettingsStore(defaults: defaults)

        #expect(store.compactKeysEnabled)
    }

    @Test func disablingCompactKeysPersistsAvailabilityAndClearsActiveMode() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        defaults.set(true, forKey: UserDefaultsKeys.compactKeysActive)
        let store = AppSettingsStore(defaults: defaults)

        store.compactKeysEnabled = false

        #expect(defaults.object(forKey: UserDefaultsKeys.compactKeysEnabled) as? Bool == false)
        #expect(defaults.object(forKey: UserDefaultsKeys.compactKeysActive) as? Bool == false)
    }

    @Test func compactKeysEnabledRestoresPersistedFalseValueAndClearsActiveMode() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        defaults.set(false, forKey: UserDefaultsKeys.compactKeysEnabled)
        defaults.set(true, forKey: UserDefaultsKeys.compactKeysActive)

        let store = AppSettingsStore(defaults: defaults)

        #expect(store.compactKeysEnabled == false)
        #expect(defaults.object(forKey: UserDefaultsKeys.compactKeysActive) as? Bool == false)
    }

    @Test func keyboardTypingTogglesDefaultToOn() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)

        let store = AppSettingsStore(defaults: defaults)

        #expect(store.autoCapitalizationEnabled)
        #expect(store.autoCorrectionEnabled)
        #expect(store.shiftCapsLockEnabled)
        #expect(store.predictiveTextEnabled)
        #expect(store.swipeTypingEnabled)
        #expect(store.adaptiveKeyTargetsEnabled)
        #expect(store.deleteSwipeEnabled)
        #expect(store.restoreSwipeEnabled)
        #expect(store.periodShortcutEnabled)
        #expect(KeyboardAppSettingsStore(defaults: defaults).isAdaptiveKeyTargetsEnabled)
        #expect(KeyboardAppSettingsStore(defaults: defaults).isDeleteSwipeEnabled)
        #expect(KeyboardAppSettingsStore(defaults: defaults).isRestoreSwipeEnabled)
    }

    @Test func pageKeyShiftIsOffUntilTurnedOn() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        let store = AppSettingsStore(defaults: defaults)

        #expect(store.pageKeyShiftEnabled == false)
        #expect(KeyboardAppSettingsStore(defaults: defaults).isPageKeyShiftEnabled == false)

        store.pageKeyShiftEnabled = true

        #expect(KeyboardAppSettingsStore(defaults: defaults).isPageKeyShiftEnabled)
        #expect(AppSettingsStore(defaults: defaults).pageKeyShiftEnabled)
    }

    @Test func disabledKeyboardTypingTogglesPersistForTheKeyboard() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        let store = AppSettingsStore(defaults: defaults)

        store.autoCapitalizationEnabled = false
        store.autoCorrectionEnabled = false
        store.shiftCapsLockEnabled = false
        store.predictiveTextEnabled = false
        store.swipeTypingEnabled = false
        store.adaptiveKeyTargetsEnabled = false
        store.deleteSwipeEnabled = false
        store.restoreSwipeEnabled = false
        store.periodShortcutEnabled = false
        let keyboardSettings = KeyboardAppSettingsStore(defaults: defaults)

        #expect(keyboardSettings.isAutoCapitalizationEnabled == false)
        #expect(keyboardSettings.isAutoCorrectionEnabled == false)
        #expect(keyboardSettings.isShiftCapsLockEnabled == false)
        #expect(keyboardSettings.isPredictiveTextEnabled == false)
        #expect(keyboardSettings.isSwipeTypingEnabled == false)
        #expect(keyboardSettings.isAdaptiveKeyTargetsEnabled == false)
        #expect(keyboardSettings.isDeleteSwipeEnabled == false)
        #expect(keyboardSettings.isRestoreSwipeEnabled == false)
        #expect(keyboardSettings.isPeriodShortcutEnabled == false)
        #expect(AppSettingsStore(defaults: defaults).adaptiveKeyTargetsEnabled == false)
        #expect(AppSettingsStore(defaults: defaults).deleteSwipeEnabled == false)
        #expect(AppSettingsStore(defaults: defaults).restoreSwipeEnabled == false)
    }

    @Test func deleteSwipeDistancesStartStandardAndPersistForTheKeyboard() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        let store = AppSettingsStore(defaults: defaults)

        #expect(store.deleteSwipeStartDistance == KeyboardDeleteSwipeDistances.standard.start)
        #expect(store.deleteSwipeWordDistance == KeyboardDeleteSwipeDistances.standard.word)
        #expect(KeyboardAppSettingsStore(defaults: defaults).deleteSwipeDistances == .standard)

        store.deleteSwipeStartDistance = 65
        store.deleteSwipeWordDistance = 30

        #expect(KeyboardAppSettingsStore(defaults: defaults).deleteSwipeDistances == KeyboardDeleteSwipeDistances(start: 65, word: 30))
        let reopened = AppSettingsStore(defaults: defaults)
        #expect(reopened.deleteSwipeStartDistance == 65)
        #expect(reopened.deleteSwipeWordDistance == 30)
    }

    @Test func spaceCursorDistancesStartStandardAndPersistForTheKeyboard() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        let store = AppSettingsStore(defaults: defaults)

        #expect(store.spaceCursorStartDistance == KeyboardSpaceCursorDistances.standard.start)
        #expect(store.spaceCursorCharacterDistance == KeyboardSpaceCursorDistances.standard.character)
        #expect(KeyboardAppSettingsStore(defaults: defaults).spaceCursorDistances == .standard)

        store.spaceCursorStartDistance = 25
        store.spaceCursorCharacterDistance = 20

        #expect(KeyboardAppSettingsStore(defaults: defaults).spaceCursorDistances
            == KeyboardSpaceCursorDistances(start: 25, character: 20))
        let reopened = AppSettingsStore(defaults: defaults)
        #expect(reopened.spaceCursorStartDistance == 25)
        #expect(reopened.spaceCursorCharacterDistance == 20)
    }

    @Test func keyboardThemeDefaultsToKeyVoxAndPersistsForTheKeyboard() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        let store = AppSettingsStore(defaults: defaults)

        #expect(store.keyboardTheme == .keyVox)
        #expect(KeyboardAppSettingsStore(defaults: defaults).keyboardTheme == .keyVox)

        store.keyboardTheme = .classic

        #expect(KeyboardAppSettingsStore(defaults: defaults).keyboardTheme == .classic)
        #expect(AppSettingsStore(defaults: defaults).keyboardTheme == .classic)
    }

    @Test func openOnNumberPageDefaultsToOffAndPersistsForTheKeyboard() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        let store = AppSettingsStore(defaults: defaults)

        #expect(store.opensOnNumberPage == false)
        #expect(KeyboardAppSettingsStore(defaults: defaults).opensOnNumberPage == false)

        store.opensOnNumberPage = true

        #expect(KeyboardAppSettingsStore(defaults: defaults).opensOnNumberPage)
    }

    @Test func emojiKeyDefaultsToOnAndPersistsForTheKeyboard() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        let store = AppSettingsStore(defaults: defaults)

        #expect(store.emojiKeyEnabled)
        #expect(KeyboardAppSettingsStore(defaults: defaults).isEmojiKeyEnabled)

        store.emojiKeyEnabled = false

        #expect(KeyboardAppSettingsStore(defaults: defaults).isEmojiKeyEnabled == false)
        #expect(AppSettingsStore(defaults: defaults).emojiKeyEnabled == false)
    }

    /// The key the Emoji Keyboard setting was stored under, so turning it off before means no emoji
    /// key now.
    @Test func emojiKeyKeepsTheEmojiKeyboardSettingsStoredValue() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        defaults.set(false, forKey: "KeyVox.EmojiKeyboardEnabled")

        #expect(AppSettingsStore(defaults: defaults).emojiKeyEnabled == false)
        #expect(KeyboardAppSettingsStore(defaults: defaults).isEmojiKeyEnabled == false)
    }

    @Test func selectedVibeDefaultsToNone() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)

        let store = AppSettingsStore(defaults: defaults)

        #expect(store.selectedVibe == .none)
    }

    @Test func selectedVibeWritesToDefaults() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        let store = AppSettingsStore(defaults: defaults)

        store.selectedVibe = .chill

        let persistedValue = defaults.string(forKey: UserDefaultsKeys.selectedVibe)
        #expect(persistedValue == StyleRewriteStyle.chill.rawValue)
    }

    @Test func selectedVibeRestoresPersistedValue() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        defaults.set(StyleRewriteStyle.polished.rawValue, forKey: UserDefaultsKeys.selectedVibe)

        let store = AppSettingsStore(defaults: defaults)

        #expect(store.selectedVibe == .polished)
    }

    @Test func selectedVibeResolvesNoneWhenVibesAccessIsUnavailable() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        defaults.set(StyleRewriteStyle.chill.rawValue, forKey: UserDefaultsKeys.selectedVibe)

        let style = AppSettingsStore.resolvedSelectedVibe(
            from: defaults,
            canUseVibes: false
        )

        #expect(style == .none)
    }

    @Test func selectedVibeRestoresNoneWhenVibesAccessIsUnavailable() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        defaults.set(StyleRewriteStyle.chill.rawValue, forKey: UserDefaultsKeys.selectedVibe)

        let store = AppSettingsStore(
            defaults: defaults,
            canUseVibesProvider: { false }
        )

        #expect(store.selectedVibe == .none)
        #expect(defaults.string(forKey: UserDefaultsKeys.selectedVibe) == StyleRewriteStyle.none.rawValue)
    }
}

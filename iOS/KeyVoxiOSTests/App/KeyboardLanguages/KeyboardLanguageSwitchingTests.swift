import Foundation
import Testing
@testable import KeyVox_iOS

/// The keyboard always has a way to switch while it has more than one language: the language key
/// beside the space bar, on unless the user turns it off, and the swipe across the space bar,
/// which switches when the user chose so and whenever the key is off. With one language nothing
/// switches. The settings start with the key on and the slide moving the cursor, and the keyboard
/// reads what the app saves.
@MainActor
struct KeyboardLanguageSwitchingTests {
    @Test func withSeveralLanguagesThereIsAlwaysAWayToSwitch() {
        for languageCount in 2...4 {
            for isLanguageKeyEnabled in [false, true] {
                for slide in KeyboardSpaceBarSlide.allCases {
                    let switching = KeyboardLanguageSwitching(
                        languageCount: languageCount,
                        isLanguageKeyEnabled: isLanguageKeyEnabled,
                        spaceBarSlide: slide
                    )
                    let comment: Comment = "\(languageCount) \(isLanguageKeyEnabled) \(slide)"
                    #expect(switching.showsLanguageKey || switching.slideSwitchesLanguage, comment)
                    // A slide does one thing.
                    #expect((switching.slideSwitchesLanguage && switching.slideMovesCursor) == false, comment)
                }
            }
        }
    }

    @Test func theLanguageKeyShowsWhileOnWithSeveralLanguages() {
        let on = KeyboardLanguageSwitching(languageCount: 2, isLanguageKeyEnabled: true, spaceBarSlide: .moveCursor)
        let off = KeyboardLanguageSwitching(languageCount: 2, isLanguageKeyEnabled: false, spaceBarSlide: .moveCursor)
        let oneLanguage = KeyboardLanguageSwitching(languageCount: 1, isLanguageKeyEnabled: true, spaceBarSlide: .moveCursor)

        #expect(on.showsLanguageKey)
        #expect(off.showsLanguageKey == false)
        #expect(oneLanguage.showsLanguageKey == false)
    }

    @Test func withTheLanguageKeyTheSlideDoesWhatTheUserChose() {
        let movesCursor = KeyboardLanguageSwitching(languageCount: 2, isLanguageKeyEnabled: true, spaceBarSlide: .moveCursor)
        let switchesLanguage = KeyboardLanguageSwitching(languageCount: 2, isLanguageKeyEnabled: true, spaceBarSlide: .switchLanguage)

        #expect(movesCursor.slideMovesCursor)
        #expect(movesCursor.slideSwitchesLanguage == false)
        #expect(movesCursor.isSlideChoiceOverridden == false)
        #expect(movesCursor.shownSpaceBarSlide(chosen: .moveCursor) == .moveCursor)
        #expect(switchesLanguage.slideSwitchesLanguage)
        #expect(switchesLanguage.slideMovesCursor == false)
        #expect(switchesLanguage.shownSpaceBarSlide(chosen: .switchLanguage) == .switchLanguage)
    }

    @Test func withTheLanguageKeyOffTheSlideSwitchesLanguagesWhateverWasChosen() {
        let switching = KeyboardLanguageSwitching(languageCount: 3, isLanguageKeyEnabled: false, spaceBarSlide: .moveCursor)

        #expect(switching.isSlideChoiceOverridden)
        #expect(switching.slideSwitchesLanguage)
        #expect(switching.slideMovesCursor == false)
        #expect(switching.shownSpaceBarSlide(chosen: .moveCursor) == .switchLanguage)
    }

    @Test func withOneLanguageNothingSwitchesAndTheSlideMovesTheCursorIfChosen() {
        for isLanguageKeyEnabled in [false, true] {
            let movesCursor = KeyboardLanguageSwitching(
                languageCount: 1,
                isLanguageKeyEnabled: isLanguageKeyEnabled,
                spaceBarSlide: .moveCursor
            )
            let switchesLanguage = KeyboardLanguageSwitching(
                languageCount: 1,
                isLanguageKeyEnabled: isLanguageKeyEnabled,
                spaceBarSlide: .switchLanguage
            )

            #expect(movesCursor.slideMovesCursor)
            #expect(movesCursor.slideSwitchesLanguage == false)
            #expect(movesCursor.isSlideChoiceOverridden == false)
            // Nothing to switch to: the slide types a space, as before.
            #expect(switchesLanguage.slideMovesCursor == false)
            #expect(switchesLanguage.slideSwitchesLanguage == false)
            #expect(switchesLanguage.shownSpaceBarSlide(chosen: .switchLanguage) == .switchLanguage)
        }
    }

    @Test func theSettingsStartWithTheLanguageKeyOnAndTheSlideMovingTheCursor() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)

        let store = AppSettingsStore(defaults: defaults)
        let keyboardSettings = KeyboardAppSettingsStore(defaults: defaults)

        #expect(store.keyboardLanguageKeyEnabled)
        #expect(store.keyboardSpaceBarSlide == .moveCursor)
        #expect(keyboardSettings.isLanguageKeyEnabled)
        #expect(keyboardSettings.spaceBarSlide == .moveCursor)
        #expect(KeyboardSpaceBarSlide.default == .moveCursor)
    }

    @Test func theSettingsPersistForTheKeyboardAndTheApp() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        let store = AppSettingsStore(defaults: defaults)

        store.keyboardLanguageKeyEnabled = false
        store.keyboardSpaceBarSlide = .switchLanguage
        let keyboardSettings = KeyboardAppSettingsStore(defaults: defaults)
        let restored = AppSettingsStore(defaults: defaults)

        #expect(keyboardSettings.isLanguageKeyEnabled == false)
        #expect(keyboardSettings.spaceBarSlide == .switchLanguage)
        #expect(restored.keyboardLanguageKeyEnabled == false)
        #expect(restored.keyboardSpaceBarSlide == .switchLanguage)

        store.keyboardLanguageKeyEnabled = true
        store.keyboardSpaceBarSlide = .moveCursor
        #expect(KeyboardAppSettingsStore(defaults: defaults).isLanguageKeyEnabled)
        #expect(KeyboardAppSettingsStore(defaults: defaults).spaceBarSlide == .moveCursor)
    }

    @Test func anUnknownSavedSlideMovesTheCursor() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        defaults.set("somethingElse", forKey: UserDefaultsKeys.keyboardSpaceBarSlide)

        #expect(AppSettingsStore(defaults: defaults).keyboardSpaceBarSlide == .moveCursor)
        #expect(KeyboardAppSettingsStore(defaults: defaults).spaceBarSlide == .moveCursor)
    }

    @Test func theAppAndTheKeyboardResolveTheSameSwitching() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        let store = AppSettingsStore(defaults: defaults)
        store.keyboardLanguageKeyEnabled = false
        store.keyboardSpaceBarSlide = .moveCursor
        let keyboardSettings = KeyboardAppSettingsStore(defaults: defaults)

        let app = store.keyboardLanguageSwitching(languageCount: 2)
        let keyboard = KeyboardLanguageSwitching(
            languageCount: 2,
            isLanguageKeyEnabled: keyboardSettings.isLanguageKeyEnabled,
            spaceBarSlide: keyboardSettings.spaceBarSlide
        )
        #expect(app.showsLanguageKey == keyboard.showsLanguageKey)
        #expect(app.slideSwitchesLanguage == keyboard.slideSwitchesLanguage)
        #expect(app.slideMovesCursor == keyboard.slideMovesCursor)
        #expect(app.isSlideChoiceOverridden == keyboard.isSlideChoiceOverridden)
    }

    @Test func theHintSaysHowTheKeyboardSwitches() {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        let store = AppSettingsStore(defaults: defaults)

        #expect(KeyboardLanguagesSettingsCopy.switchHint(for: store.keyboardLanguageSwitching(languageCount: 2))
            == KeyboardLanguagesSettingsCopy.languageKeySwitchHint)
        store.keyboardSpaceBarSlide = .switchLanguage
        #expect(KeyboardLanguagesSettingsCopy.switchHint(for: store.keyboardLanguageSwitching(languageCount: 2))
            == KeyboardLanguagesSettingsCopy.languageKeyAndSlideSwitchHint)
        store.keyboardLanguageKeyEnabled = false
        #expect(KeyboardLanguagesSettingsCopy.switchHint(for: store.keyboardLanguageSwitching(languageCount: 2))
            == KeyboardLanguagesSettingsCopy.switchHint)
        store.keyboardSpaceBarSlide = .moveCursor
        #expect(KeyboardLanguagesSettingsCopy.switchHint(for: store.keyboardLanguageSwitching(languageCount: 2))
            == KeyboardLanguagesSettingsCopy.switchHint)
    }
}

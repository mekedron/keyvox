import Foundation

extension AppSettingsStore {
    /// The languages the keyboard types in and the layout of each, resolved from what the user
    /// saved and the languages the keyboard bundles.
    var keyboardTypingLanguageSelection: KeyboardTypingLanguageSelection {
        KeyboardTypingLanguageSelection(
            savedLanguages: keyboardTypingLanguages,
            savedLetterLayouts: keyboardLetterLayouts,
            catalog: KeyboardBundledTypingLanguages.catalog,
            fallbackLanguage: KeyboardTypingLanguageSelection.systemFallbackLanguage
        )
    }

    /// How the keyboard switches among `languageCount` typing languages with the language key and
    /// space bar settings the user saved.
    func keyboardLanguageSwitching(languageCount: Int) -> KeyboardLanguageSwitching {
        KeyboardLanguageSwitching(
            languageCount: languageCount,
            isLanguageKeyEnabled: keyboardLanguageKeyEnabled,
            spaceBarSlide: keyboardSpaceBarSlide
        )
    }
}

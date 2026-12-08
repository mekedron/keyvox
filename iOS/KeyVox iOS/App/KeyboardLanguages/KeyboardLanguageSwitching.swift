import Foundation

/// How the user switches among the keyboard's typing languages, from their settings, so that there
/// is always a way while more than one language is selected: the language key beside the space bar,
/// unless the user turned it off, and the swipe across the space bar, when the user chose it for
/// switching or when the language key is off. With one language nothing switches, and the slide
/// moves the cursor if the user chose so. Shared by the KeyVox app and the keyboard extension.
nonisolated struct KeyboardLanguageSwitching: Equatable, Sendable {
    /// Whether the bottom row shows the language key beside the space bar.
    let showsLanguageKey: Bool
    /// Whether a swipe across the space bar switches the language.
    let slideSwitchesLanguage: Bool
    /// Whether a short slide along the space bar starts the cursor trackpad at once.
    let slideMovesCursor: Bool
    /// Whether the swipe switches languages whatever the user chose for it, because the language
    /// key is off while there is more than one language.
    let isSlideChoiceOverridden: Bool

    /// - Parameters:
    ///   - languageCount: How many typing languages are selected.
    ///   - isLanguageKeyEnabled: Whether the user keeps the language key on.
    ///   - spaceBarSlide: What the user chose for a slide along the space bar.
    init(languageCount: Int, isLanguageKeyEnabled: Bool, spaceBarSlide: KeyboardSpaceBarSlide) {
        let switchesLanguages = KeyboardTypingLanguageSelection.switchesLanguages(languageCount: languageCount)
        showsLanguageKey = switchesLanguages && isLanguageKeyEnabled
        isSlideChoiceOverridden = switchesLanguages && isLanguageKeyEnabled == false
        slideSwitchesLanguage = switchesLanguages && (spaceBarSlide == .switchLanguage || isSlideChoiceOverridden)
        slideMovesCursor = spaceBarSlide == .moveCursor && isSlideChoiceOverridden == false
    }

    /// What a slide along the space bar does as the settings show it: switching languages while the
    /// language key is off, otherwise what the user chose.
    func shownSpaceBarSlide(chosen: KeyboardSpaceBarSlide) -> KeyboardSpaceBarSlide {
        isSlideChoiceOverridden ? .switchLanguage : chosen
    }
}

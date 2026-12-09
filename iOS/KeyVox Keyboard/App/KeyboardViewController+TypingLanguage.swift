import KeyVoxPredictiveKeyboard
import UIKit

/// The typing language: following the user's languages and layouts, and the one place a change of
/// language reaches the keys, predictions, swipes, taps, and what the keyboard learned.
extension KeyboardViewController {
    /// Rereads the user's typing languages and how they switch among them, as each time the keyboard
    /// shows or its host comes back, judges the user's known names against them again when they
    /// changed, and shows the language they give when it changed, with the language key beside the
    /// space bar or without it as the settings say.
    func adoptTypingLanguageSettings() {
        let previousLanguages = KeyboardTypingLanguage.selection.identifiers
        let changed = KeyboardTypingLanguage.adoptSettings(appSettingsStore)
        if KeyboardTypingLanguage.selection.identifiers != previousLanguages {
            applyUserVocabulary()
        }
        let showsLanguageKeyChanged = applyLanguageSwitching()
        showLanguageCode()
        guard changed else {
            if showsLanguageKeyChanged {
                rootContainerView?.keyGridView.showPage()
            }
            return
        }
        // The page in the new language shows with the language key as the settings say.
        applyTypingLanguage()
    }

    /// Lets the space bar and the language key switch languages, and a slide along the space bar
    /// move the cursor, as the user's settings say (`KeyboardTypingLanguage.switching`). Returns
    /// whether the language key comes or goes, which shows at the next page shown.
    private func applyLanguageSwitching() -> Bool {
        guard let keyGridView = rootContainerView?.keyGridView else { return false }
        let switching = KeyboardTypingLanguage.switching
        keyGridView.allowsSpaceLanguageSlide = switching.slideSwitchesLanguage
        keyGridView.allowsSpaceCursorSlide = switching.slideMovesCursor
        guard keyGridView.showsLanguageKey != switching.showsLanguageKey else { return false }
        keyGridView.showsLanguageKey = switching.showsLanguageKey
        return true
    }

    /// Switches to the selected language `offset` places from the current one, as a slide across
    /// the space bar, the language key, or a language picked from its list asks: a light haptic,
    /// the keyboard in the new language, its keys turning over in a wave that goes the way the
    /// finger slid, or forward for the language key, and its short code on the space bar.
    func switchTypingLanguage(by offset: Int) {
        guard KeyboardTypingLanguage.switchLanguage(by: offset, settings: appSettingsStore) else { return }
        interactionHaptics.emitLightIfEnabled()
        applyTypingLanguage(keyFlipDirection: offset < 0 ? .rightToLeft : .leftToRight)
        showLanguageCode()
    }

    /// Writes the short code of the language the keyboard types in on the space bar while the
    /// keyboard has more than one language, as Apple's keyboard does, and none with one.
    private func showLanguageCode() {
        let selection = KeyboardTypingLanguage.selection
        guard selection.switchesLanguages else {
            rootContainerView?.keyGridView.languageCode = nil
            return
        }
        let identifier = KeyboardTypingLanguage.current.identifier
        rootContainerView?.keyGridView.languageCode = (
            code: KeyboardTypingLanguageName.shortCode(for: identifier, among: selection.identifiers),
            name: KeyboardTypingLanguageName.displayName(for: identifier)
        )
    }

    /// Shows the keyboard in `KeyboardTypingLanguage.current`: the letter keys in its layout, and
    /// suggestions, swipes, and taps aimed at its files and keys, with what the keyboard learned in
    /// that language. Every change of language goes through here, so here the keys on screen turn
    /// over into the new layout's (`KeyboardKeyFlipTransition`), in a wave going `keyFlipDirection`.
    func applyTypingLanguage(keyFlipDirection: KeyboardKeyFlipWave.Direction = .leftToRight) {
        KeyboardPerformanceLog.shared.noteMemory(.languageSwitch)
        dropPendingSwipes()
        let memory = KeyboardTypingMemory.current
        memory.adoptResetIfNeeded()
        predictionCoordinator.setLanguage(KeyboardTypingLanguage.current, memory: memory.memory)
        applyLearnedVocabulary()
        rootContainerView?.keyGridView.showCurrentLetterLayout(flipDirection: keyFlipDirection)
        // The emoji search, whose keys just turned over, searches in the new language's words.
        followTypingLanguageInEmojiSearch()
        prefetchNextTypingMemories()
        // Until the host hands over the field, it is read only once it does.
        guard awaitsFieldState == false else { return }
        restartTypingInCurrentLanguage()
    }

    /// Reads what the keyboard learned in the languages a switch goes to next, forward and back,
    /// off the main thread, so switching to one decodes nothing on it
    /// (`KeyboardTypingMemory.prefetch(languages:qos:)`).
    func prefetchNextTypingMemories() {
        let selection = KeyboardTypingLanguage.selection
        let current = KeyboardTypingLanguage.current.identifier
        let next = [1, -1].compactMap { selection.language($0, from: current)?.identifier }
        KeyboardTypingMemory.prefetch(languages: next.filter { $0 != current }, qos: .utility)
    }
}

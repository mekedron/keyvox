import Foundation

/// The wording for the keyboard's Languages settings screen and the Languages row that opens it.
enum KeyboardLanguagesSettingsCopy {
    static let screenTitle = String(localized: "Languages", comment: "Title of the keyboard Languages settings screen, of the Keyboard settings row that opens it, and of that screen's setting showing the languages the keyboard types in.")
    static let screenDescription = String(localized: "Typing languages and their letter layouts.", comment: "Description under the Languages row in Keyboard settings.")
    static func languageCount(_ count: Int) -> String {
        String(localized: "\(count) Languages", comment: "Value of the keyboard Languages setting when the keyboard types in several languages. %lld is how many; use plural forms.")
    }
    static let languagesDescription = String(localized: "Choose more than one to switch between them from the keyboard anytime.", comment: "Description under the keyboard Languages setting, shown in the KeyVox app's keyboard Languages settings and during onboarding: choosing several typing languages lets the user switch between them from the KeyVox keyboard whenever they want. \"them\" refers to the languages.")
    static let changeLanguagesTitle = String(localized: "Change", comment: "Button on the keyboard Languages setting that opens the list of keyboard languages.")
    static let layoutTitle = String(localized: "Layout", comment: "Title of the keyboard setting showing the letter layout, such as QWERTY, of the keyboard's only language.")
    static let layoutsTitle = String(localized: "Layouts", comment: "Title of the keyboard setting that chooses the letter layout, such as QWERTY, of each language when the keyboard has several languages.")
    static let layoutsDescription = String(localized: "Letter layout for each language.", comment: "Description under the keyboard Layouts setting when the keyboard has several languages.")
    static let switchHint = String(localized: "Slide across the space bar to switch languages.", comment: "Yellow warning line under the cards of the keyboard Languages settings screen, shown when the keyboard has several typing languages, telling how to change the language the keyboard types in.")
    static let languageKeySwitchHint = String(localized: "Tap the globe beside the space bar to switch languages.", comment: "Yellow warning line under the cards of the keyboard Languages settings screen, shown when the keyboard has several typing languages and its language key is on, telling how to change the language the keyboard types in: the globe is the language key next to the keyboard's space bar.")
    static let languageKeyAndSlideSwitchHint = String(localized: "Tap the globe or slide across the space bar to switch languages.", comment: "Yellow warning line under the cards of the keyboard Languages settings screen, shown when the keyboard has several typing languages, its language key is on, and sliding across the space bar also switches languages: the globe is the language key next to the keyboard's space bar.")
    /// How to switch languages, as the user switches with `switching`.
    static func switchHint(for switching: KeyboardLanguageSwitching) -> String {
        switch (switching.showsLanguageKey, switching.slideSwitchesLanguage) {
        case (true, true):
            return languageKeyAndSlideSwitchHint
        case (true, false):
            return languageKeySwitchHint
        case (false, _):
            return switchHint
        }
    }
    static let reorderAdvice = String(localized: "Drag a selected language to change the order.", comment: "Advice on the keyboard languages screen, after the line telling how to switch languages: the handle on a selected language reorders it, which is the order the keyboard switches through them.")
    static let languageKeyTitle = String(localized: "Language Key", comment: "Keyboard Languages settings toggle that shows a key with a globe next to the keyboard's space bar for switching typing languages, when the keyboard has several.")
    static let languageKeyDescription = String(localized: "Tap the globe beside the space bar to switch to the next language, or hold it to choose one.", comment: "Description under the Language Key toggle in the keyboard Languages settings: tapping the globe key next to the space bar switches to the next typing language, and holding it shows the languages to pick from.")
    static let spaceBarSlideTitle = String(localized: "Slide on Space Bar", comment: "Title of the keyboard Languages setting that chooses what sliding a finger sideways along the keyboard's space bar does: move the cursor or switch the typing language.")
    static let spaceBarSlideMoveCursorTitle = String(localized: "Move Cursor", comment: "Choice of the Slide on Space Bar keyboard setting: sliding a finger along the space bar moves the text cursor.")
    static let spaceBarSlideSwitchLanguageTitle = String(localized: "Switch Language", comment: "Choice of the Slide on Space Bar keyboard setting: sliding a finger across the space bar switches to the next typing language.")
    static let spaceBarSlideMoveCursorDescription = String(localized: "Slide along the space bar to move the cursor.", comment: "Description under the Slide on Space Bar keyboard setting while sliding moves the text cursor.")
    static let spaceBarSlideSwitchLanguageDescription = String(localized: "Slide across the space bar to switch to the next language.", comment: "Description under the Slide on Space Bar keyboard setting while sliding switches the typing language.")
    static let spaceBarSlideOverriddenDescription = String(localized: "With Language Key off, sliding across the space bar switches languages.", comment: "Description under the Slide on Space Bar keyboard setting, whose choice is greyed out while the Language Key setting is off and the keyboard has several languages: sliding then always switches languages, so there is a way to switch. Language Key is the name of the setting above it.")
    static let cursorSpeedTitle = String(localized: "Cursor Speed", comment: "Title of the part of the keyboard Languages settings that sets how fast the cursor moves when the user slides a finger along the keyboard's space bar, or holds the space bar and then slides.")
    static let cursorStartTitle = String(localized: "Start Moving After", comment: "Title of the Cursor Speed slider in the keyboard Languages settings that sets how far a finger slides along the keyboard's space bar before the text cursor starts to follow it.")
    static let cursorStartDescription = String(localized: "How far to slide along the space bar before the cursor follows. Longer keeps a tap that drifts typing a space.", comment: "Description under the Start Moving After slider of Cursor Speed in the keyboard Languages settings: the distance a finger slides along the space bar before the text cursor starts to move; a longer distance keeps a tap on the space bar that drifts a little sideways typing a space instead of moving the cursor.")
    static let cursorCharacterTitle = String(localized: "Each Character", comment: "Title of the Cursor Speed slider in the keyboard Languages settings that sets how far a finger slides on the keyboard's space bar for the text cursor to move one character.")
    static let cursorCharacterDescription = String(localized: "How far to slide for each character the cursor moves. Quick slides move it farther.", comment: "Description under the Each Character slider of Cursor Speed in the keyboard Languages settings: the distance a finger slides on the space bar for the text cursor to move one character; sliding quickly moves the cursor farther for the same distance.")
    static let cursorSample = String(localized: "Slide along the space bar to move the cursor through this text.", comment: "Sample text in the field under the Cursor Speed sliders in the keyboard Languages settings, for the user to move the text cursor through by sliding a finger along the KeyVox keyboard's space bar.")
    /// The name of what a slide along the space bar does.
    static func spaceBarSlideTitle(for slide: KeyboardSpaceBarSlide) -> String {
        switch slide {
        case .moveCursor:
            return spaceBarSlideMoveCursorTitle
        case .switchLanguage:
            return spaceBarSlideSwitchLanguageTitle
        }
    }
    static let switchHintVideoDescription = String(localized: "The yellow dot slides across the space bar and the keys flip to the next language.", comment: "VoiceOver label for the looping video above the cards of the keyboard Languages settings screen. The video shows a yellow dot, standing for a finger, sliding across the keyboard's space bar while the keys flip over to the next language's layout.")
    static let changeLayoutTitle = String(localized: "Change", comment: "Menu button on the keyboard Layout setting that opens the letter layouts to choose from, by language when the keyboard has several.")
}

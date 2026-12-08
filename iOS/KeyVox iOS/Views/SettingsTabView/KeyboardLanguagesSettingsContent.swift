import SwiftUI

/// The keyboard's language settings, shown by the keyboard's Languages settings screen and by the
/// onboarding step before keyboard setup: the typing languages, then the letter layout of each,
/// then, on the settings screen, how the keyboard switches languages
/// (`KeyboardLanguageSwitchingCard`). With several languages, a warning line under the cards says
/// how to switch them, and while a slide across the space bar switches them, a video of that slide
/// sits above the cards; while the language list is open they follow the languages checked in it,
/// so they are already in place when it closes. Owns the full-screen language list.
struct KeyboardLanguagesSettingsContent: View {
    @EnvironmentObject private var settingsStore: AppSettingsStore
    @State private var isLanguageListPresented = false
    /// The languages checked in the open language list, before Done saves them; nil while it is closed.
    @State private var languagesInList: [String]?
    /// Whether the card that sets how the keyboard switches languages shows: on the settings
    /// screen, not in onboarding, which keeps to choosing languages.
    var showsSwitchingSettings = false

    var body: some View {
        let selection = settingsStore.keyboardTypingLanguageSelection
        let languageCount = languagesInList?.count ?? selection.languages.count
        let switching = settingsStore.keyboardLanguageSwitching(languageCount: languageCount)
        let showsSwitchHint = KeyboardTypingLanguageSelection.switchesLanguages(languageCount: languageCount)
        VStack(alignment: .leading, spacing: AppTheme.sectionSpacing) {
            if switching.slideSwitchesLanguage {
                KeyboardLanguageSwitchVideo()
            }
            KeyboardLanguagesCard(selection: selection) {
                isLanguageListPresented = true
            }
            KeyboardLayoutsCard(selection: selection)
            if showsSwitchingSettings {
                KeyboardLanguageSwitchingCard(switching: switching)
            }
            if showsSwitchHint {
                InlineWarningRow(text: KeyboardLanguagesSettingsCopy.switchHint(for: switching), alignmentMode: .centered)
                    .frame(maxWidth: .infinity)
            }
        }
        .fullScreenCover(isPresented: $isLanguageListPresented, onDismiss: {
            languagesInList = nil
        }) {
            KeyboardLanguagesScreen(selection: selection, onSelectionChange: { languagesInList = $0 }) {
                isLanguageListPresented = false
            }
        }
    }
}

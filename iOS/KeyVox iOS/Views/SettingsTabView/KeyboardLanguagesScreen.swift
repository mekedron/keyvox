import KeyVoxTypingLanguageCatalog
import SwiftUI

/// The keyboard's typing languages, opened full screen from the Languages card of the keyboard's
/// Languages settings: the shared language list with any number of languages checked, the checked ones in
/// the order the keyboard switches through them, under advice on how to switch them and reorder
/// them. Done saves the choice.
struct KeyboardLanguagesScreen: View {
    @EnvironmentObject private var settingsStore: AppSettingsStore
    @FocusState private var isSearchFocused: Bool
    @State private var selected: [String] = []
    let selection: KeyboardTypingLanguageSelection
    /// Called with the checked languages each time they change, before Done saves them.
    var onSelectionChange: ([String]) -> Void = { _ in }
    let onDone: () -> Void

    var body: some View {
        LanguageListScreen(
            options: options,
            selection: .multiple($selected),
            actionTitle: KeyboardSettingsCopy.languagesDoneTitle,
            isSearchFocused: $isSearchFocused,
            onAction: save
        ) {
            VStack(alignment: .leading, spacing: 8) {
                Text(KeyboardSettingsCopy.languagesScreenTitle)
                    .font(.appFont(30))
                    .foregroundStyle(.white)

                Text(advice)
                    .font(.appFont(17, variant: .light))
                    .foregroundStyle(.yellow.opacity(0.78))
            }
        }
        .onAppear {
            selected = selection.identifiers
        }
        .onChange(of: selected) { _, languages in
            onSelectionChange(languages)
        }
    }

    /// How the keyboard switches languages with the settings saved, as once there are several, and
    /// how to reorder them.
    private var advice: String {
        let switching = settingsStore.keyboardLanguageSwitching(languageCount: max(selected.count, 2))
        return KeyboardLanguagesSettingsCopy.switchHint(for: switching) + " " + KeyboardLanguagesSettingsCopy.reorderAdvice
    }

    /// Every language the keyboard bundles, alphabetical by the name shown.
    private var options: [LanguageListOption] {
        KeyboardBundledTypingLanguages.catalog.languages
            .map { LanguageListOption(id: $0.identifier, name: KeyboardTypingLanguageName.displayName(for: $0.identifier)) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func save() {
        guard selected.isEmpty == false else { return }
        isSearchFocused = false
        settingsStore.keyboardTypingLanguages = selected
        onDone()
    }
}

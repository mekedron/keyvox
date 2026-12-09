import SwiftUI

/// The card of the keyboard's Languages settings that sets how the keyboard switches languages: the
/// Language Key switch, which shows a globe beside the space bar while the keyboard has more than
/// one language, then what a slide along the space bar does, Move Cursor or Switch Language, with
/// what the choice does under it. While the keyboard has more than one language and the language
/// key is off, the slide switches languages whatever was chosen, so there is always a way to
/// switch: the choice then shows Switch Language greyed out and says why, and turning the key back
/// on brings the user's choice back. Under the choice, how fast the space bar moves the cursor
/// (`KeyboardSpaceCursorSpeedView`).
struct KeyboardLanguageSwitchingCard: View {
    @EnvironmentObject private var settingsStore: AppSettingsStore
    /// How the keyboard switches with the languages shown and the settings saved.
    let switching: KeyboardLanguageSwitching

    var body: some View {
        AppCard {
            VStack(spacing: 16) {
                SettingsRow(
                    icon: "globe",
                    title: KeyboardLanguagesSettingsCopy.languageKeyTitle,
                    description: KeyboardLanguagesSettingsCopy.languageKeyDescription,
                    isOn: $settingsStore.keyboardLanguageKeyEnabled
                )

                Divider()
                    .overlay(.white.opacity(0.22))

                spaceBarSlideRow

                Divider()
                    .overlay(.white.opacity(0.22))

                KeyboardSpaceCursorSpeedView(slideMovesCursor: switching.slideMovesCursor)
            }
        }
    }

    private var spaceBarSlideRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsRow(icon: "space", title: KeyboardLanguagesSettingsCopy.spaceBarSlideTitle) {
                EmptyView()
            }

            Picker(KeyboardLanguagesSettingsCopy.spaceBarSlideTitle, selection: spaceBarSlide) {
                ForEach(KeyboardSpaceBarSlide.allCases, id: \.self) { slide in
                    Text(KeyboardLanguagesSettingsCopy.spaceBarSlideTitle(for: slide)).tag(slide)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(switching.isSlideChoiceOverridden)

            Text(spaceBarSlideDescription)
                .font(.appFont(15, variant: .light))
                .foregroundStyle(.white.opacity(0.7))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The user's choice, or Switch Language while the language key is off.
    private var spaceBarSlide: Binding<KeyboardSpaceBarSlide> {
        Binding(
            get: { switching.shownSpaceBarSlide(chosen: settingsStore.keyboardSpaceBarSlide) },
            set: { settingsStore.keyboardSpaceBarSlide = $0 }
        )
    }

    private var spaceBarSlideDescription: String {
        if switching.isSlideChoiceOverridden {
            return KeyboardLanguagesSettingsCopy.spaceBarSlideOverriddenDescription
        }
        switch settingsStore.keyboardSpaceBarSlide {
        case .moveCursor:
            return KeyboardLanguagesSettingsCopy.spaceBarSlideMoveCursorDescription
        case .switchLanguage:
            return KeyboardLanguagesSettingsCopy.spaceBarSlideSwitchLanguageDescription
        }
    }
}

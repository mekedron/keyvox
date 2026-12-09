import SwiftUI

/// The part of the Languages settings card under Slide on Space Bar that sets how the space bar
/// moves the cursor (`KeyboardSpaceCursorDistances`): how far a slide goes before the cursor
/// follows, while a slide moves the cursor, and how far the finger goes for each character, which
/// a held space bar's trackpad follows too; then a field to try them in with the KeyVox keyboard,
/// and a button back to the standard distances once either differs.
struct KeyboardSpaceCursorSpeedView: View {
    @EnvironmentObject private var settingsStore: AppSettingsStore
    /// Whether a slide along the space bar moves the cursor, which the start distance is for.
    let slideMovesCursor: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsRow(icon: "character.cursor.ibeam", title: KeyboardLanguagesSettingsCopy.cursorSpeedTitle) {
                EmptyView()
            }
            if slideMovesCursor {
                KeyboardDistanceSlider(
                    title: KeyboardLanguagesSettingsCopy.cursorStartTitle,
                    description: KeyboardLanguagesSettingsCopy.cursorStartDescription,
                    value: $settingsStore.spaceCursorStartDistance,
                    range: KeyboardSpaceCursorDistances.startRange,
                    step: KeyboardSpaceCursorDistances.step
                )
            }
            KeyboardDistanceSlider(
                title: KeyboardLanguagesSettingsCopy.cursorCharacterTitle,
                description: KeyboardLanguagesSettingsCopy.cursorCharacterDescription,
                value: $settingsStore.spaceCursorCharacterDistance,
                range: KeyboardSpaceCursorDistances.characterRange,
                step: KeyboardSpaceCursorDistances.step
            )
            KeyboardDistanceTryField(sample: KeyboardLanguagesSettingsCopy.cursorSample)
            if isStandard == false {
                KeyboardDistanceResetButton {
                    settingsStore.spaceCursorStartDistance = KeyboardSpaceCursorDistances.standard.start
                    settingsStore.spaceCursorCharacterDistance = KeyboardSpaceCursorDistances.standard.character
                }
            }
        }
    }

    private var isStandard: Bool {
        settingsStore.spaceCursorStartDistance == KeyboardSpaceCursorDistances.standard.start
            && settingsStore.spaceCursorCharacterDistance == KeyboardSpaceCursorDistances.standard.character
    }
}

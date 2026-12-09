import SwiftUI

/// Under the Swipe to Delete Words switch while it is on: how far the finger slides before the first
/// word goes and how much farther each next word takes (`KeyboardDeleteSwipeDistances`), a field to
/// try them in with the KeyVox keyboard, and a button back to the standard distances once either
/// differs.
struct KeyboardDeleteSwipeDistancesView: View {
    @EnvironmentObject private var settingsStore: AppSettingsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            KeyboardDistanceSlider(
                title: KeyboardSettingsCopy.deleteSwipeStartTitle,
                description: KeyboardSettingsCopy.deleteSwipeStartDescription,
                value: $settingsStore.deleteSwipeStartDistance,
                range: KeyboardDeleteSwipeDistances.startRange,
                step: KeyboardDeleteSwipeDistances.step
            )
            KeyboardDistanceSlider(
                title: KeyboardSettingsCopy.deleteSwipeWordTitle,
                description: KeyboardSettingsCopy.deleteSwipeWordDescription,
                value: $settingsStore.deleteSwipeWordDistance,
                range: KeyboardDeleteSwipeDistances.wordRange,
                step: KeyboardDeleteSwipeDistances.step
            )
            KeyboardDistanceTryField(sample: KeyboardSettingsCopy.deleteSwipeSample)
            if isStandard == false {
                KeyboardDistanceResetButton {
                    settingsStore.deleteSwipeStartDistance = KeyboardDeleteSwipeDistances.standard.start
                    settingsStore.deleteSwipeWordDistance = KeyboardDeleteSwipeDistances.standard.word
                }
            }
        }
    }

    private var isStandard: Bool {
        settingsStore.deleteSwipeStartDistance == KeyboardDeleteSwipeDistances.standard.start
            && settingsStore.deleteSwipeWordDistance == KeyboardDeleteSwipeDistances.standard.word
    }
}

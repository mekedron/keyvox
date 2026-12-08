import SwiftUI

/// Under the Swipe to Delete Words switch while it is on: how far the finger slides before the first
/// word goes and how much farther each next word takes (`KeyboardDeleteSwipeDistances`), a field to
/// try them in with the KeyVox keyboard, and a button back to the standard distances once either
/// differs.
struct KeyboardDeleteSwipeDistancesView: View {
    @EnvironmentObject private var settingsStore: AppSettingsStore
    /// Words to delete in the try-it field, refilled with the sample when it is left empty.
    @State private var sampleText = KeyboardSettingsCopy.deleteSwipeSample
    @FocusState private var isSampleFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            distanceSlider(
                title: KeyboardSettingsCopy.deleteSwipeStartTitle,
                description: KeyboardSettingsCopy.deleteSwipeStartDescription,
                value: $settingsStore.deleteSwipeStartDistance,
                range: KeyboardDeleteSwipeDistances.startRange
            )
            distanceSlider(
                title: KeyboardSettingsCopy.deleteSwipeWordTitle,
                description: KeyboardSettingsCopy.deleteSwipeWordDescription,
                value: $settingsStore.deleteSwipeWordDistance,
                range: KeyboardDeleteSwipeDistances.wordRange
            )
            sampleField
            if isStandard == false {
                Button {
                    settingsStore.deleteSwipeStartDistance = KeyboardDeleteSwipeDistances.standard.start
                    settingsStore.deleteSwipeWordDistance = KeyboardDeleteSwipeDistances.standard.word
                } label: {
                    Text(KeyboardSettingsCopy.deleteSwipeResetTitle)
                        .font(.appFont(16))
                        .foregroundStyle(.yellow)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var isStandard: Bool {
        settingsStore.deleteSwipeStartDistance == KeyboardDeleteSwipeDistances.standard.start
            && settingsStore.deleteSwipeWordDistance == KeyboardDeleteSwipeDistances.standard.word
    }

    private func distanceSlider(
        title: String,
        description: String,
        value: Binding<Double>,
        range: ClosedRange<Double>
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.appFont(17))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(KeyboardSettingsCopy.deleteSwipeDistanceValue(value.wrappedValue))
                    .font(.appFont(17))
                    .monospacedDigit()
                    .foregroundStyle(.yellow)
            }
            Slider(value: value, in: range, step: KeyboardDeleteSwipeDistances.step) {
                Text(title)
            }
            .tint(AppTheme.accent)
            .accessibilityValue(KeyboardSettingsCopy.deleteSwipeDistanceValue(value.wrappedValue))
            Text(description)
                .font(.appFont(14, variant: .light))
                .foregroundStyle(.white.opacity(0.7))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var sampleField: some View {
        TextField(KeyboardSettingsCopy.deleteSwipeSamplePlaceholder, text: $sampleText, axis: .vertical)
            .font(.appFont(16, variant: .light))
            .foregroundStyle(.white)
            .lineLimit(2...4)
            .focused($isSampleFocused)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(.white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .onChange(of: isSampleFocused) { _, isFocused in
                if isFocused == false, sampleText.isEmpty {
                    sampleText = KeyboardSettingsCopy.deleteSwipeSample
                }
            }
    }
}

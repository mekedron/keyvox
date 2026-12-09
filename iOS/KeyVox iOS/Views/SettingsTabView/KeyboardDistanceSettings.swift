import SwiftUI

/// A keyboard distance setting in points: its title with the distance in yellow, a slider, and what
/// it does under them, as the delete swipe's and the space bar cursor's distances show.
struct KeyboardDistanceSlider: View {
    let title: String
    let description: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.appFont(17))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(KeyboardSettingsCopy.deleteSwipeDistanceValue(value))
                    .font(.appFont(17))
                    .monospacedDigit()
                    .foregroundStyle(.yellow)
            }
            Slider(value: $value, in: range, step: step) {
                Text(title)
            }
            .tint(AppTheme.accent)
            .accessibilityValue(KeyboardSettingsCopy.deleteSwipeDistanceValue(value))
            Text(description)
                .font(.appFont(14, variant: .light))
                .foregroundStyle(.white.opacity(0.7))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A field under keyboard distance settings to try them in with the KeyVox keyboard, filled with
/// `sample` and filled with it again when it is left empty.
struct KeyboardDistanceTryField: View {
    let sample: String
    @State private var text: String
    @FocusState private var isFocused: Bool

    init(sample: String) {
        self.sample = sample
        _text = State(initialValue: sample)
    }

    var body: some View {
        TextField(KeyboardSettingsCopy.deleteSwipeSamplePlaceholder, text: $text, axis: .vertical)
            .font(.appFont(16, variant: .light))
            .foregroundStyle(.white)
            .lineLimit(2...4)
            .focused($isFocused)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(.white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .onChange(of: isFocused) { _, isFocused in
                if isFocused == false, text.isEmpty {
                    text = sample
                }
            }
    }
}

/// The yellow button under keyboard distance settings that puts them back to the standard ones.
struct KeyboardDistanceResetButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(KeyboardSettingsCopy.deleteSwipeResetTitle)
                .font(.appFont(16))
                .foregroundStyle(.yellow)
        }
        .buttonStyle(.plain)
    }
}

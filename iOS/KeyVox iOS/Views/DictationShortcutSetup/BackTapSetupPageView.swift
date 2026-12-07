import SwiftUI

/// The dictation shortcut guide's page for an iPhone without an Action Button: it teaches Back
/// Tap, which runs the Toggle KeyVox Dictation shortcut when the back of the iPhone is tapped.
struct BackTapSetupPageView: View {
    private struct Step: Identifiable {
        let id: Int
        let icon: String
        let text: String
    }

    private static let steps: [Step] = [
        Step(id: 1, icon: "gear", text: String(localized: "Open Settings → Accessibility → Touch → Back Tap.", comment: "Back Tap setup step. Use Apple's official names for Settings, Accessibility, Touch, and Back Tap in this language.")),
        Step(id: 2, icon: "hand.tap", text: String(localized: "Choose Double Tap or Triple Tap.", comment: "Back Tap setup step. Use Apple's official names for Double Tap and Triple Tap in this language.")),
        Step(id: 3, icon: "square.stack.3d.up", text: String(localized: "Scroll down to Shortcuts and pick “Toggle KeyVox Dictation.”", comment: "Back Tap setup step. “Toggle KeyVox Dictation” is the name of the bundled KeyVox shortcut and stays as written.")),
        Step(id: 4, icon: "mic", text: String(localized: "Tap the back of your iPhone to start dictating, and tap again to stop. The microphone turns off as soon as you stop, and your text is copied, or typed in when the KeyVox keyboard is open.", comment: "Back Tap setup step explaining how dictation works once Back Tap is set up. KeyVox is a brand name and stays in English.")),
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    Text("Dictate with Back Tap", comment: "Title of the Back Tap page in the dictation shortcut setup. Use Apple's official name for Back Tap in this language.")
                        .font(.appFont(35, variant: .medium))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)

                    Text("No Action Button? Tap the back of your iPhone instead.", comment: "Subtitle of the Back Tap page in the dictation shortcut setup. Use Apple's official name for the Action Button in this language.")
                        .font(.appFont(17, variant: .light))
                        .foregroundStyle(.white.opacity(0.72))
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 24)
                .padding(.bottom, 32)

                VStack(alignment: .leading, spacing: 18) {
                    ForEach(Self.steps) { step in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: step.icon)
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(.yellow)
                                .frame(width: 30)
                            Text(step.text)
                                .font(.appFont(18, variant: .light))
                                .foregroundStyle(.white)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, 24)

                Spacer(minLength: 48)
            }
            .appReadableWidth()
        }
        .scrollIndicators(.hidden)
    }
}

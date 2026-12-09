import KeyVoxPredictiveKeyboard
import UIKit

/// Letter keys whose touch targets follow the typing (`AdaptiveKeyTargets`): a touch near the edge
/// between two letter keys types the letter the typing most likely wants next, while every key is
/// drawn as before. The prediction coordinator works the targets out off the main thread after
/// each change to the text, and ahead of it as a finger lands on a letter, and hands them to the
/// key grid, which reads them as the next finger lands and falls back to the keys' frames while
/// they are not ready.
extension KeyboardViewController {
    /// Whether the letter keys' targets follow the typing here: the user's setting and the field
    /// allow them (`KeyboardTypingTraits.allowsAdaptiveKeyTargets`), the letter page shows, the
    /// keys type into the field rather than the emoji search, and VoiceOver is off, since it reads
    /// out the key under the finger as drawn.
    var keyTargetsAreAllowed: Bool {
        typingTraits.allowsAdaptiveKeyTargets
            && symbolPage == .letters
            && emojiPanel != .searching
            && UIAccessibility.isVoiceOverRunning == false
    }

    /// Hands the key grid the letter keys' targets for the text as it is now, or none where they
    /// do not follow the typing. Call after every change to the text or cursor, and when the field,
    /// its traits, or the typing language change.
    func updateKeyTargets() {
        predictionCoordinator.updateKeyTargets(
            parameters: keyTargetsAreAllowed ? AdaptiveKeyTargets.standardParameters : nil
        )
    }

    /// Starts working out the targets for the letters after the letter a finger just landed on, so
    /// the next finger finds them ready, even when it lands before this one lifts.
    func prepareKeyTargets(for activation: KeyboardKeyActivation) {
        guard keyTargetsAreAllowed, activation.isHeldKeyChoice == false,
              case let .character(value) = activation.kind,
              value.count == 1, let letter = value.first, letter.isLetter else {
            return
        }
        predictionCoordinator.prepareKeyTargets(afterTyping: letter)
    }
}

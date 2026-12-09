import KeyVoxPredictiveKeyboard
import UIKit

/// Letter keys whose touch targets follow the typing (`AdaptiveKeyTargets`).
///
/// A finger landing on a letter key near a neighbor presses the neighbor when the keyboard's
/// targets, handed over by the prediction coordinator, give it the touch: its letter is likelier
/// next and the touch is within its reach. Only letter keys of the letter page compete, never in
/// the emoji search, and the keys are drawn as always. The key is settled as the finger lands, so
/// its bubble shows the letter that types; the finger keeps the targets it landed with while it
/// moves, so a small roll stays on that key. A finger that lands while another's character still
/// waits to go in has no targets, as they are for the text before that character. Holding a key
/// is pressing the key under the finger, whichever neighbor took the touch: its popup opens, and
/// the finger is on that key from then on.
extension KeyboardKeyGridView {
    /// The targets for a finger landing now: none while a character of a finger already down
    /// waits to go in.
    var landingKeyTargets: AdaptiveKeyTargets? {
        guard heldBackCharacters.isEmpty,
              touchSessions.values.contains(where: \.isPendingCharacter) == false else {
            return nil
        }
        return keyTargets
    }

    /// The key a touch at `point` presses: the key under it, or the neighboring letter key that
    /// `targets` give it to.
    func targetedKeyView(at point: CGPoint, targets: AdaptiveKeyTargets?) -> KeyboardKeyView? {
        let landed = keyView(at: point)
        guard let targets, let landed, symbolPage == .letters, isEmojiSearch == false,
              Self.letter(on: landed) != nil else {
            return landed
        }
        var keys: [AdaptiveKeyTargets.Key] = []
        var views: [KeyboardKeyView] = []
        var landedIndex: Int?
        // The second copy of a key the split shows twice is hidden until the keyboard splits.
        for keyView in keyViews where keyView.isHidden == false {
            guard let letter = Self.letter(on: keyView) else { continue }
            if keyView === landed {
                landedIndex = keys.count
            }
            keys.append(AdaptiveKeyTargets.Key(letter: letter, frame: keyView.convert(keyView.bounds, to: self)))
            views.append(keyView)
        }
        guard let landedIndex else { return landed }
        return views[targets.targetIndex(
            forTouchAt: point,
            landedOn: landedIndex,
            keys: keys,
            pitch: CGSize(width: letterKeyPitch, height: letterRowPitch)
        )]
    }

    /// The key a hold on `session`'s finger opens the popup of: the key under the finger, which is
    /// the finger's own key unless the targets gave the touch to a neighbor.
    func heldKeyView(for session: KeyboardKeyTouchSession) -> KeyboardKeyView? {
        guard session.keyTargets != nil,
              let underFinger = keyView(at: session.location),
              underFinger !== session.keyView,
              case .character = underFinger.model.kind,
              isEnabled(underFinger) else {
            return session.keyView
        }
        return underFinger
    }

    /// Moves `session`'s finger onto `keyView`, the key its hold opens the popup of, when the
    /// targets had given its touch to a neighbor.
    func pressHeldKey(_ keyView: KeyboardKeyView, for session: KeyboardKeyTouchSession) {
        guard keyView !== session.keyView else { return }
        if let previousKey = session.keyView {
            setVisualState(.normal, for: previousKey)
        }
        session.keyView = keyView
        session.activationLocation = session.location
        setVisualState(.pressed, for: keyView)
    }

    /// The lowercased letter a letter key types, or nil for any other key.
    static func letter(on keyView: KeyboardKeyView) -> Character? {
        guard case let .character(value) = keyView.model.kind, value.count == 1,
              let letter = value.lowercased().first, letter.isLetter else {
            return nil
        }
        return letter
    }
}

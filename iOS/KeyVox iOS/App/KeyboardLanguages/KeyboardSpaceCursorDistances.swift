import Foundation

/// How the space bar moves the cursor, in points, as the user set it in the KeyVox app's Languages
/// settings: how far a finger slides along the space bar before the cursor follows it, where a
/// slide moves the cursor (`KeyboardSpaceBarSlide`), and how far the finger goes for each character
/// the cursor moves, at an unhurried pace, whether the slide or a held space bar started the
/// trackpad (`KeyboardSpaceTrackpadConfiguration`). Shared by the app, which offers them, the
/// keyboard, which reads them as each finger lands on the space bar, and the Transcription AU, which
/// builds the app's settings store.
nonisolated struct KeyboardSpaceCursorDistances: Equatable, Sendable {
    /// The start distances the settings offer: from just past a tap's drift to about a letter key.
    static let startRange: ClosedRange<Double> = 5...40
    /// The distances for each character the settings offer: from about half a typed letter to about
    /// three.
    static let characterRange: ClosedRange<Double> = 4...30
    /// How finely the settings change either distance.
    static let step: Double = 1
    /// Past the drift of a tap or a small roll before the cursor follows, and about a typed letter
    /// and a half for each character, so the cursor steps where the finger points rather than
    /// running ahead of it.
    static let standard = KeyboardSpaceCursorDistances(start: 15, character: 14)

    /// How far along the space bar the finger slides before the cursor follows it.
    let start: Double
    /// How far the finger goes for each character the cursor moves, at an unhurried pace; a quick
    /// slide takes the cursor farther.
    let character: Double

    init(start: Double, character: Double) {
        self.start = Self.clamped(start, to: Self.startRange)
        self.character = Self.clamped(character, to: Self.characterRange)
    }

    /// The distances saved in `defaults`, each the standard one until the user changes it.
    init(defaults: UserDefaults?) {
        self.init(
            start: defaults?.object(forKey: UserDefaultsKeys.spaceCursorStartDistance) as? Double
                ?? Self.standard.start,
            character: defaults?.object(forKey: UserDefaultsKeys.spaceCursorCharacterDistance) as? Double
                ?? Self.standard.character
        )
    }

    /// `value` within `range`; a value that is not a number is the range's lower bound.
    private static func clamped(_ value: Double, to range: ClosedRange<Double>) -> Double {
        guard value.isNaN == false else { return range.lowerBound }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

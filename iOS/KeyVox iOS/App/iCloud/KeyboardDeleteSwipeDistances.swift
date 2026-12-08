import Foundation

/// How far a finger slides left from the delete key before the swipe deletes its first word, and how
/// much farther each further word takes, in points, as the user set them in the KeyVox app's
/// Keyboard settings (`KeyboardDeleteSwipeTracker`). Shared by the app, which offers them, the keyboard,
/// which reads them as each finger lands on delete, and the Transcription AU, which builds the app's
/// settings store.
nonisolated struct KeyboardDeleteSwipeDistances: Equatable, Sendable {
    /// The start distances the settings offer: from a short flick to about two and a half letter
    /// keys.
    static let startRange: ClosedRange<Double> = 10...100
    /// The distances for each further word the settings offer: from half a letter key to about two
    /// and a half.
    static let wordRange: ClosedRange<Double> = 20...100
    /// How finely the settings change either distance.
    static let step: Double = 5
    /// About a letter key's width before the first word, so a press that rolls or drifts stays a
    /// press, and about a key and a quarter for each further word, so a slide across the letters
    /// deletes about six words.
    static let standard = KeyboardDeleteSwipeDistances(start: 40, word: 50)

    /// How far left the finger slides before the swipe deletes its first word.
    let start: Double
    /// How much farther left each further word takes.
    let word: Double

    init(start: Double, word: Double) {
        self.start = Self.clamped(start, to: Self.startRange)
        self.word = Self.clamped(word, to: Self.wordRange)
    }

    /// The distances saved in `defaults`, each the standard one until the user changes it.
    init(defaults: UserDefaults?) {
        self.init(
            start: defaults?.object(forKey: UserDefaultsKeys.deleteSwipeStartDistance) as? Double
                ?? Self.standard.start,
            word: defaults?.object(forKey: UserDefaultsKeys.deleteSwipeWordDistance) as? Double
                ?? Self.standard.word
        )
    }

    /// `value` within `range`; a value that is not a number is the range's lower bound.
    private static func clamped(_ value: Double, to range: ClosedRange<Double>) -> Double {
        guard value.isNaN == false else { return range.lowerBound }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

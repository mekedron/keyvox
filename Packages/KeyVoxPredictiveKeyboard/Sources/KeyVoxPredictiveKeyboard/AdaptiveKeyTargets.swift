import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Letter keys whose touch targets follow what the typing is likely to want next, as Apple's
/// keyboard grows the keys of likely letters while it draws every key the same.
///
/// A touch near the edge between two letter keys goes to the letter the typing most likely wants:
/// each letter key near the touch scores how likely the touch is for it, from a Gaussian finger
/// around its center in key pitches, plus how likely its letter is next, from the words the
/// letters typed so far begin, weighed by the words before them
/// (`PredictionComputer.adaptiveKeyTargets(for:parameters:)`). So the key of a likely letter takes
/// in a band of its unlikely neighbor's edge, and the key of an unlikely letter gives one up.
///
/// The bands are bounded: a key only takes a touch that lies within `maximumReach` of its own
/// frame, so a touch well inside a key always types that key and only neighboring keys compete;
/// a key only takes a touch from a key whose letter is less likely than its own, so keys of
/// letters equally likely stay as they are drawn; and every letter keeps a floor of likelihood
/// (`letterFloor`), so none shrinks past what the reach allows.
public struct AdaptiveKeyTargets: Sendable, Equatable {
    public struct Parameters: Sendable, Equatable {
        /// Finger spread around a key's center, in key pitches across and row pitches down.
        public var touchStandardDeviation: Double
        /// How much how likely a letter is next counts against where the touch landed.
        public var languageWeight: Double
        /// How far outside its own frame a key still takes a touch, in key pitches across and row
        /// pitches down.
        public var maximumReach: Double
        /// The share of likelihood spread evenly over every letter key, so that a letter the
        /// typing's known words never take next still keeps its key.
        public var letterFloor: Double
        /// Whether the first letter of a word is weighed too, by the words before it alone.
        public var appliesAtWordStart: Bool

        public init(
            touchStandardDeviation: Double,
            languageWeight: Double,
            maximumReach: Double,
            letterFloor: Double,
            appliesAtWordStart: Bool
        ) {
            self.touchStandardDeviation = touchStandardDeviation
            self.languageWeight = languageWeight
            self.maximumReach = maximumReach
            self.letterFloor = letterFloor
            self.appliesAtWordStart = appliesAtWordStart
        }
    }

    /// Measured with `Tools/KeyVoxTypingHarness targets` and `target-letters`
    /// (`Tools/KeyVoxTypingModels/README.md`, "Adaptive key targets"): the heaviest weight that
    /// leaves the letters of words the dictionary lacks no worse than the keys' frames, a reach
    /// well under half a key, and a word's first letter left alone, which gained little for about
    /// ten times the work.
    public static let standardParameters = Parameters(
        touchStandardDeviation: 0.2,
        languageWeight: 1,
        maximumReach: 0.3,
        letterFloor: 0.1,
        appliesAtWordStart: false
    )

    /// A letter key on screen, in the same points as the touch.
    public struct Key: Sendable, Equatable {
        public let letter: Character
        public let frame: CGRect

        public init(letter: Character, frame: CGRect) {
            self.letter = letter
            self.frame = frame
        }
    }

    public let parameters: Parameters
    /// How likely each letter key's letter is to be typed next, as natural logs, every key's at
    /// least the floor's, by the lowercased letter on the key.
    public let letterLogProbabilities: [Character: Double]

    public init(parameters: Parameters, letterLogProbabilities: [Character: Double]) {
        self.parameters = parameters
        self.letterLogProbabilities = letterLogProbabilities
    }

    /// Targets from how often each letter key's letter comes next among the words the typing may
    /// be heading for, in any measure that adds up; nil when no letter gets any, as after letters
    /// no known word begins, where the keys keep the frames they are drawn with.
    /// - Parameter letters: Every letter key of the layout, lowercased.
    public init?(parameters: Parameters, nextLetterWeights: [Character: Double], letters: some Collection<Character>) {
        let total = letters.reduce(0) { $0 + max(nextLetterWeights[$1] ?? 0, 0) }
        guard total > 0, total.isFinite, letters.isEmpty == false else { return nil }
        let floor = min(max(parameters.letterFloor, 0), 1)
        let even = floor / Double(letters.count)
        var logProbabilities: [Character: Double] = [:]
        for letter in letters {
            let share = max(nextLetterWeights[letter] ?? 0, 0) / total
            logProbabilities[letter] = log((1 - floor) * share + even)
        }
        self.init(parameters: parameters, letterLogProbabilities: logProbabilities)
    }

    /// The key a touch types, by its index in `keys`: the key it landed on, as the keys are drawn,
    /// unless a neighbor whose letter is likelier reaches the touch and scores better.
    /// - Parameters:
    ///   - landedIndex: The index of the key the touch landed on, or the nearest key to it.
    ///   - keys: The letter keys showing; a letter the split keyboard shows twice may be in it
    ///     twice.
    ///   - pitch: The distance between neighboring key centers across a row and between rows.
    public func targetIndex(
        forTouchAt point: CGPoint,
        landedOn landedIndex: Int,
        keys: [Key],
        pitch: CGSize
    ) -> Int {
        guard keys.indices.contains(landedIndex), pitch.width > 0, pitch.height > 0,
              let landedLog = logProbability(of: keys[landedIndex].letter) else {
            return landedIndex
        }
        var best = (index: landedIndex, score: score(of: keys[landedIndex], logProbability: landedLog, at: point, pitch: pitch))
        for (index, key) in keys.enumerated() where index != landedIndex {
            guard let letterLog = logProbability(of: key.letter), letterLog > landedLog,
                  Self.distance(from: point, outside: key.frame, pitch: pitch) <= parameters.maximumReach else {
                continue
            }
            let score = score(of: key, logProbability: letterLog, at: point, pitch: pitch)
            if score > best.score {
                best = (index, score)
            }
        }
        return best.index
    }

    private func logProbability(of letter: Character) -> Double? {
        letterLogProbabilities[Character(letter.lowercased())]
    }

    /// The Gaussian finger's log-likelihood of the touch for `key`, plus the weighed log-likelihood
    /// of its letter coming next.
    private func score(of key: Key, logProbability: Double, at point: CGPoint, pitch: CGSize) -> Double {
        let dx = Double(point.x - key.frame.midX) / Double(pitch.width)
        let dy = Double(point.y - key.frame.midY) / Double(pitch.height)
        let spread = parameters.touchStandardDeviation
        return parameters.languageWeight * logProbability - (dx * dx + dy * dy) / (2 * spread * spread)
    }

    /// How far a point lies outside a frame, in pitches, zero when it is on it.
    static func distance(from point: CGPoint, outside frame: CGRect, pitch: CGSize) -> Double {
        let dx = Double(max(frame.minX - point.x, 0, point.x - frame.maxX)) / Double(pitch.width)
        let dy = Double(max(frame.minY - point.y, 0, point.y - frame.maxY)) / Double(pitch.height)
        return (dx * dx + dy * dy).squareRoot()
    }
}

/// What a letter key's target is worked out for: the letters of the word typed so far at the
/// cursor and the words before it, as `PredictiveTypingSession.keyTargetsRequest` reads them.
public struct KeyTargetsRequest: Sendable, Hashable {
    /// The word typed so far, lowercased, with its apostrophes straight; empty before a word.
    public let typedLetters: String
    /// Earlier words in the sentence, newest first, as the dictionary looks them up.
    public let previousWords: [String]

    public init(typedLetters: String, previousWords: [String]) {
        self.typedLetters = typedLetters
        self.previousWords = previousWords
    }

    /// The request once `letter` is typed after these letters.
    public func appending(_ letter: Character) -> KeyTargetsRequest {
        KeyTargetsRequest(typedLetters: typedLetters + String(letter).lowercased(), previousWords: previousWords)
    }
}

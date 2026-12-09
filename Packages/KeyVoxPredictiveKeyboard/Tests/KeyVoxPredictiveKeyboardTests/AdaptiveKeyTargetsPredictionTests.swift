import CoreGraphics
import KeyVoxTypingSimulation
import XCTest
@testable import KeyVoxPredictiveKeyboard

/// How likely each letter is next, as the letter keys' targets weigh it: from the words the typed
/// letters begin, weighed by the words before them, the user's own words among them; none before
/// a word and none after letters no known word begins.
final class AdaptiveKeyTargetsPredictionTests: XCTestCase {
    private let parameters = AdaptiveKeyTargets.standardParameters

    func testTheWordsTheLettersBeginMakeTheirNextLetterLikely() throws {
        let computer = PredictionComputer(engine: try PredictiveEngine(language: .english))
        let targets = try XCTUnwrap(computer.adaptiveKeyTargets(
            for: KeyTargetsRequest(typedLetters: "th", previousWords: ["of"]),
            parameters: parameters
        ))
        let log = targets.letterLogProbabilities
        // "the", "their", "these" against "thr..." and nothing on "w", "s", or "d".
        for neighbor: Character in ["r", "w", "s", "d"] {
            XCTAssertGreaterThan(try XCTUnwrap(log["e"]), try XCTUnwrap(log[neighbor]), String(neighbor))
        }
    }

    func testTheWordsBeforeWeighTheNextLetter() throws {
        let computer = PredictionComputer(engine: try PredictiveEngine(language: .english))
        let afterThank = try XCTUnwrap(computer.adaptiveKeyTargets(
            for: KeyTargetsRequest(typedLetters: "y", previousWords: ["thank"]),
            parameters: parameters
        ))
        let afterThe = try XCTUnwrap(computer.adaptiveKeyTargets(
            for: KeyTargetsRequest(typedLetters: "y", previousWords: ["the"]),
            parameters: parameters
        ))
        // "thank you" against "the year".
        XCTAssertGreaterThan(try XCTUnwrap(afterThank.letterLogProbabilities["o"]), try XCTUnwrap(afterThe.letterLogProbabilities["o"]))
        XCTAssertGreaterThan(try XCTUnwrap(afterThe.letterLogProbabilities["e"]), try XCTUnwrap(afterThank.letterLogProbabilities["e"]))
    }

    func testTheKeysKeepTheirFramesBeforeAWordAndAfterLettersNoWordBegins() throws {
        let computer = PredictionComputer(engine: try PredictiveEngine(language: .english))
        XCTAssertNil(try computer.adaptiveKeyTargets(
            for: KeyTargetsRequest(typedLetters: "", previousWords: ["thank"]),
            parameters: parameters
        ))
        XCTAssertNil(try computer.adaptiveKeyTargets(
            for: KeyTargetsRequest(typedLetters: "qxzv", previousWords: []),
            parameters: parameters
        ))
    }

    func testTheUsersOwnWordsKeepTheirLetters() throws {
        let computer = PredictionComputer(engine: try PredictiveEngine(language: .english))
        let request = KeyTargetsRequest(typedLetters: "zorbl", previousWords: [])
        XCTAssertNil(try computer.adaptiveKeyTargets(for: request, parameters: parameters))

        try computer.updateVocabulary(PersonalVocabulary(words: ["Zorblax"], textReplacements: []))
        let targets = try XCTUnwrap(computer.adaptiveKeyTargets(for: request, parameters: parameters))
        let likeliest = try XCTUnwrap(targets.letterLogProbabilities.max { $0.value < $1.value })
        XCTAssertEqual(likeliest.key, "a")
    }

    /// The owner's example: after "пр" a touch on "т" right beside "и" types "и" for "привет",
    /// while a touch in the middle of "т" types "т".
    func testRussianTouchBesideALikelyLetterTypesIt() throws {
        let computer = PredictionComputer(engine: try PredictiveEngine(language: .russian))
        let layout = KeyboardLayoutModel(language: .russian)
        let targets = try XCTUnwrap(computer.adaptiveKeyTargets(
            for: KeyTargetsRequest(typedLetters: "пр", previousWords: []),
            parameters: parameters
        ))
        let keys = layout.keyFrames.sorted { $0.key < $1.key }.map { AdaptiveKeyTargets.Key(letter: $0.key, frame: $0.value) }
        let landed = try XCTUnwrap(keys.firstIndex { $0.letter == "т" })
        let t = keys[landed].frame
        func typed(at point: CGPoint) -> Character {
            keys[targets.targetIndex(forTouchAt: point, landedOn: landed, keys: keys, pitch: layout.keyPitch)].letter
        }
        XCTAssertEqual(typed(at: CGPoint(x: t.minX + 1, y: t.midY)), "и")
        XCTAssertEqual(typed(at: CGPoint(x: t.midX, y: t.midY)), "т")
    }
}

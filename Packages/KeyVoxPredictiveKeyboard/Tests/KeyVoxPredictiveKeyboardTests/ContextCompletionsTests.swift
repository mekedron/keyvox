import XCTest
@testable import KeyVoxPredictiveKeyboard

/// The words under the typed letters the context model finds likeliest after the words before:
/// likeliest first, only words the letters begin, never the letters themselves, the same as
/// scoring every word under the letters, and only words the dictionary offers.
final class ContextCompletionsTests: XCTestCase {
    func testTheWordsBeforeChooseTheCompletion() throws {
        let engine = try PredictiveEngine(language: .english)
        XCTAssertEqual(try engine.contextCompletions(startingWith: "m", previousWords: ["good"], breadth: 1024, limit: 8).first, "morning")
        XCTAssertEqual(try engine.contextCompletions(startingWith: "e", previousWords: ["good"], breadth: 1024, limit: 8).first, "evening")
        XCTAssertEqual(try engine.contextCompletions(startingWith: "w", previousWords: ["don't"], breadth: 1024, limit: 8).first, "worry")
    }

    func testRussianWordsBeforeChooseTheCompletion() throws {
        let engine = try PredictiveEngine(language: .russian)
        XCTAssertEqual(try engine.contextCompletions(startingWith: "п", previousWords: ["с"], breadth: 1024, limit: 8).first, "помощью")
        XCTAssertEqual(try engine.contextCompletions(startingWith: "у", previousWords: ["домашних"], breadth: 256, limit: 8).first, "условиях")
    }

    func testCompletionsAreTheLikeliestWordsTheLettersBeginWithoutTheLetters() throws {
        let engine = try PredictiveEngine(language: .english)
        let scorer = ContextLanguageScorer(engine: engine)
        for (letters, previous) in [("s", ["can", "you"]), ("a", []), ("th", ["of"])] {
            let words = try engine.contextCompletions(startingWith: letters, previousWords: previous, breadth: 1024, limit: 8)
            XCTAssertEqual(words.count, 8, letters)
            XCTAssertFalse(words.contains(letters), letters)
            XCTAssertTrue(words.allSatisfy { $0.hasPrefix(letters) }, letters)
            let scores = try words.map { try scorer.score(of: $0, previousWords: previous).logProbability }
            XCTAssertEqual(scores, scores.sorted(by: >), letters)
        }
        XCTAssertEqual(try engine.contextCompletions(startingWith: "s", previousWords: [], breadth: 1024, limit: 3).count, 3)
        XCTAssertEqual(try engine.contextCompletions(startingWith: "qxzv", previousWords: [], breadth: 1024, limit: 8), [])
    }

    /// Letters with fewer words under them than the breadth score every one of them, read from the
    /// likeliest words under the first letter or by a walk under the letters alike.
    func testCompletionsMatchScoringEveryWordUnderTheLetters() throws {
        for (language, cases) in [
            (TypingLanguage.english, [("thr", ["the"]), ("qu", ["a"]), ("ob", ["it's"]), ("str", [])]),
            (TypingLanguage.russian, [("взя", ["я"]), ("пож", ["ну"]), ("ш", ["и", "я"])]),
        ] {
            let engine = try PredictiveEngine(language: language)
            let scorer = ContextLanguageScorer(engine: engine)
            let dictionary = try engine.dictionaryWords()
            for (letters, previous) in cases {
                let under = dictionary.filter { $0.spelling.hasPrefix(letters) && $0.spelling != letters }
                XCTAssertLessThan(under.count, 5_000, letters)
                let expected = try under
                    .map { (word: $0, score: try scorer.score(of: $0.spelling, previousWords: previous).logProbability) }
                    .sorted {
                        if $0.score != $1.score { return $0.score > $1.score }
                        if $0.word.probability != $1.word.probability { return $0.word.probability > $1.word.probability }
                        return $0.word.spelling.unicodeScalars.map(\.value).lexicographicallyPrecedes($1.word.spelling.unicodeScalars.map(\.value))
                    }
                    .prefix(8)
                    .map(\.word.spelling)
                XCTAssertEqual(
                    try engine.contextCompletions(startingWith: letters, previousWords: previous, breadth: 5_000, limit: 8),
                    Array(expected),
                    letters
                )
            }
        }
    }

    /// The bar leads with the word the words before call for, which the dictionary's own few
    /// likeliest words under the letter leave out ("past" and "put" for "Tell me what the p").
    func testTheBarOffersTheWordTheWordsBeforeCallFor() throws {
        for (language, text, word) in [
            (TypingLanguage.english, "Good m", "morning"),
            (.english, "Tell me what the p", "problem"),
            (.russian, "как вы о", "относитесь"),
            (.russian, "пивные дрожжи можно ли с п", "помощью"),
        ] {
            let computer = PredictionComputer(engine: try PredictiveEngine(language: language))
            let result = try computer.compute(PredictiveTypingSession(language: language).request(textBeforeCursor: text))
            XCTAssertEqual(result.bar.primary?.text, word, text)
            XCTAssertNil(result.autocorrection, text)
        }
    }

    func testMergingRanksAsRankingAllTheCandidatesTogether() {
        typealias Word = SuggestionCandidateRanker.RankedWord
        let ranked = [Word(word: "the", score: -2), Word(word: "this", score: -5)]
        let others = [Word(word: "they", score: -3), Word(word: "The", score: -2), Word(word: "this", score: -5), Word(word: "thou", score: -11)]
        // "The" and "this" once, from `ranked`; "thou" more than the shortfall below "the".
        XCTAssertEqual(SuggestionCandidateRanker.merging(ranked, with: others).map(\.word), ["the", "they", "this"])
        XCTAssertEqual(SuggestionCandidateRanker.merging(ranked, with: []), ranked)
        XCTAssertEqual(SuggestionCandidateRanker.merging([], with: others).map(\.word), ["The", "they", "this"])
        // Ties keep the words of `ranked` first.
        XCTAssertEqual(
            SuggestionCandidateRanker.merging([Word(word: "b", score: -1)], with: [Word(word: "a", score: -1)]).map(\.word),
            ["b", "a"]
        )
        // A better word from `others` takes the words of `ranked` it leaves too far behind out.
        XCTAssertEqual(
            SuggestionCandidateRanker.merging([Word(word: "far", score: -12)], with: [Word(word: "near", score: -1)]).map(\.word),
            ["near"]
        )
    }

    func testOnlyWordsTheDictionaryOffersAreCompleted() throws {
        for language in [TypingLanguage.english, .russian] {
            let engine = try PredictiveEngine(language: language)
            let dictionary = try engine.dictionaryWords()
            let offered = Set(dictionary.filter(\.isOfferable).map(\.spelling))
            let letters = Set(dictionary.compactMap(\.spelling.first))
            for letter in letters {
                for previous in [[], ["the"], ["и"]] {
                    let words = try engine.contextCompletions(startingWith: String(letter), previousWords: previous, breadth: 1024, limit: 8)
                    XCTAssertTrue(words.allSatisfy(offered.contains), "\(letter): \(words)")
                }
            }
        }
    }
}

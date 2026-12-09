import XCTest
@testable import KeyVoxPredictiveKeyboard

/// The words before the cursor and whether a sentence starts are read back from the end of the
/// text only as far as they reach, and come out as reading the whole last sentence gives them, in
/// every language's rules, for text of any length.
final class TypingTextContextTailTests: XCTestCase {
    private let languages: [TypingLanguage] = [.english, .german, .spanish, .french, .russian]

    /// The words reading the whole last sentence gives: every run of word characters after its
    /// start, newest first.
    private func wholeSentenceWords(_ text: Substring, rules: TypingTextRules) -> [String] {
        let words = text[TypingTextContext.sentenceStart(in: text, rules: rules)...]
            .split { rules.isWordCharacter($0) == false }
            .map(String.init)
        return Array(words.reversed().prefix(3))
    }

    private func wholeSentenceStarts(_ text: Substring, rules: TypingTextRules) -> Bool {
        TypingTextContext.sentenceStart(in: text, rules: rules) == text.endIndex
    }

    private let pieces = [
        "a", "b", "word", "Über", "ñ", "é", "e\u{301}", "й", "слово", "don't", "l’", "it‘s", "'", "’", "‘",
        " ", "  ", ",", ";", ".", "..", "...", "…", "!", "?", "\n", "\t", "3", "12", "3.", "Mr.",
        "«", "»", "\u{00A0}", "\"", "“", "”", "¿", "¡", "😀", "👍🏽", "-", "—", "\u{FFFC}",
    ]

    func testTheLastWordsMatchReadingTheWholeSentence() {
        var generator = SystemRandomNumberGenerator()
        for language in languages {
            let rules = language.textRules
            for length in [0, 1, 2, 3, 5, 8, 13, 40] {
                for _ in 0..<300 {
                    let text = (0..<length).map { _ in pieces.randomElement(using: &generator)! }.joined()
                    let slice = text[...]
                    XCTAssertEqual(
                        TypingTextContext.lastWords(3, ofSentenceEndingAt: slice, rules: rules),
                        wholeSentenceWords(slice, rules: rules),
                        "\(language.identifier): \(text.debugDescription)"
                    )
                }
            }
        }
    }

    func testTheContextsWordsMatchReadingTheWholeSentence() {
        let texts = [
            "", "hello", "hello ", "hello wor", "one two three four five", "one two. three fo",
            "Am 3. Juli bin", "wait... what are you", "¿Qué tal estás", "c’est l’heure de",
            "line one\nline two has words", "it's   spaced  out   wo", "😀 emoji then wo",
        ]
        for language in languages {
            let rules = language.textRules
            for text in texts {
                let context = TypingTextContext(textBeforeCursor: text, rules: rules)
                var cursor = text.endIndex
                while cursor > text.startIndex, rules.isWordCharacter(text[text.index(before: cursor)]) {
                    cursor = text.index(before: cursor)
                }
                XCTAssertEqual(context.previousWords, wholeSentenceWords(text[..<cursor], rules: rules), "\(language.identifier): \(text)")
            }
        }
    }

    func testASentenceStartsWhereReadingTheWholeTextSaysItDoes() {
        var generator = SystemRandomNumberGenerator()
        for language in languages {
            let rules = language.textRules
            for length in [0, 1, 2, 3, 6, 12] {
                for _ in 0..<300 {
                    let text = (0..<length).map { _ in pieces.randomElement(using: &generator)! }.joined()
                    XCTAssertEqual(
                        TypingTextContext.lastSentenceStartsAtEnd(of: text[...], rules: rules),
                        wholeSentenceStarts(text[...], rules: rules),
                        "\(language.identifier): \(text.debugDescription)"
                    )
                }
            }
        }
    }
}

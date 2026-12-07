import XCTest
@testable import KeyVoxPredictiveKeyboard

/// Swiping Russian on the ЙЦУКЕН layout with French's and Spanish's encoder and a Russian lexicon.
final class RussianSwipeTypingTests: XCTestCase {
    func testRussianBundlesASwipeModel() {
        XCTAssertTrue(TypingLanguage.russian.offersSwipeTyping)
    }

    func testSwipesDecodeToRussianWords() throws {
        for word in ["привет", "спасибо", "хорошо", "сегодня", "который"] {
            XCTAssertEqual(try SwipedWord.best(swiping: word, in: .russian), word)
        }
    }

    func testAWordWithЁIsSwipedOverЕ() throws {
        // "ё" has no key of its own; the swipe passes over "е".
        let word = try SwipedWord.best(swiping: "еще", in: .russian)
        XCTAssertTrue(["ещё", "еще"].contains(word), String(describing: word))
    }
}

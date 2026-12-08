import Foundation
import XCTest
@testable import KeyVoxEmoji

/// Russian's bundled search and suggestion-bar emoji: its words find their emoji in any form of
/// their nouns, with "ё" read as "е" and case ignored, its function words offer no emoji, and a
/// search in Latin letters goes on to English's words.
final class RussianEmojiDataTests: XCTestCase {
    private static let data = Result {
        (
            search: try EmojiSearch.bundled(language: "ru"),
            predictions: try EmojiPredictions.bundled(language: "ru"),
            english: try EmojiSearch.bundled(language: "en")
        )
    }

    func testCatFindsCats() throws {
        let (search, _, _) = try Self.data.get()
        let found = search.results(for: "кот").prefix(8)
        XCTAssertTrue(found.contains("🐱"), "\(found)")
        XCTAssertTrue(found.contains("🐈"), "\(found)")
        XCTAssertEqual(search.results(for: "Кот"), search.results(for: "кот"))
    }

    func testEveryFormOfANounFindsItsEmoji() throws {
        let (search, _, _) = try Self.data.get()
        for form in ["коты", "кота", "котов", "котам", "котом", "кошка", "кошки", "кошку", "кошек"] {
            XCTAssertTrue(search.results(for: form).contains("🐈"), form)
        }
        for form in ["сердце", "сердца", "сердцем", "сердец"] {
            XCTAssertTrue(search.results(for: form).contains("❤️"), form)
        }
        for form in ["собака", "собаки", "собаку", "собакой"] {
            XCTAssertTrue(search.results(for: form).contains("🐕"), form)
        }
    }

    func testANounInAnotherFormInItsPhraseFindsByItsOtherForms() throws {
        let (search, _, _) = try Self.data.get()
        // CLDR names 😂 "смеется до слез", with "слезы", and 🤣 "катается со смеху".
        for word in ["слеза", "слезу", "слезами"] {
            XCTAssertTrue(search.results(for: word).contains("😂"), word)
        }
        for word in ["смех", "смеха", "смехом"] {
            XCTAssertTrue(search.results(for: word).contains("🤣"), word)
        }
    }

    func testYoAndCaseDoNotMatter() throws {
        let (search, _, _) = try Self.data.get()
        XCTAssertTrue(search.results(for: "слёзы").contains("😂"))
        XCTAssertEqual(search.results(for: "СЛЁЗЫ"), search.results(for: "слезы"))
    }

    func testTheBarOffersANounsEmojiInEachOfItsForms() throws {
        let (_, predictions, _) = try Self.data.get()
        XCTAssertEqual(predictions.emoji(for: "кот"), ["😻", "😹", "🐱"])
        XCTAssertEqual(predictions.emoji(for: "коты"), predictions.emoji(for: "кот"))
        XCTAssertEqual(predictions.emoji(for: "Кота"), predictions.emoji(for: "кот"))
        XCTAssertEqual(predictions.emoji(for: "сердце").first, "❤️")
        XCTAssertEqual(predictions.emoji(for: "сердца").first, "❤️")
        XCTAssertTrue(predictions.emoji(for: "спасибо").contains("🙏"))
    }

    func testASearchFindsTheBarsEmojiFirst() throws {
        let (search, predictions, _) = try Self.data.get()
        for word in ["кот", "сердце", "собака"] {
            let bar = predictions.emoji(for: word)
            XCTAssertFalse(bar.isEmpty, word)
            XCTAssertEqual(Array(search.results(for: word, first: bar).prefix(bar.count)), bar, word)
        }
    }

    func testFunctionWordsAndHomographsOfferNoEmoji() throws {
        let (_, predictions, _) = try Self.data.get()
        // Function words, and words a noun's forms would bring in that are mostly another word:
        // "какой" is a form of "кака", and "потом", "later", of "пот", "sweat".
        for word in ["в", "на", "и", "что", "как", "какой", "такой", "мой", "потом", "тест"] {
            XCTAssertEqual(predictions.emoji(for: word), [], word)
        }
    }

    func testRussianGoesOnToEnglishAndNoOtherLanguageDoes() {
        XCTAssertEqual(EmojiSearch.fallbackLanguage(for: "ru"), "en")
        XCTAssertEqual(EmojiSearch.fallbackLanguage(for: "ru-RU"), "en")
        for language in ["en", "de", "es", "es-419", "fr", "fr-CA"] {
            XCTAssertNil(EmojiSearch.fallbackLanguage(for: language), language)
        }
    }

    func testAWordInLatinLettersFindsEnglishsEmojiAfterRussiansOwn() throws {
        let (search, _, english) = try Self.data.get()
        XCTAssertTrue(search.results(for: "cat").isEmpty)
        XCTAssertEqual(search.results(for: "cat", first: [], fallback: english), english.results(for: "cat"))
        // English's words never hold Cyrillic letters, so a Russian word finds Russian's emoji alone.
        XCTAssertEqual(search.results(for: "кот", first: [], fallback: english), search.results(for: "кот"))
    }
}

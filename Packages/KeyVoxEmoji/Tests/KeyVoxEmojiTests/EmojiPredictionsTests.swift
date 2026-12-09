import Foundation
import XCTest
@testable import KeyVoxEmoji

/// The suggestion bar's emoji for a word: the data's emoji in its order, for the word compared
/// without case or accents, and none for anything but one word.
final class EmojiPredictionsTests: XCTestCase {
    func testAWordGetsItsEmojiInTheDataOrder() throws {
        let predictions = try Self.predictions("dog\t🐕 🐶\npizza\t🍕\n")
        XCTAssertEqual(predictions.emoji(for: "dog"), ["🐕", "🐶"])
        XCTAssertEqual(predictions.emoji(for: "pizza"), ["🍕"])
    }

    func testCaseAndAccentsDoNotMatter() throws {
        let predictions = try Self.predictions("cafe\t☕️\n")
        XCTAssertEqual(predictions.emoji(for: "Café"), ["☕️"])
    }

    func testOnlyOneWholeWordGetsEmoji() throws {
        let predictions = try Self.predictions("dog\t🐕\n")
        XCTAssertEqual(predictions.emoji(for: "do"), [])
        XCTAssertEqual(predictions.emoji(for: "hot dog"), [])
        XCTAssertEqual(predictions.emoji(for: ""), [])
    }

    func testWordsOutOfOrderAreFoundAndALaterLineWins() throws {
        let predictions = try Self.predictions("pizza\t🍕\ndog\t🐕\ncat\t🐈\ndog\t🐶\n")
        XCTAssertEqual(predictions.emoji(for: "cat"), ["🐈"])
        XCTAssertEqual(predictions.emoji(for: "dog"), ["🐶"])
        XCTAssertEqual(predictions.emoji(for: "pizza"), ["🍕"])
        XCTAssertEqual(predictions.emoji(for: "cow"), [])
    }

    func testEveryBundledWordFindsItsLine() throws {
        for language in ["en", "ru"] {
            let url = try EmojiDataLocator().url(name: "emoji_predictions", extension: "txt", language: language)
            let predictions = try EmojiPredictions(contentsOf: url)
            for line in try String(contentsOf: url, encoding: .utf8).split(separator: "\n") {
                let fields = line.split(separator: "\t")
                guard EmojiSearch.words(in: String(fields[0])) == [String(fields[0])] else { continue }
                XCTAssertEqual(predictions.emoji(for: String(fields[0])), fields[1].split(separator: " ").map(String.init), String(fields[0]))
            }
        }
    }

    func testDataWithoutEmojiIsRejected() throws {
        XCTAssertThrowsError(try Self.predictions("dog\t\n")) { error in
            XCTAssertEqual(error as? EmojiDataError, .invalidPredictions(line: 1))
        }
    }

    private static func predictions(_ text: String) throws -> EmojiPredictions {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).txt")
        try text.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        return try EmojiPredictions(contentsOf: url)
    }
}

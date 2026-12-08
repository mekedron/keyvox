import KeyVoxEmoji
import Testing
@testable import KeyVox_iOS

/// The emoji search follows the typing language: the index finds by the words of the language
/// asked for last once read, none before, never the language before's; Russian goes on to
/// English's words after its own, so a word in Latin letters still finds emoji on the Russian keys.
@MainActor
struct KeyboardEmojiSearchIndexTests {
    @Test func searchesInTheLanguageAskedForLast() async {
        let index = KeyboardEmojiSearchIndex(predictions: KeyboardEmojiPredictionsIndex())
        await Self.load(index, language: "en")
        #expect(index.results(for: "cat").contains("🐱"))
        #expect(index.results(for: "кот").isEmpty)

        await Self.load(index, language: "ru")
        #expect(index.results(for: "кот").contains("🐱"))
        #expect(index.results(for: "котов").contains("🐈"))
        #expect(index.results(for: "сердца").contains("❤️"))

        // German goes on to no other language, so a Russian word finds nothing there.
        await Self.load(index, language: "de")
        #expect(index.results(for: "Katze").contains("🐱"))
        #expect(index.results(for: "кот").isEmpty)
    }

    @Test func russianGoesOnToEnglishAfterItsOwnWords() async throws {
        let index = KeyboardEmojiSearchIndex(predictions: KeyboardEmojiPredictionsIndex())
        await Self.load(index, language: "ru")
        let english = try EmojiSearch.bundled(language: "en")
        #expect(index.results(for: "cat") == english.results(for: "cat"))
        // English's words hold no Cyrillic letters: a Russian word finds Russian's emoji alone.
        let russian = try EmojiSearch.bundled(language: "ru")
        #expect(Set(index.results(for: "кот")) == Set(russian.results(for: "кот")))
    }

    @Test func findsNothingUntilTheLanguageAskedForIsRead() async {
        let index = KeyboardEmojiSearchIndex(predictions: KeyboardEmojiPredictionsIndex())
        await Self.load(index, language: "en")
        // English, which Russian goes on to, is held, but Russian's own search is not read yet.
        index.load(language: "ru") {}
        #expect(index.language == "ru")
        #expect(index.results(for: "cat").isEmpty)
        #expect(index.results(for: "кот").isEmpty)
    }

    private static func load(_ index: KeyboardEmojiSearchIndex, language: String) async {
        await withCheckedContinuation { continuation in
            index.load(language: language) { continuation.resume() }
        }
    }
}

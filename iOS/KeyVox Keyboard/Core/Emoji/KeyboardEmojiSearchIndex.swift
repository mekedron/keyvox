import Foundation
import KeyVoxEmoji

/// The bundled emoji search in the typing language, read off the main thread the first time the
/// search opens in that language and kept while the keyboard types in it, finding first for a word
/// what the suggestion bar offers for it (`KeyboardEmojiPredictionsIndex`). A language written in
/// another script than English's goes on to English's search after its own
/// (`EmojiSearch.fallbackLanguage(for:)`), so the search of Russian holds English's too; a change
/// of language lets go of every search the new language does not need before its own are read,
/// so only one language's, with the one it goes on to, are ever held. Use from the main thread.
final class KeyboardEmojiSearchIndex {
    static let shared = KeyboardEmojiSearchIndex()

    /// A language's search as read: none for a language without data.
    private struct ReadSearch {
        let search: EmojiSearch?
    }

    /// Whose bar emoji a search finds first.
    private let predictions: KeyboardEmojiPredictionsIndex
    /// The searches read, by language: of the language last asked for, and the one it goes on to.
    private var searches: [String: ReadSearch] = [:]
    /// The language the keyboard last asked for, whose search `results(for:)` finds by.
    private(set) var language: String?
    /// Whether searches are being read.
    private var isReading = false
    private var waiting: [() -> Void] = []

    init(predictions: KeyboardEmojiPredictionsIndex = .shared) {
        self.predictions = predictions
    }

    /// Calls `completion` on the main thread once the search and the bar's emoji of `language`, a
    /// typing language's identifier, are read, with the search it goes on to, at once when they
    /// already are.
    func load(language: String, _ completion: @escaping () -> Void) {
        // Asked for at once, so the search finds nothing in the language it held while the bar's
        // emoji of the new one are still being read.
        self.language = language
        predictions.load(language: language) { [self] in
            // A later request replaced this one while the bar's emoji were read; that one finishes it.
            guard language == self.language else { return }
            waiting.append(completion)
            loadRequestedLanguage()
        }
    }

    /// The languages a search in `language` reads: its own, then the one it goes on to.
    private static func languages(for language: String) -> [String] {
        [language] + [EmojiSearch.fallbackLanguage(for: language)].compactMap { $0 }
    }

    /// Lets go of the searches the language last asked for does not need, then hands it to those
    /// waiting once its searches are read, reading them first when they are not.
    private func loadRequestedLanguage() {
        guard let language else { return }
        let needed = Self.languages(for: language)
        searches = searches.filter { needed.contains($0.key) }
        let missing = needed.filter { searches[$0] == nil }
        guard missing.isEmpty == false else {
            let waiting = self.waiting
            self.waiting = []
            waiting.forEach { $0() }
            return
        }
        // The searches being read come back here, to the language asked for by then.
        guard isReading == false else { return }
        isReading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let read = missing.map { ($0, ReadSearch(search: try? EmojiSearch.bundled(language: $0))) }
            DispatchQueue.main.async { [self] in
                isReading = false
                for (language, search) in read {
                    searches[language] = search
                }
                loadRequestedLanguage()
            }
        }
    }

    /// Lets go of the searches read, which the next search reads again; while they are being read,
    /// they are kept.
    func releaseSearches() {
        guard isReading == false, waiting.isEmpty else { return }
        searches = [:]
    }

    /// The emoji `text` finds, in order, the bar's emoji for it first, then those the language it
    /// goes on to finds besides, once the language last asked for is read with it; none before.
    func results(for text: String) -> [String] {
        guard let language,
              Self.languages(for: language).allSatisfy({ searches[$0] != nil }) else { return [] }
        let fallback = EmojiSearch.fallbackLanguage(for: language).flatMap { searches[$0]?.search }
        guard let search = searches[language]?.search else {
            return fallback?.results(for: text) ?? []
        }
        return search.results(for: text, first: predictions.wordEmoji(for: text), fallback: fallback)
    }
}

import Foundation

/// The words that most often follow each common word, which the next-word bar ranks beside the
/// bundled dictionary's few next words per word: the bar then offers the next word more often, and
/// always picking from the bar does not run out of new words. The list is written by
/// Tools/KeyVoxLanguageModel/write_word_followers.py, which documents the file's lines.
public struct WordFollowers: Sendable {
    private let table: FollowerTable

    public init(contentsOf url: URL) throws {
        table = try FollowerTable(contentsOf: url)
    }

    /// The words that most often follow `word`, likeliest first.
    public func words(after word: String) -> [String] {
        table.followers(of: PersonalVocabulary.key(word)).map(\.word)
    }
}

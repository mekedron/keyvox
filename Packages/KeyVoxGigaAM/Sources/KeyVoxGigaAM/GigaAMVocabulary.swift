import Foundation

/// The e2e head's 1024 SentencePiece pieces, in id order, as `tokens.json` lists them.
/// The blank id is the piece count.
public struct GigaAMVocabulary: Sendable, Equatable {
    static let wordBoundary = "\u{2581}"
    static let unknownTokenID = 0

    public let pieces: [String]

    public var blankTokenID: Int { pieces.count }

    public init(pieces: [String]) {
        self.pieces = pieces
    }

    public init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url)
        guard let pieces = try JSONSerialization.jsonObject(with: data) as? [String], !pieces.isEmpty else {
            throw GigaAMError.invalidVocabulary
        }
        self.init(pieces: pieces)
    }

    /// SentencePiece decoding: pieces join, `▁` becomes a space, and the leading space of the
    /// first word goes. `<unk>` and ids outside the vocabulary are dropped.
    public func text(for tokenIDs: [Int]) -> String {
        var text = ""
        for tokenID in tokenIDs where tokenID != Self.unknownTokenID && pieces.indices.contains(tokenID) {
            text += pieces[tokenID]
        }
        return text
            .replacingOccurrences(of: Self.wordBoundary, with: " ")
            .trimmingCharacters(in: .whitespaces)
    }
}

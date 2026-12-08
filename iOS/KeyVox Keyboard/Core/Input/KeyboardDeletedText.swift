import Foundation

/// The text the keyboard deleted last, in one unbroken run before the cursor, so a swipe right from
/// Shift can put it back (`KeyboardRestoreSwipeSession`). Delete's presses, its hold, its word
/// deletion, and the delete swipe add to the run while each starts where the last one left the
/// cursor, in the same field; a deletion anywhere else starts a new run. It is kept only while the
/// text before the cursor still reads as the last deletion left it (`matches(textBeforeCursor:)`),
/// and the keyboard forgets it once anything else edits the field.
nonisolated struct KeyboardDeletedText: Equatable {
    /// How many UTF-16 units before the cursor are compared to tell whether the text there is still
    /// as the last deletion left it: enough to tell one place in the text from another.
    static let comparedLength = 64
    /// The fewest UTF-16 units the text before the cursor may share with what the last deletion
    /// left when the field shows more or less of its text in front than it did then.
    static let shortestPartialMatch = 16

    /// What each deletion took, the last one last: each stood just before the one deleted before it.
    private var pieces: [String]
    /// The text before the cursor as the last deletion left it, as far as the field showed it.
    private(set) var textBeforeCursor: Substring
    /// The host's identifier for the document of the field the text was deleted from, which a field
    /// taking focus changes, even one whose text reads the same.
    let document: UUID?

    private init(pieces: [String], textBeforeCursor: Substring, document: UUID?) {
        self.pieces = pieces
        self.textBeforeCursor = textBeforeCursor
        self.document = document
    }

    /// `previous` with `deleted`, the end of `before`, the text before the cursor, now deleted to
    /// leave `after` in `document`. The deletion adds to `previous` when it starts where `previous`
    /// left the cursor in the same document, and starts a new run otherwise; deleting nothing
    /// leaves `previous` as it was.
    static func recording(
        _ deleted: String,
        from before: some StringProtocol,
        leaving after: Substring,
        in document: UUID?,
        onto previous: KeyboardDeletedText?
    ) -> KeyboardDeletedText? {
        guard deleted.isEmpty == false else { return previous }
        if var previous, previous.document == document, previous.matches(textBeforeCursor: before) {
            previous.pieces.append(deleted)
            previous.textBeforeCursor = after
            return previous
        }
        return KeyboardDeletedText(pieces: [deleted], textBeforeCursor: after, document: document)
    }

    /// The deleted text in the order it stood in the field, ending where the cursor is now.
    var text: String {
        pieces.reversed().joined()
    }

    /// The deleted text in the pieces a swipe puts back one at a time, in the order it puts them
    /// back: the word deleted last, nearest the cursor, first. A piece is a word as delete's word
    /// deletion measures one (`KeyboardWordDeletion`), with the spaces or line breaks after it and
    /// the punctuation written against it; spaces at the very start of the text, with no word of
    /// their own, go with the first word.
    var words: [String] {
        var remaining = text
        var words: [String] = []
        while remaining.isEmpty == false {
            let count = max(KeyboardWordDeletion.span(ofWords: 1, endingText: remaining).characterCount, 1)
            words.append(String(remaining.suffix(count)))
            remaining.removeLast(count)
        }
        words.reverse()
        if words.count > 1, words[0].allSatisfy(\.isWhitespace) {
            words[1] = words[0] + words[1]
            words.removeFirst()
        }
        return words
    }

    /// Whether `now`, the text before the cursor read now, still reads as the last deletion left
    /// it: the same up to `comparedLength` before the cursor. A field that shows only part of its
    /// text may show more, or less, of what is in front once its end is deleted, so the two may
    /// differ in length while one ends the other, as long as they share `shortestPartialMatch`.
    func matches(textBeforeCursor now: some StringProtocol) -> Bool {
        let current = now.utf16
        let left = textBeforeCursor.utf16
        let shared = min(current.count, left.count)
        if current.count != left.count, shared < Self.shortestPartialMatch {
            return false
        }
        let compared = min(shared, Self.comparedLength)
        return current.suffix(compared).elementsEqual(left.suffix(compared))
    }

    /// What is left to put back once `putBack`, typed back at the cursor, put back the start of the
    /// deleted text: nil when that was all of it, or when `putBack` is not how the text starts,
    /// so it is no longer known what is left.
    func puttingBack(_ putBack: String) -> KeyboardDeletedText? {
        let deleted = text
        guard putBack.isEmpty == false,
              deleted.unicodeScalars.starts(with: putBack.unicodeScalars) else {
            return nil
        }
        var rest = String.UnicodeScalarView()
        rest.append(contentsOf: deleted.unicodeScalars.dropFirst(putBack.unicodeScalars.count))
        guard rest.isEmpty == false else { return nil }
        return KeyboardDeletedText(
            pieces: [String(rest)],
            textBeforeCursor: Substring(String(textBeforeCursor) + putBack),
            document: document
        )
    }
}

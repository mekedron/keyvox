import Foundation

/// One swipe right from Shift that puts back the words the keyboard deleted last
/// (`KeyboardDeletedText`), live: one word at a time, the last deleted first, each typed back
/// exactly as it was. Sliding back left deletes them again, the last put back first, but only a
/// word the text before the cursor still ends with. What it puts back and deletes again goes through
/// the field's text (`KeyboardDeleteSwipeText`), which keeps what is still left to put back up to
/// date, so the next swipe goes on from there. Committing keeps what is put back.
final class KeyboardRestoreSwipeSession {
    private let text: any KeyboardDeleteSwipeText
    /// The words the swipe may put back, in the order it puts them back.
    let words: [String]
    /// How many of `words` are back.
    private(set) var restoredWords = 0
    /// Whether the finger slid far enough to start the swipe.
    private(set) var hasBegun = false
    private(set) var isCommitted = false

    /// Ready to put back `deletedText` into `text` as a finger lands on Shift; nil when there is
    /// nothing to put back.
    init?(text: any KeyboardDeleteSwipeText, deletedText: KeyboardDeletedText) {
        let words = deletedText.words
        guard words.isEmpty == false else { return nil }
        self.text = text
        self.words = words
    }

    /// Starts the swipe, putting back `words` words. Returns how many it put back; nil, changing
    /// nothing, when the session already began or ended.
    func begin(words: Int) -> Int? {
        guard hasBegun == false, isCommitted == false else { return nil }
        hasBegun = true
        return setRestoredWords(words)
    }

    /// Puts back words, or deletes again the last put back, until `count` words are back, or every
    /// word there is. Returns how many words it put back or deleted again.
    @discardableResult
    func setRestoredWords(_ count: Int) -> Int {
        guard hasBegun, isCommitted == false else { return 0 }
        let target = min(max(count, 0), words.count)
        var changes = 0
        while restoredWords > target, deleteRestoredWord() {
            changes += 1
        }
        while restoredWords < target {
            text.insertExactly(words[restoredWords])
            restoredWords += 1
            changes += 1
        }
        return changes
    }

    /// Keeps what is put back now; nothing changes after.
    func commit() {
        isCommitted = true
    }

    /// Deletes the word put back last again, remembering it as deleted so it can come back. Returns
    /// false, deleting nothing, when the text before the cursor no longer ends with that word.
    private func deleteRestoredWord() -> Bool {
        let word = words[restoredWords - 1]
        guard let before = text.textBeforeCursor, before.hasSuffix(word) else { return false }
        text.deleteCharactersBackward(word.count)
        text.rememberDeletion(word, from: before, leaving: text.textBeforeCursor ?? "")
        restoredWords -= 1
        return true
    }
}

import Foundation

/// The text a delete swipe deletes words from and puts them back into: the field's text before the
/// cursor (`KeyboardTextInputController`), or the emoji search's text while searching. A restore
/// swipe from Shift puts words back into the field's text through it too.
protocol KeyboardDeleteSwipeText: AnyObject {
    /// The text before the cursor as the field shows it, which may be only the end of what it holds.
    var textBeforeCursor: String? { get }
    /// Deletes `count` characters before the cursor.
    func deleteCharactersBackward(_ count: Int)
    /// Types `text` at the cursor exactly as given.
    func insertExactly(_ text: String)
    /// Remembers that `deleted`, the end of `before`, the text before the cursor, was just deleted
    /// to leave `after`, so a swipe from Shift can put it back; the emoji search remembers nothing.
    func rememberDeletion(_ deleted: String, from before: String, leaving after: String)
}

extension KeyboardDeleteSwipeText {
    func rememberDeletion(_ deleted: String, from before: String, leaving after: String) {}
}

/// Whether a finger on delete may swipe to delete words.
enum KeyboardDeleteSwipe {
    /// - Parameters:
    ///   - isEnabled: The Swipe to Delete Words setting; off, delete works as it always has.
    ///   - canReadField: Whether the field's text may be read, which it may not until the system
    ///     hands over the field's document state after the keyboard appears.
    ///   - isApplyingDictationChange: Whether a change to the latest dictation is landing.
    ///   - isRecordingWithMicrophone: Whether the microphone is held, with its strip in the toolbar,
    ///     or its hands-free panel is up.
    static func isAllowed(
        isEnabled: Bool,
        canReadField: Bool,
        isApplyingDictationChange: Bool,
        isRecordingWithMicrophone: Bool
    ) -> Bool {
        isEnabled && canReadField && isApplyingDictationChange == false && isRecordingWithMicrophone == false
    }
}

/// One delete swipe's words. Made as the finger lands on delete, before its press deletes; once the
/// swipe takes over from the press it puts back what the press deleted, then deletes whole words
/// before the cursor one at a time, as `KeyboardWordDeletion` measures them, keeping the text of
/// each so sliding back puts them back exactly, the last deleted first. It deletes only text it can
/// read before the cursor, so all of it can be put back: once the field shows no more, a further
/// step deletes nothing. Committing keeps what is deleted and forgets the rest; the field's text
/// still remembers each word deleted (`rememberDeletion`), so a swipe right from Shift can put the
/// words back after the swipe ends.
final class KeyboardDeleteSwipeSession {
    private let text: any KeyboardDeleteSwipeText
    /// The text before the cursor before the press deleted.
    private let textBeforePress: String
    /// What each word deleted took, in the order the words were deleted.
    private(set) var deletedWords: [String] = []
    /// Whether the swipe took over from the press.
    private(set) var hasBegun = false
    private(set) var isCommitted = false

    /// Starts watching `text` as a finger lands on delete, before its press deletes; nil when there
    /// is no text before the cursor for the swipe to delete.
    init?(text: any KeyboardDeleteSwipeText) {
        guard let textBeforePress = text.textBeforeCursor, textBeforePress.isEmpty == false else {
            return nil
        }
        self.text = text
        self.textBeforePress = textBeforePress
    }

    /// Takes over from the press: puts back what it deleted, then deletes `words` words. Returns how
    /// many words it deleted; nil, changing nothing, when the text no longer reads as the press left
    /// it, as when something else changed it, or the session already began or ended.
    func begin(words: Int) -> Int? {
        guard hasBegun == false, isCommitted == false,
              let pressed = Self.deletedText(
                  from: textBeforePress,
                  leaving: text.textBeforeCursor ?? "",
                  characterCount: 1
              ) else {
            return nil
        }
        hasBegun = true
        if pressed.isEmpty == false {
            text.insertExactly(pressed)
        }
        return setDeletedWords(words)
    }

    /// Deletes words, or puts back the last deleted, until `words` words are deleted, or as many as
    /// the text before the cursor holds. Returns how many words it deleted or put back.
    @discardableResult
    func setDeletedWords(_ words: Int) -> Int {
        guard hasBegun, isCommitted == false else { return 0 }
        var changes = 0
        while deletedWords.count > max(words, 0) {
            text.insertExactly(deletedWords.removeLast())
            changes += 1
        }
        while deletedWords.count < words, deleteWord() {
            changes += 1
        }
        return changes
    }

    /// Keeps what is deleted now; nothing is put back after.
    func commit() {
        isCommitted = true
        deletedWords.removeAll()
    }

    /// Deletes the word before the cursor with the spaces after it, keeping what it took. Returns
    /// false when there is nothing to read before the cursor, or the field deleted nothing.
    private func deleteWord() -> Bool {
        guard let before = text.textBeforeCursor, before.isEmpty == false else { return false }
        let count = KeyboardWordDeletion.span(ofWords: 1, endingText: before).characterCount
        guard count > 0 else { return false }
        text.deleteCharactersBackward(count)
        let after = text.textBeforeCursor ?? ""
        let deleted = Self.deletedText(from: before, leaving: after, characterCount: count)
            ?? String(before.suffix(count))
        guard deleted.isEmpty == false else { return false }
        deletedWords.append(deleted)
        text.rememberDeletion(deleted, from: before, leaving: after)
        return true
    }

    /// What was deleted from the end of `before`, the text before the cursor, to leave `after`; nil
    /// when `after` is not `before` with its end deleted. A field that shows only the end of a long
    /// text shows more of it once its end is deleted, so `after` may also be `before` less its last
    /// `characterCount` characters with earlier text shown in front.
    static func deletedText(from before: String, leaving after: String, characterCount: Int) -> String? {
        if before.unicodeScalars.starts(with: after.unicodeScalars) {
            var deleted = String.UnicodeScalarView()
            deleted.append(contentsOf: before.unicodeScalars.dropFirst(after.unicodeScalars.count))
            return String(deleted)
        }
        guard characterCount > 0, before.count >= characterCount,
              after.hasSuffix(before.dropLast(characterCount)) else {
            return nil
        }
        return String(before.suffix(characterCount))
    }
}

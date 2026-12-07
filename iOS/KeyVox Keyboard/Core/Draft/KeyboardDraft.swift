import Foundation
import KeyVoxPredictiveKeyboard

/// The keyboard's draft: text dictated and fixed inside the keyboard, which goes into the field
/// once, with Insert. The field is never touched before then. The caret and the selection are
/// UTF-16 offsets, as `NSString` and the draft's JSON count them, and always fall between whole
/// characters.
struct KeyboardDraft: Equatable {
    private(set) var text: String
    /// The selected range, empty for a caret.
    private(set) var selection: Range<Int>
    var fieldEdit: KeyboardDraftRecord.FieldEdit?

    init(text: String = "", caret: Int? = nil, fieldEdit: KeyboardDraftRecord.FieldEdit? = nil) {
        self.text = text
        let caret = Self.snapped(caret ?? text.utf16.count, in: text)
        selection = caret..<caret
        self.fieldEdit = fieldEdit
    }

    var caret: Int { selection.upperBound }
    var hasSelection: Bool { !selection.isEmpty }
    /// Whether the draft holds nothing but whitespace.
    var isBlank: Bool { text.allSatisfy(\.isWhitespace) }

    var wordCount: Int {
        var count = 0
        (text as NSString).enumerateSubstrings(
            in: NSRange(location: 0, length: (text as NSString).length),
            options: [.byWords, .substringNotRequired]
        ) { _, _, _, _ in count += 1 }
        return count
    }

    /// The text before the selection or the caret.
    var textBeforeSelection: String { substring(0..<selection.lowerBound) }
    /// The text after the selection or the caret.
    var textAfterSelection: String { substring(selection.upperBound..<text.utf16.count) }
    var selectedText: String { substring(selection) }

    // MARK: - Typing

    /// Types `string` in place of the selection, or at the caret, leaving the caret after it.
    mutating func insert(_ string: String) {
        replace(selection, with: string)
    }

    /// Deletes the selection, or the character before the caret. Returns false when there was
    /// nothing to delete.
    @discardableResult
    mutating func deleteBackward() -> Bool {
        if hasSelection {
            replace(selection, with: "")
            return true
        }
        guard caret > 0 else { return false }
        let range = (text as NSString).rangeOfComposedCharacterSequence(at: caret - 1)
        replace(range.location..<caret, with: "")
        return true
    }

    /// Deletes `count` whole words before the caret, each with the whitespace after it, as a held
    /// delete key does. Returns false when there was nothing to delete.
    @discardableResult
    mutating func deleteWordsBackward(_ count: Int) -> Bool {
        if hasSelection {
            return deleteBackward()
        }
        var before = textBeforeSelection
        let original = before
        for _ in 0..<max(count, 1) {
            while before.last?.isWhitespace == true {
                before.removeLast()
            }
            while let last = before.last, !last.isWhitespace {
                before.removeLast()
            }
        }
        guard before != original else { return false }
        replace(before.utf16.count..<caret, with: "")
        return true
    }

    /// Applies an edit made before the caret, such as the accent key's mark on the letter before
    /// it: `deleteCount` characters go, then `insertText` goes in.
    mutating func apply(_ edit: TextEdit) {
        let before = textBeforeSelection
        let kept = String(before.dropLast(edit.deleteCount))
        let after = textAfterSelection
        let following = String(after.prefix(edit.deleteAfterCount))
        replace(kept.utf16.count..<(caret + following.utf16.count), with: edit.insertText)
    }

    // MARK: - Caret and selection

    /// Puts the caret at `offset`, moved to the nearest place between two characters.
    mutating func placeCaret(at offset: Int) {
        let caret = Self.snapped(offset, in: text)
        selection = caret..<caret
    }

    /// Selects the word at `offset`, or the word just before it when it sits after one; places
    /// the caret there when no word is at `offset`.
    mutating func selectWord(at offset: Int) {
        let offset = Self.snapped(offset, in: text)
        let nsText = text as NSString
        var found: Range<Int>?
        nsText.enumerateSubstrings(
            in: NSRange(location: 0, length: nsText.length),
            options: [.byWords, .substringNotRequired]
        ) { _, range, _, stop in
            if range.location <= offset, offset <= NSMaxRange(range) {
                found = range.location..<NSMaxRange(range)
                // A word starting right where the one before ends takes the offset.
                if offset < NSMaxRange(range) {
                    stop.pointee = true
                }
            } else if range.location > offset {
                stop.pointee = true
            }
        }
        guard let found else {
            placeCaret(at: offset)
            return
        }
        selection = found
    }

    /// Selects `range`, kept inside the text and between whole characters.
    mutating func select(_ range: Range<Int>) {
        let lower = Self.snapped(range.lowerBound, in: text)
        let upper = max(lower, Self.snapped(range.upperBound, in: text))
        selection = lower..<upper
    }

    // MARK: - Dictation

    /// Puts a dictation's transcript in place of the selection, or at the caret, composed for the
    /// draft's text on both sides as an insertion into a field is (`compose`, E1): capitalized for
    /// what comes before, spaced, without a closing period the text after carries on from, and in
    /// place of the mark after the caret it ends with. Returns false, changing nothing, for a
    /// transcript of only whitespace.
    @discardableResult
    mutating func insertDictation(
        _ transcript: String,
        compose: (_ text: String, _ before: String?, _ after: String?) -> KeyboardDictationComposition
    ) -> Bool {
        guard let cleaned = KeyboardTextInputController.cleanedTranscript(transcript) else { return false }
        let composition = compose(cleaned, textBeforeSelection, textAfterSelection)
        var replaced = selection
        if composition.replacesFollowingPunctuation, selection.upperBound < text.utf16.count {
            let following = (text as NSString).rangeOfComposedCharacterSequence(at: selection.upperBound)
            replaced = selection.lowerBound..<NSMaxRange(following)
        }
        replace(replaced, with: composition.text)
        return true
    }

    // MARK: - Helpers

    private mutating func replace(_ range: Range<Int>, with string: String) {
        let nsRange = NSRange(location: range.lowerBound, length: range.count)
        text = (text as NSString).replacingCharacters(in: nsRange, with: string)
        let caret = range.lowerBound + string.utf16.count
        selection = caret..<caret
    }

    private func substring(_ range: Range<Int>) -> String {
        (text as NSString).substring(with: NSRange(location: range.lowerBound, length: range.count))
    }

    /// `offset` kept inside `text` and moved to the nearer edge of a character it falls inside.
    static func snapped(_ offset: Int, in text: String) -> Int {
        let length = text.utf16.count
        let offset = min(max(0, offset), length)
        guard offset > 0, offset < length else { return offset }
        let range = (text as NSString).rangeOfComposedCharacterSequence(at: offset)
        guard range.location < offset else { return offset }
        let end = NSMaxRange(range)
        return offset - range.location <= end - offset ? range.location : end
    }
}

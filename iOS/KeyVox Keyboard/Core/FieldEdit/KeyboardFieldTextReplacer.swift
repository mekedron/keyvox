import Foundation

/// Puts the text edited from a field back in place of the field's text, only when it is safe.
///
/// A selection is replaced with one `insertText`, which a field applies to the selection, so nothing
/// else in the field is touched. The whole text is replaced only after every check below passes; then
/// only the part that changed is deleted, character by character in batches with pauses so the
/// keyboard keeps answering touches, and the new part is typed in its place. Text before and after
/// the change stays untouched, with any formatting the field gives it.
///
/// Replacing is allowed only when all of these hold, and is `unsafe` otherwise, with nothing in the
/// field changed:
/// - (a) a fresh read of the field completed, without reaching the cap or timing out;
/// - (b) neither the field nor the original text holds characters that stand for content the
///   keyboard cannot see, such as an image or a mention (`KeyboardFieldText.isAttachmentLike(_:)`);
/// - (c) a second, quick read around the cursor right before deleting matches the snapshot;
/// - (d) the field's text, or the selection, has exactly the snapshot's length, and then the same
///   text.
///
/// The caller then inserts the edited text at the cursor, or offers to copy it, and never deletes
/// anything from the field.
@MainActor
final class KeyboardFieldTextReplacer {
    enum UnsafeReason: String, Equatable, Sendable {
        /// (a) The fresh read did not complete.
        case incompleteRead
        /// (a) The field holds more than the reader takes.
        case hitCap
        /// (b) The field holds content the keyboard cannot see.
        case containsAttachments
        /// (c) The field around the cursor no longer matches, right before deleting.
        case contextChanged
        /// (d) The field's text or selection has another length than the snapshot.
        case lengthMismatch
        /// (d) The field's text or selection has the snapshot's length but other text, or the
        /// selection is gone, or a selection appeared where the whole text was read.
        case textChanged
        case cancelled
    }

    /// Why a replacement that had begun to change the field did not finish. The field holds part of
    /// the change or all of it, so the caller must not insert the text again; it keeps the draft
    /// and tells the user to check the field.
    enum FailureReason: String, Equatable, Sendable {
        /// The field did not follow the deletes as expected, and deleting stopped.
        case deletionDiverged
        /// The field does not hold the edited text after the change.
        case verificationFailed
        case cancelled
    }

    enum Outcome: Equatable, Sendable {
        /// The field holds the edited text, checked by reading it again.
        case replaced
        /// The edited text is the same as the original, and the field was left alone.
        case unchanged
        /// Nothing in the field changed; the caller inserts at the cursor or offers to copy instead.
        case unsafe(UnsafeReason)
        case failed(FailureReason)
    }

    let walker: KeyboardFieldWalker
    let reader: KeyboardFieldTextReader

    init(walker: KeyboardFieldWalker, maximumUTF16Length: Int = KeyboardFieldTextReader.maximumUTF16Length) {
        self.walker = walker
        reader = KeyboardFieldTextReader(walker: walker, maximumUTF16Length: maximumUTF16Length)
    }

    /// Replaces `original`'s text in the field with `newText`, and leaves the cursor at
    /// `caretUTF16Offset` in it, or after the changed part when nil.
    func replace(
        _ original: KeyboardDraftRecord.FieldEdit,
        with newText: String,
        caretUTF16Offset: Int? = nil
    ) async -> Outcome {
        guard KeyboardFieldText.containsAttachments(original.originalText) == false else {
            return .unsafe(.containsAttachments)
        }
        guard original.originalText.utf16.count <= reader.maximumUTF16Length else {
            return .unsafe(.hitCap)
        }
        if original.isSelection {
            return await replaceSelection(original.originalText, with: newText, caretUTF16Offset: caretUTF16Offset)
        }
        return await replaceWholeText(original.originalText, with: newText, caretUTF16Offset: caretUTF16Offset)
    }

    // MARK: Selection

    private func replaceSelection(_ original: String, with newText: String, caretUTF16Offset: Int?) async -> Outcome {
        let context = walker.read()
        guard let selected = context.selected, selected.isEmpty == false else { return .unsafe(.textChanged) }
        guard KeyboardFieldText.containsAttachments(selected) == false else { return .unsafe(.containsAttachments) }
        guard selected.utf16.count == original.utf16.count else { return .unsafe(.lengthMismatch) }
        guard KeyboardFieldText.equal(selected, original) else { return .unsafe(.textChanged) }
        guard KeyboardFieldText.equal(newText, original) == false else { return .unchanged }
        // (c) The field once more, right before it changes.
        guard walker.read() == context else { return .unsafe(.contextChanged) }

        let updatesAtStart = walker.hostUpdates
        if newText.isEmpty {
            walker.proxy.deleteBackward()
        } else {
            for (index, chunk) in KeyboardFieldText.chunks(newText, length: walker.timing.insertChunkLength).enumerated() {
                if index > 0 {
                    await walker.pause()
                }
                walker.proxy.insertText(chunk)
            }
        }
        let after = await walker.settleAfterEdits(updatesAtStart: updatesAtStart)
        guard KeyboardFieldText.context(after, sitsBetween: context.before + newText, and: context.after) else {
            return .failed(walker.isCancelled ? .cancelled : .verificationFailed)
        }
        await moveCaret(from: newText.utf16.count, to: caretUTF16Offset, in: newText)
        return .replaced
    }

    // MARK: Whole text

    private func replaceWholeText(_ original: String, with newText: String, caretUTF16Offset: Int?) async -> Outcome {
        guard walker.read().hasSelection == false else { return .unsafe(.textChanged) }
        let read = await reader.read()
        if read.hitCap {
            return .unsafe(.hitCap)
        }
        guard read.isComplete else {
            return .unsafe(read.problem == .cancelled ? .cancelled : .incompleteRead)
        }
        guard read.scope == .wholeText else { return .unsafe(.textChanged) }
        guard read.containsAttachments == false else { return .unsafe(.containsAttachments) }
        guard read.text.utf16.count == original.utf16.count else { return .unsafe(.lengthMismatch) }
        guard KeyboardFieldText.equal(read.text, original) else { return .unsafe(.textChanged) }
        guard KeyboardFieldText.equal(newText, original) == false else { return .unchanged }

        let oldCharacters = Array(original)
        let newCharacters = Array(newText)
        let common = KeyboardFieldText.commonAffixLengths(oldCharacters, newCharacters)
        let prefix = String(oldCharacters[..<common.prefix])
        let oldMiddle = Array(oldCharacters[common.prefix..<(oldCharacters.count - common.suffix)])
        let suffix = String(oldCharacters[(oldCharacters.count - common.suffix)...])
        let newMiddle = String(newCharacters[common.prefix..<(newCharacters.count - common.suffix)])

        // To the end of the part that changed.
        let caret = read.caretUTF16Offset
        let target = prefix.utf16.count + String(oldMiddle).utf16.count
        let positioned = await walker.move(by: target - caret).context
        if walker.isCancelled {
            _ = await walker.move(by: caret - target)
            return .unsafe(.cancelled)
        }
        // (c) The field around the cursor, right before deleting.
        guard KeyboardFieldText.context(positioned, sitsBetween: prefix + String(oldMiddle), and: suffix) else {
            _ = await walker.move(by: caret - target)
            return .unsafe(.contextChanged)
        }

        if oldMiddle.isEmpty == false {
            if let failure = await delete(oldMiddle, after: prefix, before: suffix) {
                return .failed(failure)
            }
        }

        var updatesAtStart = walker.hostUpdates
        for (index, chunk) in KeyboardFieldText.chunks(newMiddle, length: walker.timing.insertChunkLength).enumerated() {
            if index > 0 {
                await walker.pause()
            }
            walker.proxy.insertText(chunk)
        }
        let insertedEnd = prefix.utf16.count + newMiddle.utf16.count
        if let caretUTF16Offset, caretUTF16Offset != insertedEnd {
            _ = await walker.settleAfterEdits(updatesAtStart: updatesAtStart)
            updatesAtStart = walker.hostUpdates
            await moveCaret(from: insertedEnd, to: caretUTF16Offset, in: newText)
        }
        _ = await walker.settleAfterEdits(updatesAtStart: updatesAtStart)
        if walker.isCancelled {
            return .failed(.cancelled)
        }

        let check = await reader.read()
        guard check.isComplete, KeyboardFieldText.equal(check.text, newText) else {
            return .failed(walker.isCancelled ? .cancelled : .verificationFailed)
        }
        return .replaced
    }

    /// Deletes `characters`, which sit right before the cursor between `prefix` and `suffix`, in
    /// batches with a pause after each, checking every few batches and at the end that the field
    /// follows; returns why it stopped early.
    private func delete(_ characters: [Character], after prefix: String, before suffix: String) async -> FailureReason? {
        let timing = walker.timing
        var remaining = characters.count
        var batches = 0
        var updatesAtCheck = walker.hostUpdates
        while remaining > 0 {
            if walker.isCancelled {
                return .cancelled
            }
            let count = min(max(1, timing.deleteBatchSize), remaining)
            for _ in 0..<count {
                walker.proxy.deleteBackward()
            }
            remaining -= count
            batches += 1
            if remaining == 0 || batches % max(1, timing.batchesPerCheck) == 0 {
                let context = await walker.settleAfterEdits(updatesAtStart: updatesAtCheck)
                updatesAtCheck = walker.hostUpdates
                let expectedBefore = prefix + String(characters[..<remaining])
                guard KeyboardFieldText.context(context, sitsBetween: expectedBefore, and: suffix) else {
                    return walker.isCancelled ? .cancelled : .deletionDiverged
                }
            } else {
                await walker.pause()
            }
        }
        return nil
    }

    /// Moves the cursor from `offset` to `target` in `text`, kept inside it.
    private func moveCaret(from offset: Int, to target: Int?, in text: String) async {
        guard let target else { return }
        let clamped = min(max(0, target), text.utf16.count)
        guard clamped != offset else { return }
        _ = await walker.move(by: clamped - offset)
    }
}

import Foundation

/// Moves the field's cursor to the end of its text, for the draft's Insert at End. A host shows
/// the keyboard only part of a long text after the cursor (`documentContextAfterInput`), and some
/// update what they show a moment after the cursor moves, so the cursor moves past what is shown,
/// waits for the host to catch up, and goes again, until nothing is left after it. A host that
/// never catches up stops the walk where it got to.
final class KeyboardFieldEndCursor {
    /// The most moves before giving up on a host that keeps showing text after the cursor.
    static let maximumMoves = 64
    /// How often, and how many times, the text is read again for a host to catch up after a move.
    static let catchUpInterval: TimeInterval = 0.02
    static let catchUpChecks = 10

    private let document: any KeyboardTextDocumentProxying
    private let scheduleAction: KeyboardActionScheduler
    private var pendingAction: KeyboardScheduledAction?

    init(document: any KeyboardTextDocumentProxying, scheduleAction: @escaping KeyboardActionScheduler) {
        self.document = document
        self.scheduleAction = scheduleAction
    }

    /// Moves the cursor to the end, then calls `completion` with whether nothing is left after
    /// it.
    func move(completion: @escaping (_ reachedEnd: Bool) -> Void) {
        cancel()
        step(movesLeft: Self.maximumMoves, completion: completion)
    }

    func cancel() {
        pendingAction?.cancel()
        pendingAction = nil
    }

    private func step(movesLeft: Int, completion: @escaping (Bool) -> Void) {
        let after = document.documentContextAfterInput ?? ""
        guard !after.isEmpty else {
            completion(true)
            return
        }
        guard movesLeft > 0 else {
            completion(false)
            return
        }
        let before = document.documentContextBeforeInput ?? ""
        // Past the end the cursor stays at the end, so a move longer than what is left is safe.
        document.adjustTextPosition(byCharacterOffset: after.utf16.count)
        waitForHost(before: before, after: after, checksLeft: Self.catchUpChecks) { [weak self] caughtUp in
            guard caughtUp else {
                completion(self?.document.documentContextAfterInput?.isEmpty ?? true)
                return
            }
            self?.step(movesLeft: movesLeft - 1, completion: completion)
        }
    }

    /// Calls `then` with true once the host shows the text around the cursor changed from
    /// `before` and `after`, or with false after `catchUpChecks` reads that it did not.
    private func waitForHost(
        before: String,
        after: String,
        checksLeft: Int,
        then: @escaping (Bool) -> Void
    ) {
        let currentBefore = document.documentContextBeforeInput ?? ""
        let currentAfter = document.documentContextAfterInput ?? ""
        if currentBefore != before || currentAfter != after {
            then(true)
            return
        }
        guard checksLeft > 0 else {
            then(false)
            return
        }
        pendingAction = scheduleAction(Self.catchUpInterval) { [weak self] in
            self?.pendingAction = nil
            self?.waitForHost(before: before, after: after, checksLeft: checksLeft - 1, then: then)
        }
    }
}

/// Puts a draft Edit Field read from a field back in place of the text it was read from: the
/// keyboard hands it to Edit Field's `KeyboardFieldTextReplacer`, which replaces it only when that
/// is safe.
protocol KeyboardFieldTextReplacing: AnyObject {
    func replace(
        _ fieldEdit: KeyboardDraftRecord.FieldEdit,
        with text: String,
        caretUTF16Offset: Int?,
        completion: @escaping (KeyboardFieldTextReplacer.Outcome) -> Void
    )
}

import Foundation

/// Insert on the keyboard's draft: the draft goes into the field once, and is then removed.
///
/// - At the cursor: in place of the field's selection, or at its cursor, composed for the text
///   around it as a dictation is (E1).
/// - At the end: the field's cursor walks to the end of its text first (`KeyboardFieldEndCursor`).
/// - A draft read from the field by Edit Field replaces the text it was read from
///   (`KeyboardFieldTextReplacing`). When that is not safe, the field is untouched and the draft
///   goes in at the cursor with a notice; when the replacement began but did not finish, the
///   field holds part of it, so the draft stays, with a notice to check the field.
final class KeyboardDraftInserter {
    enum Place: Equatable {
        case cursor
        case end
    }

    enum Outcome: Equatable {
        /// The draft went in where asked.
        case inserted
        /// The draft replaced the text it was read from.
        case replaced
        /// Replacing the text the draft was read from was not safe, so it went in at the cursor.
        case insertedAtCursorInstead
        /// Replacing began but did not finish; the draft stays and nothing more goes in.
        case replaceFailed
        /// Nothing went in: the draft is blank, or another Insert is still under way.
        case nothing
    }

    private let draft: KeyboardDraftEditor
    private let textInput: KeyboardTextInputController
    private let endCursor: KeyboardFieldEndCursor
    private let replacer: any KeyboardFieldTextReplacing
    /// Whether an Insert waits on the field: for the cursor to reach the end, or for Replace.
    private(set) var isInserting = false

    init(
        draft: KeyboardDraftEditor,
        textInput: KeyboardTextInputController,
        endCursor: KeyboardFieldEndCursor,
        replacer: any KeyboardFieldTextReplacing
    ) {
        self.draft = draft
        self.textInput = textInput
        self.endCursor = endCursor
        self.replacer = replacer
    }

    /// Puts the draft in at `place`, removes it, and calls `completion` with how it went, at once
    /// or once the field caught up.
    func insert(at place: Place, completion: @escaping (Outcome) -> Void) {
        let contents = draft.draft
        guard !isInserting else {
            completion(.nothing)
            return
        }
        if let fieldEdit = contents.fieldEdit {
            isInserting = true
            replacer.replace(fieldEdit, with: contents.text, caretUTF16Offset: contents.caret) { [weak self] outcome in
                guard let self else { return }
                self.isInserting = false
                switch outcome {
                case .replaced, .unchanged:
                    self.draft.finishInsert()
                    completion(.replaced)
                case .unsafe:
                    _ = self.textInput.insertTranscriptionWithResult(contents.text)
                    self.draft.finishInsert(notice: .insertedAtCursorInstead)
                    completion(.insertedAtCursorInstead)
                case .failed:
                    self.draft.showNotice(.replaceFailed)
                    completion(.replaceFailed)
                }
            }
            return
        }
        guard !contents.isBlank else {
            completion(.nothing)
            return
        }
        guard place == .end else {
            insertAtCursor(contents.text, completion: completion)
            return
        }
        isInserting = true
        draft.dismissQuestion()
        endCursor.move { [weak self] _ in
            guard let self else { return }
            self.isInserting = false
            self.insertAtCursor(contents.text, completion: completion)
        }
    }

    /// Stops an Insert waiting on the field, as the keyboard goes away.
    func cancel() {
        endCursor.cancel()
        isInserting = false
    }

    private func insertAtCursor(_ text: String, completion: (Outcome) -> Void) {
        _ = textInput.insertTranscriptionWithResult(text)
        draft.finishInsert()
        completion(.inserted)
    }
}

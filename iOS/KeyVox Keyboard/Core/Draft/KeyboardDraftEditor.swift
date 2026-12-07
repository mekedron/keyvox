import Foundation
import KeyVoxPredictiveKeyboard

/// The keyboard's draft and its view's state: whether the draft shows over the keys and how tall,
/// the words of a dictation going into it, and the question its action row asks. Every change to
/// the text is saved at once (`KeyboardDraftStoring`), so the draft outlives the keyboard; it is
/// removed once it goes into the field or is discarded.
final class KeyboardDraftEditor {
    /// What the action row asks in place of its buttons.
    enum Question: Equatable {
        /// Whether to throw away a draft longer than `discardConfirmationLength`.
        case discard
        /// Where Insert puts the draft: at the field's cursor, or at the end of its text.
        case insertPlace
    }

    /// A draft shorter than this, in characters, is discarded without asking.
    static let discardConfirmationLength = 20
    /// How long a short notice shows.
    static let noticeDuration: TimeInterval = 2.5

    var onChange: (() -> Void)?

    private(set) var draft = KeyboardDraft()
    /// Whether the draft shows over the keys, which type into it.
    private(set) var isOpen = false
    /// Whether the draft takes the keyboard's full height (`KeyboardDraftGeometry`).
    private(set) var isExpanded = false
    /// The words of the dictation going into the draft so far, shown at the caret until its
    /// transcript replaces them.
    private(set) var liveWords: String?
    private(set) var question: Question?
    /// A short note in the suggestion bar after the draft went into the field.
    private(set) var notice: KeyboardDraftNotice?

    private let store: any KeyboardDraftStoring
    private let now: () -> Date
    private let scheduleAction: KeyboardActionScheduler
    private var noticeAction: KeyboardScheduledAction?

    init(
        store: any KeyboardDraftStoring,
        now: @escaping () -> Date = Date.init,
        scheduleAction: @escaping KeyboardActionScheduler = keyboardMainQueueScheduler
    ) {
        self.store = store
        self.now = now
        self.scheduleAction = scheduleAction
        draft = store.load()?.draft ?? KeyboardDraft()
    }

    /// Whether a draft is kept, open or not.
    var hasDraft: Bool { !draft.isBlank || draft.fieldEdit != nil }
    /// Whether Insert replaces the text the draft was read from rather than inserting it.
    var editsField: Bool { draft.fieldEdit != nil }

    /// The chip that reopens a kept draft, "Draft · 12 words", shown while it is closed.
    var chipTitle: String? {
        guard !isOpen, hasDraft else { return nil }
        let words = draft.wordCount
        return String(
            localized: "Draft · \(words) words",
            comment: "Keyboard suggestion bar chip that reopens the draft kept in the keyboard; the number is how many words it holds."
        )
    }

    // MARK: - Showing

    /// The keyboard appeared: the draft kept, possibly changed elsewhere meanwhile, is read again
    /// and stays closed until its chip or the microphone opens it.
    func keyboardAppeared() {
        draft = store.load()?.draft ?? KeyboardDraft()
        isOpen = false
        isExpanded = false
        liveWords = nil
        question = nil
        clearNotice()
        onChange?()
    }

    /// Opens the draft; a notice showing stays for its moment, on the draft now.
    func open(expanded: Bool = false) {
        isOpen = true
        isExpanded = expanded
        question = nil
        onChange?()
    }

    /// Reads the kept draft again and opens it, as for the toolbar's Edit Field.
    func reloadAndOpen(expanded: Bool) {
        draft = store.load()?.draft ?? KeyboardDraft()
        liveWords = nil
        open(expanded: expanded)
    }

    func toggleExpanded() {
        guard isOpen else { return }
        isExpanded.toggle()
        onChange?()
    }

    // MARK: - Typing

    func type(_ string: String) {
        edit { $0.insert(string) }
    }

    @discardableResult
    func deleteBackward() -> Bool {
        var changed = false
        edit { changed = $0.deleteBackward() }
        return changed
    }

    @discardableResult
    func deleteWordsBackward(_ count: Int) -> Bool {
        var changed = false
        edit { changed = $0.deleteWordsBackward(count) }
        return changed
    }

    func apply(_ textEdit: TextEdit) {
        edit { $0.apply(textEdit) }
    }

    func placeCaret(at offset: Int) {
        guard liveWords == nil else { return }
        edit { $0.placeCaret(at: offset) }
    }

    func selectWord(at offset: Int) {
        guard liveWords == nil else { return }
        edit { $0.selectWord(at: offset) }
    }

    // MARK: - Dictation

    /// The words of the dictation going into the draft so far, or nil once it ends.
    func showLiveWords(_ words: String?) {
        let words = words?.trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = words.flatMap { $0.isEmpty ? nil : $0 }
        guard shown != liveWords else { return }
        liveWords = shown
        onChange?()
    }

    /// Puts a transcript in at the caret, or in place of the selection, composed for the draft's
    /// text around it (E1), and opens the draft. Returns false for a transcript of only
    /// whitespace, which changes nothing.
    @discardableResult
    func insertDictation(
        _ transcript: String,
        compose: (_ text: String, _ before: String?, _ after: String?) -> KeyboardDictationComposition
    ) -> Bool {
        liveWords = nil
        var inserted = false
        edit { inserted = $0.insertDictation(transcript, compose: compose) }
        if inserted, !isOpen {
            open()
        } else {
            onChange?()
        }
        return inserted
    }

    // MARK: - The action row

    /// ✕ on the action row. A draft read from a field closes, leaving the field as it is; a
    /// longer draft asks first. Returns whether the draft went.
    @discardableResult
    func discardTapped() -> Bool {
        if !editsField, draft.text.count > Self.discardConfirmationLength {
            question = .discard
            onChange?()
            return false
        }
        discard()
        return true
    }

    /// Throws the draft away and shows the keys.
    func discard() {
        draft = KeyboardDraft()
        store.save(nil)
        close()
    }

    /// Asks where Insert puts the draft, from its ▾ or a long press.
    func askInsertPlace() {
        guard !editsField, !draft.isBlank else { return }
        question = .insertPlace
        onChange?()
    }

    func dismissQuestion() {
        guard question != nil else { return }
        question = nil
        onChange?()
    }

    /// The draft went into the field: it is removed and the keys show, with `notice` in the
    /// suggestion bar for a moment when there is one.
    func finishInsert(notice: KeyboardDraftNotice? = nil) {
        draft = KeyboardDraft()
        store.save(nil)
        close()
        guard let notice else { return }
        showNotice(notice)
    }

    /// Shows `notice` for a moment: on the draft while it shows, in the suggestion bar otherwise.
    func showNotice(_ notice: KeyboardDraftNotice) {
        noticeAction?.cancel()
        self.notice = notice
        noticeAction = scheduleAction(notice.duration) { [weak self] in
            self?.clearNotice()
            self?.onChange?()
        }
        onChange?()
    }

    // MARK: - Helpers

    private func close() {
        isOpen = false
        isExpanded = false
        liveWords = nil
        question = nil
        onChange?()
    }

    private func clearNotice() {
        noticeAction?.cancel()
        noticeAction = nil
        notice = nil
    }

    private func edit(_ change: (inout KeyboardDraft) -> Void) {
        let before = draft
        change(&draft)
        question = nil
        if draft.text != before.text || draft.caret != before.caret || draft.fieldEdit != before.fieldEdit {
            save()
        }
        onChange?()
    }

    private func save() {
        guard hasDraft else {
            store.save(nil)
            return
        }
        store.save(KeyboardDraftRecord(draft: draft, updatedAt: now()))
    }
}

/// A short note in the suggestion bar after the draft went into the field.
enum KeyboardDraftNotice: Equatable {
    /// Replacing the text the draft was read from was not safe, so the draft went in at the
    /// cursor instead.
    case insertedAtCursorInstead
    /// Replacing began but did not finish: the field holds part of it, and the draft stays.
    case replaceFailed
    /// The cursor moved, or the field or its text changed, while dictating from the panel, so the
    /// dictation went into the draft instead of the field.
    case dictationInterrupted

    /// How long the notice shows: long enough to read.
    var duration: TimeInterval {
        self == .insertedAtCursorInstead ? KeyboardDraftEditor.noticeDuration : 4
    }

    var title: String {
        switch self {
        case .insertedAtCursorInstead:
            String(
                localized: "The text changed, so the draft went in at the cursor",
                comment: "Short notice in the keyboard's suggestion bar after Replace found the field's text changed and inserted the draft at the cursor instead."
            )
        case .replaceFailed:
            String(
                localized: "Replace stopped partway. Check the text; your draft is kept.",
                comment: "Short notice on the keyboard's draft when replacing a text field's text began but did not finish: the field may hold part of the change, and the draft is kept."
            )
        case .dictationInterrupted:
            String(
                localized: "Cursor moved: your dictation is in the draft",
                comment: "Short notice on the keyboard's draft when the cursor moved or the text field changed during a dictation, which went into the draft instead of the text field."
            )
        }
    }
}

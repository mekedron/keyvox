import Foundation

/// Runs Edit Field: reads the field's text, or its selection, into the keyboard's draft and asks for
/// the draft editor; and, for the draft editor's Insert, puts the edited text back in its place when
/// that is safe (`KeyboardFieldTextReplacer`). One walk runs at a time, and while it does the host's
/// reports of text and selection changes go to it.
@MainActor
final class KeyboardFieldEditController {
    enum Activity: Equatable {
        case idle
        case reading
        case replacing
    }

    /// How a tap on Edit Field ended.
    enum EditOutcome: Equatable {
        /// The field's text, or its selection, is in a new draft, and the draft editor was asked for.
        case opened(KeyboardDraftRecord)
        /// The draft already held the user's text, which a new draft never replaces; the draft editor
        /// was asked for to show it.
        case keptDraft
        /// The field holds more than the reader takes.
        case tooLong
        /// The field could not be read whole.
        case unreadable(KeyboardFieldTextReader.Result.Problem?)
        /// The draft could not be saved, as without Full Access.
        case unavailable
        /// Another walk is running.
        case busy
    }

    private(set) var activity: Activity = .idle {
        didSet {
            guard activity != oldValue else { return }
            onChange?()
        }
    }

    /// A short message for the toolbar, or nil.
    private(set) var statusText: String? {
        didSet {
            guard statusText != oldValue else { return }
            onChange?()
        }
    }

    /// Called whenever `activity` or `statusText` changes.
    var onChange: (() -> Void)?
    /// Called when a walk ends, after the host's reports of changes went to it rather than to the
    /// keyboard.
    var onWalkFinished: (() -> Void)?

    var isBusy: Bool {
        activity != .idle
    }

    private let defaults: UserDefaults?
    private let timing: KeyboardFieldWalkTiming
    private let maximumUTF16Length: Int
    private let sleep: @MainActor (Duration) async -> Void
    private let clock: @MainActor () -> ContinuousClock.Instant
    private let date: () -> Date
    private let statusDuration: Duration
    private var walker: KeyboardFieldWalker?
    private var statusClearTask: Task<Void, Never>?

    init(
        defaults: UserDefaults? = UserDefaults(suiteName: KeyVoxIPCBridge.appGroupID),
        timing: KeyboardFieldWalkTiming = .host,
        maximumUTF16Length: Int = KeyboardFieldTextReader.maximumUTF16Length,
        sleep: @escaping @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) },
        now: @escaping @MainActor () -> ContinuousClock.Instant = { ContinuousClock.now },
        date: @escaping () -> Date = Date.init,
        statusDuration: Duration = .seconds(4)
    ) {
        self.defaults = defaults
        self.timing = timing
        self.maximumUTF16Length = maximumUTF16Length
        self.sleep = sleep
        clock = now
        self.date = date
        self.statusDuration = statusDuration
    }

    /// Hands the host's report of a text or selection change to the walk under way; false when none
    /// is, and the keyboard handles the change as usual.
    func hostDidUpdate() -> Bool {
        guard let walker else { return false }
        walker.hostDidUpdate()
        return true
    }

    /// Stops the walk under way at its next step.
    func cancel() {
        walker?.isCancelled = true
    }

    /// Edit Field: reads the field's text, or its selection, saves it as the keyboard's draft, and
    /// asks `presenter` for the draft editor. A draft that holds the user's text is never replaced.
    @discardableResult
    func editField(
        proxy: any KeyboardTextDocumentProxying,
        documentIdentifier: UUID?,
        presenter: (any KeyboardDraftPresenting)?
    ) async -> EditOutcome {
        guard isBusy == false else { return .busy }
        guard let defaults else {
            return .unavailable
        }
        if let draft = KeyboardDraftRecord.read(from: defaults), draft.holdsUserText {
            presenter?.presentDraftEditor(expanded: true)
            if draft.fieldEdit == nil {
                showStatus(Self.keptDraftMessage)
            }
            return .keptDraft
        }

        showStatus(Self.readingMessage, clearsAutomatically: false)
        let walker = makeWalker(proxy: proxy)
        activity = .reading
        let result = await KeyboardFieldTextReader(walker: walker, maximumUTF16Length: maximumUTF16Length).read()
        finishWalk()

        if result.hitCap {
            showStatus(Self.tooLongMessage)
            return .tooLong
        }
        guard result.isComplete else {
            if result.problem == .cancelled {
                showStatus(nil)
            } else {
                showStatus(Self.unreadableMessage)
            }
            return .unreadable(result.problem)
        }
        let draft = KeyboardDraftRecord(fieldRead: result, documentIdentifier: documentIdentifier, updatedAt: date())
        guard draft.write(to: defaults) else {
            showStatus(Self.unreadableMessage)
            return .unavailable
        }
        showStatus(nil)
        presenter?.presentDraftEditor(expanded: true)
        return .opened(draft)
    }

    /// The draft editor's Insert for a draft begun from a field: replaces the field's text, or its
    /// selection, with `text` when it is safe, and leaves the cursor at `caretUTF16Offset` in it.
    /// On `unsafe` nothing in the field changed, and the caller inserts at the cursor instead.
    func replaceFieldText(
        _ fieldEdit: KeyboardDraftRecord.FieldEdit,
        with text: String,
        caretUTF16Offset: Int?,
        proxy: any KeyboardTextDocumentProxying
    ) async -> KeyboardFieldTextReplacer.Outcome {
        guard isBusy == false else { return .unsafe(.incompleteRead) }
        let walker = makeWalker(proxy: proxy)
        activity = .replacing
        showStatus(Self.replacingMessage, clearsAutomatically: false)
        let outcome = await KeyboardFieldTextReplacer(walker: walker, maximumUTF16Length: maximumUTF16Length)
            .replace(fieldEdit, with: text, caretUTF16Offset: caretUTF16Offset)
        finishWalk()
        showStatus(nil)
        return outcome
    }

    private func makeWalker(proxy: any KeyboardTextDocumentProxying) -> KeyboardFieldWalker {
        let walker = KeyboardFieldWalker(proxy: proxy, timing: timing, sleep: sleep, now: clock)
        self.walker = walker
        return walker
    }

    private func finishWalk() {
        walker = nil
        activity = .idle
        onWalkFinished?()
    }

    private func showStatus(_ text: String?, clearsAutomatically: Bool = true) {
        statusClearTask?.cancel()
        statusClearTask = nil
        statusText = text
        guard text != nil, clearsAutomatically else { return }
        let duration = statusDuration
        statusClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: duration)
            guard Task.isCancelled == false else { return }
            self?.statusText = nil
        }
    }

    // MARK: Messages

    static var readingMessage: String {
        String(localized: "Reading text…", comment: "Shown in the keyboard's suggestion bar while Edit Field reads the text of the field being typed in. Tapping it stops reading.")
    }

    static var replacingMessage: String {
        String(localized: "Replacing text…", comment: "Shown in the keyboard's suggestion bar while the keyboard puts edited text back in place of the field's text.")
    }

    static var tooLongMessage: String {
        String(localized: "This field holds more than 50,000 characters. Select the part to edit.", comment: "Shown in the keyboard's suggestion bar when Edit Field cannot take the field's whole text because it is too long.")
    }

    static var unreadableMessage: String {
        String(localized: "Couldn’t read the whole field. Select the part to edit.", comment: "Shown in the keyboard's suggestion bar when Edit Field could not read the whole text of the field being typed in.")
    }

    static var keptDraftMessage: String {
        String(localized: "Insert or clear your draft first.", comment: "Shown in the keyboard's suggestion bar when Edit Field is tapped while the keyboard's draft still holds text, which Edit Field does not replace.")
    }

    /// For the draft editor: why Insert will put the edited text in at the cursor rather than replace
    /// the field's text.
    static var insertsOnlyNotice: String {
        String(localized: "This field has images or formatting: the edit will be inserted, not replaced.", comment: "Shown in the keyboard's draft editor when the field the text came from holds images, mentions, or other content the keyboard cannot see, so the edited text will be inserted at the cursor instead of replacing the field's text.")
    }
}

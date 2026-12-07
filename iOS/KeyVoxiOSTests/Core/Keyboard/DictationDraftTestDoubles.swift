import Foundation
@testable import KeyVox_iOS

// Test doubles for Full-Screen Dictation and the keyboard's draft: a text field that can show
// only part of its text and catch up late as hosts do, a dictation that starts and stops as the
// keyboard's does, a scheduler run by hand, and a draft store in memory.

final class DraftTestBox<Value> {
    var value: Value

    init(_ value: Value) {
        self.value = value
    }
}

/// A text field: the text, the cursor or the selection, and what the host shows and does.
final class DraftTestDocument: KeyboardTextDocumentProxying {
    private var characters: [Character]
    var caret: Int
    var selection: Range<Int>?
    /// How much of the text before and after the cursor the host shows; all of it when nil.
    var beforeLimit: Int?
    var afterLimit: Int?
    /// A host that moves the cursor only once `scheduler` runs, as some do a moment later.
    var movesLater: DraftTestScheduler?
    private(set) var moveCount = 0
    private(set) var insertedTexts: [String] = []

    init(text: String, caret: Int? = nil) {
        characters = Array(text)
        self.caret = caret ?? text.count
    }

    var text: String { String(characters) }

    func moveCaret(to offset: Int) {
        selection = nil
        caret = offset
    }

    func select(_ range: Range<Int>) {
        selection = range
        caret = range.lowerBound
    }

    var documentContextBeforeInput: String? {
        let before = String(characters[..<(selection?.lowerBound ?? caret)])
        guard let beforeLimit else { return before }
        return String(before.suffix(beforeLimit))
    }

    var documentContextAfterInput: String? {
        let after = String(characters[(selection?.upperBound ?? caret)...])
        guard let afterLimit else { return after }
        return String(after.prefix(afterLimit))
    }

    var hasText: Bool { !characters.isEmpty }

    var selectedText: String? {
        guard let selection else { return nil }
        return String(characters[selection])
    }

    func insertText(_ text: String) {
        insertedTexts.append(text)
        let inserted = Array(text)
        if let selection {
            characters.replaceSubrange(selection, with: inserted)
            caret = selection.lowerBound + inserted.count
            self.selection = nil
        } else {
            characters.insert(contentsOf: inserted, at: caret)
            caret += inserted.count
        }
    }

    func deleteBackward() {
        if let selection {
            characters.removeSubrange(selection)
            caret = selection.lowerBound
            self.selection = nil
            return
        }
        guard caret > 0 else { return }
        characters.remove(at: caret - 1)
        caret -= 1
    }

    /// Moves by characters; the tests' texts are all one UTF-16 unit per character.
    func adjustTextPosition(byCharacterOffset offset: Int) {
        moveCount += 1
        let move = { [self] in
            caret = min(max(0, (selection?.upperBound ?? caret) + offset), characters.count)
            selection = nil
        }
        if let movesLater {
            _ = movesLater.schedule(after: 0.01, action: move)
        } else {
            move()
        }
    }
}

/// A dictation that starts, stops, and is cancelled as `KeyboardDictationController` does.
final class DraftTestDictation: KeyboardDictationRunning {
    enum StartBehavior {
        /// The containing app records at once.
        case records
        /// The microphone opens KeyVox, which has yet to record.
        case opensApp
        /// The recording cannot start.
        case fails
    }

    var onStateChange: ((KeyboardState, KeyboardState) -> Void)?
    var onTranscript: ((String) -> Void)?
    var startBehavior = StartBehavior.records
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var cancelCount = 0

    var state: KeyboardState = .idle {
        didSet {
            onStateChange?(oldValue, state)
        }
    }

    func syncStateFromSharedState() {}

    func handleMicTap() {
        switch state {
        case .idle:
            startCount += 1
            switch startBehavior {
            case .records:
                state = .waitingForApp
                state = .recording
            case .opensApp:
                state = .waitingForApp
            case .fails:
                state = .dictationStartFailed
            }
        case .recording:
            stopCount += 1
            state = .transcribing
        default:
            break
        }
    }

    func handleCancelTap() {
        cancelCount += 1
        state = .idle
    }

    /// The transcript arrives, before the dictation goes idle; one arriving after it went idle is
    /// dropped.
    func deliver(_ transcript: String) {
        guard state != .idle else { return }
        onTranscript?(transcript)
        state = .idle
    }

    /// The recording ended with no speech: idle without a transcript.
    func endWithoutSpeech() {
        state = .idle
    }
}

/// Runs scheduled actions only when the test says.
final class DraftTestScheduler {
    private var actions: [(isCancelled: DraftTestBox<Bool>, action: () -> Void)] = []

    var pendingCount: Int { actions.filter { !$0.isCancelled.value }.count }

    func schedule(after delay: TimeInterval, action: @escaping () -> Void) -> KeyboardScheduledAction {
        let isCancelled = DraftTestBox(false)
        actions.append((isCancelled, action))
        return KeyboardScheduledAction(cancel: { isCancelled.value = true })
    }

    func runAll() {
        let pending = actions
        actions = []
        for entry in pending where !entry.isCancelled.value {
            entry.action()
        }
    }

    /// Runs actions, and the actions they schedule, until none are left; returns the rounds run.
    @discardableResult
    func runUntilIdle(maximumRounds: Int = 1_000) -> Int {
        var rounds = 0
        while !actions.isEmpty, rounds < maximumRounds {
            runAll()
            rounds += 1
        }
        return rounds
    }
}

final class DraftTestStore: KeyboardDraftStoring {
    var record: KeyboardDraftRecord?
    private(set) var saveCount = 0

    init(record: KeyboardDraftRecord? = nil) {
        self.record = record
    }

    func load() -> KeyboardDraftRecord? {
        record
    }

    func save(_ record: KeyboardDraftRecord?) {
        saveCount += 1
        self.record = record
    }
}

/// A replacer that answers as told, for the keyboard's side of Edit Field's Replace.
final class DraftTestReplacer: KeyboardFieldTextReplacing {
    var result = KeyboardFieldTextReplacement.replaced
    private(set) var replacements: [(KeyboardDraftFieldEdit, String)] = []

    func replace(
        _ fieldEdit: KeyboardDraftFieldEdit,
        with text: String,
        completion: @escaping (KeyboardFieldTextReplacement) -> Void
    ) {
        replacements.append((fieldEdit, text))
        completion(result)
    }
}

/// A containing app that records, transcribes, and cancels as soon as the keyboard asks.
final class DraftTestIPC: KeyboardDictationIPCManaging {
    var onRecordingStarted: (() -> Void)?
    var onRecordingStartFailed: (() -> Void)?
    var onTranscribingStarted: (() -> Void)?
    var onTranscriptionReady: ((String) -> Void)?
    var onNoSpeech: (() -> Void)?

    var isSessionWarmValue = true
    private var sharedState = KeyboardState.idle
    private(set) var sendStartCommandCallCount = 0
    private(set) var sendStopCommandCallCount = 0

    func registerObservers() {}
    func unregisterObservers() {}

    func sendStartCommand() {
        sendStartCommandCallCount += 1
        sharedState = .recording
    }

    func sendStopCommand() {
        sendStopCommandCallCount += 1
        sharedState = .transcribing
    }

    func sendCancelCommand() {
        sharedState = .idle
    }

    func deliverTranscript(_ text: String) {
        sharedState = .idle
        onTranscriptionReady?(text)
    }

    func clearRecordingStartFailure() {}
    func currentRecordingState() -> KeyboardState { sharedState }
    func reconciledRecordingStateIfNeeded() -> KeyboardState { sharedState }
    func currentTranscription() -> String? { nil }
    func isSessionWarm() -> Bool { isSessionWarmValue }
    func hasBluetoothAudioRoute() -> Bool { false }
    func hadRecentTTSPlayback() -> Bool { false }
}

/// Full-Screen Dictation and the draft wired as the keyboard's view controller wires them, against
/// a fake field and a fake dictation: transcripts go where `transcriptArrived` says, and released
/// keys act where the text went.
@MainActor
final class DictationDraftHarness {
    let document: DraftTestDocument
    let dictation = DraftTestDictation()
    let store: DraftTestStore
    let scheduler = DraftTestScheduler()
    let clock = DraftTestBox<TimeInterval>(1_000)
    let replacer = DraftTestReplacer()
    let textInput: KeyboardTextInputController
    let draft: KeyboardDraftEditor
    let flow: KeyboardFullScreenDictation
    let inserter: KeyboardDraftInserter
    let endCursor: KeyboardFieldEndCursor
    /// The keys released after each dictation, with where they acted.
    private(set) var releasedKeys: [([KeyboardKeyKind], KeyboardFullScreenDictation.Destination)] = []
    private(set) var insertOutcomes: [KeyboardDraftInserter.Outcome] = []

    init(text: String = "", caret: Int? = nil, isEnabled: Bool = true, stored: KeyboardDraftRecord? = nil) {
        let document = DraftTestDocument(text: text, caret: caret)
        self.document = document
        store = DraftTestStore(record: stored)
        textInput = KeyboardTextInputController(documentProxy: document, emitKeypress: {})
        let scheduler = scheduler
        draft = KeyboardDraftEditor(
            store: store,
            now: { Date(timeIntervalSince1970: 1_800_000_000) },
            scheduleAction: scheduler.schedule
        )
        let clock = clock
        flow = KeyboardFullScreenDictation(dictation: dictation, draft: draft, now: { clock.value })
        endCursor = KeyboardFieldEndCursor(document: document, scheduleAction: scheduler.schedule)
        inserter = KeyboardDraftInserter(draft: draft, textInput: textInput, endCursor: endCursor, replacer: replacer)
        flow.configure(.init(isEnabled: isEnabled))
        let flow = flow
        dictation.onStateChange = { oldState, newState in
            flow.dictationStateChanged(from: oldState, to: newState)
        }
        dictation.onTranscript = { [weak self] text in
            self?.transcriptArrived(text)
        }
        flow.onKeysReleased = { [weak self] keys, destination in
            self?.release(keys, into: destination)
        }
        draft.keyboardAppeared()
        flow.keyboardAppeared()
    }

    func advance() {
        clock.value += 1
    }

    @discardableResult
    func tapMic() -> KeyboardFullScreenDictation.MicTap {
        advance()
        return flow.microphoneTapped()
    }

    @discardableResult
    func tapStop() -> KeyboardFullScreenDictation.MicTap {
        advance()
        return flow.stopTapped()
    }

    @discardableResult
    func tapInsert() -> KeyboardFullScreenDictation.MicTap {
        advance()
        return flow.insertTapped()
    }

    /// A key on the panel, or on the keys while the draft shows: acts now unless a dictation takes
    /// it.
    func tapKey(_ key: KeyboardKeyKind) {
        guard !flow.keyTapped(key) else { return }
        if draft.isOpen {
            typeIntoDraft(key)
        } else {
            var page = KeyboardSymbolPage.letters
            _ = textInput.handleKeyActivation(key, emitsKeypress: false, symbolPage: &page)
        }
    }

    func speak(_ words: String) {
        flow.liveWordsRead(words)
    }

    /// Records with the panel's microphone, then ■ and the transcript: the text goes to the draft.
    func dictateIntoDraft(_ transcript: String) {
        tapMic()
        tapStop()
        dictation.deliver(transcript)
    }

    func insert(at place: KeyboardDraftInserter.Place = .cursor) {
        inserter.insert(at: place) { [weak self] outcome in
            self?.insertOutcomes.append(outcome)
        }
    }

    func recreateKeyboard() {
        draft.keyboardAppeared()
        flow.keyboardAppeared()
    }

    private func transcriptArrived(_ text: String) {
        switch flow.transcriptArrived() {
        case .draft:
            draft.insertDictation(text) { [textInput] text, before, after in
                textInput.composedDictationText(text, before: before, after: after)
            }
        case .field:
            _ = textInput.insertTranscriptionWithResult(text)
        }
    }

    private func release(_ keys: [KeyboardKeyKind], into destination: KeyboardFullScreenDictation.Destination) {
        releasedKeys.append((keys, destination))
        for key in keys {
            if destination == .draft {
                typeIntoDraft(key)
            } else {
                var page = KeyboardSymbolPage.letters
                _ = textInput.handleKeyActivation(key, emitsKeypress: false, symbolPage: &page)
            }
        }
    }

    private func typeIntoDraft(_ key: KeyboardKeyKind) {
        switch key {
        case let .character(value):
            draft.type(value)
        case .space:
            draft.type(" ")
        case .returnKey:
            draft.type("\n")
        case .delete:
            draft.deleteBackward()
        default:
            break
        }
    }
}

/// The App Group as a keyboard finds it with no dictation under way: tests of the containing
/// app's side leave its recording state behind, and a keyboard that finds one running shows it.
enum KeyboardTestAppGroup {
    static func resetDictation() {
        KeyVoxIPCBridge.clearTransientOperationState()
    }
}

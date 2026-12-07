import Foundation

/// The dictation the keyboard runs, as Full-Screen Dictation drives it.
protocol KeyboardDictationRunning: AnyObject {
    var state: KeyboardState { get }
    func syncStateFromSharedState()
    func handleMicTap()
    func handleCancelTap()
}

extension KeyboardDictationController: KeyboardDictationRunning {}

/// Full-Screen Dictation, by the rules in ENGINEERING.md's Full-Screen Dictation section, while the
/// user has it on; with it off the microphone dictates at the cursor as it always did, except into
/// a draft kept from before, while it shows. It decides where each dictation shows and where its
/// text goes, and nothing about the field's text: the keyboard puts the text where
/// `transcriptArrived` says.
///
/// - The toolbar's microphone records under an opaque panel over the keys. Its stop button sends
///   the text to the keyboard's draft (`KeyboardDraftEditor`); its ✓ stops and inserts the text
///   into the field at the cursor; cancel drops it.
/// - With the draft open, the microphone records into the draft at its caret, with the words so
///   far in the draft, and the panel stays away.
/// - A key tapped while recording stops the recording as ✓ does, or as the draft's stop does while
///   recording into the draft, and acts once the text is in; keys tapped while the recording is
///   transcribed wait and act in order; keys act even when no text comes (`onKeysReleased`).
/// - Taps while the recording is transcribed, and taps right after another, do nothing
///   (`KeyboardMicTapGate`).
/// - A dictation started outside the keyboard, or running as the keyboard comes back, shows the
///   same way, its stop sending the text to the draft.
final class KeyboardFullScreenDictation {
    struct Settings: Equatable {
        var isEnabled = true
    }

    /// Where a dictation's text goes.
    enum Destination: Equatable {
        /// Into the field, at the cursor or in place of the selection.
        case field
        /// Into the keyboard's draft, at its caret.
        case draft
    }

    enum MicTap: Equatable {
        /// The tap did nothing: the recording is being transcribed, the tap came right after
        /// another, or the dictation is still starting.
        case ignored
        case started
        case stopped
        /// Full-Screen Dictation is off; the dictation handled the tap as it always does.
        case forwarded
    }

    /// The toolbar microphone's press: undecided until it lifts or is held past
    /// `holdThreshold`; held, it records only while the finger stays down (push to talk).
    enum Press: Equatable {
        case none
        case undecided
        case holding
    }

    /// How long the microphone must be held for push to talk; a shorter press is a tap.
    static let holdThreshold: TimeInterval = 0.35
    /// How long after the keyboard's own edit of the field a change the host reports counts as
    /// that edit, rather than the user's: hosts report it late.
    static let ownEditGrace: TimeInterval = 1

    /// Reads the field: the text around the cursor, the selection, and the document; nil while
    /// the field cannot be read yet.
    var readField: (() -> KeyboardFieldSnapshot?)?

    var onChange: (() -> Void)?
    /// The keys tapped while dictating, to act in order where the text went, once it is in or the
    /// dictation ended without any.
    var onKeysReleased: (([KeyboardKeyKind], Destination) -> Void)?

    let draft: KeyboardDraftEditor
    private(set) var settings = Settings()
    /// Whether a dictation runs that this keyboard shows, from its start until it ends.
    private(set) var isRunning = false
    /// Whether the running dictation goes into the open draft, which shows it, rather than under
    /// the panel.
    private(set) var dictatesIntoDraft = false
    /// Where the running dictation's text goes, once a stop chose.
    private(set) var chosenDestination: Destination?
    /// The toolbar microphone's press, while one started the running dictation.
    private(set) var press = Press.none
    /// Whether the cursor moved, or the field or its text changed, under the running dictation
    /// from the panel, whose text then goes into the draft.
    private(set) var wasInterrupted = false
    /// The field as the running dictation began on it, or as the keyboard's own last edit left it.
    private var fieldSnapshot: KeyboardFieldSnapshot?
    private var lastFieldEditAt = -TimeInterval.infinity

    private let dictation: any KeyboardDictationRunning
    private let now: () -> TimeInterval
    private let scheduleAction: KeyboardActionScheduler
    private var holdTimer: KeyboardScheduledAction?
    private var tapGate = KeyboardMicTapGate()
    private var pendingKeys: [KeyboardKeyKind] = []
    /// Whether a key or a stop button already asked the recording to stop.
    private var isStopping = false

    init(
        dictation: any KeyboardDictationRunning,
        draft: KeyboardDraftEditor,
        now: @escaping () -> TimeInterval,
        scheduleAction: @escaping KeyboardActionScheduler = keyboardMainQueueScheduler
    ) {
        self.dictation = dictation
        self.draft = draft
        self.now = now
        self.scheduleAction = scheduleAction
    }

    func configure(_ settings: Settings) {
        guard settings != self.settings else { return }
        self.settings = settings
        if !runsDictations {
            reset()
        }
    }

    /// Whether the keyboard runs its dictations here: with Full-Screen Dictation on, and into the
    /// open draft.
    var runsDictations: Bool {
        settings.isEnabled || draft.isOpen || dictatesIntoDraft
    }

    /// Whether the panel covers the keys: while a dictation of the toolbar's microphone runs.
    var showsPanel: Bool {
        settings.isEnabled && isRunning && !dictatesIntoDraft && press == .none
    }

    /// Whether the microphone is held for push to talk: the keys stay, with the words in the
    /// suggestion bar.
    var isHolding: Bool {
        isRunning && press == .holding
    }

    /// Where the running dictation's text goes: where a stop chose, the draft for one recording
    /// into it, and the field's cursor for one stopped some other way, as the panel's stop sends
    /// it.
    var destination: Destination {
        chosenDestination ?? .field
    }

    // MARK: - Taps

    /// The toolbar's microphone, or the draft's: starts a dictation, under the panel or into the
    /// open draft, or stops the one recording, sending its text where the panel's stop or the
    /// draft's sends it.
    @discardableResult
    func microphoneTapped() -> MicTap {
        dictation.syncStateFromSharedState()
        guard runsDictations else {
            dictation.handleMicTap()
            return .forwarded
        }
        let state = dictation.state
        guard tapGate.allowsTap(in: state, at: now()) else { return .ignored }
        switch state {
        case .idle:
            begin()
            dictation.handleMicTap()
            return .started
        case .recording:
            return stopRecording(to: dictatesIntoDraft ? .draft : .field) ? .stopped : .ignored
        case .waitingForApp, .startingDictation, .dictationStartFailed, .transcribing,
             .preparingPlayback, .speaking, .pausedSpeaking:
            return .ignored
        }
    }

    /// The toolbar's microphone went down: with Full-Screen Dictation on and no dictation
    /// running, the recording starts at once, and the press decides what it is once it lifts or
    /// is held past `holdThreshold`. Returns false when the press starts nothing, for its lift to
    /// act as a tap.
    @discardableResult
    func microphonePressed() -> Bool {
        dictation.syncStateFromSharedState()
        guard settings.isEnabled, !draft.isOpen, !isRunning, dictation.state == .idle,
              tapGate.allowsTap(in: .idle, at: now()) else { return false }
        begin()
        press = .undecided
        holdTimer = scheduleAction(Self.holdThreshold) { [weak self] in
            self?.holdThresholdReached()
        }
        dictation.handleMicTap()
        onChange?()
        return true
    }

    /// The toolbar's microphone lifted, over it or after sliding off. A tap shows the panel; a
    /// held press stops the recording, its text going in at the field's cursor, or cancels it
    /// when the finger slid off. Returns false when no press of the microphone started the
    /// dictation, for the lift to act as a tap.
    @discardableResult
    func microphoneReleased(inside: Bool) -> Bool {
        holdTimer?.cancel()
        holdTimer = nil
        switch press {
        case .none:
            return false
        case .undecided:
            press = .none
        case .holding:
            press = .none
            if inside, dictation.state == .recording {
                stopRecording(to: .field)
            } else if dictation.state.isDictating {
                dictation.handleCancelTap()
            }
        }
        onChange?()
        return true
    }

    /// The panel's big stop button: the text goes into the field at the cursor.
    @discardableResult
    func stopTapped() -> MicTap {
        guard settings.isEnabled, tapGate.allowsTap(in: dictation.state, at: now()) else { return .ignored }
        return stopRecording(to: .field) ? .stopped : .ignored
    }

    /// The panel's → Draft: the text goes into the draft, to fix before inserting it.
    @discardableResult
    func draftTapped() -> MicTap {
        guard settings.isEnabled, tapGate.allowsTap(in: dictation.state, at: now()) else { return .ignored }
        return stopRecording(to: .draft) ? .stopped : .ignored
    }

    /// Cancel, on the panel, the draft, or the toolbar: the dictation ends without text.
    func cancelTapped() {
        dictation.handleCancelTap()
    }

    /// Space, return, or delete tapped while dictating: on the panel's row, or on the keys while
    /// recording into the draft. While recording the tap stops the recording, whose text goes
    /// into the field from the panel (as ✓ sends it) or into the draft; while it is transcribed
    /// the key waits; before it records the dictation is cancelled. Each key acts, in the order
    /// tapped, once the text is in or the dictation ended without any. Returns false when no
    /// dictation of the keyboard runs, for the key to act now.
    func keyTapped(_ key: KeyboardKeyKind) -> Bool {
        guard runsDictations, isRunning else { return false }
        switch dictation.state {
        case .recording:
            pendingKeys.append(key)
            stopRecording(to: dictatesIntoDraft ? .draft : .field)
            return true
        case .transcribing:
            pendingKeys.append(key)
            return true
        case .waitingForApp, .startingDictation:
            pendingKeys.append(key)
            if chosenDestination == nil {
                chosenDestination = dictatesIntoDraft ? .draft : .field
            }
            dictation.handleCancelTap()
            return true
        case .idle, .dictationStartFailed, .preparingPlayback, .speaking, .pausedSpeaking:
            return false
        }
    }

    // MARK: - The dictation

    /// The dictation's state changed: a dictation started outside the keyboard shows as one of its
    /// own, and one that ended lets its keys act.
    func dictationStateChanged(from oldState: KeyboardState, to newState: KeyboardState) {
        guard runsDictations else { return }
        if newState.isDictating, !isRunning {
            begin()
        }
        let wasRunning = oldState.isDictating || oldState == .dictationStartFailed
        if isRunning, wasRunning, !newState.isDictating, newState != .dictationStartFailed {
            ended()
        } else {
            onChange?()
        }
    }

    /// A transcript arrived: where it goes. With Full-Screen Dictation off, or for a dictation the
    /// keyboard does not show, into the field. One that was interrupted goes into the draft, which
    /// says why.
    func transcriptArrived() -> Destination {
        guard runsDictations, isRunning else { return .field }
        if wasInterrupted {
            draft.showNotice(.dictationInterrupted)
        }
        return destination
    }

    /// The host reported a change of the field's text or selection. A dictation from the panel
    /// whose field changed since it began, by the cursor moving, a selection, another field, or the
    /// text changing, is interrupted: the recording stops, and the text goes into the draft, never
    /// into the field, where it could land in the wrong place. Changes right after the keyboard's
    /// own edits are its own. Returns whether it interrupted the dictation.
    @discardableResult
    func fieldChanged() -> Bool {
        guard isRunning, settings.isEnabled, !dictatesIntoDraft, !wasInterrupted else { return false }
        let current = readField?()
        guard press == .none, dictation.state.isDictating, chosenDestination != .draft,
              now() - lastFieldEditAt >= Self.ownEditGrace,
              let snapshot = fieldSnapshot else {
            fieldSnapshot = current ?? fieldSnapshot
            return false
        }
        guard let current, current != snapshot else { return false }
        interrupt()
        return true
    }

    /// The keyboard itself changed the field, which the host may report a moment later.
    func noteFieldEdited() {
        lastFieldEditAt = now()
        if isRunning, let current = readField?() {
            fieldSnapshot = current
        }
    }

    /// The words recorded so far, shown in the draft while recording into it.
    func liveWordsRead(_ words: String?) {
        guard isRunning, dictatesIntoDraft else { return }
        draft.showLiveWords(words)
    }

    /// The keyboard appeared, or its host came back to the front: a dictation still running shows
    /// again, under the panel, and keys tapped before are dropped.
    func keyboardAppeared() {
        reset()
        dictationStateRead()
    }

    /// The dictation's state was read again; one running shows.
    func dictationStateRead() {
        guard runsDictations, !isRunning, dictation.state.isDictating else { return }
        begin()
        onChange?()
    }

    // MARK: - Helpers

    private func begin() {
        wasInterrupted = false
        fieldSnapshot = readField?()
        isRunning = true
        dictatesIntoDraft = draft.isOpen
        chosenDestination = dictatesIntoDraft ? .draft : nil
        pendingKeys = []
        isStopping = false
    }

    /// Stops the recording once, its text going to `destination`. Returns false when it is not
    /// recording or already stopping.
    @discardableResult
    private func stopRecording(to destination: Destination) -> Bool {
        guard isRunning, dictation.state == .recording, !isStopping else { return false }
        isStopping = true
        chosenDestination = dictatesIntoDraft ? .draft : destination
        dictation.handleMicTap()
        return true
    }

    private func ended() {
        let keys = pendingKeys
        let keyDestination = destination
        reset()
        if !keys.isEmpty {
            onKeysReleased?(keys, keyDestination)
        }
        onChange?()
    }

    private func interrupt() {
        wasInterrupted = true
        chosenDestination = .draft
        if dictation.state == .recording, !isStopping {
            isStopping = true
            dictation.handleMicTap()
        }
        onChange?()
    }

    private func holdThresholdReached() {
        holdTimer = nil
        guard press == .undecided, isRunning else { return }
        press = .holding
        onChange?()
    }

    private func reset() {
        holdTimer?.cancel()
        holdTimer = nil
        press = .none
        wasInterrupted = false
        fieldSnapshot = nil
        isRunning = false
        dictatesIntoDraft = false
        chosenDestination = nil
        pendingKeys = []
        isStopping = false
        draft.showLiveWords(nil)
    }
}

/// The field as the keyboard reads it: the text around the cursor, the selection, and the host's
/// identifier for its document.
struct KeyboardFieldSnapshot: Equatable {
    var before: String
    var after: String
    var selected: String
    var documentIdentifier: UUID?
}

/// Ignores microphone taps while the recording is transcribed, and a tap right after another, so
/// a double tap does not stop the dictation it just started.
struct KeyboardMicTapGate {
    static let debounceInterval: TimeInterval = 0.6

    private var lastTapAt: TimeInterval?

    mutating func allowsTap(in state: KeyboardState, at now: TimeInterval) -> Bool {
        guard state != .transcribing else { return false }
        if let lastTapAt, now - lastTapAt < Self.debounceInterval {
            return false
        }
        lastTapAt = now
        return true
    }
}

extension KeyboardState {
    /// Whether a dictation is starting, recording, or being transcribed.
    var isDictating: Bool {
        switch self {
        case .waitingForApp, .startingDictation, .recording, .transcribing:
            return true
        case .idle, .dictationStartFailed, .preparingPlayback, .speaking, .pausedSpeaking:
            return false
        }
    }
}

import Foundation

/// The dictation the keyboard runs, as a dictation session drives it.
protocol KeyboardDictationRunning: AnyObject {
    var state: KeyboardState { get }
    func syncStateFromSharedState()
    func handleMicTap()
    func handleCancelTap()
}

extension KeyboardDictationController: KeyboardDictationRunning {}

/// Runs each dictation as a session at the cursor or the selection, by the rules in
/// ENGINEERING.md's Dictation Sessions section, whenever Full-Screen Dictation or Type While
/// Speaking is on; with both off the microphone dictates as it always did. It owns what happens
/// to the text and nothing on screen: Full-Screen Dictation's panel (`KeyboardFullScreenDictation`)
/// follows its `Event`s, and with the panel off a session runs from the toolbar's microphone just
/// the same.
///
/// - E2: a selection at the tap is dictated over, and put back when nothing replaces it.
/// - E3: with Type While Speaking, a change under its words stops the dictation, which is
///   cancelled, keeps the words typed, and never inserts its transcript. Its own edits are told
///   apart by the field still matching what it typed.
/// - E4: a session kept from before the keyboard went away is picked up once the field is read
///   (`fieldArrived`), or when the host comes back to the front.
/// - E5: the transcript replaces the words typed, rewriting only the end that differs.
/// - E6: taps while the recording is transcribed, and taps right after another, do nothing.
/// - E8: a dictation started outside the keyboard runs as a session, without typing its words.
/// - E11: a key on the panel's row ends the dictation, as typing ends the system's dictation, and
///   acts once the text is in (`keyTapped`).
final class KeyboardDictationSessionCoordinator {
    struct Settings: Equatable {
        /// Whether dictations run as sessions: while Full-Screen Dictation or Type While Speaking
        /// is on.
        var runsSessions = false
        var typesWhileSpeaking = false
    }

    enum MicTap: Equatable {
        /// The tap did nothing (E6, or the dictation is still starting or showing a failure).
        case ignored
        case started
        case stopped
        /// Sessions are off; the dictation handled the tap as it always does.
        case forwarded
    }

    /// What happened to the session, for what shows on screen.
    enum Event: Equatable {
        /// A session began at a microphone tap, or for a dictation started outside the keyboard.
        case began
        /// A session kept from before the keyboard went away runs on (E4).
        case resumed
        /// The dictation ended, with its text in or without any.
        case ended
        /// The text moved under Type While Speaking's words, which stopped the dictation (E3).
        case stoppedBecauseTextMoved
        /// Something else changed that may change what shows.
        case updated
    }

    /// How long after its own edit a change of the text is taken for the host catching up with
    /// that edit, not for the user; the check before the next words and the transcript still
    /// runs.
    static let ownEditSettleInterval: TimeInterval = 0.3

    var onEvent: ((Event) -> Void)?
    /// The text changed by the session's own edits.
    var onTextChanged: (() -> Void)?
    /// The keys tapped while dictating, to type in order now that the dictation's text is in or
    /// it ended without any (E11).
    var onKeysReleased: (([KeyboardKeyKind]) -> Void)?

    let session: KeyboardDictationSessionController
    private(set) var settings = Settings()
    /// Whether the keyboard has yet to read the field, as before it first appears and after each
    /// appearance until the system hands the field over, before which the text is not touched and
    /// a kept session is not picked up.
    private(set) var awaitsField = true

    private let dictation: any KeyboardDictationRunning
    private let now: () -> TimeInterval
    private let documentIdentifier: () -> UUID?
    private var tapGate = KeyboardMicTapGate()
    /// The keys tapped while dictating, waiting for the dictation to end (E11).
    private var pendingKeys: [KeyboardKeyKind] = []
    /// Whether a key asked the recording to stop, which it does once.
    private var keyStoppedRecording = false
    /// Whether the dictation was stopped for its text moving (E3): its transcript never goes in,
    /// and its end shows nothing more, until the next dictation starts.
    private var isStoppedForTextMove = false
    /// Whether the host left the front; the text is not touched until it is back.
    private var isHostInactive = false
    /// Whether a kept session is to be picked up once the field can be read again.
    private var needsResume = false
    private var lastOwnEditAt = -TimeInterval.infinity
    private var lastLiveWords = ""

    init(
        dictation: any KeyboardDictationRunning,
        session: KeyboardDictationSessionController,
        now: @escaping () -> TimeInterval,
        documentIdentifier: @escaping () -> UUID?
    ) {
        self.dictation = dictation
        self.session = session
        self.now = now
        self.documentIdentifier = documentIdentifier
    }

    var isDictating: Bool {
        dictation.state.isDictating
    }

    /// Whether the session types its words into the field while they are spoken.
    var typesWhileSpeaking: Bool {
        session.typesWhileSpeaking
    }

    func configure(_ settings: Settings) {
        self.settings = settings
    }

    // MARK: - Taps

    /// The toolbar's or the panel's microphone. Starts a session at the cursor or the selection,
    /// stops the recording, or does nothing.
    func micTapped() -> MicTap {
        dictation.syncStateFromSharedState()
        guard settings.runsSessions else {
            dictation.handleMicTap()
            return .forwarded
        }
        resumeIfNeeded()
        let state = dictation.state
        guard tapGate.allowsTap(in: state, at: now()) else { return .ignored }
        switch state {
        case .idle:
            begin(isExternal: false)
            dictation.handleMicTap()
            return .started
        case .recording:
            // A key on the panel already stopped it.
            guard !keyStoppedRecording else { return .ignored }
            dictation.handleMicTap()
            return .stopped
        case .waitingForApp, .startingDictation, .dictationStartFailed, .transcribing,
             .preparingPlayback, .speaking, .pausedSpeaking:
            return .ignored
        }
    }

    /// The panel's or the toolbar's cancel: the dictation ends without a transcript, which puts
    /// the field back as it was.
    func cancelTapped() {
        dictation.handleCancelTap()
    }

    /// Space, return, or delete on the panel (E11). While recording the tap stops the recording,
    /// which goes in as usual; while it is transcribed the key waits; before it records the
    /// dictation is cancelled. Each key acts, in the order tapped, once the text is in or the
    /// dictation ended without any. Returns false when no dictation runs, for the key to act now.
    func keyTapped(_ key: KeyboardKeyKind) -> Bool {
        guard settings.runsSessions, !awaitsField, !isHostInactive else { return false }
        switch dictation.state {
        case .recording:
            pendingKeys.append(key)
            if !keyStoppedRecording {
                keyStoppedRecording = true
                dictation.handleMicTap()
            }
            return true
        case .transcribing:
            pendingKeys.append(key)
            return true
        case .waitingForApp, .startingDictation:
            pendingKeys.append(key)
            dictation.handleCancelTap()
            return true
        case .idle, .dictationStartFailed, .preparingPlayback, .speaking, .pausedSpeaking:
            return false
        }
    }

    // MARK: - The dictation

    func dictationStateChanged(from oldState: KeyboardState, to newState: KeyboardState) {
        guard settings.runsSessions else { return }
        if newState.isDictating {
            if !oldState.isDictating {
                isStoppedForTextMove = false
            }
            if !session.isActive, !awaitsField, !isHostInactive {
                // E8: a dictation started outside the keyboard.
                begin(isExternal: true)
            }
            return
        }
        guard oldState.isDictating || oldState == .dictationStartFailed,
              newState != .dictationStartFailed else { return }
        dictationEnded()
    }

    /// The words recorded so far, read while recording; with Type While Speaking they are typed
    /// into the field.
    func liveWordsRead(_ words: String) {
        guard settings.runsSessions, !awaitsField, !isHostInactive else { return }
        resumeIfNeeded()
        guard dictation.state == .recording, session.typesWhileSpeaking else { return }
        let trimmedWords = words.trimmingCharacters(in: .whitespacesAndNewlines)
        // A pass with no words keeps the words typed before.
        guard !trimmedWords.isEmpty, trimmedWords != lastLiveWords else { return }
        let placement = session.receiveLiveWords(trimmedWords, documentIdentifier: documentIdentifier())
        lastOwnEditAt = now()
        guard placement == .inPlace else {
            stopBecauseTextMoved()
            return
        }
        lastLiveWords = trimmedWords
        onTextChanged?()
    }

    /// The text, the selection, or the field changed (E3).
    func fieldChanged() {
        guard settings.runsSessions, !awaitsField, !isHostInactive else { return }
        resumeIfNeeded()
        guard session.typesWhileSpeaking, dictation.state.isDictating,
              now() - lastOwnEditAt >= Self.ownEditSettleInterval else { return }
        if session.placement(documentIdentifier: documentIdentifier()) == .moved {
            stopBecauseTextMoved()
        }
    }

    /// The dictation's transcript: it goes in as the session says, or at the cursor without one.
    func transcriptReady(_ transcript: String) -> KeyboardDictationSessionController.Ending {
        if isStoppedForTextMove {
            return .stoppedWithoutInserting
        }
        resumeIfNeeded()
        let ending = session.finish(with: transcript, documentIdentifier: documentIdentifier())
        lastOwnEditAt = now()
        if ending == .stoppedWithoutInserting {
            isStoppedForTextMove = true
            onEvent?(.stoppedBecauseTextMoved)
        }
        return ending
    }

    /// A transcript finished in the background, offered as a rescued dictation: it replaces the
    /// words Type While Speaking typed for it, when the session still waits for it (E4, E5).
    /// Returns nil when no session waits.
    func rescuedTranscriptArrived(_ transcript: String) -> KeyboardDictationSessionController.Ending? {
        guard settings.runsSessions, !awaitsField, !isHostInactive else { return nil }
        resumeIfNeeded()
        guard session.awaitsTranscript, !dictation.state.isDictating else { return nil }
        let ending = session.finish(with: transcript, documentIdentifier: documentIdentifier())
        lastOwnEditAt = now()
        return ending
    }

    // MARK: - The keyboard coming and going

    /// The keyboard appears, before it reads the dictation's state; the field is read once
    /// `fieldArrived` says so.
    func keyboardAppeared() {
        awaitsField = true
        isHostInactive = false
        needsResume = true
        isStoppedForTextMove = false
        lastLiveWords = ""
        // Keys tapped before the keyboard went away are not typed into what shows now.
        pendingKeys = []
        keyStoppedRecording = false
    }

    /// Whether a session kept from before the keyboard appeared still dictates, for the panel to
    /// show at once.
    var hasKeptRunningSession: Bool {
        settings.runsSessions && dictation.state.isDictating && session.keptRecord() != nil
    }

    /// The field can be read: a session kept from before is picked up (E4). `rescuedTranscript`
    /// is the dictation finished in the background, if any; `hasPendingTranscript` says whether a
    /// transcript arrived before the field could be read, which goes in next through
    /// `transcriptReady`. Returns how a session that ended meanwhile ended, if it did.
    @discardableResult
    func fieldArrived(
        rescuedTranscript: String?,
        hasPendingTranscript: Bool = false
    ) -> KeyboardDictationSessionController.Ending? {
        awaitsField = false
        guard settings.runsSessions else {
            needsResume = false
            return nil
        }
        return resume(rescuedTranscript: rescuedTranscript, hasPendingTranscript: hasPendingTranscript)
    }

    /// The host is leaving the front, as when the microphone opens KeyVox: the dictation may go on
    /// or finish in the background, and the text is left alone until the host is back.
    func hostWillResignActive() {
        isHostInactive = true
    }

    /// The host is back in front; the field takes a new identifier, so the kept session is
    /// checked against the text the next time the field is read.
    func hostDidBecomeActive() {
        isHostInactive = false
        needsResume = true
    }

    // MARK: - Private

    private func begin(isExternal: Bool) {
        isStoppedForTextMove = false
        lastLiveWords = ""
        pendingKeys = []
        keyStoppedRecording = false
        // The field is not read before the system hands it over, so a dictation started before
        // then types nothing while it is spoken; its transcript goes in at the cursor.
        let canReadField = !awaitsField
        session.begin(
            typesWhileSpeaking: settings.typesWhileSpeaking && !isExternal && canReadField,
            documentIdentifier: canReadField ? documentIdentifier() : nil,
            isExternal: isExternal
        )
        onEvent?(.began)
    }

    /// The dictation is over: its transcript went in already, or there was none (cancelled, no
    /// speech, or failed), which puts the field back as it was.
    private func dictationEnded() {
        let keys = pendingKeys
        pendingKeys = []
        keyStoppedRecording = false
        lastLiveWords = ""
        // A dictation stopped for its text moving ended already, and the keys tapped for it go
        // with its transcript.
        guard !isStoppedForTextMove else {
            onEvent?(.updated)
            return
        }
        if session.isActive, !awaitsField, !isHostInactive {
            session.end(documentIdentifier: documentIdentifier())
            lastOwnEditAt = now()
            onTextChanged?()
        }
        guard !awaitsField, !isHostInactive else {
            onEvent?(.updated)
            return
        }
        // The session is over, so the keys' edits are no longer checked against its words.
        if !keys.isEmpty {
            onKeysReleased?(keys)
        }
        onEvent?(.ended)
    }

    private func stopBecauseTextMoved() {
        session.abandon()
        isStoppedForTextMove = true
        pendingKeys = []
        keyStoppedRecording = false
        onEvent?(.stoppedBecauseTextMoved)
        if dictation.state.isDictating {
            dictation.handleCancelTap()
        }
    }

    private func resumeIfNeeded() {
        guard needsResume, !awaitsField, !isHostInactive else { return }
        resume(rescuedTranscript: nil, hasPendingTranscript: false)
    }

    @discardableResult
    private func resume(
        rescuedTranscript: String?,
        hasPendingTranscript: Bool
    ) -> KeyboardDictationSessionController.Ending? {
        needsResume = false
        let isRunning = dictation.state.isDictating || hasPendingTranscript
        switch session.resume(isDictationRunning: isRunning, rescuedTranscript: rescuedTranscript) {
        case .none:
            if dictation.state.isDictating, !isStoppedForTextMove {
                // E8: a dictation started outside the keyboard.
                begin(isExternal: true)
            }
            return nil
        case .continued:
            onEvent?(.resumed)
            return nil
        case .stopped:
            if isRunning {
                stopBecauseTextMoved()
            } else {
                onEvent?(.updated)
            }
            return nil
        case .ended(let ending):
            lastOwnEditAt = now()
            if case .inserted = ending {
                onTextChanged?()
            }
            onEvent?(.updated)
            return ending
        case .awaitingTranscript:
            return nil
        }
    }
}

/// Ignores the microphone taps that would start a dictation twice (E6): any while the recording is
/// transcribed, and one right after another, as the second tap of a double tap.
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

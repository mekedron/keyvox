import Foundation

/// The dictation the keyboard runs, as Full-Screen Dictation drives it.
protocol KeyboardDictationRunning: AnyObject {
    var state: KeyboardState { get }
    func syncStateFromSharedState()
    func handleMicTap()
    func handleCancelTap()
}

extension KeyboardDictationController: KeyboardDictationRunning {}

/// Full-Screen Dictation: the toolbar microphone covers the keyboard with a panel that records at
/// once and shows the words, and the session it starts follows the rules in ENGINEERING.md's
/// Full-Screen Dictation section. The keyboard's view controller hands it the mic and cancel
/// taps, the dictation's state, the words recorded so far, the transcript, and every change of
/// the text or the selection; it decides what the panel shows and what happens to the text.
///
/// - E3: with Type While Speaking, a change under its words stops the dictation, which is
///   cancelled, keeps the words typed, never inserts its transcript, and shows the keyboard after
///   a short notice. Its own edits are told apart by the field still matching what it typed.
/// - E4: a dictation kept from before the keyboard went away is picked up once the field is read
///   (`fieldArrived`), or when the host comes back to the front.
/// - E6: taps while the recording is transcribed, and taps right after another, do nothing.
/// - E8: a dictation started outside the keyboard shows the panel, without typing its words.
/// - E9: a dictation that fails to start shows why on the panel, then the keyboard.
final class KeyboardFullScreenDictation {
    struct Settings: Equatable {
        var isEnabled = false
        var typesWhileSpeaking = false
        var opensOnDictationScreen = false
    }

    enum MicTap: Equatable {
        /// The tap did nothing (E6, or the dictation is still starting or showing a failure).
        case ignored
        case started
        case stopped
        /// Full-Screen Dictation is off; the dictation handled the tap as it always does.
        case forwarded
    }

    /// How long a notice shows on the panel before the keyboard does.
    static let noticeDuration: TimeInterval = 1.4
    /// How long after its own edit a change of the text is taken for the host catching up with
    /// that edit, not for the user; the check before the next words and the transcript still
    /// runs.
    static let ownEditSettleInterval: TimeInterval = 0.3

    var onChange: (() -> Void)?
    /// The text changed by the dictation's own edits.
    var onTextChanged: (() -> Void)?

    let session: KeyboardDictationSessionController
    private(set) var panelMode = KeyboardDictationPanelMode()
    /// What the panel says for a moment before the keyboard shows (E3, E9).
    private(set) var notice: KeyboardDictationOnlyStatus?
    private(set) var settings = Settings()
    /// Whether the keyboard has yet to read the field, as before it first appears and after each
    /// appearance until the system hands the field over, before which the text is not touched and
    /// a kept dictation is not picked up.
    private(set) var awaitsField = true

    private let dictation: any KeyboardDictationRunning
    private let scheduleAction: KeyboardActionScheduler
    private let now: () -> TimeInterval
    private let documentIdentifier: () -> UUID?
    private var tapGate = KeyboardMicTapGate()
    private var noticeAction: KeyboardScheduledAction?
    private var reachedRecording = false
    private var startFailed = false
    private var isCancelling = false
    /// Whether the host left the front; the text is not touched until it is back.
    private var isHostInactive = false
    /// Whether a kept dictation is to be picked up once the field can be read again.
    private var needsResume = false
    private var lastOwnEditAt = -TimeInterval.infinity
    private var lastLiveWords = ""

    init(
        dictation: any KeyboardDictationRunning,
        session: KeyboardDictationSessionController,
        scheduleAction: @escaping KeyboardActionScheduler,
        now: @escaping () -> TimeInterval,
        documentIdentifier: @escaping () -> UUID?
    ) {
        self.dictation = dictation
        self.session = session
        self.scheduleAction = scheduleAction
        self.now = now
        self.documentIdentifier = documentIdentifier
    }

    // MARK: - What shows

    /// Whether the panel covers the keyboard.
    var showsPanel: Bool {
        notice != nil || panelMode.showsPanel
    }

    /// Whether the panel shows a dictation, without the dictation screen's keys.
    var showsSession: Bool {
        notice != nil || panelMode.sessionOrigin != nil
    }

    func configure(_ settings: Settings) {
        guard settings != self.settings else { return }
        self.settings = settings
        panelMode.configure(
            isFullScreenEnabled: settings.isEnabled,
            opensOnDictationScreen: settings.opensOnDictationScreen
        )
        if !settings.isEnabled {
            clearNotice()
        }
    }

    // MARK: - Taps

    /// The toolbar's or the panel's microphone. Starts a session at the cursor or the selection,
    /// stops the recording, or does nothing.
    func micTapped() -> MicTap {
        dictation.syncStateFromSharedState()
        guard settings.isEnabled else {
            dictation.handleMicTap()
            return .forwarded
        }
        resumeIfNeeded()
        let state = dictation.state
        guard tapGate.allowsTap(in: state, at: now()) else { return .ignored }
        switch state {
        case .idle:
            let origin = notice == nil ? panelMode.currentOrigin : .keyboard
            finishNotice()
            begin(origin: origin, isExternal: false)
            dictation.handleMicTap()
            return .started
        case .recording:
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
        isCancelling = true
        dictation.handleCancelTap()
        isCancelling = false
    }

    /// The dictation screen's microphone, while dictation cannot run: `reason` shows on the panel
    /// for a moment, then the keyboard, whose toolbar keeps warning (E9).
    func startBlocked(reason: String) {
        showNotice(.warning(reason)) { [weak self] in
            self?.panelMode.showKeyboard()
        }
    }

    func showKeyboard() {
        finishNotice()
        panelMode.showKeyboard()
        onChange?()
    }

    func selectionChanged(selectedText: String?) {
        panelMode.selectionChanged(selectedText: selectedText)
    }

    func rescuedDictationOffered() {
        panelMode.rescuedDictationOffered()
    }

    // MARK: - The dictation

    func dictationStateChanged(from oldState: KeyboardState, to newState: KeyboardState) {
        guard settings.isEnabled else { return }
        if newState == .recording {
            reachedRecording = true
        }
        if newState == .dictationStartFailed {
            startFailed = true
        }
        if newState.isDictating {
            if !session.isActive, !awaitsField, !isHostInactive, notice == nil, panelMode.sessionOrigin == nil {
                // E8: a dictation started outside the keyboard.
                begin(origin: panelMode.currentOrigin, isExternal: true)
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
        guard settings.isEnabled, notice == nil, !awaitsField, !isHostInactive else { return }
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
        guard settings.isEnabled, !awaitsField, !isHostInactive, notice == nil else { return }
        resumeIfNeeded()
        guard session.typesWhileSpeaking, dictation.state.isDictating,
              now() - lastOwnEditAt >= Self.ownEditSettleInterval else { return }
        if session.placement(documentIdentifier: documentIdentifier()) == .moved {
            stopBecauseTextMoved()
        }
    }

    /// The dictation's transcript: it goes in as the session says, or at the cursor without one.
    func transcriptReady(_ transcript: String) -> KeyboardDictationSessionController.Ending {
        if notice == .stoppedTextMoved {
            return .stoppedWithoutInserting
        }
        resumeIfNeeded()
        let ending = session.finish(with: transcript, documentIdentifier: documentIdentifier())
        lastOwnEditAt = now()
        if ending == .stoppedWithoutInserting {
            showNotice(.stoppedTextMoved) { [weak self] in
                self?.panelMode.sessionEnded(returningTo: .keyboard)
            }
        }
        return ending
    }

    /// A transcript finished in the background, offered as a rescued dictation: it replaces the
    /// words Type While Speaking typed for it, when the session still waits for it (E4, E5).
    /// Returns nil when no session waits.
    func rescuedTranscriptArrived(_ transcript: String) -> KeyboardDictationSessionController.Ending? {
        guard settings.isEnabled, !awaitsField, !isHostInactive else { return nil }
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
        clearNotice()
        panelMode.keyboardAppeared()
        lastLiveWords = ""
    }

    /// The dictation's state is read: a dictation kept from before shows the panel at once.
    func dictationStateRead() {
        guard settings.isEnabled, dictation.state.isDictating, panelMode.sessionOrigin == nil,
              let kept = session.keptRecord() else { return }
        panelMode.sessionBegan(from: kept.origin)
    }

    /// The field can be read: a dictation kept from before is picked up (E4). `rescuedTranscript`
    /// is the dictation finished in the background, if any; `hasPendingTranscript` says whether a
    /// transcript arrived before the field could be read, which goes in next through
    /// `transcriptReady`. Returns how a session that ended meanwhile ended, if it did.
    @discardableResult
    func fieldArrived(
        rescuedTranscript: String?,
        hasPendingTranscript: Bool = false
    ) -> KeyboardDictationSessionController.Ending? {
        awaitsField = false
        guard settings.isEnabled else {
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

    /// The host is back in front; the field takes a new identifier, so the kept dictation is
    /// checked against the text the next time the field is read.
    func hostDidBecomeActive() {
        isHostInactive = false
        needsResume = true
        // A dictation that finished in the background no longer shows; its words typed wait for
        // the field to be read.
        if settings.isEnabled, !dictation.state.isDictating, notice == nil {
            panelMode.sessionEnded(returningTo: .origin)
        }
    }

    // MARK: - Private

    private func begin(origin: KeyboardDictationSessionRecord.Origin, isExternal: Bool) {
        reachedRecording = dictation.state == .recording
        startFailed = false
        lastLiveWords = ""
        // The field is not read before the system hands it over, so a dictation started before
        // then types nothing while it is spoken; its transcript goes in at the cursor.
        let canReadField = !awaitsField
        session.begin(
            origin: origin,
            typesWhileSpeaking: settings.typesWhileSpeaking && !isExternal && canReadField,
            documentIdentifier: canReadField ? documentIdentifier() : nil,
            isExternal: isExternal
        )
        panelMode.sessionBegan(from: origin)
        onChange?()
    }

    /// The dictation is over: its transcript went in already, or there was none (cancelled, no
    /// speech, or failed), which puts the field back as it was.
    private func dictationEnded() {
        defer {
            reachedRecording = false
            startFailed = false
            lastLiveWords = ""
            onChange?()
        }
        // A stopped dictation shows its notice, then the keyboard.
        guard notice == nil else { return }
        if session.isActive, !awaitsField, !isHostInactive {
            session.end(documentIdentifier: documentIdentifier())
            lastOwnEditAt = now()
            onTextChanged?()
        }
        guard !awaitsField, !isHostInactive else { return }
        let failed = startFailed || (!reachedRecording && !isCancelling)
        panelMode.sessionEnded(returningTo: failed ? .keyboard : .origin)
    }

    private func stopBecauseTextMoved() {
        session.abandon()
        showNotice(.stoppedTextMoved) { [weak self] in
            self?.panelMode.sessionEnded(returningTo: .keyboard)
        }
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
            if dictation.state.isDictating, panelMode.sessionOrigin == nil, notice == nil {
                // E8: a dictation started outside the keyboard.
                begin(origin: panelMode.currentOrigin, isExternal: true)
            }
            return nil
        case .continued(let origin):
            if panelMode.sessionOrigin == nil {
                panelMode.sessionBegan(from: origin)
            }
            onChange?()
            return nil
        case .stopped:
            if isRunning {
                stopBecauseTextMoved()
            }
            onChange?()
            return nil
        case .ended(let ending):
            lastOwnEditAt = now()
            if case .inserted = ending {
                onTextChanged?()
            }
            onChange?()
            return ending
        case .awaitingTranscript:
            return nil
        }
    }

    private func showNotice(_ status: KeyboardDictationOnlyStatus, then completion: @escaping () -> Void) {
        noticeAction?.cancel()
        notice = status
        noticeAction = scheduleAction(Self.noticeDuration) { [weak self] in
            guard let self else { return }
            self.noticeAction = nil
            self.notice = nil
            completion()
            self.onChange?()
        }
        onChange?()
    }

    /// Ends the notice now, going where it was to go.
    private func finishNotice() {
        guard notice != nil else { return }
        let status = notice
        clearNotice()
        if status == .stoppedTextMoved {
            panelMode.sessionEnded(returningTo: .keyboard)
        } else {
            panelMode.showKeyboard()
        }
    }

    private func clearNotice() {
        noticeAction?.cancel()
        noticeAction = nil
        notice = nil
    }
}

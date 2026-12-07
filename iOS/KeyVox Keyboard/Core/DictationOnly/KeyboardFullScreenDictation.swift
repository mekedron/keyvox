import Foundation

/// Full-Screen Dictation: while a dictation runs, an opaque panel covers the keyboard, records at
/// once, and shows the words; when the dictation ends the panel goes and the keys show as they
/// were, on the page the microphone was tapped from. The keyboard always opens with its keys. The
/// dictation itself runs as a session of `KeyboardDictationSessionCoordinator`, which owns what
/// happens to the text; this follows the session's events and decides whether the panel shows.
///
/// - E3: a dictation stopped for its text moving shows a short notice on the panel, then the keys.
/// - E7: the keys under the panel keep their page, so the session ends where it started.
/// - E8: a dictation started outside the keyboard shows the panel.
/// - E9: a dictation that fails to start shows why on the panel, then the keys.
final class KeyboardFullScreenDictation {
    struct Settings: Equatable {
        var isEnabled = false
    }

    /// How long a notice shows on the panel before the keys do.
    static let noticeDuration: TimeInterval = 1.4

    var onChange: (() -> Void)?

    let sessions: KeyboardDictationSessionCoordinator
    /// Whether the panel shows a session.
    private(set) var showsSession = false
    /// What the panel says for a moment before the keys show (E3).
    private(set) var notice: KeyboardDictationOnlyStatus?
    private(set) var settings = Settings()

    private let scheduleAction: KeyboardActionScheduler
    private var noticeAction: KeyboardScheduledAction?

    init(sessions: KeyboardDictationSessionCoordinator, scheduleAction: @escaping KeyboardActionScheduler) {
        self.sessions = sessions
        self.scheduleAction = scheduleAction
        sessions.onEvent = { [weak self] event in
            self?.sessionChanged(event)
        }
    }

    /// Whether the panel covers the keyboard.
    var showsPanel: Bool {
        notice != nil || showsSession
    }

    func configure(_ settings: Settings) {
        guard settings != self.settings else { return }
        self.settings = settings
        if !settings.isEnabled {
            clearNotice()
            showsSession = false
        }
    }

    // MARK: - The keyboard coming and going

    /// The keyboard appears with its keys.
    func keyboardAppeared() {
        clearNotice()
        showsSession = false
    }

    /// The dictation's state is read: a session kept from before that still dictates shows the
    /// panel at once.
    func dictationStateRead() {
        guard settings.isEnabled, !showsSession, sessions.hasKeptRunningSession else { return }
        showsSession = true
    }

    /// The host is back in front: a dictation that finished in the background no longer shows;
    /// its words typed wait for the field to be read.
    func hostDidBecomeActive() {
        guard settings.isEnabled, !sessions.isDictating, notice == nil else { return }
        showsSession = false
    }

    // MARK: - Private

    private func sessionChanged(_ event: KeyboardDictationSessionCoordinator.Event) {
        defer { onChange?() }
        guard settings.isEnabled else { return }
        switch event {
        case .began, .resumed:
            clearNotice()
            showsSession = true
        case .ended:
            showsSession = false
        case .stoppedBecauseTextMoved:
            showNotice(.stoppedTextMoved)
        case .updated:
            break
        }
    }

    /// Shows `status` on the panel for a moment, then the keys.
    private func showNotice(_ status: KeyboardDictationOnlyStatus) {
        noticeAction?.cancel()
        notice = status
        showsSession = false
        noticeAction = scheduleAction(Self.noticeDuration) { [weak self] in
            guard let self else { return }
            self.noticeAction = nil
            self.notice = nil
            self.onChange?()
        }
    }

    private func clearNotice() {
        noticeAction?.cancel()
        noticeAction = nil
        notice = nil
    }
}

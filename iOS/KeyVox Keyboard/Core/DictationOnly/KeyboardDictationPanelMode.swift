import Foundation

/// When Full-Screen Dictation's panel covers the keyboard, and which screen shows once a dictation
/// ends.
///
/// - A dictation started from the toolbar microphone, or from the dictation screen, shows the
///   panel over the whole keyboard until it ends, at the keyboard's height.
/// - Once it ends the screen it started from shows again: the keyboard page it covered, or the
///   dictation screen. A dictation stopped because the text moved under Type While Speaking, or
///   one that failed to start, shows the keyboard.
/// - With Open on Dictation Screen on, the dictation screen shows whenever the keyboard appears;
///   its keyboard key, selecting text, and an offered rescued dictation show the keyboard.
struct KeyboardDictationPanelMode: Equatable {
    enum Screen: Equatable {
        case dictation
        case keyboard
    }

    /// Where the screen goes once a dictation ends.
    enum Return: Equatable {
        case origin
        case keyboard
    }

    private(set) var isFullScreenEnabled = false
    private(set) var opensOnDictationScreen = false
    /// The screen that shows while no dictation runs.
    private(set) var idleScreen = Screen.dictation
    /// Where the dictation in progress started, while the panel shows it.
    private(set) var sessionOrigin: KeyboardDictationSessionRecord.Origin?

    /// Whether the dictation screen is the screen the keyboard opens on.
    var isDictationScreenEnabled: Bool {
        isFullScreenEnabled && opensOnDictationScreen
    }

    /// Whether the panel covers the keyboard, for a dictation or as the dictation screen.
    var showsPanel: Bool {
        sessionOrigin != nil || showsDictationScreen
    }

    /// Whether the idle dictation screen shows, with its keys to type spaces and returns.
    var showsDictationScreen: Bool {
        sessionOrigin == nil && isDictationScreenEnabled && idleScreen == .dictation
    }

    /// The screen a dictation started now starts from.
    var currentOrigin: KeyboardDictationSessionRecord.Origin {
        showsDictationScreen ? .dictationScreen : .keyboard
    }

    /// Applies the settings; turning the dictation screen on shows it.
    mutating func configure(isFullScreenEnabled: Bool, opensOnDictationScreen: Bool) {
        let wasDictationScreenEnabled = isDictationScreenEnabled
        self.isFullScreenEnabled = isFullScreenEnabled
        self.opensOnDictationScreen = opensOnDictationScreen
        if !isFullScreenEnabled {
            sessionOrigin = nil
        }
        if isDictationScreenEnabled, !wasDictationScreenEnabled {
            idleScreen = .dictation
        }
    }

    /// The keyboard appears, in a new field or the same one again; a dictation kept from before is
    /// picked up again with `sessionBegan(from:)`.
    mutating func keyboardAppeared() {
        idleScreen = .dictation
        sessionOrigin = nil
        hasRescuedDictationOffer = false
    }

    /// The dictation screen's keyboard key.
    mutating func showKeyboard() {
        idleScreen = .keyboard
    }

    /// The selection changed while no dictation runs; `selectedText` is nil when the host does not
    /// say, which changes nothing.
    mutating func selectionChanged(selectedText: String?) {
        guard sessionOrigin == nil, let selectedText, !selectedText.isEmpty else { return }
        idleScreen = .keyboard
    }

    /// The suggestion bar, which only the keyboard shows, offers a rescued dictation; offered
    /// during a dictation, the keyboard shows once it ends.
    mutating func rescuedDictationOffered() {
        guard sessionOrigin == nil else {
            hasRescuedDictationOffer = true
            return
        }
        idleScreen = .keyboard
    }

    mutating func sessionBegan(from origin: KeyboardDictationSessionRecord.Origin) {
        guard isFullScreenEnabled else { return }
        sessionOrigin = origin
    }

    mutating func sessionEnded(returningTo destination: Return) {
        guard let origin = sessionOrigin else { return }
        sessionOrigin = nil
        let returnsToDictationScreen = destination == .origin && origin == .dictationScreen
            && !hasRescuedDictationOffer
        idleScreen = returnsToDictationScreen ? .dictation : .keyboard
        hasRescuedDictationOffer = false
    }

    /// Whether a rescued dictation was offered during the dictation in progress.
    private var hasRescuedDictationOffer = false
}

/// Which microphone taps go through (E6): none while the recording is transcribed, and none right
/// after the last one that went through, which is most often the same tap landing twice and
/// would stop the dictation it just started.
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

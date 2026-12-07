import Foundation

/// Which of its two screens the keyboard shows while Dictation First is on: the dictation screen,
/// with the big microphone, or the full keyboard, to fix a letter or edit a selection.
///
/// - The dictation screen shows whenever the keyboard appears in a field and when the setting
///   turns on.
/// - The keyboard key on the dictation screen shows the full keyboard.
/// - Selecting text while not dictating shows the full keyboard; clearing the selection does not
///   go back, so editing never flips the screens back and forth.
/// - A dictation finished after its keyboard went away shows the full keyboard, whose suggestion
///   bar offers it.
/// - Tapping the toolbar microphone on the full keyboard goes back to the dictation screen as the
///   dictation starts, and the dictation screen stays once it finishes.
///
/// With the setting off the keyboard always shows the full keyboard.
struct KeyboardDictationFirstMode: Equatable {
    enum Screen: Equatable {
        case dictation
        case keyboard
    }

    private(set) var isEnabled: Bool
    private(set) var screen: Screen

    init(isEnabled: Bool = false, screen: Screen = .dictation) {
        self.isEnabled = isEnabled
        self.screen = screen
    }

    /// Whether the dictation screen shows in place of the keys.
    var showsDictation: Bool {
        isEnabled && screen == .dictation
    }

    /// The setting changed in the KeyVox app; turning it on starts on the dictation screen.
    mutating func setEnabled(_ isEnabled: Bool) {
        guard isEnabled != self.isEnabled else { return }
        self.isEnabled = isEnabled
        screen = .dictation
    }

    /// The keyboard appears, in a new field or the same one again.
    mutating func keyboardAppeared() {
        screen = .dictation
    }

    /// The user tapped the dictation screen's keyboard key.
    mutating func showKeyboard() {
        screen = .keyboard
    }

    /// The selection in the field changed. `selectedText` is nil when the host or missing Full
    /// Access does not say, which never changes the screen.
    mutating func selectionChanged(selectedText: String?, isDictating: Bool) {
        guard isEnabled, !isDictating, let selectedText, !selectedText.isEmpty else { return }
        screen = .keyboard
    }

    /// The suggestion bar offers a dictation finished after its keyboard went away, which only the
    /// full keyboard shows; while not dictating, the full keyboard shows so the offer is seen.
    mutating func rescuedDictationOffered(isDictating: Bool) {
        guard isEnabled, !isDictating else { return }
        screen = .keyboard
    }

    /// The toolbar microphone was tapped in `state`. Returns whether the dictation screen now
    /// shows in place of the keys; reading aloud keeps the keyboard.
    mutating func microphoneTapped(in state: KeyboardState) -> Bool {
        guard isEnabled, screen == .keyboard else { return false }
        switch state {
        case .idle, .waitingForApp, .startingDictation, .dictationStartFailed, .recording, .transcribing:
            screen = .dictation
            return true
        case .preparingPlayback, .speaking, .pausedSpeaking:
            return false
        }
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

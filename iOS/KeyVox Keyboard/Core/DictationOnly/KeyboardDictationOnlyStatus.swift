import Foundation

/// What the dictation-only keyboard says above its microphone, from the keyboard's state and
/// the toolbar's warning, which comes first.
enum KeyboardDictationOnlyStatus: Equatable {
    /// Nothing is happening; a tap on the microphone dictates.
    case ready
    /// The microphone is being switched on, by the keyboard or the containing app.
    case starting
    case listening
    case transcribing
    /// The dictation just went into the text.
    case inserted
    case startFailed
    /// Copied text is being read aloud.
    case speaking
    /// Dictation cannot run until the user fixes what the toolbar would warn about.
    case warning(String)

    static func resolve(
        state: KeyboardState,
        warningText: String?,
        showsInsertedConfirmation: Bool
    ) -> KeyboardDictationOnlyStatus {
        switch state {
        case .recording:
            return .listening
        case .transcribing:
            return .transcribing
        case .waitingForApp, .startingDictation:
            return .starting
        case .dictationStartFailed:
            return .startFailed
        case .preparingPlayback, .speaking, .pausedSpeaking:
            return .speaking
        case .idle:
            if let warningText {
                return .warning(warningText)
            }
            return showsInsertedConfirmation ? .inserted : .ready
        }
    }

    var title: String {
        switch self {
        case .ready:
            return String(localized: "Tap to dictate", comment: "Status above the big microphone of the dictation-only keyboard while it is ready to dictate.")
        case .starting:
            return String(localized: "Starting…", comment: "Status above the big microphone of the dictation-only keyboard while the microphone is being switched on.")
        case .listening:
            return String(localized: "Listening…", comment: "Status above the big microphone of the dictation-only keyboard while it records what the user says.")
        case .transcribing:
            return String(localized: "Transcribing…", comment: "Status above the big microphone of the dictation-only keyboard while the recording is turned into text.")
        case .inserted:
            return String(localized: "Done", comment: "Status above the big microphone of the dictation-only keyboard right after the dictated text was put into the text field.")
        case .startFailed:
            return String(localized: "Couldn't start dictation", comment: "Status above the big microphone of the dictation-only keyboard when the microphone could not be switched on, such as during a call.")
        case .speaking:
            return String(localized: "Speaking…", comment: "Status above the big microphone of the dictation-only keyboard while KeyVox reads copied text aloud.")
        case .warning(let text):
            return text
        }
    }

    var isWarning: Bool {
        if case .warning = self { return true }
        return false
    }

    /// Whether the words recorded so far show under the microphone.
    var showsLivePreview: Bool {
        self == .listening || self == .transcribing
    }
}

/// The dictation-only keyboard's measurements: shorter than the full keyboard, with room for the
/// status, the microphone over its wave, the words, and a row of keys.
enum KeyboardDictationOnlyLayout {
    /// The keyboard's height upright, and on its side, where the screen leaves less room.
    static let portraitHeight: CGFloat = 236
    static let landscapeHeight: CGFloat = 172

    static let microphoneDiameter: CGFloat = 76
    static let landscapeMicrophoneDiameter: CGFloat = 54
    /// The lines of words shown under the microphone.
    static let previewLineCount = 2
    static let landscapePreviewLineCount = 1
    static let keyRowHeight: CGFloat = 44
    static let landscapeKeyRowHeight: CGFloat = 34

    /// The keyboard's height, shrunk by the Display Zoom like the other keyboards' heights.
    static func keyboardHeight(isLandscape: Bool, zoom: KeyboardDisplayZoom = .none) -> CGFloat {
        (isLandscape ? landscapeHeight : portraitHeight) * zoom.sizeScale
    }

    static func microphoneDiameter(isLandscape: Bool) -> CGFloat {
        isLandscape ? landscapeMicrophoneDiameter : microphoneDiameter
    }

    static func previewLineCount(isLandscape: Bool) -> Int {
        isLandscape ? landscapePreviewLineCount : previewLineCount
    }

    static func keyRowHeight(isLandscape: Bool) -> CGFloat {
        isLandscape ? landscapeKeyRowHeight : keyRowHeight
    }
}

import CoreGraphics
import Foundation

/// What Full-Screen Dictation's panel says above its microphone, from the keyboard's state and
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
    /// Type While Speaking stopped the dictation because the cursor, the selection, or the text
    /// changed under its words.
    case stoppedTextMoved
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
        case .stoppedTextMoved:
            return String(localized: "Stopped: the cursor moved", comment: "Status on the full-screen dictation panel for a moment after dictation stopped because the cursor, the selection, or the text changed while the words were being typed into the text field.")
        case .speaking:
            return String(localized: "Speaking…", comment: "Status above the big microphone of the dictation-only keyboard while KeyVox reads copied text aloud.")
        case .warning(let text):
            return text
        }
    }

    var isWarning: Bool {
        switch self {
        case .warning, .startFailed, .stoppedTextMoved:
            return true
        default:
            return false
        }
    }

    /// Whether the words recorded so far show under the microphone.
    var showsLivePreview: Bool {
        self == .listening || self == .transcribing
    }
}

/// The panel's measurements, which follow the keyboard's height, so the panel fits the keyboard
/// on its side, under Display Zoom, and on iPad.
enum KeyboardDictationOnlyLayout {
    static let keyRowHeight: CGFloat = 44
    static let compactKeyRowHeight: CGFloat = 34
    /// Below this height the panel uses its compact sizes.
    static let compactHeight: CGFloat = 200
    static let largestMicrophoneDiameter: CGFloat = 84
    static let smallestMicrophoneDiameter: CGFloat = 44
    static let maximumPreviewLineCount = 4

    static func isCompact(height: CGFloat) -> Bool {
        height < compactHeight
    }

    static func keyRowHeight(height: CGFloat) -> CGFloat {
        isCompact(height: height) ? compactKeyRowHeight : keyRowHeight
    }

    /// The microphone's diameter for `room`, the height between the status and the keys.
    static func microphoneDiameter(room: CGFloat) -> CGFloat {
        min(max(room * 0.45, smallestMicrophoneDiameter), largestMicrophoneDiameter)
    }

    /// How many lines of words fit in `room` under the microphone, at least one.
    static func previewLineCount(room: CGFloat, lineHeight: CGFloat) -> Int {
        guard lineHeight > 0 else { return 1 }
        return min(max(Int(room / lineHeight), 1), maximumPreviewLineCount)
    }
}

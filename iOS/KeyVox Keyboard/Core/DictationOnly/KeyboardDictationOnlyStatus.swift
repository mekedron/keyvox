import CoreGraphics
import Foundation

/// What Full-Screen Dictation's panel says above its stop button, from the keyboard's state.
enum KeyboardDictationOnlyStatus: Equatable {
    /// The microphone is being switched on, by the keyboard or the containing app.
    case starting
    case listening
    case transcribing
    case startFailed
    /// Type While Speaking stopped the dictation because the cursor, the selection, or the text
    /// changed under its words.
    case stoppedTextMoved

    static func resolve(state: KeyboardState) -> KeyboardDictationOnlyStatus {
        switch state {
        case .recording:
            return .listening
        case .transcribing:
            return .transcribing
        case .dictationStartFailed:
            return .startFailed
        case .idle, .waitingForApp, .startingDictation, .preparingPlayback, .speaking, .pausedSpeaking:
            // The panel shows only for a dictation, which is idle just before it starts.
            return .starting
        }
    }

    var title: String {
        switch self {
        case .starting:
            return String(localized: "Starting…", comment: "Status above the big microphone of the dictation-only keyboard while the microphone is being switched on.")
        case .listening:
            return String(localized: "Listening…", comment: "Status above the big microphone of the dictation-only keyboard while it records what the user says.")
        case .transcribing:
            return String(localized: "Transcribing…", comment: "Status above the big microphone of the dictation-only keyboard while the recording is turned into text.")
        case .startFailed:
            return String(localized: "Couldn't start dictation", comment: "Status above the big microphone of the dictation-only keyboard when the microphone could not be switched on, such as during a call.")
        case .stoppedTextMoved:
            return String(localized: "Stopped: the cursor moved", comment: "Status on the full-screen dictation panel for a moment after dictation stopped because the cursor, the selection, or the text changed while the words were being typed into the text field.")
        }
    }

    var isWarning: Bool {
        self == .startFailed || self == .stoppedTextMoved
    }

    /// Whether the words recorded so far show under the stop button.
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

    /// The stop button's diameter for `room`, the height between the status and the keys.
    static func microphoneDiameter(room: CGFloat) -> CGFloat {
        min(max(room * 0.45, smallestMicrophoneDiameter), largestMicrophoneDiameter)
    }

    static let smallestCancelDiameter: CGFloat = 34

    /// The cancel button's diameter, a smaller circle on the stop button's line.
    static func cancelDiameter(microphoneDiameter: CGFloat) -> CGFloat {
        max(microphoneDiameter * 0.55, smallestCancelDiameter)
    }

    /// The space between the cancel button and the stop button.
    static func cancelGap(microphoneDiameter: CGFloat) -> CGFloat {
        max(microphoneDiameter * 0.3, 14)
    }

    /// How many lines of words fit in `room` under the stop button, at least one.
    static func previewLineCount(room: CGFloat, lineHeight: CGFloat) -> Int {
        guard lineHeight > 0 else { return 1 }
        return min(max(Int(room / lineHeight), 1), maximumPreviewLineCount)
    }
}

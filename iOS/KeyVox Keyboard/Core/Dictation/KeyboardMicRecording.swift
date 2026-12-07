import CoreGraphics
import Foundation

/// The dictation the keyboard's microphone drives: started, stopped, cancelled, and paused.
protocol KeyboardMicDictating: AnyObject {
    var state: KeyboardState { get }
    /// Starts a dictation when idle, stops one that is recording.
    func handleMicTap()
    func handleCancelTap()
    /// Pauses or resumes the recording; audio while paused is left out of the transcript.
    func setRecordingPaused(_ isPaused: Bool)
}

extension KeyboardDictationController: KeyboardMicDictating {}

/// The toolbar microphone's gestures, as in a messaging app's voice recording:
///
/// - Press: recording starts at once, so a hold loses nothing.
/// - Hold past `holdThreshold`: quick recording. The keyboard stays; the toolbar shows the words
///   so far. Releasing inserts the text at the cursor.
/// - While holding, slide up past `lockDistance`: hands-free. Slide left past `cancelDistance`:
///   cancel.
/// - Tap (released before `holdThreshold`): hands-free.
/// - Hands-free: a panel covers the keyboard with cancel, stop (insert at the cursor), pause or
///   resume, and Copy, which copies the text instead of inserting it.
///
/// After the text is in, copied, or cancelled, the keyboard is back as it was.
final class KeyboardMicRecording {
    enum Mode: Equatable {
        case none
        /// Pressed, not yet held long enough to be a hold.
        case pressing
        /// Held: quick recording with the keyboard showing.
        case holding
        /// The panel shows, from a tap or a lock.
        case handsFree
    }

    /// What happens to the transcript.
    enum Destination: Equatable {
        case insert
        case copy
    }

    /// Moments the keyboard answers with a haptic.
    enum Event: Equatable {
        case held
        case locked
        case cancelled
    }

    static let holdThreshold: TimeInterval = 0.3
    /// How far up the finger slides from where it pressed to lock into hands-free.
    static let lockDistance: CGFloat = 40
    /// How far left the finger slides from where it pressed to cancel.
    static let cancelDistance: CGFloat = 90

    var onChange: (() -> Void)?
    var onEvent: ((Event) -> Void)?

    private(set) var mode = Mode.none
    private(set) var isPaused = false
    /// Where the transcript of the latest dictation goes; it stays set after the dictation ends,
    /// until the next begins, since the transcript arrives as it ends.
    private(set) var destination = Destination.insert
    /// How far the held finger has slid toward cancelling and locking, from 0 to 1.
    private(set) var cancelProgress: CGFloat = 0
    private(set) var lockProgress: CGFloat = 0

    private let dictation: KeyboardMicDictating
    private let scheduleAction: KeyboardActionScheduler
    private var holdTimer: KeyboardScheduledAction?
    private var pressOrigin = CGPoint.zero
    /// Stop was asked for before the recording started; it stops once it does.
    private var stopsOnceRecording = false
    /// The finger that pressed the microphone is still down and its press is this flow's, even
    /// after a lock or a cancel; its lift must not count as a plain tap.
    private var ownsPress = false

    init(dictation: KeyboardMicDictating, scheduleAction: @escaping KeyboardActionScheduler = keyboardMainQueueScheduler) {
        self.dictation = dictation
        self.scheduleAction = scheduleAction
    }

    /// Whether the toolbar shows the words so far in place of its buttons.
    var showsHoldStrip: Bool {
        mode == .holding
    }

    var showsPanel: Bool {
        mode == .handsFree
    }

    /// Whether the dictation is stopping, so the panel waits for the transcript.
    var isStopping: Bool {
        stopsOnceRecording || dictation.state == .transcribing
    }

    // MARK: - The toolbar microphone

    /// The microphone went down at `point`. Starts a dictation when none runs; returns whether it
    /// did, so the press is this flow's. A press it does not take is a plain tap of the microphone.
    @discardableResult
    func micPressed(at point: CGPoint) -> Bool {
        guard mode == .none, dictation.state == .idle else { return false }
        begin()
        dictation.handleMicTap()
        guard dictation.state != .idle, dictation.state != .dictationStartFailed else {
            reset()
            return false
        }
        mode = .pressing
        ownsPress = true
        pressOrigin = point
        holdTimer = scheduleAction(Self.holdThreshold) { [weak self] in
            self?.holdThresholdReached()
        }
        onChange?()
        return true
    }

    /// The pressed finger moved to `point`.
    func micMoved(to point: CGPoint) {
        guard mode == .pressing || mode == .holding else { return }
        let dx = point.x - pressOrigin.x
        let dy = point.y - pressOrigin.y
        if dx <= -Self.cancelDistance {
            cancelTapped()
            onEvent?(.cancelled)
        } else if dy <= -Self.lockDistance {
            lock()
        } else {
            cancelProgress = min(max(-dx / Self.cancelDistance, 0), 1)
            lockProgress = min(max(-dy / Self.lockDistance, 0), 1)
            onChange?()
        }
    }

    /// The pressed finger lifted. A quick tap opens the panel; a hold stops and inserts. Returns
    /// whether the press was this flow's, including one that locked or cancelled before the lift.
    @discardableResult
    func micReleased() -> Bool {
        guard ownsPress else { return false }
        ownsPress = false
        switch mode {
        case .pressing:
            cancelHoldTimer()
            mode = .handsFree
            onChange?()
        case .holding:
            mode = .none
            stop(to: .insert)
            onChange?()
        case .handsFree, .none:
            break
        }
        return true
    }

    /// The system took the touch away, as when the finger slid off the top of the keyboard: the
    /// recording goes on, hands-free.
    func micTouchCancelled() {
        ownsPress = false
        guard mode == .pressing || mode == .holding else { return }
        lock()
    }

    // MARK: - The panel

    /// ■: stops and inserts the text at the cursor.
    func stopTapped() {
        stop(to: .insert)
        onChange?()
    }

    /// Copy: stops and copies the text, inserting nothing.
    func copyTapped() {
        stop(to: .copy)
        onChange?()
    }

    func cancelTapped() {
        guard mode != .none || dictation.state != .idle else { return }
        dictation.handleCancelTap()
        reset()
        onChange?()
    }

    func pauseTapped() {
        guard mode == .handsFree, !isPaused, dictation.state == .recording, !stopsOnceRecording else { return }
        isPaused = true
        dictation.setRecordingPaused(true)
        onChange?()
    }

    func resumeTapped() {
        guard isPaused, dictation.state == .recording else { return }
        isPaused = false
        dictation.setRecordingPaused(false)
        onChange?()
    }

    // MARK: - The dictation

    /// The dictation's state changed: a stop asked for before recording began goes through, and
    /// the flow ends once the dictation is over.
    func dictationStateChanged() {
        guard mode != .none || stopsOnceRecording else { return }
        switch dictation.state {
        case .recording:
            if stopsOnceRecording {
                stopsOnceRecording = false
                dictation.handleMicTap()
            }
        case .idle, .dictationStartFailed, .speaking, .pausedSpeaking, .preparingPlayback:
            reset()
            onChange?()
        case .waitingForApp, .startingDictation, .transcribing:
            break
        }
    }

    /// Hands a transcript to `insert`, which puts it in at the cursor, or to `copy` when the
    /// panel's Copy stopped the dictation.
    func deliver(_ text: String, insert: (String) -> Void, copy: (String) -> Void) {
        destination == .copy ? copy(text) : insert(text)
    }

    /// The keyboard went away: the dictation goes on as the keyboard leaves any, but the gesture
    /// and the panel are over.
    func keyboardDisappeared() {
        ownsPress = false
        guard mode != .none else { return }
        reset()
    }

    // MARK: - Private

    private func begin() {
        destination = .insert
        isPaused = false
        stopsOnceRecording = false
        cancelProgress = 0
        lockProgress = 0
    }

    private func stop(to destination: Destination) {
        cancelHoldTimer()
        self.destination = destination
        isPaused = false
        switch dictation.state {
        case .recording:
            dictation.handleMicTap()
        case .waitingForApp, .startingDictation:
            stopsOnceRecording = true
        default:
            break
        }
    }

    private func lock() {
        cancelHoldTimer()
        mode = .handsFree
        cancelProgress = 0
        lockProgress = 0
        onEvent?(.locked)
        onChange?()
    }

    private func holdThresholdReached() {
        holdTimer = nil
        guard mode == .pressing else { return }
        mode = .holding
        onEvent?(.held)
        onChange?()
    }

    private func cancelHoldTimer() {
        holdTimer?.cancel()
        holdTimer = nil
    }

    private func reset() {
        cancelHoldTimer()
        mode = .none
        isPaused = false
        stopsOnceRecording = false
        cancelProgress = 0
        lockProgress = 0
    }
}

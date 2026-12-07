import AVFoundation
import CoreGraphics
import Foundation
import Testing
@testable import KeyVox_iOS

@MainActor
struct KeyboardMicRecordingTests {
    private static let mic = CGPoint(x: 20, y: 20)

    // MARK: - Tap and hold

    @Test func pressStartsRecordingAtOnce() {
        let harness = MicHarness()

        #expect(harness.flow.micPressed(at: Self.mic))

        #expect(harness.dictation.state == .recording)
        #expect(harness.flow.mode == .pressing)
        #expect(harness.flow.showsHoldStrip == false)
        #expect(harness.flow.showsPanel == false)
    }

    @Test func quickTapOpensHandsFree() {
        let harness = MicHarness()

        harness.flow.micPressed(at: Self.mic)
        #expect(harness.flow.micReleased())

        #expect(harness.flow.mode == .handsFree)
        #expect(harness.flow.showsPanel)
        #expect(harness.dictation.state == .recording)
        // The hold threshold no longer matters.
        harness.scheduler.runAll()
        #expect(harness.flow.mode == .handsFree)
        #expect(harness.events.isEmpty)
    }

    @Test func holdPastTheThresholdRecordsWithTheKeyboardShowing() {
        let harness = MicHarness()

        harness.flow.micPressed(at: Self.mic)
        #expect(harness.scheduler.delays == [KeyboardMicRecording.holdThreshold])
        harness.scheduler.runAll()

        #expect(harness.flow.mode == .holding)
        #expect(harness.flow.showsHoldStrip)
        #expect(harness.flow.showsPanel == false)
        #expect(harness.events == [.held])
    }

    @Test func releasingAHoldInsertsAtTheCursor() {
        let harness = MicHarness(before: "Start. ", after: " End.")

        harness.hold()
        #expect(harness.flow.micReleased())

        #expect(harness.flow.mode == .none)
        #expect(harness.dictation.state == .transcribing)
        harness.dictation.deliver("Middle.")

        #expect(harness.document.text.hasPrefix("Start. Middle"))
        #expect(harness.document.text.hasSuffix(" End."))
        #expect(harness.clipboard == nil)
        #expect(harness.dictation.state == .idle)
    }

    @Test func aPressWhileADictationRunsIsAPlainTap() {
        let harness = MicHarness()
        harness.dictation.state = .recording

        #expect(harness.flow.micPressed(at: Self.mic) == false)
        #expect(harness.flow.micReleased() == false)
        #expect(harness.flow.mode == .none)
        #expect(harness.dictation.micTapCount == 0)
    }

    // MARK: - Sliding

    @Test func slidingUpLocksIntoHandsFree() {
        let harness = MicHarness()
        harness.hold()

        harness.flow.micMoved(to: CGPoint(x: Self.mic.x, y: Self.mic.y - 20))
        #expect(harness.flow.mode == .holding)
        #expect(harness.flow.lockProgress == 0.5)

        harness.flow.micMoved(to: CGPoint(x: Self.mic.x, y: Self.mic.y - KeyboardMicRecording.lockDistance))

        #expect(harness.flow.mode == .handsFree)
        #expect(harness.events == [.held, .locked])
        // Lifting the finger once locked keeps recording, and the lift is the gesture's, so the
        // keyboard doesn't take it for a plain tap that would stop the recording.
        #expect(harness.flow.micReleased())
        #expect(harness.flow.mode == .handsFree)
        #expect(harness.dictation.state == .recording)
        #expect(harness.dictation.micTapCount == 1)
        #expect(harness.document.insertedTexts.isEmpty)
        // A later, unrelated lift isn't the gesture's.
        #expect(harness.flow.micReleased() == false)
    }

    @Test func slidingOffTheKeyboardLocks() {
        let harness = MicHarness()
        harness.hold()

        // The system takes the touch away as it leaves the keyboard's top.
        harness.flow.micTouchCancelled()

        #expect(harness.flow.mode == .handsFree)
        #expect(harness.dictation.state == .recording)
    }

    @Test func slidingLeftCancels() {
        let harness = MicHarness()
        harness.hold()

        harness.flow.micMoved(to: CGPoint(x: Self.mic.x - 45, y: Self.mic.y))
        #expect(harness.flow.cancelProgress == 0.5)
        #expect(harness.dictation.state == .recording)

        harness.flow.micMoved(to: CGPoint(x: Self.mic.x - KeyboardMicRecording.cancelDistance, y: Self.mic.y))

        #expect(harness.flow.mode == .none)
        #expect(harness.dictation.state == .idle)
        #expect(harness.dictation.cancelCount == 1)
        #expect(harness.events == [.held, .cancelled])
        // The lift after a cancel is the gesture's, so it doesn't start a new dictation.
        #expect(harness.flow.micReleased())
        #expect(harness.dictation.state == .idle)
        #expect(harness.dictation.micTapCount == 1)
        #expect(harness.document.insertedTexts.isEmpty)
    }

    // MARK: - Hands-free

    @Test func stopInsertsAtTheCursor() {
        let harness = MicHarness(before: "Start. ", after: " End.")
        harness.tap()

        harness.flow.stopTapped()
        #expect(harness.flow.showsPanel)
        #expect(harness.flow.isStopping)
        harness.dictation.deliver("Middle.")

        #expect(harness.document.text.hasPrefix("Start. Middle"))
        #expect(harness.document.text.hasSuffix(" End."))
        #expect(harness.clipboard == nil)
        // Back to the keyboard as it was.
        #expect(harness.flow.mode == .none)
        #expect(harness.flow.showsPanel == false)
    }

    @Test func copyWritesTheClipboardAndInsertsNothing() {
        let harness = MicHarness(before: "Start. ", after: " End.")
        harness.tap()

        harness.flow.copyTapped()
        harness.dictation.deliver("Paste me anywhere.")

        #expect(harness.clipboard == "Paste me anywhere.")
        #expect(harness.document.text == "Start.  End.")
        #expect(harness.document.insertedTexts.isEmpty)
        #expect(harness.flow.mode == .none)

        // The next dictation inserts again.
        harness.hold()
        harness.flow.micReleased()
        harness.dictation.deliver("Middle.")
        #expect(harness.document.text.hasPrefix("Start. Middle"))
    }

    @Test func cancelEndsHandsFreeWithNothingInserted() {
        let harness = MicHarness()
        harness.tap()

        harness.flow.cancelTapped()

        #expect(harness.flow.mode == .none)
        #expect(harness.dictation.state == .idle)
        #expect(harness.dictation.cancelCount == 1)
        #expect(harness.document.insertedTexts.isEmpty)
        #expect(harness.clipboard == nil)
    }

    @Test func pauseAndResume() {
        let harness = MicHarness()
        harness.tap()

        harness.flow.pauseTapped()
        #expect(harness.flow.isPaused)
        #expect(harness.dictation.pausedValues == [true])
        // Pausing twice asks once.
        harness.flow.pauseTapped()
        #expect(harness.dictation.pausedValues == [true])

        harness.flow.resumeTapped()
        #expect(harness.flow.isPaused == false)
        #expect(harness.dictation.pausedValues == [true, false])
        #expect(harness.dictation.state == .recording)
    }

    @Test func stopWhilePausedInsertsWhatWasSaidBefore() {
        let harness = MicHarness()
        harness.tap()
        harness.flow.pauseTapped()

        harness.flow.stopTapped()

        #expect(harness.flow.isPaused == false)
        #expect(harness.dictation.state == .transcribing)
        harness.dictation.deliver("Before the pause.")
        #expect(harness.document.text == "Before the pause.")
    }

    @Test func stopBeforeRecordingBeganStopsOnceItDoes() {
        let harness = MicHarness()
        harness.dictation.startsAtOnce = false
        harness.tap()
        #expect(harness.dictation.state == .startingDictation)

        harness.flow.stopTapped()
        #expect(harness.dictation.state == .startingDictation)
        #expect(harness.flow.isStopping)

        harness.dictation.recordingStarted()

        #expect(harness.dictation.state == .transcribing)
        harness.dictation.deliver("Quick.")
        #expect(harness.document.text == "Quick.")
    }

    @Test func aFailedStartEndsTheFlow() {
        let harness = MicHarness()
        harness.tap()

        harness.dictation.setState(.dictationStartFailed)

        #expect(harness.flow.mode == .none)
        #expect(harness.flow.showsPanel == false)
    }

    // MARK: - The panel's buttons

    @Test func panelSwapsItsButtonsWhilePaused() {
        let view = KeyboardHandsFreeView(frame: CGRect(x: 0, y: 0, width: 390, height: 260))
        var actions: [String] = []
        view.onStop = { actions.append("stop") }
        view.onPause = { actions.append("pause") }
        view.onResume = { actions.append("resume") }

        view.apply(.init(phase: .listening))
        #expect(view.centerSymbolName == "stop.fill")
        #expect(view.trailingSymbolName == "pause.fill")
        view.tapCenter()
        view.tapTrailing()
        #expect(actions == ["stop", "pause"])

        view.apply(.init(phase: .paused))
        #expect(view.centerSymbolName == "play.fill")
        #expect(view.trailingSymbolName == "stop.fill")
        view.tapCenter()
        view.tapTrailing()
        #expect(actions == ["stop", "pause", "resume", "stop"])

        view.apply(.init(phase: .transcribing))
        #expect(view.showsTrailingButton == false)
        #expect(view.showsCopyButton == false)
    }

    // MARK: - The containing app's recorder

    @Test func pausedCaptureDropsTheAudio() throws {
        let accumulator = AudioCaptureAccumulator()
        let format = AudioCaptureTuning.outputFormat
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1_600))
        buffer.frameLength = 1_600
        let samples = try #require(buffer.floatChannelData?[0])
        for index in 0..<1_600 {
            samples[index] = 0.3 * sin(Float(index) * 0.2)
        }
        func feed() -> CaptureMeterUpdate? {
            accumulator.process(
                inputBuffer: buffer,
                outputFormat: format,
                deadSignalPeakThreshold: AudioCaptureTuning.deadSignalPeakThreshold,
                activeSignalRMSThreshold: AudioCaptureTuning.activeSignalRMSThreshold,
                visualActiveSignalThresholdMultiplier: AudioCaptureTuning.visualActiveSignalThresholdMultiplier,
                deadStateHoldDuration: AudioCaptureTuning.deadStateHoldDuration,
                visualActiveStateHoldDuration: AudioCaptureTuning.visualActiveStateHoldDuration
            )
        }

        #expect(feed() != nil)
        let recorded = accumulator.snapshot().samples.count
        #expect(recorded > 0)

        accumulator.isPaused = true
        #expect(feed() == nil)
        #expect(accumulator.snapshot().samples.count == recorded)

        accumulator.isPaused = false
        #expect(feed() != nil)
        #expect(accumulator.snapshot().samples.count > recorded)

        accumulator.isPaused = true
        accumulator.reset()
        #expect(accumulator.isPaused == false)
    }
}

// MARK: - Test doubles

@MainActor
private final class MicHarness {
    let dictation = FakeMicDictation()
    let scheduler = FakeScheduler()
    let document: MicTestDocument
    let textInput: KeyboardTextInputController
    let flow: KeyboardMicRecording
    private(set) var events: [KeyboardMicRecording.Event] = []
    private(set) var clipboard: String?

    init(before: String = "", after: String = "") {
        document = MicTestDocument(before: before, after: after)
        textInput = KeyboardTextInputController(documentProxy: document, emitKeypress: {})
        flow = KeyboardMicRecording(dictation: dictation, scheduleAction: scheduler.schedule)
        flow.onEvent = { [unowned self] event in
            self.events.append(event)
        }
        // As the keyboard wires them.
        dictation.onStateChange = { [unowned self] in
            self.flow.dictationStateChanged()
        }
        dictation.onTranscript = { [unowned self] text in
            self.flow.deliver(text, insert: { text in
                _ = self.textInput.insertTranscriptionWithResult(text)
            }, copy: { text in
                self.clipboard = text
            })
        }
    }

    func tap() {
        flow.micPressed(at: CGPoint(x: 20, y: 20))
        flow.micReleased()
    }

    func hold() {
        flow.micPressed(at: CGPoint(x: 20, y: 20))
        scheduler.runAll()
    }
}

/// A dictation as the keyboard's controller runs it: idle, starting, recording, transcribing.
private final class FakeMicDictation: KeyboardMicDictating {
    var onStateChange: (() -> Void)?
    var onTranscript: ((String) -> Void)?
    /// Whether a start records at once, as a warm app does, or starts first.
    var startsAtOnce = true
    private(set) var micTapCount = 0
    private(set) var cancelCount = 0
    private(set) var pausedValues: [Bool] = []

    var state = KeyboardState.idle

    func setState(_ state: KeyboardState) {
        self.state = state
        onStateChange?()
    }

    func handleMicTap() {
        micTapCount += 1
        switch state {
        case .idle:
            setState(startsAtOnce ? .recording : .startingDictation)
        case .recording:
            setState(.transcribing)
        default:
            break
        }
    }

    func handleCancelTap() {
        cancelCount += 1
        setState(.idle)
    }

    func setRecordingPaused(_ isPaused: Bool) {
        pausedValues.append(isPaused)
    }

    func recordingStarted() {
        setState(.recording)
    }

    /// The transcript arrives, then the dictation is over, as with the keyboard's controller.
    func deliver(_ text: String) {
        onTranscript?(text)
        setState(.idle)
    }
}

private final class FakeScheduler {
    private var actions: [(delay: TimeInterval, action: () -> Void, isCancelled: () -> Bool)] = []
    private(set) var delays: [TimeInterval] = []

    func schedule(after delay: TimeInterval, action: @escaping () -> Void) -> KeyboardScheduledAction {
        final class Token { var isCancelled = false }
        let token = Token()
        delays.append(delay)
        actions.append((delay, action, { token.isCancelled }))
        return KeyboardScheduledAction(cancel: { token.isCancelled = true })
    }

    func runAll() {
        let pending = actions
        actions.removeAll()
        for entry in pending where !entry.isCancelled() {
            entry.action()
        }
    }
}

/// A text field with a cursor, which inserts where the cursor is.
private final class MicTestDocument: KeyboardTextDocumentProxying {
    private var before: String
    private var after: String
    private(set) var insertedTexts: [String] = []

    init(before: String, after: String) {
        self.before = before
        self.after = after
    }

    var text: String { before + after }
    var documentContextBeforeInput: String? { before }
    var documentContextAfterInput: String? { after }
    var hasText: Bool { !text.isEmpty }
    var selectedText: String? { nil }
    var deletesSelectionSmartly: Bool { false }

    func insertText(_ text: String) {
        insertedTexts.append(text)
        before += text
    }

    func deleteBackward() {
        guard !before.isEmpty else { return }
        before.removeLast()
    }

    func adjustTextPosition(byCharacterOffset offset: Int) {
        if offset > 0 {
            let moved = after.prefix(offset)
            before += moved
            after.removeFirst(moved.count)
        } else if offset < 0 {
            let moved = before.suffix(-offset)
            before.removeLast(moved.count)
            after = moved + after
        }
    }
}

import Foundation
import Testing
@testable import KeyVox_iOS

/// Full-Screen Dictation's rules (ENGINEERING.md, Full-Screen Dictation): where each dictation
/// shows, where its text goes, and what keys tapped while dictating do, against a fake field and
/// a fake dictation wired as the keyboard wires them (`DictationDraftHarness`).
@MainActor
struct KeyboardFullScreenDictationTests {
    // MARK: - E1: the text goes in composed for the text around it

    @Test func e1MidSentenceSpacesBothSidesLowercasesAndDropsThePeriod() {
        let harness = DictationDraftHarness(text: "We met at the cafe yesterday.", caret: 13)

        harness.tapMic()
        harness.tapInsert()
        harness.dictation.deliver("Old town.")

        #expect(harness.document.text == "We met at the old town cafe yesterday.")
    }

    @Test func e1AddsTheSpaceAfterBeforeAWordAndNeverDoublesSpaces() {
        let before = DictationDraftHarness(text: "Hello world", caret: 6)
        before.tapMic()
        before.tapInsert()
        before.dictation.deliver("There.")
        #expect(before.document.text == "Hello there world")

        let after = DictationDraftHarness(text: "Hello world", caret: 5)
        after.tapMic()
        after.tapInsert()
        after.dictation.deliver("There ")
        #expect(after.document.text == "Hello there world")
    }

    @Test func e1NumberAfterTheCursorDropsThePeriod() {
        let harness = DictationDraftHarness(text: "We have 42 items", caret: 8)

        harness.tapMic()
        harness.tapInsert()
        harness.dictation.deliver("About.")

        #expect(harness.document.text == "We have about 42 items")
    }

    @Test func e1SentenceStartKeepsTheCapitalAndThePeriod() {
        let harness = DictationDraftHarness(text: "First one. Second one.", caret: 11)

        harness.tapMic()
        harness.tapInsert()
        harness.dictation.deliver("Middle one.")

        #expect(harness.document.text == "First one. Middle one. Second one.")
    }

    @Test func e1TranscriptReplacesTheFieldsSelection() {
        let harness = DictationDraftHarness(text: "Hello old friend")
        harness.document.select(6..<9)

        harness.tapMic()
        harness.tapInsert()
        harness.dictation.deliver("Dear.")

        #expect(harness.document.text == "Hello dear friend")
    }

    // MARK: - The panel: stop sends the text to the draft, ✓ inserts it

    @Test func panelShowsOnlyWhileTheDictationRuns() {
        let harness = DictationDraftHarness(text: "Hi")
        #expect(harness.flow.showsPanel == false)

        #expect(harness.tapMic() == .started)
        #expect(harness.flow.showsPanel)
        #expect(harness.tapStop() == .stopped)
        #expect(harness.flow.showsPanel)
        harness.dictation.deliver("Done.")

        #expect(harness.flow.showsPanel == false)
    }

    @Test func stopSendsTheTextToTheDraftAndLeavesTheFieldAlone() {
        let harness = DictationDraftHarness(text: "Field text", caret: 5)

        harness.dictateIntoDraft("Hello there.")

        #expect(harness.document.text == "Field text")
        #expect(harness.document.insertedTexts.isEmpty)
        #expect(harness.draft.isOpen)
        #expect(harness.draft.draft.text == "Hello there.")
        #expect(harness.draft.draft.caret == "Hello there.".utf16.count)
        #expect(harness.store.record?.text == "Hello there.")
    }

    @Test func checkMarkInsertsAtTheCursorWithoutTheDraft() {
        let harness = DictationDraftHarness(text: "Hello", caret: 5)

        harness.tapMic()
        #expect(harness.tapInsert() == .stopped)
        harness.dictation.deliver("World.")

        #expect(harness.document.text == "Hello world.")
        #expect(harness.draft.isOpen == false)
        #expect(harness.draft.hasDraft == false)
        #expect(harness.store.record == nil)
    }

    @Test func stopAddsToADraftKeptFromBeforeAtItsCaret() {
        let stored = KeyboardDraftRecord(draft: KeyboardDraft(text: "First part.", caret: 11), updatedAt: .now)
        let harness = DictationDraftHarness(text: "", stored: stored)
        #expect(harness.draft.isOpen == false)

        harness.dictateIntoDraft("Second part.")

        #expect(harness.draft.isOpen)
        #expect(harness.draft.draft.text == "First part. Second part.")
    }

    @Test func cancelOnThePanelDropsTheTextEverywhere() {
        let harness = DictationDraftHarness(text: "Keep", caret: 4)

        harness.tapMic()
        harness.flow.cancelTapped()
        harness.dictation.deliver("Gone.")

        #expect(harness.document.text == "Keep")
        #expect(harness.draft.hasDraft == false)
        #expect(harness.flow.showsPanel == false)
    }

    @Test func stopFromOutsideTheKeyboardSendsTheTextToTheDraft() {
        let harness = DictationDraftHarness(text: "Field")

        harness.tapMic()
        // The containing app or its Live Activity stops the recording.
        harness.dictation.state = .transcribing
        harness.dictation.deliver("From outside.")

        #expect(harness.document.text == "Field")
        #expect(harness.draft.draft.text == "From outside.")
    }

    // MARK: - Keys on the panel's row

    @Test func spaceWhileRecordingInsertsTheTextThenTheSpace() {
        let harness = DictationDraftHarness(text: "Hello", caret: 5)
        harness.tapMic()

        harness.tapKey(.space)
        #expect(harness.dictation.state == .transcribing)
        #expect(harness.dictation.stopCount == 1)
        harness.dictation.deliver("World.")

        #expect(harness.document.text == "Hello world. ")
        #expect(harness.draft.hasDraft == false)
    }

    @Test func returnWhileRecordingInsertsTheTextThenANewLine() {
        let harness = DictationDraftHarness(text: "Hello", caret: 5)
        harness.tapMic()

        harness.tapKey(.returnKey)
        harness.dictation.deliver("World.")

        #expect(harness.document.text == "Hello world.\n")
    }

    @Test func deleteWhileRecordingInsertsTheTextThenDeletesOnce() {
        let harness = DictationDraftHarness(text: "Hello", caret: 5)
        harness.tapMic()

        harness.tapKey(.delete)
        harness.dictation.deliver("World.")

        #expect(harness.document.text == "Hello world")
    }

    @Test func keysWhileTranscribingWaitAndActInOrderOncePerTap() {
        let harness = DictationDraftHarness(text: "Hello", caret: 5)
        harness.tapMic()
        harness.tapInsert()

        harness.tapKey(.delete)
        harness.tapKey(.delete)
        harness.tapKey(.space)
        #expect(harness.document.text == "Hello")
        harness.dictation.deliver("World.")

        #expect(harness.document.text == "Hello worl ")
        #expect(harness.releasedKeys.count == 1)
        #expect(harness.releasedKeys.first?.0 == [.delete, .delete, .space])
        #expect(harness.dictation.stopCount == 1)
    }

    @Test func keysAfterStopActInTheDraftWithTheText() {
        let harness = DictationDraftHarness(text: "Field", caret: 5)
        harness.tapMic()
        harness.tapStop()

        harness.tapKey(.space)
        harness.dictation.deliver("Draft text.")

        #expect(harness.document.text == "Field")
        #expect(harness.draft.draft.text == "Draft text. ")
    }

    @Test func keysStillActWhenNoTextComes() {
        let cancelled = DictationDraftHarness(text: "Hello", caret: 5)
        cancelled.tapMic()
        cancelled.tapInsert()
        cancelled.tapKey(.space)
        cancelled.flow.cancelTapped()
        #expect(cancelled.document.text == "Hello ")

        let silent = DictationDraftHarness(text: "Hello", caret: 5)
        silent.tapMic()
        silent.tapKey(.returnKey)
        silent.dictation.endWithoutSpeech()
        #expect(silent.document.text == "Hello\n")
    }

    @Test func keyWhileStartingCancelsTheStartAndActs() {
        let harness = DictationDraftHarness(text: "Hello", caret: 5)
        harness.dictation.startBehavior = .opensApp
        harness.tapMic()
        #expect(harness.dictation.state == .waitingForApp)

        harness.tapKey(.space)

        #expect(harness.dictation.cancelCount == 1)
        #expect(harness.document.text == "Hello ")
    }

    @Test func keysWithoutADictationActAtOnce() {
        let harness = DictationDraftHarness(text: "Hello", caret: 5)

        harness.tapKey(.space)

        #expect(harness.document.text == "Hello ")
        #expect(harness.releasedKeys.isEmpty)
    }

    // MARK: - E6: taps while transcribing and double taps

    @Test func e6TapWhileTranscribingIsIgnored() {
        let harness = DictationDraftHarness(text: "")
        harness.tapMic()
        harness.tapStop()

        #expect(harness.tapMic() == .ignored)
        #expect(harness.tapStop() == .ignored)
        #expect(harness.tapInsert() == .ignored)
        #expect(harness.dictation.startCount == 1)
    }

    @Test func e6SecondTapOfADoubleTapDoesNotStopTheNewDictation() {
        let harness = DictationDraftHarness(text: "")
        #expect(harness.flow.microphoneTapped() == .started)
        #expect(harness.flow.stopTapped() == .ignored)
        #expect(harness.dictation.state == .recording)
    }

    // MARK: - E8: a dictation started outside the keyboard

    @Test func e8DictationStartedOutsideShowsThePanelAndItsStopGoesToTheDraft() {
        let harness = DictationDraftHarness(text: "Hello")

        harness.dictation.state = .waitingForApp
        harness.dictation.state = .recording
        #expect(harness.flow.showsPanel)
        harness.tapStop()
        harness.dictation.deliver("World.")

        #expect(harness.document.text == "Hello")
        #expect(harness.draft.draft.text == "World.")
    }

    @Test func dictationRunningAsTheKeyboardComesBackShowsThePanel() {
        let harness = DictationDraftHarness(text: "Hello")
        harness.tapMic()

        harness.recreateKeyboard()

        #expect(harness.flow.showsPanel)
        harness.tapInsert()
        harness.dictation.deliver("World.")
        #expect(harness.document.text == "Hello world.")
    }

    // MARK: - E9: a start that fails

    @Test func e9FailedStartShowsWhyThenTheKeys() {
        let harness = DictationDraftHarness(text: "")
        harness.dictation.startBehavior = .fails

        harness.tapMic()
        #expect(harness.dictation.state == .dictationStartFailed)
        #expect(harness.flow.showsPanel)
        harness.dictation.state = .idle

        #expect(harness.flow.showsPanel == false)
        harness.dictation.startBehavior = .records
        #expect(harness.tapMic() == .started)
    }

    // MARK: - Off

    @Test func withFullScreenDictationOffTheMicrophoneInsertsAtTheCursorAsBefore() {
        let harness = DictationDraftHarness(text: "Hello", caret: 5, isEnabled: false)

        #expect(harness.tapMic() == .forwarded)
        #expect(harness.flow.showsPanel == false)
        #expect(harness.flow.keyTapped(.space) == false)
        harness.dictation.handleMicTap()
        harness.dictation.deliver("World.")

        #expect(harness.document.text == "Hello world.")
        #expect(harness.draft.hasDraft == false)
    }

    @Test func newDictationStartsCleanlyAfterInsert() {
        let harness = DictationDraftHarness(text: "", caret: 0)
        harness.dictateIntoDraft("First.")
        harness.insert()
        #expect(harness.document.text == "First.")
        #expect(harness.draft.isOpen == false)

        #expect(harness.tapMic() == .started)
        #expect(harness.flow.showsPanel)
        #expect(harness.flow.dictatesIntoDraft == false)
        harness.tapInsert()
        harness.dictation.deliver("Second.")

        #expect(harness.document.text == "First. Second.")
        #expect(harness.draft.hasDraft == false)
        #expect(harness.releasedKeys.isEmpty)
    }

    /// Against the real `KeyboardDictationController`: the panel's stop sends the text to the
    /// draft, and a tap while it is transcribed does nothing.
    @Test func realDictationControllerSendsTheStopToTheDraft() {
        let ipc = DraftTestIPC()
        let scheduler = DraftTestScheduler()
        let controller = KeyboardDictationController(
            ipcManager: ipc,
            scheduleAction: scheduler.schedule,
            openContainingApp: { _ in },
            startRecordingURL: nil
        )
        let clock = DraftTestBox<TimeInterval>(1_000)
        let draft = KeyboardDraftEditor(store: DraftTestStore(), scheduleAction: scheduler.schedule)
        let flow = KeyboardFullScreenDictation(dictation: controller, draft: draft, now: { clock.value })
        var lastState = controller.state
        controller.onStateChange = { newState in
            let oldState = lastState
            lastState = newState
            flow.dictationStateChanged(from: oldState, to: newState)
        }
        var destinations: [KeyboardFullScreenDictation.Destination] = []
        controller.onTranscriptionReady = { _ in
            destinations.append(flow.transcriptArrived())
        }
        controller.registerObservers()

        #expect(flow.microphoneTapped() == .started)
        #expect(controller.state == .recording)
        #expect(flow.showsPanel)
        clock.value += 1
        #expect(flow.stopTapped() == .stopped)
        #expect(controller.state == .transcribing)
        clock.value += 1
        #expect(flow.microphoneTapped() == .ignored)
        ipc.deliverTranscript("Hello.")

        #expect(destinations == [.draft])
        #expect(controller.state == .idle)
        #expect(flow.showsPanel == false)
        #expect(ipc.sendStartCommandCallCount == 1)
    }
}

import Foundation
import Testing
@testable import KeyVox_iOS

/// The smart microphone and Full-Screen Dictation (ENGINEERING.md, Full-Screen Dictation): a hold
/// to talk, a tap for the panel, where each dictation's text goes, what keys tapped while
/// dictating do, and the interruptions that send a dictation to the draft, against a fake field
/// and a fake dictation wired as the keyboard wires them (`DictationDraftHarness`).
@MainActor
struct KeyboardFullScreenDictationTests {
    // MARK: - E1: the text goes in composed for the text around it

    @Test func e1MidSentenceSpacesBothSidesLowercasesAndDropsThePeriod() {
        let harness = DictationDraftHarness(text: "We met at the cafe yesterday.", caret: 13)

        harness.tapMic()
        harness.tapStop()
        harness.dictation.deliver("Old town.")

        #expect(harness.document.text == "We met at the old town cafe yesterday.")
    }

    @Test func e1AddsTheSpaceAfterBeforeAWordAndNeverDoublesSpaces() {
        let before = DictationDraftHarness(text: "Hello world", caret: 6)
        before.tapMic()
        before.tapStop()
        before.dictation.deliver("There.")
        #expect(before.document.text == "Hello there world")

        let after = DictationDraftHarness(text: "Hello world", caret: 5)
        after.tapMic()
        after.tapStop()
        after.dictation.deliver("There ")
        #expect(after.document.text == "Hello there world")
    }

    @Test func e1NumberAfterTheCursorDropsThePeriod() {
        let harness = DictationDraftHarness(text: "We have 42 items", caret: 8)

        harness.tapMic()
        harness.tapStop()
        harness.dictation.deliver("About.")

        #expect(harness.document.text == "We have about 42 items")
    }

    @Test func e1SentenceStartKeepsTheCapitalAndThePeriod() {
        let harness = DictationDraftHarness(text: "First one. Second one.", caret: 11)

        harness.tapMic()
        harness.tapStop()
        harness.dictation.deliver("Middle one.")

        #expect(harness.document.text == "First one. Middle one. Second one.")
    }

    @Test func e1TranscriptReplacesTheFieldsSelection() {
        let harness = DictationDraftHarness(text: "Hello old friend")
        harness.document.select(6..<9)

        harness.tapMic()
        harness.tapStop()
        harness.dictation.deliver("Dear.")

        #expect(harness.document.text == "Hello dear friend")
    }

    // MARK: - The smart microphone: hold to talk, tap for the panel

    @Test func pressStartsRecordingAtOnceAndShowsNothingUntilItIsATapOrAHold() {
        let harness = DictationDraftHarness(text: "")

        #expect(harness.pressMic())

        #expect(harness.dictation.state == .recording)
        #expect(harness.flow.press == .undecided)
        #expect(harness.flow.showsPanel == false)
        #expect(harness.flow.isHolding == false)
        #expect(harness.scheduler.pendingCount == 1)
    }

    @Test func liftBeforeTheThresholdIsATapThatShowsThePanel() {
        let harness = DictationDraftHarness(text: "")

        harness.pressMic()
        harness.releaseMic()

        #expect(harness.flow.showsPanel)
        #expect(harness.flow.isHolding == false)
        #expect(harness.dictation.state == .recording)
        // The threshold's timer no longer turns it into a hold.
        harness.scheduler.runAll()
        #expect(harness.flow.isHolding == false)
        #expect(harness.flow.showsPanel)
    }

    @Test func holdPastTheThresholdKeepsTheKeysAndReleaseInsertsAtTheCursor() {
        let harness = DictationDraftHarness(text: "Hello", caret: 5)

        harness.holdMic()
        #expect(KeyboardFullScreenDictation.holdThreshold == 0.35)
        #expect(harness.flow.isHolding)
        #expect(harness.flow.showsPanel == false)
        harness.releaseMic()
        #expect(harness.dictation.state == .transcribing)
        #expect(harness.flow.isHolding == false)
        harness.dictation.deliver("World.")

        #expect(harness.document.text == "Hello world.")
        #expect(harness.draft.hasDraft == false)
        #expect(harness.flow.isRunning == false)
    }

    @Test func holdInsertsWhereTheCursorIsAtRelease() {
        let harness = DictationDraftHarness(text: "One two", caret: 7)

        harness.holdMic()
        // The cursor moves while holding: no interruption, the text goes where it is.
        harness.document.moveCaret(to: 3)
        harness.advance()
        harness.advance()
        harness.hostReportsChange()
        harness.releaseMic()
        harness.dictation.deliver("And.")

        #expect(harness.flow.wasInterrupted == false)
        #expect(harness.document.text == "One and two")
        #expect(harness.draft.hasDraft == false)
    }

    @Test func slidingOffTheHeldMicrophoneCancels() {
        let harness = DictationDraftHarness(text: "Keep", caret: 4)

        harness.holdMic()
        harness.releaseMic(inside: false)

        #expect(harness.dictation.cancelCount == 1)
        #expect(harness.dictation.state == .idle)
        #expect(harness.document.text == "Keep")
        #expect(harness.flow.isRunning == false)
    }

    @Test func pressWithFullScreenDictationOffStartsNothingAndTheTapWorksAsBefore() {
        let harness = DictationDraftHarness(text: "Hello", caret: 5, isEnabled: false)

        #expect(harness.pressMic() == false)
        #expect(harness.dictation.state == .idle)
        harness.releaseMic()

        #expect(harness.dictation.state == .recording)
        #expect(harness.flow.showsPanel == false)
    }

    // MARK: - The panel: ■ inserts at the cursor, → Draft sends the text to the draft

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

    @Test func stopInsertsAtTheCursor() {
        let harness = DictationDraftHarness(text: "Hello", caret: 5)

        harness.pressMic()
        harness.releaseMic()
        #expect(harness.tapStop() == .stopped)
        harness.dictation.deliver("World.")

        #expect(harness.document.text == "Hello world.")
        #expect(harness.draft.isOpen == false)
        #expect(harness.draft.hasDraft == false)
        #expect(harness.store.record == nil)
    }

    @Test func draftButtonSendsTheTextToTheDraftAndLeavesTheFieldAlone() {
        let harness = DictationDraftHarness(text: "Field text", caret: 5)

        harness.pressMic()
        harness.releaseMic()
        #expect(harness.tapDraft() == .stopped)
        harness.dictation.deliver("Hello there.")

        #expect(harness.document.text == "Field text")
        #expect(harness.document.insertedTexts.isEmpty)
        #expect(harness.draft.isOpen)
        #expect(harness.draft.draft.text == "Hello there.")
        #expect(harness.draft.notice == nil)
        #expect(harness.store.record?.text == "Hello there.")
    }

    @Test func draftButtonAddsToADraftKeptFromBeforeAtItsCaret() {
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

    @Test func stopFromOutsideTheKeyboardInsertsAtTheCursor() {
        let harness = DictationDraftHarness(text: "Field", caret: 5)

        harness.tapMic()
        // The containing app or its Live Activity stops the recording.
        harness.dictation.state = .transcribing
        harness.dictation.deliver("From outside.")

        #expect(harness.document.text == "Field from outside.")
        #expect(harness.draft.hasDraft == false)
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
        harness.tapStop()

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

    @Test func keysAfterTheDraftButtonActInTheDraftWithTheText() {
        let harness = DictationDraftHarness(text: "Field", caret: 5)
        harness.tapMic()
        harness.tapDraft()

        harness.tapKey(.space)
        harness.dictation.deliver("Draft text.")

        #expect(harness.document.text == "Field")
        #expect(harness.draft.draft.text == "Draft text. ")
    }

    @Test func keysStillActWhenNoTextComes() {
        let cancelled = DictationDraftHarness(text: "Hello", caret: 5)
        cancelled.tapMic()
        cancelled.tapStop()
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

    // MARK: - Interruptions: the text goes to the draft, never into the field

    /// A dictation from the panel on "We met at the cafe." whose field `change` changes, after
    /// stopping with ■ first when `afterStop`.
    private func interrupted(afterStop: Bool = false, by change: (DraftTestDocument) -> Void) -> DictationDraftHarness {
        let harness = DictationDraftHarness(text: "We met at the cafe.", caret: 13)
        harness.pressMic()
        harness.releaseMic()
        if afterStop {
            harness.tapStop()
        }
        harness.advance()
        harness.advance()
        change(harness.document)
        harness.hostReportsChange()
        return harness
    }

    private func expectInDraft(
        _ harness: DictationDraftHarness,
        fieldText: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(harness.flow.wasInterrupted, sourceLocation: sourceLocation)
        #expect(harness.dictation.state == .transcribing, sourceLocation: sourceLocation)
        harness.dictation.deliver("Old town.")
        #expect(harness.document.text == fieldText, sourceLocation: sourceLocation)
        #expect(harness.document.insertedTexts.isEmpty, sourceLocation: sourceLocation)
        #expect(harness.draft.isOpen, sourceLocation: sourceLocation)
        #expect(harness.draft.draft.text == "Old town.", sourceLocation: sourceLocation)
        #expect(harness.draft.notice == .dictationInterrupted, sourceLocation: sourceLocation)
    }

    @Test func cursorMovedWhileRecordingStopsAndSendsTheTextToTheDraft() {
        let harness = interrupted { $0.moveCaret(to: 2) }
        #expect(harness.dictation.stopCount == 1)
        expectInDraft(harness, fieldText: "We met at the cafe.")
    }

    @Test func selectionWhileRecordingSendsTheTextToTheDraft() {
        let harness = interrupted { $0.select(3..<6) }
        expectInDraft(harness, fieldText: "We met at the cafe.")
    }

    @Test func anotherFieldWhileRecordingSendsTheTextToTheDraft() {
        // The same text in another field: only the document tells them apart.
        let harness = interrupted { $0.identifier = UUID() }
        expectInDraft(harness, fieldText: "We met at the cafe.")
    }

    @Test func textChangedByTheHostWhileRecordingSendsTheTextToTheDraft() {
        let harness = interrupted { $0.replaceText("We met at the cafe. Sent from my phone", caret: 13) }
        expectInDraft(harness, fieldText: "We met at the cafe. Sent from my phone")
    }

    @Test func cursorMovedWhileTranscribingAfterStopSendsTheTextToTheDraft() {
        let harness = interrupted(afterStop: true) { $0.moveCaret(to: 0) }
        #expect(harness.dictation.stopCount == 1)
        expectInDraft(harness, fieldText: "We met at the cafe.")
    }

    @Test func keysAfterAnInterruptionActInTheDraft() {
        let harness = interrupted { $0.moveCaret(to: 0) }

        harness.tapKey(.space)
        harness.dictation.deliver("Old town.")

        #expect(harness.document.text == "We met at the cafe.")
        #expect(harness.draft.draft.text == "Old town. ")
    }

    @Test func reportWithoutAChangeDoesNotInterrupt() {
        let harness = DictationDraftHarness(text: "Hello", caret: 5)
        harness.tapMic()
        harness.advance()
        harness.advance()

        harness.hostReportsChange()
        harness.tapStop()
        harness.dictation.deliver("World.")

        #expect(harness.flow.wasInterrupted == false)
        #expect(harness.document.text == "Hello world.")
    }

    @Test func keyboardsOwnEditsDoNotInterrupt() {
        let harness = DictationDraftHarness(text: "Hello", caret: 5)
        harness.tapMic()
        // The keyboard types into the field, which the host reports right after.
        harness.flow.noteFieldEdited()
        harness.document.insertText("!")
        harness.hostReportsChange()
        #expect(harness.flow.wasInterrupted == false)
        // A host that reports it late, within the grace, still counts it as the keyboard's.
        harness.flow.noteFieldEdited()
        harness.document.insertText("?")
        harness.clock.value += KeyboardFullScreenDictation.ownEditGrace / 2
        harness.hostReportsChange()
        #expect(harness.flow.wasInterrupted == false)

        harness.tapStop()
        harness.dictation.deliver("World.")
        #expect(harness.document.text == "Hello!? World.")
    }

    @Test func keyboardsInsertAndReleasedKeysDoNotInterruptTheNextDictation() {
        let harness = DictationDraftHarness(text: "Hello", caret: 5)
        harness.tapMic()
        harness.tapStop()
        harness.tapKey(.space)
        harness.dictation.deliver("World.")
        #expect(harness.document.text == "Hello world. ")

        // The next dictation begins at once, and the host reports the edits only then.
        harness.tapMic()
        harness.hostReportsChange()
        harness.tapStop()
        harness.dictation.deliver("Again.")

        #expect(harness.flow.wasInterrupted == false)
        #expect(harness.document.text == "Hello world. Again.")
        #expect(harness.draft.hasDraft == false)
    }

    @Test func fieldNotYetReadableTakesItsFirstReadingAsTheStart() {
        let harness = DictationDraftHarness(text: "Hello", caret: 5)
        let isReadable = DraftTestBox(false)
        let document = harness.document
        harness.flow.readField = { isReadable.value ? document.snapshot : nil }
        harness.tapMic()
        harness.advance()
        harness.advance()

        isReadable.value = true
        harness.hostReportsChange()
        #expect(harness.flow.wasInterrupted == false)
        harness.document.moveCaret(to: 1)
        harness.hostReportsChange()

        #expect(harness.flow.wasInterrupted)
    }

    // MARK: - E6: taps while transcribing and double taps

    @Test func e6TapWhileTranscribingIsIgnored() {
        let harness = DictationDraftHarness(text: "")
        harness.tapMic()
        harness.tapStop()

        #expect(harness.tapMic() == .ignored)
        #expect(harness.tapStop() == .ignored)
        #expect(harness.tapDraft() == .ignored)
        #expect(harness.dictation.startCount == 1)
    }

    @Test func e6SecondTapOfADoubleTapDoesNotStopTheNewDictation() {
        let harness = DictationDraftHarness(text: "")
        #expect(harness.flow.microphoneTapped() == .started)
        #expect(harness.flow.stopTapped() == .ignored)
        #expect(harness.dictation.state == .recording)

        let pressed = DictationDraftHarness(text: "")
        #expect(pressed.flow.microphonePressed())
        _ = pressed.flow.microphoneReleased(inside: true)
        #expect(pressed.flow.stopTapped() == .ignored)
        #expect(pressed.flow.microphonePressed() == false)
        #expect(pressed.dictation.state == .recording)
    }

    // MARK: - E8: a dictation started outside the keyboard

    @Test func e8DictationStartedOutsideShowsThePanelAndItsStopInsertsAtTheCursor() {
        let harness = DictationDraftHarness(text: "Hello")

        harness.dictation.state = .waitingForApp
        harness.dictation.state = .recording
        #expect(harness.flow.showsPanel)
        harness.tapStop()
        harness.dictation.deliver("World.")

        #expect(harness.document.text == "Hello world.")
        #expect(harness.draft.hasDraft == false)
    }

    @Test func dictationRunningAsTheKeyboardComesBackShowsThePanel() {
        let harness = DictationDraftHarness(text: "Hello")
        harness.tapMic()

        harness.recreateKeyboard()

        #expect(harness.flow.showsPanel)
        harness.tapStop()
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
        harness.tapStop()
        harness.dictation.deliver("Second.")

        #expect(harness.document.text == "First. Second.")
        #expect(harness.draft.hasDraft == false)
        #expect(harness.releasedKeys.isEmpty)
    }

    /// Against the real `KeyboardDictationController`: the panel's → Draft sends the text to the
    /// draft, its stop to the field, and a tap while it is transcribed does nothing.
    @Test func realDictationControllerSendsEachStopWhereItSays() {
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
        let flow = KeyboardFullScreenDictation(dictation: controller, draft: draft, now: { clock.value }, scheduleAction: scheduler.schedule)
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
        #expect(flow.draftTapped() == .stopped)
        #expect(controller.state == .transcribing)
        clock.value += 1
        #expect(flow.microphoneTapped() == .ignored)
        ipc.deliverTranscript("Hello.")

        clock.value += 1
        #expect(flow.microphonePressed())
        _ = flow.microphoneReleased(inside: true)
        clock.value += 1
        #expect(flow.stopTapped() == .stopped)
        ipc.deliverTranscript("Again.")

        #expect(destinations == [.draft, .field])
        #expect(controller.state == .idle)
        #expect(flow.showsPanel == false)
        #expect(ipc.sendStartCommandCallCount == 2)
    }
}

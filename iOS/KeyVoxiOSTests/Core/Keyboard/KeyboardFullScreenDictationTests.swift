import Foundation
import Testing
@testable import KeyVox_iOS

/// Full-Screen Dictation's text rules (ENGINEERING.md, Full-Screen Dictation), one test or more
/// per rule, against a fake text field that can truncate the text it shows and rewrite what is
/// typed, as hosts do.
@MainActor
struct KeyboardFullScreenDictationTests {
    // MARK: - E1: cursor in the middle of text

    @Test func e1MidSentenceSpacesBothSidesLowercasesAndDropsThePeriod() {
        let harness = Harness(text: "We met at the cafe yesterday.", caret: 13)

        harness.dictate("Old town.")

        #expect(harness.document.text == "We met at the old town cafe yesterday.")
    }

    @Test func e1AddsTheSpaceAfterBeforeAWord() {
        let harness = Harness(text: "Hello world", caret: 6)

        harness.dictate("There.")

        #expect(harness.document.text == "Hello there world")
    }

    @Test func e1NeverDoublesSpaces() {
        let harness = Harness(text: "Hello world", caret: 5)

        harness.dictate("There ")

        #expect(harness.document.text == "Hello there world")
        #expect(!harness.document.text.contains("  "))
    }

    @Test func e1KeepsCapitalsTheCapitalizationKeeps() {
        let pronoun = Harness(text: "Yesterday went home.", caret: 9)
        pronoun.dictate("I.")
        #expect(pronoun.document.text == "Yesterday I went home.")

        // A name from the user's dictionary.
        let name = Harness(text: "We flew to today.", caret: 10)
        name.dictate("Paris.")
        #expect(name.document.text == "We flew to Paris today.")
    }

    @Test func e1NumberAfterTheCursorDropsThePeriod() {
        let harness = Harness(text: "We have 42 items", caret: 8)

        harness.dictate("About.")

        #expect(harness.document.text == "We have about 42 items")
    }

    @Test func e1SentenceStartKeepsTheCapitalAndThePeriodBeforeANewSentence() {
        let harness = Harness(text: "First one. Second one.", caret: 11)

        harness.dictate("Middle one.")

        #expect(harness.document.text == "First one. Middle one. Second one.")
    }

    @Test func e1LiveWordsFollowTheSameRules() {
        let harness = Harness(text: "We met at the cafe yesterday.", caret: 13, typesWhileSpeaking: true)
        harness.tapMic()

        harness.speak("Old town.")
        #expect(harness.document.text == "We met at the old town cafe yesterday.")

        harness.document.resetCounts()
        harness.stopAndDeliver("Old town.")
        #expect(harness.document.text == "We met at the old town cafe yesterday.")
        #expect(harness.document.deleteCount == 0)
        #expect(harness.document.insertedTexts.isEmpty)
    }

    // MARK: - E2: a selection is dictated over

    @Test func e2TranscriptReplacesTheSelection() {
        let harness = Harness(text: "I like green apples.", selection: 7..<12)

        harness.dictate("Red.")

        #expect(harness.document.text == "I like red apples.")
    }

    @Test func e2FirstWordsReplaceTheSelectionAndTheTranscriptReplacesThem() {
        let harness = Harness(text: "I like green apples.", selection: 7..<12, typesWhileSpeaking: true)
        harness.tapMic()

        harness.speak("Bright red")
        #expect(harness.document.text == "I like bright red apples.")

        harness.stopAndDeliver("Bright red.")
        #expect(harness.document.text == "I like bright red apples.")
    }

    @Test func e2CancelPutsTheSelectedTextBack() {
        let harness = Harness(text: "I like green apples.", selection: 7..<12, typesWhileSpeaking: true)
        harness.tapMic()
        harness.speak("Bright red")

        harness.fullScreen.cancelTapped()

        #expect(harness.document.text == "I like green apples.")
        #expect(harness.dictation.cancelCount == 1)
    }

    @Test func e2NoSpeechPutsTheSelectedTextBack() {
        let harness = Harness(text: "I like green apples.", selection: 7..<12, typesWhileSpeaking: true)
        harness.tapMic()
        harness.speak("Bright red")

        harness.dictation.state = .idle

        #expect(harness.document.text == "I like green apples.")
    }

    @Test func e2EmptyTranscriptPutsTheSelectedTextBack() {
        let harness = Harness(text: "I like green apples.", selection: 7..<12, typesWhileSpeaking: true)
        harness.tapMic()
        harness.speak("Bright red")

        harness.stopAndDeliver("")

        #expect(harness.document.text == "I like green apples.")
        #expect(harness.endings == [.nothingInserted])
    }

    @Test func e2SelectionTheHostDoesNotReportCountsAsACursor() {
        let harness = Harness(text: "I like green apples.", selection: 7..<12, typesWhileSpeaking: true)
        harness.document.reportsSelection = false
        harness.tapMic()

        #expect(harness.fullScreen.session.record?.live?.anchor.selectedText == nil)
        harness.speak("Red")
        harness.stopAndDeliver("Red.")

        #expect(harness.document.text == "I like red apples.")
        #expect(harness.dictation.cancelCount == 0)
    }

    // MARK: - E3: the field changes during the dictation

    @Test func e3CursorMoveStopsTypeWhileSpeaking() {
        let harness = Harness.typingAtTheEnd()

        harness.document.moveCaret(to: 5)
        harness.fieldChanged()

        harness.expectStoppedKeepingTheWords()
    }

    @Test func e3SelectionStopsTypeWhileSpeaking() {
        let harness = Harness.typingAtTheEnd()

        harness.document.select(0..<5)
        harness.fieldChanged()

        harness.expectStoppedKeepingTheWords()
    }

    @Test func e3FieldSwitchStopsTypeWhileSpeaking() {
        let harness = Harness.typingAtTheEnd()

        harness.documentID.value = UUID()
        harness.fieldChanged()

        harness.expectStoppedKeepingTheWords()
    }

    @Test func e3HostChangingTheTextStopsTypeWhileSpeaking() {
        let harness = Harness.typingAtTheEnd()

        harness.document.replace(0..<5, with: "Howdy")
        harness.fieldChanged()

        #expect(harness.dictation.cancelCount == 1)
        #expect(harness.fullScreen.notice == .stoppedTextMoved)
        #expect(harness.document.text == "Howdy world. This is new")
    }

    @Test func e3MoveWhileTranscribingStopsBeforeTheTranscript() {
        let harness = Harness.typingAtTheEnd()
        harness.tapMic()
        #expect(harness.dictation.state == .transcribing)

        harness.document.moveCaret(to: 5)
        harness.fieldChanged()
        harness.dictation.deliver("This is new.")

        harness.expectStoppedKeepingTheWords()
    }

    @Test func e3CheckRightBeforeTheTranscriptCatchesAMoveNoHostReported() {
        let harness = Harness.typingAtTheEnd()
        harness.document.moveCaret(to: 5)

        harness.stopAndDeliver("This is new.")

        #expect(harness.endings == [.stoppedWithoutInserting])
        #expect(harness.fullScreen.notice == .stoppedTextMoved)
        #expect(harness.document.text == "Hello world. This is new")
    }

    @Test func e3CheckBeforeTheNextWordsCatchesAMoveNoHostReported() {
        let harness = Harness.typingAtTheEnd()
        harness.document.moveCaret(to: 5)

        harness.speak("This is newer")

        harness.expectStoppedKeepingTheWords()
    }

    @Test func e3OwnEditsDoNotStopTheDictation() {
        let harness = Harness.typingAtTheEnd()
        // The host reports the dictation's own edit, at once and later.
        harness.fullScreen.fieldChanged()
        harness.fieldChanged()
        harness.speak("This is newer")
        harness.fieldChanged()

        #expect(harness.dictation.cancelCount == 0)
        #expect(harness.document.text == "Hello world. This is newer")
    }

    @Test func e3WithoutTypeWhileSpeakingTheTranscriptGoesWhereTheCursorIs() {
        let moved = Harness(text: "Hello world.")
        moved.tapMic()
        moved.document.moveCaret(to: 5)
        moved.fieldChanged()
        moved.stopAndDeliver("There.")
        #expect(moved.document.text == "Hello there world.")

        let selected = Harness(text: "Hello world.")
        selected.tapMic()
        selected.document.select(6..<11)
        selected.fieldChanged()
        selected.stopAndDeliver("Earth.")
        #expect(selected.document.text == "Hello earth.")

        let switched = Harness(text: "Hello world.")
        switched.tapMic()
        switched.documentID.value = UUID()
        switched.document.replaceAll(with: "Other field")
        switched.fieldChanged()
        switched.stopAndDeliver("Yes.")
        #expect(switched.document.text == "Other field yes.")

        let rewritten = Harness(text: "Hello world.")
        rewritten.tapMic()
        rewritten.document.replace(0..<5, with: "Howdy")
        rewritten.fieldChanged()
        rewritten.stopAndDeliver("Bye.")
        #expect(rewritten.document.text == "Howdy world. Bye.")

        for harness in [moved, selected, switched, rewritten] {
            #expect(harness.dictation.cancelCount == 0)
            #expect(harness.endings.count == 1)
        }
    }

    @Test func newDictationStartsCleanlyAfterAStop() {
        let harness = Harness.typingAtTheEnd()
        harness.document.moveCaret(to: 5)
        harness.fieldChanged()
        #expect(harness.dictation.state == .idle)

        #expect(harness.tapMic() == .started)
        #expect(harness.dictation.state == .recording)
        #expect(harness.fullScreen.notice == nil)
        harness.speak("Big")
        harness.stopAndDeliver("Big.")

        #expect(harness.document.text == "Hello big world. This is new")
        #expect(harness.endings.count == 1)
    }

    /// Problem (b): moving the cursor during a Type While Speaking dictation left it recording,
    /// so the next tap, meant to start at the new cursor, stopped the old recording, the tap after
    /// landed while it was transcribed, which the dictation controller drops, and the old
    /// transcript went in at the new cursor next to the words already typed. Run here against the
    /// real `KeyboardDictationController`.
    @Test func reproducesTheMidTextStartWithTheRealDictationController() {
        let harness = RealDictationHarness(text: "Hello world.")

        #expect(harness.fullScreen.micTapped() == .started)
        #expect(harness.controller.state == .recording)
        harness.speak("This is new")
        #expect(harness.document.text == "Hello world. This is new")

        // The trap: a tap while the recording is transcribed does nothing.
        let raw = RealDictationHarness(text: "")
        raw.controller.handleMicTap()
        raw.controller.handleMicTap()
        #expect(raw.controller.state == .transcribing)
        raw.controller.handleMicTap()
        #expect(raw.controller.state == .transcribing)
        #expect(raw.ipc.sendStartCommandCallCount == 1)

        // Moving the cursor now stops the dictation, so the next tap starts a new one there.
        harness.document.moveCaret(to: 5)
        harness.fieldChanged()
        #expect(harness.ipc.sendCancelCommandCallCount == 1)
        #expect(harness.controller.state == .idle)

        harness.advance()
        #expect(harness.fullScreen.micTapped() == .started)
        #expect(harness.controller.state == .recording)
        #expect(harness.ipc.sendStartCommandCallCount == 2)
        harness.speak("Big")
        harness.advance()
        #expect(harness.fullScreen.micTapped() == .stopped)
        harness.advance()
        #expect(harness.fullScreen.micTapped() == .ignored)
        harness.ipc.deliverTranscript("Big.")

        #expect(harness.document.text == "Hello big world. This is new")
        #expect(harness.controller.state == .idle)
    }

    // MARK: - E4: the keyboard goes away during the dictation

    @Test func e4RecreatedKeyboardContinuesInTheSameField() {
        let harness = Harness.typingAtTheEnd()

        harness.recreateKeyboard()
        #expect(harness.fullScreen.showsSession)
        harness.fullScreen.fieldArrived(rescuedTranscript: nil)
        harness.document.resetCounts()
        harness.speak("This is newer")
        #expect(harness.document.deleteCount == 0)
        harness.stopAndDeliver("This is newer.")

        #expect(harness.document.text == "Hello world. This is newer.")
        #expect(harness.dictation.cancelCount == 0)
    }

    @Test func e4RecreatedKeyboardInAnotherFieldStops() {
        let harness = Harness.typingAtTheEnd()
        let otherField = FakeTextDocument(text: "Something else")

        harness.recreateKeyboard(document: otherField)
        harness.fullScreen.fieldArrived(rescuedTranscript: nil)
        harness.dictation.deliver("This is new.")

        #expect(harness.dictation.cancelCount == 1)
        #expect(otherField.text == "Something else")
    }

    @Test func e4ColdStartKeepsWorkingInTheSameField() {
        let harness = Harness(text: "Hello world.", typesWhileSpeaking: true)
        harness.dictation.startBehavior = .opensApp
        harness.tapMic()
        #expect(harness.dictation.state == .waitingForApp)
        harness.fullScreen.hostWillResignActive()

        harness.recreateKeyboard(appState: .recording)
        harness.fullScreen.fieldArrived(rescuedTranscript: nil)
        harness.speak("This is new")
        harness.stopAndDeliver("This is new.")

        #expect(harness.document.text == "Hello world. This is new.")
    }

    @Test func e4TranscriptFinishedInTheBackgroundReplacesTheWords() {
        let harness = Harness.typingAtTheEnd()

        harness.recreateKeyboard(appState: .idle)
        let ending = harness.fullScreen.fieldArrived(rescuedTranscript: "This is new, and more.")

        #expect(harness.document.text == "Hello world. This is new, and more.")
        guard case .inserted = ending else {
            Issue.record("expected the transcript to go in")
            return
        }
    }

    @Test func e4WordsWaitForATranscriptStillBeingFinished() {
        let harness = Harness.typingAtTheEnd()
        harness.recreateKeyboard(appState: .idle)
        #expect(harness.fullScreen.fieldArrived(rescuedTranscript: nil) == nil)
        #expect(harness.document.text == "Hello world. This is new")

        let ending = harness.fullScreen.rescuedTranscriptArrived("This is new.")

        #expect(harness.document.text == "Hello world. This is new.")
        #expect(ending != nil)
    }

    @Test func e4HostLeavingTheFrontKeepsTheWordsForTheTranscript() {
        let harness = Harness.typingAtTheEnd()

        harness.fullScreen.hostWillResignActive()
        harness.dictation.state = .idle
        #expect(harness.document.text == "Hello world. This is new")
        harness.fullScreen.hostDidBecomeActive()
        #expect(harness.fullScreen.showsPanel == false)
        let ending = harness.fullScreen.rescuedTranscriptArrived("This is new.")

        #expect(harness.document.text == "Hello world. This is new.")
        #expect(ending != nil)
    }

    @Test func e4SessionIsKeptInTheAppGroupAndDroppedWhenStale() {
        let suiteName = "KeyboardFullScreenDictationTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        var now = Date(timeIntervalSince1970: 1_000)
        let store = KeyboardDictationSessionStore(defaults: defaults, now: { now })
        let record = KeyboardDictationSessionRecord(
            startedAt: now,
            documentIdentifier: UUID(),
            live: KeyboardLiveDictationText(
                anchor: KeyboardDictationAnchor(before: "Hi ", after: "", selectedText: "there"),
                typedText: "you",
                hasTyped: true
            )
        )

        store.save(record)
        #expect(store.load() == record)

        now += KeyboardDictationSessionStore.maximumAge + 1
        #expect(store.load() == nil)

        store.save(nil)
        #expect(defaults.data(forKey: UserDefaultsKeys.keyboardDictationSession) == nil)
    }

    @Test func dictationStartedBeforeTheFieldIsHandedOverLeavesTheFieldUnread() {
        let harness = Harness(text: "Hello world.", typesWhileSpeaking: true, fieldArrives: false)

        #expect(harness.tapMic() == .started)
        harness.speak("This is new")

        #expect(harness.document.readCount == 0)
        #expect(harness.fullScreen.session.record?.live == nil)
        #expect(harness.document.text == "Hello world.")

        // Once the field is handed over, the transcript goes in at the cursor.
        harness.fullScreen.fieldArrived(rescuedTranscript: nil)
        harness.stopAndDeliver("This is new.")
        #expect(harness.document.text == "Hello world. This is new.")
    }

    // MARK: - E5: the transcript replaces the words typed

    @Test func e5TranscriptTypesOnlyTheEndThatDiffers() {
        let harness = Harness(text: "", typesWhileSpeaking: true)
        harness.tapMic()
        harness.speak("The quick brown fox")
        harness.document.resetCounts()

        harness.stopAndDeliver("The quick brown fox jumps.")

        #expect(harness.document.text == "The quick brown fox jumps.")
        #expect(harness.document.deleteCount == 0)
        #expect(harness.document.insertedTexts == [" jumps."])
    }

    @Test func e5DifferentTranscriptRewritesOnlyFromWhereItDiffers() {
        let harness = Harness(text: "", typesWhileSpeaking: true)
        harness.tapMic()
        harness.speak("Their going home")
        harness.document.resetCounts()

        harness.stopAndDeliver("They're going home.")

        #expect(harness.document.text == "They're going home.")
        #expect(harness.document.deleteCount == "ir going home".count)
    }

    @Test func e5EmptyTranscriptRemovesTheWords() {
        let harness = Harness(text: "Note: ", typesWhileSpeaking: true)
        harness.tapMic()
        harness.speak("Hello there")

        harness.stopAndDeliver("  ")

        #expect(harness.document.text == "Note: ")
    }

    // MARK: - E6: taps that do nothing

    @Test func e6TapWhileTranscribingIsIgnored() {
        let harness = Harness(text: "")
        #expect(harness.tapMic() == .started)
        #expect(harness.tapMic() == .stopped)

        #expect(harness.tapMic() == .ignored)
        #expect(harness.dictation.startCount == 1)
        #expect(harness.dictation.stopCount == 1)
    }

    @Test func e6SecondTapOfADoubleTapDoesNotStopTheNewDictation() {
        let harness = Harness(text: "")
        harness.tapMic()

        #expect(harness.fullScreen.micTapped() == .ignored)
        #expect(harness.dictation.state == .recording)
    }

    // MARK: - E7: the panel shows only while a dictation runs

    @Test func e7PanelShowsOnlyWhileTheDictationRuns() {
        let harness = Harness(text: "")
        #expect(harness.fullScreen.showsPanel == false)
        harness.tapMic()
        #expect(harness.fullScreen.showsSession)
        harness.stopAndDeliver("Hi.")
        #expect(harness.fullScreen.showsPanel == false)

        // A stop for a moved cursor shows its notice, then the keys.
        let stopped = Harness.typingAtTheEnd()
        stopped.document.moveCaret(to: 0)
        stopped.fieldChanged()
        #expect(stopped.fullScreen.showsPanel)
        stopped.scheduler.runAll()
        #expect(stopped.fullScreen.showsPanel == false)
    }

    // MARK: - E8: a dictation started outside the keyboard

    @Test func e8DictationStartedOutsideShowsThePanelWithoutTyping() {
        let harness = Harness(text: "Hello", typesWhileSpeaking: true)

        harness.dictation.state = .waitingForApp
        harness.dictation.state = .recording
        #expect(harness.fullScreen.showsSession)
        harness.speak("World")
        #expect(harness.document.text == "Hello")

        harness.dictation.state = .transcribing
        harness.dictation.deliver("World.")
        #expect(harness.document.text == "Hello world.")
        #expect(harness.fullScreen.showsPanel == false)
    }

    // MARK: - E9: a start that fails

    @Test func e9FailedStartShowsWhyThenTheKeyboard() {
        let harness = Harness(text: "")
        harness.dictation.startBehavior = .fails

        harness.tapMic()
        #expect(harness.dictation.state == .dictationStartFailed)
        #expect(harness.fullScreen.showsSession)
        harness.dictation.state = .idle

        #expect(harness.fullScreen.showsPanel == false)
        harness.dictation.startBehavior = .records
        #expect(harness.tapMic() == .started)
    }

    // MARK: - Hosts

    @Test func hostShowingLittleTextStillCountsTheWordsAsInPlace() {
        let text = String(repeating: "word ", count: 40)
        let harness = Harness(text: text, typesWhileSpeaking: true)
        harness.document.beforeLimit = 30
        harness.tapMic()

        harness.speak("Alpha beta gamma delta epsilon zeta")
        harness.speak("Alpha beta gamma delta epsilon zeta eta")
        harness.stopAndDeliver("Alpha beta gamma delta epsilon zeta eta.")

        #expect(harness.document.text == text + "alpha beta gamma delta epsilon zeta eta.")
        #expect(harness.dictation.cancelCount == 0)
    }

    @Test func hostCurlingQuotesKeepsTheDictation() {
        let harness = Harness(text: "", typesWhileSpeaking: true)
        harness.document.rewrite = { $0.replacingOccurrences(of: "'", with: "\u{2019}") }
        harness.tapMic()

        harness.speak("I don't know")
        harness.speak("I don't know why")
        harness.stopAndDeliver("I don't know why.")

        #expect(harness.document.text == "I don\u{2019}t know why.")
        #expect(harness.dictation.cancelCount == 0)
    }

    @Test func hostRewritingTheWordsStopsWithoutDuplicates() {
        let harness = Harness(text: "", typesWhileSpeaking: true)
        harness.document.rewrite = { $0.replacingOccurrences(of: "teh", with: "the") }
        harness.tapMic()

        harness.speak("Teh cat teh dog")
        harness.speak("Teh cat teh dog sat")
        harness.dictation.deliver("The cat, the dog sat.")

        #expect(harness.dictation.cancelCount == 1)
        #expect(harness.document.text == "Teh cat the dog")
    }

    @Test func placementComparesOnlyWhatTheHostShows() {
        let live = KeyboardLiveDictationText(
            anchor: KeyboardDictationAnchor(before: "The start of a long note. ", after: " and more", selectedText: nil),
            typedText: "Typed words",
            hasTyped: true
        )
        #expect(KeyboardDictationPlacement.matches(live, before: "a long note. Typed words", after: " and", selectedText: nil))
        #expect(KeyboardDictationPlacement.matches(live, before: "Typed words", after: " and more text", selectedText: ""))
        #expect(KeyboardDictationPlacement.matches(live, before: "Other note. Typed words", after: " and more", selectedText: nil) == false)
        #expect(KeyboardDictationPlacement.matches(live, before: "a long note. Typed words", after: "", selectedText: nil) == false)
        #expect(KeyboardDictationPlacement.matches(live, before: "a long note. Typed words", after: " and more", selectedText: "words") == false)
        #expect(KeyboardDictationPlacement.matches(live, before: "a long note. Typed", after: " words and more", selectedText: nil) == false)
    }
}

// MARK: - Harnesses

private final class Box<Value> {
    var value: Value

    init(_ value: Value) {
        self.value = value
    }
}

/// Runs Full-Screen Dictation over a fake field and a fake dictation, as the keyboard's view
/// controller does.
@MainActor
private final class Harness {
    var document: FakeTextDocument
    let dictation: FakeDictation
    let store: MemorySessionStore
    let scheduler: SchedulerSpy
    let clock: Box<TimeInterval>
    let documentID: Box<UUID?>
    let settings: SessionsAndPanel.Settings
    private(set) var fullScreen: SessionsAndPanel
    private(set) var endings: [KeyboardDictationSessionController.Ending] = []

    init(
        text: String,
        caret: Int? = nil,
        selection: Range<Int>? = nil,
        typesWhileSpeaking: Bool = false,
        isFullScreenEnabled: Bool = true,
        fieldArrives: Bool = true
    ) {
        let document = FakeTextDocument(text: text, caret: caret)
        document.selection = selection
        let dictation = FakeDictation()
        let store = MemorySessionStore()
        let scheduler = SchedulerSpy()
        let clock = Box<TimeInterval>(1_000)
        let documentID = Box<UUID?>(UUID())
        self.document = document
        self.dictation = dictation
        self.store = store
        self.scheduler = scheduler
        self.clock = clock
        self.documentID = documentID
        settings = SessionsAndPanel.Settings(
            isFullScreenEnabled: isFullScreenEnabled,
            typesWhileSpeaking: typesWhileSpeaking
        )
        fullScreen = Self.makeFullScreen(
            document: document,
            dictation: dictation,
            store: store,
            scheduler: scheduler,
            clock: clock,
            documentID: documentID
        )
        wire()
        fullScreen.keyboardAppeared()
        fullScreen.dictationStateRead()
        if fieldArrives {
            fullScreen.fieldArrived(rescuedTranscript: nil)
        }
    }

    /// A dictation with Type While Speaking at the end of "Hello world.", its words typed.
    static func typingAtTheEnd(isFullScreenEnabled: Bool = true) -> Harness {
        let harness = Harness(text: "Hello world.", typesWhileSpeaking: true, isFullScreenEnabled: isFullScreenEnabled)
        harness.tapMic()
        harness.speak("This is new")
        #expect(harness.document.text == "Hello world. This is new")
        return harness
    }

    @discardableResult
    func tapMic() -> KeyboardDictationSessionCoordinator.MicTap {
        clock.value += 1
        return fullScreen.micTapped()
    }

    func speak(_ words: String) {
        clock.value += 1
        fullScreen.liveWordsRead(words)
    }

    func fieldChanged() {
        clock.value += 1
        fullScreen.fieldChanged()
    }

    /// Stops the recording and hands over its transcript.
    func stopAndDeliver(_ transcript: String) {
        if dictation.state == .recording {
            tapMic()
        }
        dictation.deliver(transcript)
    }

    /// Starts, stops, and hands over a transcript.
    func dictate(_ transcript: String) {
        tapMic()
        stopAndDeliver(transcript)
    }

    /// The keyboard is torn down and created again in `document` (the same field when nil), which
    /// takes a new identifier; the containing app's dictation is then in `appState`.
    func recreateKeyboard(document newDocument: FakeTextDocument? = nil, appState: KeyboardState? = nil) {
        if let newDocument {
            document = newDocument
        }
        documentID.value = UUID()
        fullScreen = Self.makeFullScreen(
            document: document,
            dictation: dictation,
            store: store,
            scheduler: scheduler,
            clock: clock,
            documentID: documentID
        )
        wire()
        fullScreen.keyboardAppeared()
        if let appState {
            dictation.state = appState
        }
        fullScreen.dictationStateRead()
    }

    func expectStoppedKeepingTheWords(sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(dictation.cancelCount == 1, sourceLocation: sourceLocation)
        #expect(dictation.state == .idle, sourceLocation: sourceLocation)
        #expect(fullScreen.notice == .stoppedTextMoved, sourceLocation: sourceLocation)
        #expect(fullScreen.transcriptReady("This is new.") == .stoppedWithoutInserting, sourceLocation: sourceLocation)
        #expect(document.text == "Hello world. This is new", sourceLocation: sourceLocation)
        #expect(fullScreen.session.isActive == false, sourceLocation: sourceLocation)
        scheduler.runAll()
        #expect(fullScreen.showsPanel == false, sourceLocation: sourceLocation)
    }

    private func wire() {
        fullScreen.configure(settings)
        let fullScreen = self.fullScreen
        dictation.onStateChange = { oldState, newState in
            fullScreen.dictationStateChanged(from: oldState, to: newState)
        }
        dictation.onTranscript = { [weak self] text in
            guard let self else { return }
            self.endings.append(fullScreen.transcriptReady(text))
        }
    }

    private static func makeFullScreen(
        document: FakeTextDocument,
        dictation: FakeDictation,
        store: MemorySessionStore,
        scheduler: SchedulerSpy,
        clock: Box<TimeInterval>,
        documentID: Box<UUID?>
    ) -> SessionsAndPanel {
        let textInput = KeyboardTextInputController(
            documentProxy: document,
            emitKeypress: {},
            shouldPreserveLeadingCapitalization: { $0.hasPrefix("Paris") }
        )
        return SessionsAndPanel(
            sessions: KeyboardDictationSessionCoordinator(
                dictation: dictation,
                session: KeyboardDictationSessionController(
                    textInputController: textInput,
                    store: store,
                    now: { Date(timeIntervalSince1970: clock.value) }
                ),
                now: { clock.value },
                documentIdentifier: { documentID.value }
            ),
            scheduleAction: scheduler.schedule
        )
    }
}

/// Full-Screen Dictation over the real `KeyboardDictationController`, with a containing app that
/// takes every command at once.
@MainActor
private final class RealDictationHarness {
    let document: FakeTextDocument
    let ipc: DictationIPCSpy
    let scheduler: SchedulerSpy
    let clock: Box<TimeInterval>
    let controller: KeyboardDictationController
    let fullScreen: SessionsAndPanel

    init(text: String) {
        let document = FakeTextDocument(text: text)
        let ipc = DictationIPCSpy()
        let scheduler = SchedulerSpy()
        let clock = Box<TimeInterval>(1_000)
        ipc.isSessionWarmValue = true
        let controller = KeyboardDictationController(
            ipcManager: ipc,
            scheduleAction: scheduler.schedule,
            openContainingApp: { _ in },
            startRecordingURL: nil
        )
        self.document = document
        self.ipc = ipc
        self.scheduler = scheduler
        self.clock = clock
        self.controller = controller
        let documentID = UUID()
        fullScreen = SessionsAndPanel(
            sessions: KeyboardDictationSessionCoordinator(
                dictation: controller,
                session: KeyboardDictationSessionController(
                    textInputController: KeyboardTextInputController(documentProxy: document, emitKeypress: {}),
                    store: MemorySessionStore()
                ),
                now: { clock.value },
                documentIdentifier: { documentID }
            ),
            scheduleAction: scheduler.schedule
        )
        fullScreen.configure(.init(isFullScreenEnabled: true, typesWhileSpeaking: true))
        fullScreen.keyboardAppeared()
        fullScreen.fieldArrived(rescuedTranscript: nil)
        let fullScreen = self.fullScreen
        var lastState = controller.state
        controller.onStateChange = { newState in
            let oldState = lastState
            lastState = newState
            fullScreen.dictationStateChanged(from: oldState, to: newState)
        }
        controller.onTranscriptionReady = { text in
            _ = fullScreen.transcriptReady(text)
        }
        controller.registerObservers()
    }

    func advance() {
        clock.value += 1
    }

    func speak(_ words: String) {
        advance()
        fullScreen.liveWordsRead(words)
    }

    func fieldChanged() {
        advance()
        fullScreen.fieldChanged()
    }
}

// MARK: - Fakes

/// The dictation sessions and Full-Screen Dictation's panel as the keyboard's view controller
/// drives them, behind one set of calls.
private final class SessionsAndPanel {
    struct Settings: Equatable {
        var isFullScreenEnabled = true
        var typesWhileSpeaking = false
    }

    let sessions: KeyboardDictationSessionCoordinator
    let panel: KeyboardFullScreenDictation
    /// The keys the session released to type, in order.
    private(set) var releasedKeys: [KeyboardKeyKind] = []
    var onKeysReleased: (([KeyboardKeyKind]) -> Void)?

    init(sessions: KeyboardDictationSessionCoordinator, scheduleAction: @escaping KeyboardActionScheduler) {
        self.sessions = sessions
        panel = KeyboardFullScreenDictation(sessions: sessions, scheduleAction: scheduleAction)
        sessions.onKeysReleased = { [weak self] keys in
            self?.releasedKeys += keys
            self?.onKeysReleased?(keys)
        }
    }

    var session: KeyboardDictationSessionController { sessions.session }
    var notice: KeyboardDictationOnlyStatus? { panel.notice }
    var showsPanel: Bool { panel.showsPanel }
    var showsSession: Bool { panel.showsSession }

    func configure(_ settings: Settings) {
        sessions.configure(.init(
            runsSessions: settings.isFullScreenEnabled || settings.typesWhileSpeaking,
            typesWhileSpeaking: settings.typesWhileSpeaking
        ))
        panel.configure(.init(isEnabled: settings.isFullScreenEnabled))
    }

    func micTapped() -> KeyboardDictationSessionCoordinator.MicTap { sessions.micTapped() }
    func cancelTapped() { sessions.cancelTapped() }
    func keyTapped(_ key: KeyboardKeyKind) -> Bool { sessions.keyTapped(key) }
    func liveWordsRead(_ words: String) { sessions.liveWordsRead(words) }
    func fieldChanged() { sessions.fieldChanged() }

    func transcriptReady(_ transcript: String) -> KeyboardDictationSessionController.Ending {
        sessions.transcriptReady(transcript)
    }

    func rescuedTranscriptArrived(_ transcript: String) -> KeyboardDictationSessionController.Ending? {
        sessions.rescuedTranscriptArrived(transcript)
    }

    @discardableResult
    func fieldArrived(
        rescuedTranscript: String?,
        hasPendingTranscript: Bool = false
    ) -> KeyboardDictationSessionController.Ending? {
        sessions.fieldArrived(rescuedTranscript: rescuedTranscript, hasPendingTranscript: hasPendingTranscript)
    }

    func keyboardAppeared() {
        sessions.keyboardAppeared()
        panel.keyboardAppeared()
    }

    func dictationStateRead() { panel.dictationStateRead() }
    func hostWillResignActive() { sessions.hostWillResignActive() }

    func hostDidBecomeActive() {
        sessions.hostDidBecomeActive()
        panel.hostDidBecomeActive()
    }

    func dictationStateChanged(from oldState: KeyboardState, to newState: KeyboardState) {
        sessions.dictationStateChanged(from: oldState, to: newState)
    }
}

/// A text field: the text, the cursor or the selection, and what the host shows and does.
private final class FakeTextDocument: KeyboardTextDocumentProxying {
    private var characters: [Character]
    var caret: Int
    var selection: Range<Int>?
    /// How much of the text before the cursor the host shows; all of it when nil.
    var beforeLimit: Int?
    /// Whether the host says what is selected.
    var reportsSelection = true
    /// How the host changes what is typed, as with smart quotes or its own corrections.
    var rewrite: ((String) -> String)?
    private(set) var deleteCount = 0
    private(set) var insertedTexts: [String] = []
    /// How often the text or the selection was read.
    private(set) var readCount = 0

    init(text: String, caret: Int? = nil) {
        characters = Array(text)
        self.caret = caret ?? text.count
    }

    var text: String { String(characters) }

    func resetCounts() {
        deleteCount = 0
        insertedTexts = []
    }

    func moveCaret(to offset: Int) {
        selection = nil
        caret = offset
    }

    func select(_ range: Range<Int>) {
        selection = range
        caret = range.lowerBound
    }

    func replace(_ range: Range<Int>, with text: String) {
        characters.replaceSubrange(range, with: Array(text))
        caret += text.count - range.count
    }

    func replaceAll(with text: String) {
        characters = Array(text)
        caret = characters.count
        selection = nil
    }

    var documentContextBeforeInput: String? {
        readCount += 1
        let before = String(characters[..<(selection?.lowerBound ?? caret)])
        guard let beforeLimit else { return before }
        return String(before.suffix(beforeLimit))
    }

    var documentContextAfterInput: String? {
        readCount += 1
        return String(characters[(selection?.upperBound ?? caret)...])
    }

    var hasText: Bool { !characters.isEmpty }

    var selectedText: String? {
        readCount += 1
        guard reportsSelection, let selection else { return nil }
        return String(characters[selection])
    }

    func insertText(_ text: String) {
        insertedTexts.append(text)
        let inserted = Array(rewrite?(text) ?? text)
        if let selection {
            characters.replaceSubrange(selection, with: inserted)
            caret = selection.lowerBound + inserted.count
            self.selection = nil
        } else {
            characters.insert(contentsOf: inserted, at: caret)
            caret += inserted.count
        }
        // A host correcting the words typed so far, as some do as each word ends.
        if let rewrite {
            let before = String(characters[..<caret])
            let rewritten = Array(rewrite(before))
            if rewritten.count == caret {
                characters.replaceSubrange(0..<caret, with: rewritten)
            }
        }
    }

    func deleteBackward() {
        deleteCount += 1
        if let selection {
            characters.removeSubrange(selection)
            caret = selection.lowerBound
            self.selection = nil
            return
        }
        guard caret > 0 else { return }
        characters.remove(at: caret - 1)
        caret -= 1
    }

    func adjustTextPosition(byCharacterOffset offset: Int) {
        caret = min(max(0, caret + offset), characters.count)
        selection = nil
    }
}

/// A dictation that starts, stops, and is cancelled as `KeyboardDictationController` does.
private final class FakeDictation: KeyboardDictationRunning {
    enum StartBehavior {
        /// The containing app records at once.
        case records
        /// The microphone opens KeyVox, which has yet to record.
        case opensApp
        /// The recording cannot start.
        case fails
    }

    var onStateChange: ((KeyboardState, KeyboardState) -> Void)?
    var onTranscript: ((String) -> Void)?
    var startBehavior = StartBehavior.records
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var cancelCount = 0

    var state: KeyboardState = .idle {
        didSet {
            onStateChange?(oldValue, state)
        }
    }

    func syncStateFromSharedState() {}

    func handleMicTap() {
        switch state {
        case .idle:
            startCount += 1
            switch startBehavior {
            case .records:
                state = .waitingForApp
                state = .recording
            case .opensApp:
                state = .waitingForApp
            case .fails:
                state = .dictationStartFailed
            }
        case .recording:
            stopCount += 1
            state = .transcribing
        default:
            break
        }
    }

    func handleCancelTap() {
        cancelCount += 1
        state = .idle
    }

    /// The transcript arrives, before the dictation goes idle; one arriving after it went idle is
    /// dropped.
    func deliver(_ transcript: String) {
        guard state != .idle else { return }
        onTranscript?(transcript)
        state = .idle
    }
}

private final class MemorySessionStore: KeyboardDictationSessionStoring {
    private var record: KeyboardDictationSessionRecord?

    func load() -> KeyboardDictationSessionRecord? {
        record
    }

    func save(_ record: KeyboardDictationSessionRecord?) {
        self.record = record
    }
}

private final class SchedulerSpy {
    private var actions: [(isCancelled: Box<Bool>, action: () -> Void)] = []

    func schedule(after delay: TimeInterval, action: @escaping () -> Void) -> KeyboardScheduledAction {
        let isCancelled = Box(false)
        actions.append((isCancelled, action))
        return KeyboardScheduledAction(cancel: { isCancelled.value = true })
    }

    func runAll() {
        let pending = actions
        actions = []
        for entry in pending where !entry.isCancelled.value {
            entry.action()
        }
    }
}

/// A containing app that records, transcribes, and cancels as soon as the keyboard asks.
private final class DictationIPCSpy: KeyboardDictationIPCManaging {
    var onRecordingStarted: (() -> Void)?
    var onRecordingStartFailed: (() -> Void)?
    var onTranscribingStarted: (() -> Void)?
    var onTranscriptionReady: ((String) -> Void)?
    var onNoSpeech: (() -> Void)?

    var isSessionWarmValue = false
    private var sharedState = KeyboardState.idle
    private(set) var sendStartCommandCallCount = 0
    private(set) var sendCancelCommandCallCount = 0

    func registerObservers() {}
    func unregisterObservers() {}

    func sendStartCommand() {
        sendStartCommandCallCount += 1
        sharedState = .recording
    }

    func sendStopCommand() {
        sharedState = .transcribing
    }

    func sendCancelCommand() {
        sendCancelCommandCallCount += 1
        sharedState = .idle
    }

    func deliverTranscript(_ text: String) {
        sharedState = .idle
        onTranscriptionReady?(text)
    }

    func clearRecordingStartFailure() {}
    func currentRecordingState() -> KeyboardState { sharedState }
    func reconciledRecordingStateIfNeeded() -> KeyboardState { sharedState }
    func currentTranscription() -> String? { nil }
    func isSessionWarm() -> Bool { isSessionWarmValue }
    func hasBluetoothAudioRoute() -> Bool { false }
    func hadRecentTTSPlayback() -> Bool { false }
}

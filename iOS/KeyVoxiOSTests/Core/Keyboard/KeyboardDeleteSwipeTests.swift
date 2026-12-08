import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import KeyVox_iOS

/// A finger sliding left from delete: when it starts, and how many words it deletes as it goes.
@MainActor
struct KeyboardDeleteSwipeTrackerTests {
    @Test func aSlideShorterThanTheStartDistanceStaysAPress() {
        let finger = TrackedDeleteFinger()

        #expect(finger.move(left: 6) == nil)
        #expect(finger.move(left: finger.tracker.startDistance - 0.5) == nil)
        #expect(finger.tracker.phase == .watching)
        #expect(finger.tracker.hasSwiped == false)
    }

    @Test func slidingLeftPastTheStartDistanceDeletesTheFirstWord() {
        let finger = TrackedDeleteFinger()

        #expect(finger.move(left: finger.tracker.startDistance) == .began(words: 1))
        #expect(finger.tracker.phase == .swiping)
        #expect(finger.tracker.hasSwiped)
    }

    @Test func aQuickFlickThatLandsFarStartsWithEveryWordItReached() {
        let finger = TrackedDeleteFinger()

        #expect(finger.move(left: 16 + 32 * 2) == .began(words: 3))
    }

    @Test func smallVerticalDriftStillStartsTheSwipe() {
        let finger = TrackedDeleteFinger()

        #expect(finger.move(left: 4, down: 6) == nil)
        #expect(finger.move(left: 20, down: -9) == .began(words: 1))
    }

    @Test func aClearlyVerticalMoveNeverStartsTheSwipe() {
        let finger = TrackedDeleteFinger()

        #expect(finger.move(left: 2, down: 20) == nil)
        #expect(finger.tracker.phase == .pressing)
        // Sliding left afterwards deletes no words: the finger is a press.
        #expect(finger.move(left: 80, down: 20) == nil)
        #expect(finger.move(left: 120, down: 0) == nil)
        #expect(finger.tracker.hasSwiped == false)
    }

    @Test func aSlideMoreUpThanLeftDoesNotStartTheSwipe() {
        let finger = TrackedDeleteFinger()

        #expect(finger.move(left: 16, down: -17) == nil)
        #expect(finger.tracker.phase == .pressing)
    }

    @Test func eachFurtherStepDeletesOneMoreWord() {
        let finger = TrackedDeleteFinger()
        let step = finger.tracker.wordDistance

        #expect(finger.move(left: 16) == .began(words: 1))
        #expect(finger.move(left: 16 + step - 1) == nil)
        #expect(finger.move(left: 16 + step) == .words(2))
        #expect(finger.move(left: 16 + step * 2) == .words(3))
        #expect(finger.move(left: 16 + step * 3 + 5) == .words(4))
        #expect(finger.tracker.words == 4)
    }

    @Test func comingBackRightGivesWordsBackPastEachStepsSlackDownToNone() {
        let finger = TrackedDeleteFinger()
        let slack = KeyboardDeleteSwipeTracker.returnSlack

        _ = finger.move(left: 80)
        #expect(finger.tracker.words == 3)
        // Resting on a step keeps its word.
        #expect(finger.move(left: 80 - slack) == nil)
        #expect(finger.move(left: 80 - slack - 0.5) == .words(2))
        #expect(finger.move(left: 48 - slack - 0.5) == .words(1))
        // Back where it landed, every word is back.
        #expect(finger.move(left: 0) == .words(0))
        // And it deletes again going left.
        #expect(finger.move(left: 16) == .words(1))
    }

    @Test func verticalDriftAfterTheSwipeStartsIsIgnored() {
        let finger = TrackedDeleteFinger()

        _ = finger.move(left: 20)
        #expect(finger.move(left: 20, down: 60) == nil)
        #expect(finger.move(left: 52, down: -40) == .words(2))
    }

    @Test func stoppingEndsTheWatchOrTheSwipeOnce() {
        let watching = TrackedDeleteFinger()
        #expect(watching.stop())
        #expect(watching.stop() == false)
        #expect(watching.tracker.hasSwiped == false)
        #expect(watching.move(left: 60) == nil)

        let swiping = TrackedDeleteFinger()
        _ = swiping.move(left: 20)
        #expect(swiping.stop())
        #expect(swiping.stop() == false)
        #expect(swiping.tracker.hasSwiped)
        #expect(swiping.move(left: 90) == nil)
    }

    @Test func theStandardDistancesNeedAboutAKeyBeforeTheFirstWord() {
        let finger = TrackedDeleteFinger(distances: .standard)

        #expect(finger.tracker.startDistance == 40)
        #expect(finger.tracker.wordDistance == 50)
        // A slide that started the swipe at the old 16 points now stays a press.
        #expect(finger.move(left: 30) == nil)
        #expect(finger.move(left: 40) == .began(words: 1))
        #expect(finger.move(left: 89) == nil)
        #expect(finger.move(left: 90) == .words(2))
    }

    @Test func theUsersDistancesSetWhereEachWordGoes() {
        let finger = TrackedDeleteFinger(distances: KeyboardDeleteSwipeDistances(start: 60, word: 80))

        #expect(finger.move(left: 59) == nil)
        #expect(finger.move(left: 60) == .began(words: 1))
        #expect(finger.move(left: 139) == nil)
        #expect(finger.move(left: 140) == .words(2))
        // Coming back keeps the same slack before a word is given back.
        #expect(finger.move(left: 140 - KeyboardDeleteSwipeTracker.returnSlack) == nil)
        #expect(finger.move(left: 140 - KeyboardDeleteSwipeTracker.returnSlack - 0.5) == .words(1))
    }

    @Test func slidingHalfwayToTheSwipeStopsTheHold() {
        let finger = TrackedDeleteFinger(distances: .standard)

        #expect(finger.tracker.holdStopDistance == 20)
        #expect(finger.stopsHold(left: 19) == false)
        #expect(finger.stopsHold(left: 20))
        // A finger moving more up than left keeps holding.
        #expect(finger.stopsHold(left: 25, down: -30) == false)
        // Even once the hold repeated and the finger can no longer swipe, sliding left stops it.
        #expect(finger.stop())
        #expect(finger.stopsHold(left: 40))
    }

    @Test func aFingerThatMovedUpOrDownFirstKeepsHolding() {
        let finger = TrackedDeleteFinger(distances: .standard)

        #expect(finger.move(left: 0, down: -45) == nil)
        #expect(finger.tracker.phase == .pressing)
        #expect(finger.stopsHold(left: 90) == false)
    }

    @Test func theHoldStopsAtLeastTenPointsLeftAndNeverPastTheSwipe() {
        #expect(TrackedDeleteFinger(distances: KeyboardDeleteSwipeDistances(start: 10, word: 20)).tracker.holdStopDistance == 10)
        #expect(TrackedDeleteFinger(distances: KeyboardDeleteSwipeDistances(start: 15, word: 20)).tracker.holdStopDistance == 10)
        #expect(TrackedDeleteFinger(distances: KeyboardDeleteSwipeDistances(start: 100, word: 20)).tracker.holdStopDistance == 50)
    }

    @Test func aFingerHeldStillPressesDeleteAtTheFirstLook() {
        let finger = TrackedDeleteFinger(distances: .standard)

        #expect(finger.pressDeletes(left: 0, previousLeftward: nil))
        #expect(finger.pressDeletes(left: 5, down: 2, previousLeftward: nil))
    }

    @Test func aFingerSlidingLeftKeepsThePressWaitingUntilItStops() {
        let finger = TrackedDeleteFinger(distances: .standard)

        // Already sliding at the first look: it waits.
        #expect(finger.pressDeletes(left: 8, previousLeftward: nil) == false)
        // Still going left: it waits on.
        #expect(finger.pressDeletes(left: 12, previousLeftward: 8) == false)
        // Stopped where it rolled to: the press deletes after all.
        #expect(finger.pressDeletes(left: 13, previousLeftward: 12))
    }

    @Test func aFingerMovingUpOrDownOrNoLongerWatchingPressesDelete() {
        let upward = TrackedDeleteFinger(distances: .standard)
        #expect(upward.pressDeletes(left: 8, down: -12, previousLeftward: nil))

        let stopped = TrackedDeleteFinger(distances: .standard)
        #expect(stopped.stop())
        #expect(stopped.pressDeletes(left: 15, previousLeftward: nil))
    }

    @Test func distancesStayWithinWhatTheSettingsOffer() {
        let tooShort = KeyboardDeleteSwipeDistances(start: 1, word: 2)
        #expect(tooShort.start == KeyboardDeleteSwipeDistances.startRange.lowerBound)
        #expect(tooShort.word == KeyboardDeleteSwipeDistances.wordRange.lowerBound)

        let tooLong = KeyboardDeleteSwipeDistances(start: 500, word: 500)
        #expect(tooLong.start == KeyboardDeleteSwipeDistances.startRange.upperBound)
        #expect(tooLong.word == KeyboardDeleteSwipeDistances.wordRange.upperBound)

        let notANumber = KeyboardDeleteSwipeDistances(start: .nan, word: .nan)
        #expect(notANumber.start == KeyboardDeleteSwipeDistances.startRange.lowerBound)
        #expect(notANumber.word == KeyboardDeleteSwipeDistances.wordRange.lowerBound)

        #expect(KeyboardDeleteSwipeDistances.startRange.contains(KeyboardDeleteSwipeDistances.standard.start))
        #expect(KeyboardDeleteSwipeDistances.wordRange.contains(KeyboardDeleteSwipeDistances.standard.word))
    }

    @Test func swipeDeletesOnlyWhileTheKeyboardAllowsIt() {
        #expect(KeyboardDeleteSwipe.isAllowed(isEnabled: true, canReadField: true, isApplyingDictationChange: false, isRecordingWithMicrophone: false))
        // The setting off leaves delete as it was.
        #expect(KeyboardDeleteSwipe.isAllowed(isEnabled: false, canReadField: true, isApplyingDictationChange: false, isRecordingWithMicrophone: false) == false)
        #expect(KeyboardDeleteSwipe.isAllowed(isEnabled: true, canReadField: false, isApplyingDictationChange: false, isRecordingWithMicrophone: false) == false)
        #expect(KeyboardDeleteSwipe.isAllowed(isEnabled: true, canReadField: true, isApplyingDictationChange: true, isRecordingWithMicrophone: false) == false)
        #expect(KeyboardDeleteSwipe.isAllowed(isEnabled: true, canReadField: true, isApplyingDictationChange: false, isRecordingWithMicrophone: true) == false)
    }
}

/// A finger that landed on delete, followed by its tracker; by default with the short distances
/// the swipe first shipped with, which the step-by-step tests count in.
@MainActor
private final class TrackedDeleteFinger {
    private let origin = CGPoint(x: 360, y: 150)
    private(set) var tracker: KeyboardDeleteSwipeTracker

    init(distances: KeyboardDeleteSwipeDistances = KeyboardDeleteSwipeDistances(start: 16, word: 32)) {
        tracker = KeyboardDeleteSwipeTracker(origin: origin, distances: distances)
    }

    func move(left: CGFloat, down: CGFloat = 0) -> KeyboardDeleteSwipeTracker.Change? {
        tracker.move(to: CGPoint(x: origin.x - left, y: origin.y + down))
    }

    func stop() -> Bool {
        tracker.stop()
    }

    func pressDeletes(left: CGFloat, down: CGFloat = 0, previousLeftward: CGFloat?) -> Bool {
        tracker.pressDeletes(at: CGPoint(x: origin.x - left, y: origin.y + down), previousLeftward: previousLeftward)
    }

    func stopsHold(left: CGFloat, down: CGFloat = 0) -> Bool {
        tracker.stopsHold(at: CGPoint(x: origin.x - left, y: origin.y + down))
    }
}

/// The words a delete swipe deletes from the text before the cursor, and puts back.
@MainActor
struct KeyboardDeleteSwipeSessionTests {
    /// The finger lands on delete, then its press deletes a character, before the swipe takes over.
    private func pressDelete(_ field: SwipeField) -> KeyboardDeleteSwipeSession? {
        let session = KeyboardDeleteSwipeSession(text: field)
        field.deleteCharactersBackward(1)
        return session
    }

    @Test func theSwipePutsBackThePressesCharacterAndDeletesTheWordAtTheCursor() throws {
        let field = SwipeField("Send it to Anna tomorrow")
        let session = try #require(pressDelete(field))
        #expect(field.text == "Send it to Anna tomorro")

        #expect(session.begin(words: 1) == 1)

        #expect(field.text == "Send it to Anna ")
        #expect(session.deletedWords == ["tomorrow"])
    }

    @Test func eachStepDeletesOneMoreWord() throws {
        let field = SwipeField("Send it to Anna tomorrow")
        let session = try #require(pressDelete(field))

        _ = session.begin(words: 1)
        #expect(session.setDeletedWords(2) == 1)
        #expect(field.text == "Send it to ")
        #expect(session.setDeletedWords(3) == 1)
        #expect(field.text == "Send it ")
        #expect(session.setDeletedWords(5) == 2)
        #expect(field.text == "")
    }

    @Test func slidingBackPutsTheWordsBackExactlyAndInOrder() throws {
        let original = "one,  two;\tthree\nfour five"
        let field = SwipeField(original)
        let session = try #require(pressDelete(field))

        _ = session.begin(words: 4)
        #expect(field.text == "one,  ")

        #expect(session.setDeletedWords(3) == 1)
        #expect(field.text == "one,  two;\t")
        #expect(session.setDeletedWords(1) == 2)
        #expect(field.text == "one,  two;\tthree\nfour ")
        #expect(session.setDeletedWords(0) == 1)
        #expect(field.text == original)
        // Put back the last deleted first: each word as it was, with the spaces it took.
        #expect(field.inserts == ["e", "two;\t", "three\n", "four ", "five"])
    }

    @Test func backWhereItStartedNothingIsDeletedNotEvenThePressesCharacter() throws {
        let field = SwipeField("Hello there")
        let session = try #require(pressDelete(field))

        _ = session.begin(words: 2)
        _ = session.setDeletedWords(0)

        #expect(field.text == "Hello there")
    }

    @Test func wordsGoWithTheSpacesAfterThemAndThePunctuationAgainstThem() throws {
        let field = SwipeField("Hello, world! How are you?  ")
        let session = try #require(pressDelete(field))

        _ = session.begin(words: 1)
        #expect(field.text == "Hello, world! How are ")
        _ = session.setDeletedWords(3)
        #expect(field.text == "Hello, world! ")
        _ = session.setDeletedWords(4)
        #expect(field.text == "Hello, ")
        #expect(session.deletedWords == ["you?  ", "are ", "How ", "world! "])
    }

    @Test func lineBreaksGoWithTheWordBeforeThem() throws {
        let field = SwipeField("first line\nsecond")
        let session = try #require(pressDelete(field))

        _ = session.begin(words: 2)

        #expect(field.text == "first ")
        _ = session.setDeletedWords(0)
        #expect(field.text == "first line\nsecond")
    }

    @Test func cyrillicWordsDeleteAndComeBackWhole() throws {
        let original = "Привет, как дела? Всё хорошо"
        let field = SwipeField(original)
        let session = try #require(pressDelete(field))

        _ = session.begin(words: 1)
        #expect(field.text == "Привет, как дела? Всё ")
        _ = session.setDeletedWords(3)
        #expect(field.text == "Привет, как ")
        _ = session.setDeletedWords(5)
        #expect(field.text == "")
        #expect(session.deletedWords == ["хорошо", "Всё ", "дела? ", "как ", "Привет, "])

        _ = session.setDeletedWords(0)
        #expect(field.text == original)
    }

    @Test func aFieldShowingOnlyItsCurrentLineLosesOnlyThatLine() throws {
        let original = "earlier text\nlast line here"
        let field = SwipeField(original)
        field.showsOnlyCurrentLine = true
        let session = try #require(pressDelete(field))

        _ = session.begin(words: 1)
        #expect(field.text == "earlier text\nlast line ")
        // Six steps asked for, three words shown: what is shown goes, nothing past it.
        #expect(session.setDeletedWords(6) == 2)
        #expect(field.text == "earlier text\n")
        #expect(session.deletedWords.count == 3)

        // Coming back over the steps that deleted nothing changes nothing until a word's step.
        #expect(session.setDeletedWords(3) == 0)
        #expect(session.setDeletedWords(2) == 1)
        #expect(field.text == "earlier text\nlast ")
        _ = session.setDeletedWords(0)
        #expect(field.text == original)
    }

    @Test func aFieldShowingOnlyTheEndOfALongTextStillDeletesWholeWords() throws {
        let original = "the quick brown fox"
        let field = SwipeField(original)
        field.shownCount = 8
        let session = try #require(pressDelete(field))
        // The field shows one character more of the text in front once the press deleted one.
        #expect(field.textBeforeCursor == "brown fo")

        #expect(session.begin(words: 2) == 2)

        #expect(field.text == "the quick ")
        _ = session.setDeletedWords(0)
        #expect(field.text == original)
    }

    @Test func nothingIsDeletedPastTheStartOfTheText() throws {
        let field = SwipeField("two words")
        let session = try #require(pressDelete(field))

        #expect(session.begin(words: 4) == 2)
        #expect(field.text == "")
        #expect(session.setDeletedWords(9) == 0)
    }

    @Test func committingKeepsWhatIsDeleted() throws {
        let field = SwipeField("keep this gone")
        let session = try #require(pressDelete(field))

        _ = session.begin(words: 2)
        session.commit()

        #expect(field.text == "keep ")
        #expect(session.setDeletedWords(0) == 0)
        #expect(field.text == "keep ")
        #expect(session.begin(words: 1) == nil)
    }

    @Test func textChangedSinceThePressIsLeftAsItIs() throws {
        let field = SwipeField("hello")
        let session = try #require(KeyboardDeleteSwipeSession(text: field))
        // Something other than the press changed the text: a letter typed in place of a delete.
        field.insertExactly("m")

        #expect(session.begin(words: 1) == nil)
        #expect(field.text == "hellom")
        #expect(session.setDeletedWords(2) == 0)
    }

    @Test func noTextBeforeTheCursorMeansNoSwipe() {
        #expect(KeyboardDeleteSwipeSession(text: SwipeField("")) == nil)
        let field = SwipeField("after")
        field.isUnreadable = true
        #expect(KeyboardDeleteSwipeSession(text: field) == nil)
    }

    @Test func whatTheFieldDeletedIsReadFromItsText() {
        #expect(KeyboardDeleteSwipeSession.deletedText(from: "abc", leaving: "ab", characterCount: 1) == "c")
        #expect(KeyboardDeleteSwipeSession.deletedText(from: "abc", leaving: "abc", characterCount: 1) == "")
        // A field that deletes a code point at a time leaves the rest of the character.
        #expect(KeyboardDeleteSwipeSession.deletedText(from: "ke\u{301}", leaving: "ke", characterCount: 1) == "\u{301}")
        // More of the text in front shows once its end is gone.
        #expect(KeyboardDeleteSwipeSession.deletedText(from: "rown fox", leaving: "brown fo", characterCount: 1) == "x")
        #expect(KeyboardDeleteSwipeSession.deletedText(from: "abc", leaving: "abx", characterCount: 1) == nil)
    }

    @Test func theTextInputControllerDeletesAndTypesExactlyThroughItsEditHooks() {
        let proxy = DeleteSwipeDocumentProxySpy()
        proxy.documentContextBeforeInput = "say "
        var edits = 0
        var editsDone = 0
        let controller = KeyboardTextInputController(
            documentProxy: proxy,
            emitKeypress: {},
            willEdit: { edits += 1 },
            didEdit: { editsDone += 1 }
        )

        controller.deleteCharactersBackward(3)
        controller.insertExactly("\"it's\" ")

        #expect(controller.textBeforeCursor == "say ")
        #expect(proxy.deleteBackwardCallCount == 3)
        // No smart quotes: what a swipe puts back goes in as it was.
        #expect(proxy.insertedTexts == ["\"it's\" "])
        #expect(edits == 2)
        #expect(editsDone == 2)
    }
}

/// The delete key on the key grid with the swipe: a tap deletes as it lifts and a hold a moment after
/// it lands, then repeats as it always has; a slide left deletes words instead, the press deleting
/// nothing, and stops a hold.
@MainActor
struct KeyboardKeyGridDeleteSwipeTests {
    /// Long enough for the held delete's first repeat, which comes half a second after the press
    /// deletes.
    private static let pastFirstRepeat: Duration = .milliseconds(800)
    /// Long enough for a waiting press to look at its finger once.
    private static let pastPressDelay: Duration = .milliseconds(140)

    @MainActor
    private final class Recorder {
        var activations: [KeyboardKeyActivation] = []
        var events: [KeyboardDeleteSwipeEvent] = []
        var keyUps = 0
        var allowsWatching = true
        var allowsSwiping = true
    }

    @MainActor
    private struct Fixture {
        let grid: KeyboardKeyGridView
        let session: KeyboardKeyTouchSession
        let recorder: Recorder
        /// Keeps the finger's identifier alive while the test runs.
        let touch: NSObject

        func move(left: CGFloat, down: CGFloat = 0) {
            let location = CGPoint(x: session.activationLocation.x - left, y: session.activationLocation.y + down)
            session.location = location
            grid.followDeleteKey(session, to: location)
        }

        func lift() {
            grid.touchSessions[ObjectIdentifier(touch)] = nil
            grid.releaseDeleteKey(session, lifted: true)
        }

        func cancel() {
            grid.touchSessions[ObjectIdentifier(touch)] = nil
            grid.releaseDeleteKey(session, lifted: false)
        }

        var repeats: Int {
            recorder.activations.filter(\.isRepeat).count
        }
    }

    private func pressDelete() throws -> Fixture {
        let grid = KeyboardKeyGridView(frame: CGRect(x: 0, y: 0, width: 390, height: 216))
        grid.layoutIfNeeded()
        // The short distances the swipe first shipped with, which these tests count in.
        grid.deleteSwipeDistances = KeyboardDeleteSwipeDistances(start: 16, word: 32)
        let deleteKey = try #require(grid.keyViews.first { $0.model.kind == .delete })
        let recorder = Recorder()
        grid.onKeyActivated = { activation in
            recorder.activations.append(activation)
            return true
        }
        grid.onDeleteWords = { _ in true }
        grid.onDeleteKeyUp = { recorder.keyUps += 1 }
        grid.onDeleteSwipe = { event in
            recorder.events.append(event)
            switch event {
            case .armed: return recorder.allowsWatching
            case .began: return recorder.allowsSwiping
            case .words, .ended: return true
            }
        }
        let center = deleteKey.convert(CGPoint(x: deleteKey.bounds.midX, y: deleteKey.bounds.midY), to: grid)
        let session = KeyboardKeyTouchSession(keyView: deleteKey, location: center, timestamp: 0)
        let touch = NSObject()
        grid.touchSessions[ObjectIdentifier(touch)] = session
        return Fixture(grid: grid, session: session, recorder: recorder, touch: touch)
    }

    private func press(_ fixture: Fixture) {
        fixture.grid.pressDeleteKey(fixture.session)
    }

    @Test func aTapDeletesOnceAsItLiftsAndPlaysItsHaptic() throws {
        let finger = try pressDelete()
        press(finger)

        // The press waits a moment in case the finger swipes.
        #expect(finger.recorder.activations.isEmpty)
        #expect(finger.recorder.events == [.armed])

        finger.move(left: 3, down: 3)
        finger.lift()

        #expect(finger.recorder.activations.map(\.kind) == [.delete])
        #expect(finger.recorder.activations.first?.isRepeat == false)
        #expect(finger.recorder.events == [.armed, .ended])
        #expect(finger.recorder.keyUps == 1)
    }

    @Test func aFingerHeldStillDeletesAMomentAfterItLands() async throws {
        let finger = try pressDelete()
        press(finger)

        try await Task.sleep(for: Self.pastPressDelay)
        #expect(finger.recorder.activations.map(\.kind) == [.delete])

        finger.lift()
        #expect(finger.recorder.activations.count == 1)
        #expect(finger.recorder.keyUps == 1)
    }

    @Test func aFingerThatRollsLeftAndStopsDeletesALittleLater() async throws {
        let finger = try pressDelete()
        press(finger)
        finger.move(left: 8)

        try await Task.sleep(for: Self.pastPressDelay)
        // Still where it rolled to at the second look: the press deletes.
        try await Task.sleep(for: Self.pastPressDelay)
        #expect(finger.recorder.activations.map(\.kind) == [.delete])
        finger.lift()
        #expect(finger.recorder.activations.count == 1)
    }

    @Test func aSlideLeftSwipesWithNothingDeletedAndNeverRepeats() async throws {
        let finger = try pressDelete()
        press(finger)

        finger.move(left: 20)
        #expect(finger.recorder.events == [.armed, .began(words: 1)])
        finger.move(left: 52)
        finger.move(left: 0)
        try await Task.sleep(for: Self.pastFirstRepeat)
        finger.lift()

        #expect(finger.recorder.events == [.armed, .began(words: 1), .words(2), .words(0), .ended])
        #expect(finger.repeats == 0)
        // The press never deleted its character, so the swipe has nothing to put back.
        #expect(finger.recorder.activations.isEmpty)
        // A swipe is no press: no press haptic as it lifts.
        #expect(finger.recorder.keyUps == 0)
    }

    @Test func aHoldRepeatsAndStopsOnceTheFingerSlidesLeft() async throws {
        let finger = try pressDelete()
        press(finger)

        try await Task.sleep(for: Self.pastFirstRepeat)
        #expect(finger.repeats > 0)
        #expect(finger.recorder.events == [.armed, .ended])

        finger.move(left: 90)
        let deletes = finger.recorder.activations.count
        try await Task.sleep(for: Self.pastFirstRepeat)
        #expect(finger.recorder.activations.count == deletes)
        finger.lift()

        #expect(finger.recorder.events == [.armed, .ended])
        // The slide stopped the hold: no press haptic as it lifts.
        #expect(finger.recorder.keyUps == 0)
    }

    @Test func aVerticalMoveLeavesThePressAHold() async throws {
        let finger = try pressDelete()
        press(finger)

        finger.move(left: 0, down: -24)
        finger.move(left: 70, down: -24)
        try await Task.sleep(for: Self.pastFirstRepeat)
        finger.lift()

        #expect(finger.recorder.events == [.armed, .ended])
        #expect(finger.repeats > 0)
        #expect(finger.recorder.keyUps == 1)
    }

    @Test func withTheSettingOffDeleteWorksAsItAlwaysHas() async throws {
        let finger = try pressDelete()
        // The keyboard answers as it does with Swipe to Delete Words off.
        finger.recorder.allowsWatching = false
        press(finger)

        finger.move(left: 70)
        try await Task.sleep(for: Self.pastFirstRepeat)
        finger.lift()

        #expect(finger.recorder.events == [.armed])
        #expect(finger.recorder.activations.first?.kind == .delete)
        #expect(finger.recorder.activations.first?.isRepeat == false)
        #expect(finger.repeats > 0)
        #expect(finger.recorder.keyUps == 1)
    }

    @Test func aKeyboardThatCannotTakeTheSwipeLeavesThePressAHold() async throws {
        let finger = try pressDelete()
        // As while a dictation lands or the microphone records.
        finger.recorder.allowsSwiping = false
        press(finger)

        finger.move(left: 30)
        finger.move(left: 90)
        try await Task.sleep(for: Self.pastFirstRepeat)
        finger.lift()

        #expect(finger.recorder.events == [.armed, .began(words: 1)])
        // Refused, the finger deleted and held after all.
        #expect(finger.recorder.activations.first?.isRepeat == false)
        #expect(finger.repeats > 0)
        #expect(finger.recorder.keyUps == 1)
    }

    @Test func anotherFingerLandingEndsTheSwipeKeepingWhatItDeleted() throws {
        let finger = try pressDelete()
        press(finger)
        finger.move(left: 52)

        // What a finger landing anywhere on the keys does first.
        finger.grid.stopDeleteSwipes()
        finger.move(left: 0)
        finger.lift()

        #expect(finger.recorder.events == [.armed, .began(words: 2), .ended])
        #expect(finger.recorder.keyUps == 0)
    }

    @Test func aTouchTheSystemTakesAwayEndsTheSwipeKeepingWhatItDeleted() throws {
        let finger = try pressDelete()
        press(finger)
        finger.move(left: 20)

        finger.cancel()

        #expect(finger.recorder.events == [.armed, .began(words: 1), .ended])
        #expect(finger.recorder.keyUps == 0)
    }

    @Test func lettingGoOfEveryKeyEndsTheSwipe() throws {
        let finger = try pressDelete()
        press(finger)
        finger.move(left: 20)

        finger.grid.resetInteractionState()

        #expect(finger.recorder.events == [.armed, .began(words: 1), .ended])
    }
}

/// The keyboard's side of the swipe: what a finger on delete may swipe, and the emoji search's text,
/// which delete edits while searching.
@MainActor
struct KeyboardViewControllerDeleteSwipeTests {
    private func shownKeyboard() -> KeyboardViewController {
        let controller = KeyboardViewController(nibName: nil, bundle: nil)
        controller.loadViewIfNeeded()
        controller.viewWillAppear(false)
        return controller
    }

    private func pressDelete(on controller: KeyboardViewController) {
        controller.handleKeyActivation(KeyboardKeyActivation(
            kind: .delete,
            location: .zero,
            keyFrame: .null,
            timestamp: 0,
            isRepeat: false,
            isHeldKeyChoice: false
        ))
    }

    @Test func aFingerOnDeleteSwipesNothingBeforeTheFieldIsHandedOver() {
        let controller = shownKeyboard()
        controller.emojiPanel = .searching
        controller.setEmojiSearchText("cat face")

        #expect(controller.awaitsFieldState)
        #expect(controller.handleDeleteSwipe(.armed) == false)
        #expect(controller.deleteSwipe == nil)
    }

    @Test func aFingerOnDeleteSwipesNothingWithNoTextBeforeTheCursor() {
        let controller = shownKeyboard()
        controller.textDidChange(nil)

        // The test has no host, so the field shows no text.
        #expect(controller.handleDeleteSwipe(.armed) == false)
        #expect(controller.deleteSwipe == nil)
    }

    @Test func inTheEmojiSearchTheSwipeDeletesAndPutsBackTheSearchsWords() {
        let controller = shownKeyboard()
        controller.textDidChange(nil)
        controller.emojiPanel = .searching
        controller.setEmojiSearchText("happy cat face")

        #expect(controller.handleDeleteSwipe(.armed))
        pressDelete(on: controller)
        #expect(controller.emojiSearchText == "happy cat fac")

        #expect(controller.handleDeleteSwipe(.began(words: 1)))
        #expect(controller.emojiSearchText == "happy cat ")
        #expect(controller.handleDeleteSwipe(.words(2)))
        #expect(controller.emojiSearchText == "happy ")
        #expect(controller.handleDeleteSwipe(.words(0)))
        #expect(controller.emojiSearchText == "happy cat face")
        #expect(controller.handleDeleteSwipe(.words(1)))
        #expect(controller.handleDeleteSwipe(.ended))

        #expect(controller.emojiSearchText == "happy cat ")
        #expect(controller.deleteSwipe == nil)
        // Ended: what it deleted stays.
        #expect(controller.handleDeleteSwipe(.words(0)))
        #expect(controller.emojiSearchText == "happy cat ")
        controller.leaveEmojiSearch()
    }
}

/// A field's text before the cursor, as a document proxy shows it to a delete swipe.
private final class SwipeField: KeyboardDeleteSwipeText {
    /// Everything before the cursor.
    private(set) var text: String
    /// Shows the keyboard only the text since the start of the cursor's line, as web views do.
    var showsOnlyCurrentLine = false
    /// Shows the keyboard only this many characters before the cursor.
    var shownCount: Int?
    /// Shows the keyboard nothing, as before the system hands over the field.
    var isUnreadable = false
    private(set) var inserts: [String] = []

    init(_ text: String) {
        self.text = text
    }

    var textBeforeCursor: String? {
        guard isUnreadable == false else { return nil }
        var shown = Substring(text)
        if showsOnlyCurrentLine, let lineBreak = shown.lastIndex(of: "\n") {
            shown = shown[shown.index(after: lineBreak)...]
        }
        if let shownCount {
            shown = shown.suffix(shownCount)
        }
        return String(shown)
    }

    func deleteCharactersBackward(_ count: Int) {
        text.removeLast(min(count, text.count))
    }

    func insertExactly(_ text: String) {
        self.text += text
        inserts.append(text)
    }
}

private final class DeleteSwipeDocumentProxySpy: KeyboardTextDocumentProxying {
    var documentContextBeforeInput: String?
    var documentContextAfterInput: String?
    var hasText = false
    var selectedText: String?
    var deleteBackwardCallCount = 0
    var insertedTexts: [String] = []

    func insertText(_ text: String) {
        insertedTexts.append(text)
    }

    func deleteBackward() {
        deleteBackwardCallCount += 1
    }

    func adjustTextPosition(byCharacterOffset offset: Int) {}
}

import CoreGraphics
import Foundation
import KeyVoxPredictiveKeyboard
import Testing
import UIKit
@testable import KeyVox_iOS

/// What the keyboard remembers of what delete deleted: one unbroken run before the cursor, the words
/// a swipe from Shift puts back, and whether the text before the cursor still reads as it was left.
struct KeyboardDeletedTextTests {
    /// Deletes the last character of `text` one at a time, `count` times, as delete's presses do.
    private func pressDelete(
        _ count: Int,
        from text: String,
        in document: UUID? = nil,
        onto previous: KeyboardDeletedText? = nil
    ) -> KeyboardDeletedText? {
        var remembered = previous
        var before = text
        for _ in 0..<count {
            let deleted = String(before.removeLast())
            remembered = KeyboardDeletedText.recording(
                deleted,
                from: before + deleted,
                leaving: Substring(before),
                in: document,
                onto: remembered
            )
        }
        return remembered
    }

    @Test func charactersDeletedOneAfterAnotherMakeOneRunInTheFieldsOrder() throws {
        let remembered = try #require(pressDelete(15, from: "Tell the brave new world"))

        #expect(remembered.text == "brave new world")
        #expect(remembered.textBeforeCursor == "Tell the ")
    }

    @Test func theWordsComeBackTheLastDeletedFirstWithTheSpacesAfterThem() throws {
        let remembered = try #require(pressDelete(15, from: "Tell the brave new world"))

        #expect(remembered.words == ["brave ", "new ", "world"])
    }

    @Test func aWordDeletedOnlyInPartComesBackAsThatPart() throws {
        let remembered = try #require(pressDelete(8, from: "hello world"))

        #expect(remembered.text == "lo world")
        #expect(remembered.words == ["lo ", "world"])
    }

    @Test func spacesAtTheStartGoWithTheFirstWord() throws {
        let remembered = try #require(pressDelete(6, from: "hello world"))

        #expect(remembered.words == [" world"])
        #expect(try #require(pressDelete(2, from: "ab  ")).words == ["  "])
    }

    @Test func punctuationLineBreaksAndCyrillicStayWithTheirWords() throws {
        let original = "Привет, как дела?\nВсё хорошо"
        let remembered = try #require(pressDelete(original.count, from: original))

        #expect(remembered.text == original)
        #expect(remembered.words == ["Привет, ", "как ", "дела?\n", "Всё ", "хорошо"])
        #expect(remembered.words.joined() == original)
    }

    @Test func aDeletionElsewhereStartsANewRun() throws {
        let first = try #require(pressDelete(3, from: "one two"))
        #expect(first.text == "two")

        // The cursor moved to the end of "one" in some other text and delete took its "e".
        let moved = KeyboardDeletedText.recording(
            "e",
            from: "Somewhere else entirely, one",
            leaving: "Somewhere else entirely, on",
            in: nil,
            onto: first
        )

        #expect(moved?.text == "e")
        #expect(moved?.textBeforeCursor == "Somewhere else entirely, on")
    }

    @Test func aDeletionInAnotherFieldStartsANewRunEvenWhereTheTextReadsTheSame() throws {
        let fieldA = UUID()
        let first = try #require(pressDelete(4, from: "Hi John", in: fieldA))
        #expect(first.textBeforeCursor == "Hi ")

        // Another field, whose text before the cursor reads the same, took the keyboard.
        let other = pressDelete(1, from: "Hi ", in: UUID(), onto: first)

        #expect(other?.text == " ")
        #expect(pressDelete(1, from: "Hi ", in: fieldA, onto: first)?.text == " John")
    }

    @Test func deletingNothingKeepsWhatWasRemembered() throws {
        let remembered = try #require(pressDelete(2, from: "abc"))

        let unchanged = KeyboardDeletedText.recording("", from: "a", leaving: "a", in: nil, onto: remembered)

        #expect(unchanged == remembered)
    }

    @Test func theTextBeforeTheCursorMustStillReadAsTheDeletionLeftIt() throws {
        let remembered = try #require(pressDelete(5, from: "Short note"))

        #expect(remembered.matches(textBeforeCursor: "Short"))
        // The host changed the text, or the cursor moved.
        #expect(remembered.matches(textBeforeCursor: "Shirt") == false)
        #expect(remembered.matches(textBeforeCursor: "Short note") == false)
        #expect(remembered.matches(textBeforeCursor: "") == false)
        // A short text read differently is not trusted, even when it ends the same.
        #expect(remembered.matches(textBeforeCursor: "Not so Short") == false)
    }

    @Test func aFieldShowingMoreOrLessOfALongTextStillMatchesNearTheCursor() throws {
        let earlier = String(repeating: "Earlier sentences of the note. ", count: 4)
        let remembered = try #require(pressDelete(5, from: earlier + "And the last line here"))
        let left = earlier + "And the last line"
        #expect(String(remembered.textBeforeCursor) == left)

        // The field now shows more of what is in front, or only its last line.
        #expect(remembered.matches(textBeforeCursor: "A heading.\n" + left))
        #expect(remembered.matches(textBeforeCursor: "And the last line"))
        // Too little of it to tell where the cursor is.
        #expect(remembered.matches(textBeforeCursor: "last line") == false)
        // Something near the cursor changed.
        #expect(remembered.matches(textBeforeCursor: earlier + "And the last lime") == false)
    }

    @Test func nothingLeftBeforeTheCursorMatchesOnlyNothing() throws {
        let remembered = try #require(pressDelete(3, from: "abc"))

        #expect(remembered.matches(textBeforeCursor: ""))
        #expect(remembered.matches(textBeforeCursor: "x") == false)
    }

    @Test func puttingBackTheStartLeavesTheRest() throws {
        let remembered = try #require(pressDelete(9, from: "say new world"))

        let rest = try #require(remembered.puttingBack("new "))

        #expect(rest.text == "world")
        #expect(rest.textBeforeCursor == "say new ")
        #expect(rest.puttingBack("world") == nil)
        // Text that is not how the deleted text starts leaves nothing known.
        #expect(remembered.puttingBack("world") == nil)
        #expect(remembered.puttingBack("") == nil)
    }
}

/// The finger's travel from Shift: the delete swipe's, mirrored toward the right, at the user's
/// distances.
@MainActor
struct KeyboardRestoreSwipeTrackerTests {
    private let origin = CGPoint(x: 30, y: 150)
    private let short = KeyboardDeleteSwipeDistances(start: 16, word: 32)

    @Test func slidingRightPastTheStartDistancePutsBackTheFirstWord() {
        var tracker = KeyboardRestoreSwipeTracker(origin: origin, distances: short)

        #expect(tracker.move(to: CGPoint(x: origin.x + 10, y: origin.y)) == nil)
        #expect(tracker.phase == .watching)
        #expect(tracker.move(to: CGPoint(x: origin.x + 16, y: origin.y)) == .began(words: 1))
        #expect(tracker.hasSwiped)
    }

    @Test func eachStepRightPutsBackOneMoreAndComingBackTakesThemAway() {
        var tracker = KeyboardRestoreSwipeTracker(origin: origin, distances: short)

        _ = tracker.move(to: CGPoint(x: origin.x + 16, y: origin.y))
        #expect(tracker.move(to: CGPoint(x: origin.x + 48, y: origin.y)) == .words(2))
        #expect(tracker.move(to: CGPoint(x: origin.x + 80, y: origin.y + 30)) == .words(3))
        #expect(tracker.move(to: CGPoint(x: origin.x, y: origin.y)) == .words(0))
    }

    @Test func theUsersDistancesSetEachStep() {
        // The standard distances: 40 points before the first word, 50 more for each next one.
        var standard = KeyboardRestoreSwipeTracker(origin: origin)
        #expect(standard.move(to: CGPoint(x: origin.x + 39, y: origin.y)) == nil)
        #expect(standard.move(to: CGPoint(x: origin.x + 40, y: origin.y)) == .began(words: 1))
        #expect(standard.move(to: CGPoint(x: origin.x + 89, y: origin.y)) == nil)
        #expect(standard.move(to: CGPoint(x: origin.x + 90, y: origin.y)) == .words(2))

        var custom = KeyboardRestoreSwipeTracker(
            origin: origin,
            distances: KeyboardDeleteSwipeDistances(start: 25, word: 20)
        )
        #expect(custom.move(to: CGPoint(x: origin.x + 25, y: origin.y)) == .began(words: 1))
        #expect(custom.move(to: CGPoint(x: origin.x + 65, y: origin.y)) == .words(3))
    }

    @Test func slidingLeftOrClearlyUpNeverStartsTheSwipe() {
        var leftward = KeyboardRestoreSwipeTracker(origin: origin, distances: short)
        #expect(leftward.move(to: CGPoint(x: origin.x - 60, y: origin.y)) == nil)
        #expect(leftward.hasSwiped == false)

        var upward = KeyboardRestoreSwipeTracker(origin: origin, distances: short)
        #expect(upward.move(to: CGPoint(x: origin.x + 4, y: origin.y - 20)) == nil)
        #expect(upward.phase == .pressing)
        #expect(upward.move(to: CGPoint(x: origin.x + 90, y: origin.y)) == nil)
        #expect(upward.hasSwiped == false)
    }
}

/// What the text input controller remembers as delete deletes, and what makes it forget.
@MainActor
struct KeyboardTextInputControllerDeletedTextTests {
    private func controller(for field: RestoreField) -> KeyboardTextInputController {
        KeyboardTextInputController(documentProxy: field, emitKeypress: {})
    }

    private func pressDelete(_ controller: KeyboardTextInputController, times: Int = 1) {
        var symbolPage = KeyboardSymbolPage.letters
        for _ in 0..<times {
            _ = controller.handleKeyActivation(.delete, symbolPage: &symbolPage)
        }
    }

    @Test func deletePressesAndTheirHoldRememberEachCharacter() {
        let field = RestoreField("Send it tomorrow")
        let controller = controller(for: field)

        pressDelete(controller, times: 9)

        #expect(field.before == "Send it")
        #expect(controller.deletedText?.text == " tomorrow")
        #expect(controller.restorableDeletedText()?.words == [" tomorrow"])
    }

    @Test func aDeletePressReadsTheFieldNoMoreThanToDelete() {
        let field = RestoreField("Send it tomorrow")
        let controller = controller(for: field)

        pressDelete(controller)

        // The selection and the text before the cursor, once each; remembering reads nothing more.
        #expect(field.reads == 2)
    }

    @Test func aHeldDeletesWordsAreRemembered() {
        let field = RestoreField("Call me when you land")
        let controller = controller(for: field)

        #expect(controller.deleteWordsBackward(2) {})

        #expect(field.before == "Call me when ")
        #expect(controller.deletedText?.words == ["you ", "land"])
    }

    @Test func pressesAndWordsAddUpWhileEachStartsWhereTheLastLeftTheCursor() {
        let field = RestoreField("one two three")
        let controller = controller(for: field)

        pressDelete(controller, times: 2)
        #expect(controller.deleteWordsBackward(1) {})
        #expect(controller.deleteWordsBackward(1) {})
        pressDelete(controller)

        #expect(field.before == "one")
        #expect(controller.deletedText?.text == " two three")
    }

    @Test func typingAnythingForgetsWhatWasDeleted() {
        for edit in ["letter", "space", "return", "dictation", "suggestion", "cursor"] {
            let field = RestoreField("Hello there")
            let controller = controller(for: field)
            pressDelete(controller, times: 5)
            #expect(controller.deletedText != nil, "\(edit)")

            var symbolPage = KeyboardSymbolPage.letters
            switch edit {
            case "letter": _ = controller.handleKeyActivation(.character("a"), symbolPage: &symbolPage)
            case "space": _ = controller.handleKeyActivation(.space, symbolPage: &symbolPage)
            case "return": _ = controller.handleKeyActivation(.returnKey, symbolPage: &symbolPage)
            case "dictation": _ = controller.insertTranscriptionWithResult("dictated words")
            case "suggestion": controller.apply(TextEdit(deleteCount: 2, insertText: "Hi"))
            default: controller.adjustCursorPosition(by: -1)
            }

            #expect(controller.deletedText == nil, "\(edit)")
            #expect(controller.restorableDeletedText() == nil, "\(edit)")
        }
    }

    @Test func switchingPagesKeepsWhatWasDeleted() {
        let field = RestoreField("Hello there")
        let controller = controller(for: field)
        pressDelete(controller, times: 3)
        var symbolPage = KeyboardSymbolPage.letters

        _ = controller.handleKeyActivation(.numberSymbols, symbolPage: &symbolPage)
        _ = controller.handleKeyActivation(.abc, symbolPage: &symbolPage)

        #expect(controller.deletedText?.text == "ere")
    }

    @Test func aSelectionDeletedIsNotRemembered() {
        let field = RestoreField("Hello there")
        let controller = controller(for: field)
        pressDelete(controller, times: 2)

        field.selectedText = "Hello"
        pressDelete(controller)

        #expect(controller.deletedText == nil)
    }

    @Test func pressesWithNothingShownBeforeTheCursorKeepWhatWasDeleted() {
        let field = RestoreField("Hi")
        field.after = " and the rest"
        let controller = controller(for: field)

        // A hold that runs on past the start of the text.
        pressDelete(controller, times: 6)

        #expect(field.before == "")
        #expect(controller.restorableDeletedText()?.text == "Hi")
    }

    @Test func theWordDeletedRightAfterASwipeIsRememberedOnlyWhenAsked() {
        let field = RestoreField("I said hello")
        let controller = controller(for: field)

        controller.apply(TextEdit(deleteCount: 5, insertText: ""), remembersDeletion: true)
        #expect(field.before == "I said ")
        #expect(controller.deletedText?.text == "hello")

        controller.apply(TextEdit(deleteCount: 1, insertText: ""))
        #expect(controller.deletedText == nil)
    }

    @Test func theHostChangingTheTextOrTheCursorForgetsWhatWasDeleted() {
        let field = RestoreField("Hello there")
        let controller = controller(for: field)
        pressDelete(controller, times: 6)

        // The user cut "Hello" in the host's menu.
        field.before = ""
        #expect(controller.restorableDeletedText() == nil)
        #expect(controller.deletedText == nil)

        let moved = RestoreField("Hello there")
        let movedController = self.controller(for: moved)
        pressDelete(movedController, times: 6)
        // The user tapped elsewhere in the text.
        moved.after = moved.before
        moved.before = ""
        #expect(movedController.restorableDeletedText() == nil)

        let selecting = RestoreField("Hello there")
        let selectingController = self.controller(for: selecting)
        pressDelete(selectingController, times: 6)
        selecting.selectedText = "Hello"
        #expect(selectingController.restorableDeletedText() == nil)
    }

    @Test func anotherFieldTakingTheKeyboardForgetsWhatWasDeleted() {
        let field = RestoreField("John")
        var document = UUID()
        let controller = KeyboardTextInputController(
            documentProxy: field,
            emitKeypress: {},
            documentIdentifier: { document }
        )
        var symbolPage = KeyboardSymbolPage.letters
        for _ in 0..<4 {
            _ = controller.handleKeyActivation(.delete, symbolPage: &symbolPage)
        }
        #expect(controller.restorableDeletedText()?.text == "John")

        // Another field, as empty as this one now is.
        document = UUID()

        #expect(controller.restorableDeletedText() == nil)
        #expect(controller.deletedText == nil)
    }

    @Test func nothingRememberedReadsNothing() {
        let field = RestoreField("Hello")
        let controller = controller(for: field)

        #expect(controller.restorableDeletedText() == nil)
        #expect(field.reads == 0)
    }
}

/// A swipe from Shift putting back what delete deleted, through the text input controller.
@MainActor
struct KeyboardRestoreSwipeSessionTests {
    private func deleted(_ count: Int, from text: String) -> (RestoreField, KeyboardTextInputController) {
        let field = RestoreField(text)
        let controller = KeyboardTextInputController(documentProxy: field, emitKeypress: {})
        var symbolPage = KeyboardSymbolPage.letters
        for _ in 0..<count {
            _ = controller.handleKeyActivation(.delete, symbolPage: &symbolPage)
        }
        return (field, controller)
    }

    private func session(_ controller: KeyboardTextInputController) throws -> KeyboardRestoreSwipeSession {
        let deletedText = try #require(controller.restorableDeletedText())
        return try #require(KeyboardRestoreSwipeSession(text: controller, deletedText: deletedText))
    }

    @Test func eachStepPutsBackOneMoreWordTheLastDeletedFirst() throws {
        let (field, controller) = deleted(15, from: "Tell the brave new world")
        let restore = try session(controller)

        #expect(restore.begin(words: 1) == 1)
        #expect(field.before == "Tell the brave ")
        #expect(restore.setRestoredWords(2) == 1)
        #expect(field.before == "Tell the brave new ")
        #expect(restore.setRestoredWords(9) == 1)
        #expect(field.before == "Tell the brave new world")
        #expect(controller.deletedText == nil)
    }

    @Test func slidingBackDeletesThemAgainAndTheyStayRemembered() throws {
        let (field, controller) = deleted(15, from: "Tell the brave new world")
        let restore = try session(controller)

        _ = restore.begin(words: 3)
        #expect(restore.setRestoredWords(1) == 2)
        #expect(field.before == "Tell the brave ")
        #expect(controller.deletedText?.text == "new world")
        #expect(restore.setRestoredWords(0) == 1)
        #expect(field.before == "Tell the ")
        #expect(controller.deletedText?.text == "brave new world")
    }

    @Test func theNextSwipeGoesOnWhereTheLastLeftOff() throws {
        let (field, controller) = deleted(15, from: "Tell the brave new world")
        let first = try session(controller)
        _ = first.begin(words: 1)
        first.commit()
        #expect(first.setRestoredWords(3) == 0)

        let second = try session(controller)
        #expect(second.words == ["new ", "world"])
        _ = second.begin(words: 2)

        #expect(field.before == "Tell the brave new world")
    }

    @Test func wordsComeBackExactlyAsTheyWere() throws {
        let original = "He said \"it's fine\"  ok?\n"
        let (field, controller) = deleted(original.count - 8, from: original)
        let restore = try session(controller)

        _ = restore.begin(words: 10)

        #expect(field.before == original)
        #expect(field.inserts == ["\"it's ", "fine\"  ", "ok?\n"])
    }

    @Test func aWordNoLongerAtTheCursorIsNotDeletedAgain() throws {
        let (field, controller) = deleted(9, from: "say new world")
        let restore = try session(controller)
        _ = restore.begin(words: 2)

        // Something else changed the text meanwhile.
        field.before += "!"

        #expect(restore.setRestoredWords(0) == 0)
        #expect(field.before == "say new world!")
    }

    @Test func aWordsDeletedByTheDeleteSwipeComeBack() throws {
        let field = RestoreField("Meet me at the station")
        let controller = KeyboardTextInputController(documentProxy: field, emitKeypress: {})
        let deleteSwipe = try #require(KeyboardDeleteSwipeSession(text: controller))
        var symbolPage = KeyboardSymbolPage.letters
        // Delete's press, then the swipe taking over from it.
        _ = controller.handleKeyActivation(.delete, symbolPage: &symbolPage)
        #expect(deleteSwipe.begin(words: 3) == 3)
        deleteSwipe.commit()
        #expect(field.before == "Meet me ")
        #expect(controller.deletedText?.text == "at the station")

        let restore = try session(controller)
        _ = restore.begin(words: 2)

        #expect(field.before == "Meet me at the ")
    }

    @Test func wordsTheDeleteSwipeGaveBackAreNotRememberedTwice() throws {
        let field = RestoreField("Meet me at the station")
        let controller = KeyboardTextInputController(documentProxy: field, emitKeypress: {})
        let deleteSwipe = try #require(KeyboardDeleteSwipeSession(text: controller))
        var symbolPage = KeyboardSymbolPage.letters
        _ = controller.handleKeyActivation(.delete, symbolPage: &symbolPage)
        _ = deleteSwipe.begin(words: 3)
        _ = deleteSwipe.setDeletedWords(1)
        deleteSwipe.commit()

        #expect(field.before == "Meet me at the ")
        #expect(controller.deletedText?.text == "station")
    }

    @Test func nothingDeletedMeansNoSwipe() {
        let field = RestoreField("Hello")
        let controller = KeyboardTextInputController(documentProxy: field, emitKeypress: {})

        #expect(controller.restorableDeletedText() == nil)
    }
}

/// Shift on the key grid with the restore swipe: a tap works as it always has, and a slide right
/// puts back words instead of pressing Shift.
@MainActor
struct KeyboardKeyGridRestoreSwipeTests {
    @MainActor
    private final class Recorder {
        var events: [KeyboardRestoreSwipeEvent] = []
        var allowsWatching = true
        var allowsSwiping = true
    }

    @MainActor
    private struct Fixture {
        let grid: KeyboardKeyGridView
        let session: KeyboardKeyTouchSession
        let recorder: Recorder
        let touch: NSObject

        /// Follows the finger; returns whether the move was the swipe's.
        @discardableResult
        func move(right: CGFloat, down: CGFloat = 0) -> Bool {
            let location = CGPoint(x: session.activationLocation.x + right, y: session.activationLocation.y + down)
            session.location = location
            return grid.followShiftKey(session, to: location)
        }

        /// Lifts the finger; returns whether its lift presses nothing.
        func lift() -> Bool {
            grid.touchSessions[ObjectIdentifier(touch)] = nil
            return grid.releaseShiftKey(session)
        }
    }

    private func pressShift(watching: Bool = true, swiping: Bool = true) throws -> Fixture {
        let grid = KeyboardKeyGridView(frame: CGRect(x: 0, y: 0, width: 390, height: 216))
        grid.layoutIfNeeded()
        // The short distances the swipe first shipped with, which these tests count in.
        grid.restoreSwipeDistances = KeyboardDeleteSwipeDistances(start: 16, word: 32)
        let shiftKey = try #require(grid.keyViews.first { $0.model.kind == .shift })
        let recorder = Recorder()
        recorder.allowsWatching = watching
        recorder.allowsSwiping = swiping
        grid.onRestoreSwipe = { event in
            recorder.events.append(event)
            switch event {
            case .armed: return recorder.allowsWatching
            case .began: return recorder.allowsSwiping
            case .words, .ended: return true
            }
        }
        let center = shiftKey.convert(CGPoint(x: shiftKey.bounds.midX, y: shiftKey.bounds.midY), to: grid)
        let session = KeyboardKeyTouchSession(keyView: shiftKey, location: center, timestamp: 0)
        let touch = NSObject()
        grid.touchSessions[ObjectIdentifier(touch)] = session
        grid.pressShiftKey(session)
        return Fixture(grid: grid, session: session, recorder: recorder, touch: touch)
    }

    @Test func withNothingToPutBackShiftIsOnlyShift() throws {
        let finger = try pressShift(watching: false)

        #expect(finger.move(right: 40) == false)
        #expect(finger.lift() == false)
        #expect(finger.recorder.events == [.armed])
    }

    @Test func aTapStaysAPressOfShift() throws {
        let finger = try pressShift()

        #expect(finger.move(right: 5, down: 3))
        #expect(finger.lift() == false)
        #expect(finger.recorder.events == [.armed, .ended])
    }

    @Test func aSlideRightPutsBackWordsAndPressesNothing() throws {
        let finger = try pressShift()

        #expect(finger.move(right: 20))
        #expect(finger.move(right: 52))
        #expect(finger.move(right: 0))
        #expect(finger.lift())

        #expect(finger.recorder.events == [.armed, .began(words: 1), .words(2), .words(0), .ended])
    }

    @Test func aFingerMovingClearlyUpFirstIsAPressFreeToSlideOntoAnotherKey() throws {
        let finger = try pressShift()

        #expect(finger.move(right: 2, down: -24) == false)
        #expect(finger.move(right: 80, down: -24) == false)
        #expect(finger.lift() == false)
        #expect(finger.recorder.events == [.armed, .ended])
    }

    @Test func aKeyboardThatCannotTakeTheSwipeLeavesAPressOfShift() throws {
        let finger = try pressShift(swiping: false)

        #expect(finger.move(right: 30) == false)
        #expect(finger.lift() == false)
        #expect(finger.recorder.events == [.armed, .began(words: 1)])
    }

    @Test func anotherFingerLandingEndsTheSwipeAndTheFingerPressesNothing() throws {
        let finger = try pressShift()
        finger.move(right: 52)

        finger.grid.stopRestoreSwipes()

        #expect(finger.move(right: 0))
        #expect(finger.lift())
        #expect(finger.recorder.events == [.armed, .began(words: 2), .ended])
    }

    @Test func lettingGoOfEveryKeyEndsTheSwipe() throws {
        let finger = try pressShift()
        finger.move(right: 20)

        finger.grid.resetInteractionState()

        #expect(finger.recorder.events == [.armed, .began(words: 1), .ended])
    }
}

/// The key in Shift's place on the number and symbol pages, #+= and the 123 that goes back from
/// the #+= page, swipes to put back words as Shift does, while its tap still switches the page and
/// the bottom row's 123 is never watched.
@MainActor
struct KeyboardKeyGridShiftPlaceRestoreSwipeTests {
    private func grid(on page: KeyboardSymbolPage, events: @escaping (KeyboardRestoreSwipeEvent) -> Void) -> KeyboardKeyGridView {
        let grid = KeyboardKeyGridView(frame: CGRect(x: 0, y: 0, width: 390, height: 216))
        grid.setLayout(
            symbolPage: page,
            keysMode: .full,
            isEmojiSearch: false,
            showsEmojiKey: true,
            showsNextKeyboardKey: false,
            fieldKeys: .standard
        )
        grid.layoutIfNeeded()
        grid.restoreSwipeDistances = KeyboardDeleteSwipeDistances(start: 16, word: 32)
        grid.onRestoreSwipe = { event in
            events(event)
            return true
        }
        return grid
    }

    /// Lands a finger on `keyView`, as the grid does for the key in Shift's place.
    private func land(on keyView: KeyboardKeyView, in grid: KeyboardKeyGridView) -> KeyboardKeyTouchSession {
        let center = keyView.convert(CGPoint(x: keyView.bounds.midX, y: keyView.bounds.midY), to: grid)
        let session = KeyboardKeyTouchSession(keyView: keyView, location: center, timestamp: 0)
        grid.touchSessions[ObjectIdentifier(session)] = session
        if grid.isInShiftPlace(keyView) {
            grid.pressShiftKey(session)
        }
        return session
    }

    private func slide(_ session: KeyboardKeyTouchSession, right: CGFloat, in grid: KeyboardKeyGridView) -> Bool {
        let location = CGPoint(x: session.activationLocation.x + right, y: session.activationLocation.y)
        session.location = location
        return grid.followShiftKey(session, to: location)
    }

    @Test func aSlideRightFromAlternateSymbolsPutsBackWords() throws {
        var events: [KeyboardRestoreSwipeEvent] = []
        let grid = grid(on: .primary) { events.append($0) }
        let key = try #require(grid.keyViews.first { $0.model.kind == .alternateSymbols })
        #expect(grid.isInShiftPlace(key))
        let session = land(on: key, in: grid)

        #expect(slide(session, right: 20, in: grid))
        #expect(grid.releaseShiftKey(session))

        #expect(events == [.armed, .began(words: 1), .ended])
    }

    @Test func aSlideRightFrom123OnTheAlternatePagePutsBackWords() throws {
        var events: [KeyboardRestoreSwipeEvent] = []
        let grid = grid(on: .alternate) { events.append($0) }
        let keys = grid.keyViews.filter { $0.model.kind == .numberSymbols }
        #expect(keys.count == 1)
        let key = try #require(keys.first)
        #expect(grid.isInShiftPlace(key))
        let session = land(on: key, in: grid)

        #expect(slide(session, right: 52, in: grid))
        #expect(grid.releaseShiftKey(session))

        #expect(events == [.armed, .began(words: 2), .ended])
    }

    @Test func aTapOnTheKeyInShiftsPlaceStillSwitchesThePage() throws {
        var events: [KeyboardRestoreSwipeEvent] = []
        let grid = grid(on: .primary) { events.append($0) }
        let key = try #require(grid.keyViews.first { $0.model.kind == .alternateSymbols })
        let session = land(on: key, in: grid)

        #expect(slide(session, right: 4, in: grid))
        // Not swiped: the lift is the key's tap.
        #expect(grid.releaseShiftKey(session) == false)
        #expect(events == [.armed, .ended])
    }

    @Test func theBottomRowsPageKeyIsNeverWatched() throws {
        var events: [KeyboardRestoreSwipeEvent] = []
        let lettersGrid = grid(on: .letters) { events.append($0) }
        let pageKey = try #require(lettersGrid.keyViews.first { $0.model.kind == .numberSymbols })
        #expect(lettersGrid.isInShiftPlace(pageKey) == false)
        let primaryGrid = grid(on: .primary) { events.append($0) }
        let abc = try #require(primaryGrid.keyViews.first { $0.model.kind == .abc })
        #expect(primaryGrid.isInShiftPlace(abc) == false)

        let session = land(on: pageKey, in: lettersGrid)

        #expect(slide(session, right: 40, in: lettersGrid) == false)
        #expect(events.isEmpty)
    }

    @Test func aSwipeFromAlternateSymbolsDoesNotOpenCompactKeys() async throws {
        let grid = grid(on: .primary) { _ in }
        let key = try #require(grid.keyViews.first { $0.model.kind == .alternateSymbols })
        let session = land(on: key, in: grid)
        var requested = false
        grid.compactKeysHoldController.begin(onCompactKeysTrigger: true) {
            requested = true
            return true
        }

        #expect(slide(session, right: 20, in: grid))
        try await Task.sleep(for: .milliseconds(700))

        #expect(requested == false)
        grid.releaseShiftKey(session)
    }

    @Test func holdingAlternateSymbolsStillOpensCompactKeys() async throws {
        let grid = grid(on: .primary) { _ in }
        let key = try #require(grid.keyViews.first { $0.model.kind == .alternateSymbols })
        let session = land(on: key, in: grid)
        var requested = false
        grid.compactKeysHoldController.begin(onCompactKeysTrigger: true) {
            requested = true
            return true
        }

        try await Task.sleep(for: .milliseconds(700))

        #expect(requested)
        grid.releaseShiftKey(session)
    }
}

/// Delete on the key grid, its press held off while the finger may swipe, deleting from a field
/// through the text input controller: whatever its press deletes, as the finger lifts or a moment
/// after it lands, is remembered for the swipe from Shift, and a press a slide left called off
/// deletes nothing and changes nothing remembered.
@MainActor
struct KeyboardKeyGridDeletePressRememberedTests {
    /// Long enough for a waiting press to look at its finger once.
    private static let pastPressDelay: Duration = .milliseconds(140)

    @MainActor
    private final class Keyboard {
        let field: RestoreField
        let controller: KeyboardTextInputController
        let grid: KeyboardKeyGridView
        private let deleteKey: KeyboardKeyView
        private var deleteSwipe: KeyboardDeleteSwipeSession?
        private var finger: (session: KeyboardKeyTouchSession, touch: NSObject)?

        init(_ text: String) throws {
            let field = RestoreField(text)
            let controller = KeyboardTextInputController(documentProxy: field, emitKeypress: {})
            let grid = KeyboardKeyGridView(frame: CGRect(x: 0, y: 0, width: 390, height: 216))
            grid.layoutIfNeeded()
            // The standard distances: 40 points before the first word, a hold stopping at 20.
            grid.deleteSwipeDistances = .standard
            self.field = field
            self.controller = controller
            self.grid = grid
            deleteKey = try #require(grid.keyViews.first { $0.model.kind == .delete })
            grid.onKeyActivated = { activation in
                var symbolPage = KeyboardSymbolPage.letters
                return controller.handleKeyActivation(activation.kind, symbolPage: &symbolPage)
            }
            grid.onDeleteWords = { count in
                controller.deleteWordsBackward(count) {}
            }
            // As the keyboard answers with Swipe to Delete Words on.
            grid.onDeleteSwipe = { [unowned self] event in
                switch event {
                case .armed:
                    deleteSwipe = KeyboardDeleteSwipeSession(text: controller)
                    return deleteSwipe != nil
                case let .began(words):
                    return deleteSwipe?.begin(words: words) != nil
                case let .words(words):
                    deleteSwipe?.setDeletedWords(words)
                    return true
                case .ended:
                    deleteSwipe?.commit()
                    deleteSwipe = nil
                    return true
                }
            }
        }

        func land() {
            let center = deleteKey.convert(CGPoint(x: deleteKey.bounds.midX, y: deleteKey.bounds.midY), to: grid)
            let session = KeyboardKeyTouchSession(keyView: deleteKey, location: center, timestamp: 0)
            let touch = NSObject()
            grid.touchSessions[ObjectIdentifier(touch)] = session
            finger = (session, touch)
            grid.pressDeleteKey(session)
        }

        func move(left: CGFloat) {
            guard let session = finger?.session else { return }
            let location = CGPoint(x: session.activationLocation.x - left, y: session.activationLocation.y)
            session.location = location
            grid.followDeleteKey(session, to: location)
        }

        func lift() {
            guard let finger else { return }
            grid.touchSessions[ObjectIdentifier(finger.touch)] = nil
            grid.releaseDeleteKey(finger.session, lifted: true)
            self.finger = nil
        }
    }

    @Test func aTapDeletingAsItLiftsIsRemembered() throws {
        let keyboard = try Keyboard("Hello world")

        keyboard.land()
        #expect(keyboard.field.before == "Hello world")
        keyboard.lift()

        #expect(keyboard.field.before == "Hello worl")
        #expect(keyboard.controller.deletedText?.text == "d")
    }

    @Test func aPressDeletingAMomentAfterItLandsIsRemembered() async throws {
        let keyboard = try Keyboard("Hello world")

        keyboard.land()
        try await Task.sleep(for: Self.pastPressDelay)
        #expect(keyboard.field.before == "Hello worl")
        keyboard.lift()

        #expect(keyboard.field.before == "Hello worl")
        #expect(keyboard.controller.deletedText?.text == "d")
    }

    @Test func aPressCalledOffBySlidingLeftDeletesNothingAndChangesNothingRemembered() throws {
        let keyboard = try Keyboard("Hello world")
        keyboard.land()
        keyboard.lift()
        let remembered = keyboard.controller.deletedText
        #expect(remembered?.text == "d")

        // Past where a hold stops, short of the swipe.
        keyboard.land()
        keyboard.move(left: 25)
        keyboard.lift()

        #expect(keyboard.field.before == "Hello worl")
        #expect(keyboard.controller.deletedText == remembered)
    }

    @Test func aSwipeBeforeThePressDeletesRemembersOnlyItsWordsAndShiftPutsThemBack() throws {
        let keyboard = try Keyboard("Meet me at the station")

        keyboard.land()
        keyboard.move(left: 45)
        keyboard.lift()

        #expect(keyboard.field.before == "Meet me at the ")
        #expect(keyboard.controller.deletedText?.text == "station")
        let deletedText = try #require(keyboard.controller.restorableDeletedText())
        let restore = try #require(KeyboardRestoreSwipeSession(text: keyboard.controller, deletedText: deletedText))
        _ = restore.begin(words: 1)
        #expect(keyboard.field.before == "Meet me at the station")
        #expect(keyboard.controller.deletedText == nil)
    }
}

/// The keyboard's side of the restore swipe.
@MainActor
struct KeyboardViewControllerRestoreSwipeTests {
    @Test func withNothingDeletedAFingerOnShiftIsNeverWatched() {
        let controller = KeyboardViewController(nibName: nil, bundle: nil)
        controller.loadViewIfNeeded()
        controller.viewWillAppear(false)
        controller.textDidChange(nil)

        #expect(controller.handleRestoreSwipe(.armed) == false)
        #expect(controller.restoreSwipe == nil)
        #expect(controller.handleRestoreSwipe(.began(words: 1)) == false)
    }
}

/// A field's text around the cursor, as a document proxy shows it, editing as a host does.
private final class RestoreField: KeyboardTextDocumentProxying {
    /// Everything before the cursor.
    var before: String
    /// Everything after the cursor.
    var after = ""
    var selectedTextValue: String?
    private(set) var inserts: [String] = []
    /// How many times the text around the cursor or the selection was read.
    private(set) var reads = 0

    init(_ before: String) {
        self.before = before
    }

    var documentContextBeforeInput: String? {
        reads += 1
        return before
    }

    var documentContextAfterInput: String? {
        reads += 1
        return after
    }

    var hasText: Bool {
        before.isEmpty == false || after.isEmpty == false
    }

    var selectedText: String? {
        get {
            reads += 1
            return selectedTextValue
        }
        set { selectedTextValue = newValue }
    }

    func insertText(_ text: String) {
        selectedTextValue = nil
        before += text
        inserts.append(text)
    }

    func deleteBackward() {
        if selectedTextValue?.isEmpty == false {
            selectedTextValue = nil
            return
        }
        if before.isEmpty == false {
            before.removeLast()
        }
    }

    func adjustTextPosition(byCharacterOffset offset: Int) {
        if offset < 0 {
            let moved = before.suffix(-offset)
            before.removeLast(moved.count)
            after = moved + after
        } else {
            let moved = after.prefix(offset)
            after.removeFirst(moved.count)
            before += moved
        }
    }
}

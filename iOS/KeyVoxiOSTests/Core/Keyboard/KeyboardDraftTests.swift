import Foundation
import KeyVoxPredictiveKeyboard
import Testing
import UIKit
@testable import KeyVox_iOS

/// The keyboard's draft: typing into it, its caret and selection, dictating more into it, Insert
/// and Replace, discarding, and keeping it in the App Group.
@MainActor
struct KeyboardDraftTests {
    // MARK: - Typing, caret, and selection

    @Test func typingGoesInAtTheCaretAndReturnStartsANewLine() {
        var draft = KeyboardDraft(text: "Hello world", caret: 5)

        draft.insert(",")
        draft.insert("\n")
        draft.insert("dear")

        #expect(draft.text == "Hello,\ndear world")
        #expect(draft.caret == 11)
    }

    @Test func deleteTakesWholeCharactersAndWords() {
        var draft = KeyboardDraft(text: "Hi 👍🏽")
        let deletedEmoji = draft.deleteBackward()
        #expect(deletedEmoji)
        #expect(draft.text == "Hi ")

        var words = KeyboardDraft(text: "one two three  ")
        let deletedOne = words.deleteWordsBackward(1)
        #expect(deletedOne)
        #expect(words.text == "one two ")
        let deletedTwo = words.deleteWordsBackward(2)
        #expect(deletedTwo)
        #expect(words.text == "")
        let deletedNothing = words.deleteBackward()
        #expect(deletedNothing == false)
    }

    @Test func caretSnapsToTheNearestPlaceBetweenCharacters() {
        // The thumbs up with its skin tone is four UTF-16 units, 3 to 7.
        var draft = KeyboardDraft(text: "Hi 👍🏽!")
        draft.placeCaret(at: 4)
        #expect(draft.caret == 3)
        draft.placeCaret(at: 6)
        #expect(draft.caret == 7)
        draft.placeCaret(at: 99)
        #expect(draft.caret == draft.text.utf16.count)
        draft.placeCaret(at: -5)
        #expect(draft.caret == 0)
    }

    @Test func doubleTapSelectsTheWordAndTypingReplacesIt() {
        var draft = KeyboardDraft(text: "Hello old friend")

        draft.selectWord(at: 7)
        #expect(draft.selectedText == "old")
        draft.insert("dear")

        #expect(draft.text == "Hello dear friend")
        #expect(draft.hasSelection == false)
        #expect(draft.caret == 10)

        // On the space between words there is no word, so the caret goes there.
        var space = KeyboardDraft(text: "a  b")
        space.selectWord(at: 2)
        #expect(space.hasSelection == false)
        #expect(space.caret == 2)
    }

    @Test func deleteTakesTheSelection() {
        var draft = KeyboardDraft(text: "Hello old friend")
        draft.select(6..<10)

        draft.deleteBackward()

        #expect(draft.text == "Hello friend")
    }

    @Test func accentEditReplacesTheLetterBeforeTheCaret() {
        var draft = KeyboardDraft(text: "cafe au", caret: 4)

        draft.apply(TextEdit(deleteCount: 1, insertText: "é"))

        #expect(draft.text == "café au")
        #expect(draft.caret == 4)
    }

    @Test func editorSavesEveryChange() {
        let harness = DictationDraftHarness()
        harness.draft.open()

        harness.draft.type("Hi")
        #expect(harness.store.record?.text == "Hi")
        harness.draft.placeCaret(at: 0)
        #expect(harness.store.record?.caretUTF16Offset == 0)
        harness.draft.deleteBackward()
        #expect(harness.store.record?.text == "Hi")
        harness.draft.placeCaret(at: 2)
        harness.draft.deleteBackward()
        harness.draft.deleteBackward()
        // An empty draft is not kept.
        #expect(harness.store.record == nil)
    }

    // MARK: - Dictating more into the draft

    @Test func dictatingMoreGoesInAtTheCaretComposedForTheDraft() {
        let stored = KeyboardDraftRecord(draft: KeyboardDraft(text: "We met at the cafe yesterday.", caret: 13), updatedAt: .now)
        let harness = DictationDraftHarness(stored: stored)
        harness.draft.open()

        #expect(harness.tapMic() == .started)
        #expect(harness.flow.dictatesIntoDraft)
        #expect(harness.flow.showsPanel == false)
        harness.speak("old town")
        #expect(harness.draft.liveWords == "old town")
        #expect(harness.draft.draft.text == "We met at the cafe yesterday.")
        #expect(harness.tapMic() == .stopped)
        harness.dictation.deliver("Old town.")

        #expect(harness.draft.draft.text == "We met at the old town cafe yesterday.")
        #expect(harness.draft.liveWords == nil)
        #expect(harness.document.insertedTexts.isEmpty)
    }

    @Test func dictatingMoreReplacesTheSelection() {
        let harness = DictationDraftHarness(stored: KeyboardDraftRecord(draft: KeyboardDraft(text: "Hello old friend"), updatedAt: .now))
        harness.draft.open()
        harness.draft.selectWord(at: 7)

        harness.tapMic()
        harness.tapMic()
        harness.dictation.deliver("Dear.")

        #expect(harness.draft.draft.text == "Hello dear friend")
    }

    @Test func cancellingDictationIntoTheDraftLeavesItUnchanged() {
        let harness = DictationDraftHarness(stored: KeyboardDraftRecord(draft: KeyboardDraft(text: "Keep this."), updatedAt: .now))
        harness.draft.open()

        harness.tapMic()
        harness.speak("Not this")
        harness.flow.cancelTapped()
        harness.dictation.deliver("Not this.")

        #expect(harness.draft.draft.text == "Keep this.")
        #expect(harness.draft.liveWords == nil)
        #expect(harness.draft.isOpen)
        #expect(harness.flow.isRunning == false)
    }

    @Test func typingWhileDictatingIntoTheDraftStopsItAndTypesAfterTheText() {
        let harness = DictationDraftHarness(stored: KeyboardDraftRecord(draft: KeyboardDraft(text: "Start."), updatedAt: .now))
        harness.draft.open()
        harness.tapMic()

        harness.tapKey(.character("!"))
        harness.tapKey(.space)
        #expect(harness.dictation.stopCount == 1)
        harness.dictation.deliver("More.")

        #expect(harness.draft.draft.text == "Start. More.! ")
        #expect(harness.document.insertedTexts.isEmpty)
    }

    // MARK: - Insert

    @Test func insertPutsTheDraftAtTheCursorComposedForTheFieldAndRemovesIt() {
        let harness = DictationDraftHarness(text: "We met at the cafe yesterday.", caret: 13)
        harness.dictateIntoDraft("old town.")

        harness.insert()

        #expect(harness.insertOutcomes == [.inserted])
        #expect(harness.document.text == "We met at the old town cafe yesterday.")
        #expect(harness.draft.isOpen == false)
        #expect(harness.draft.hasDraft == false)
        #expect(harness.store.record == nil)
    }

    @Test func insertReplacesTheFieldsSelection() {
        let harness = DictationDraftHarness(text: "Hello old friend")
        harness.dictateIntoDraft("Dear.")
        harness.document.select(6..<9)

        harness.insert()

        #expect(harness.document.text == "Hello dear friend")
    }

    @Test func insertAtEndWalksPastTextTheHostCutsShort() {
        let text = "First line.\nSecond line.\nThird line."
        let harness = DictationDraftHarness(text: text, caret: 0)
        harness.document.afterLimit = 8
        harness.dictateIntoDraft("Last words.")

        harness.insert(at: .end)
        harness.scheduler.runUntilIdle()

        #expect(harness.document.text == text + " Last words.")
        #expect(harness.document.moveCount > 1)
        #expect(harness.insertOutcomes == [.inserted])
        #expect(harness.draft.hasDraft == false)
    }

    @Test func insertAtEndWaitsForAHostThatMovesTheCursorLater() {
        let harness = DictationDraftHarness(text: "Hello there", caret: 2)
        harness.document.afterLimit = 4
        harness.document.movesLater = harness.scheduler
        harness.dictateIntoDraft("Done.")

        harness.insert(at: .end)
        #expect(harness.insertOutcomes.isEmpty)
        #expect(harness.draft.hasDraft)
        harness.scheduler.runUntilIdle()

        #expect(harness.document.text == "Hello there. Done." || harness.document.text == "Hello there done.")
        #expect(harness.document.text.hasPrefix("Hello there"))
        #expect(harness.document.caret == harness.document.text.count)
        #expect(harness.insertOutcomes == [.inserted])
    }

    @Test func insertAtEndGivesUpOnAHostThatNeverCatchesUp() {
        let harness = DictationDraftHarness(text: "Hello there", caret: 0)
        // The host takes the moves but never shows them.
        harness.document.movesLater = DraftTestScheduler()
        harness.dictateIntoDraft("Done.")

        harness.insert(at: .end)
        let rounds = harness.scheduler.runUntilIdle()

        #expect(rounds <= KeyboardFieldEndCursor.catchUpChecks + 1)
        #expect(harness.insertOutcomes == [.inserted])
        #expect(harness.draft.hasDraft == false)
    }

    @Test func blankDraftInsertsNothing() {
        let harness = DictationDraftHarness(text: "Field")
        harness.draft.open()
        harness.draft.type("   ")

        harness.insert()

        #expect(harness.insertOutcomes == [.nothing])
        #expect(harness.document.text == "Field")
    }

    // MARK: - Edit Field's drafts: Replace

    private static func fieldEditRecord(text: String, original: String, isSelection: Bool = false) -> KeyboardDraftRecord {
        KeyboardDraftRecord(
            draft: KeyboardDraft(
                text: text,
                fieldEdit: KeyboardDraftFieldEdit(
                    originalText: original,
                    isSelection: isSelection,
                    originalCaretUTF16Offset: 0,
                    documentIdentifier: nil
                )
            ),
            updatedAt: .now
        )
    }

    @Test func replaceHandsTheEditedTextToTheReplacer() {
        let harness = DictationDraftHarness(text: "Teh text", stored: Self.fieldEditRecord(text: "The text", original: "Teh text"))
        harness.draft.reloadAndOpen(expanded: true)
        #expect(harness.draft.editsField)
        #expect(harness.draft.isExpanded)

        harness.insert()

        #expect(harness.replacer.replacements.count == 1)
        #expect(harness.replacer.replacements.first?.1 == "The text")
        #expect(harness.insertOutcomes == [.replaced])
        #expect(harness.draft.hasDraft == false)
        #expect(harness.draft.notice == nil)
    }

    @Test func replaceOnAChangedFieldInsertsAtTheCursorWithANotice() {
        let harness = DictationDraftHarness(text: "Other", caret: 5, stored: Self.fieldEditRecord(text: "Fixed.", original: "Fixd."))
        harness.replacer.result = .mismatch
        harness.draft.reloadAndOpen(expanded: false)

        harness.insert()

        #expect(harness.insertOutcomes == [.insertedAtCursorInstead])
        #expect(harness.document.text == "Other fixed.")
        #expect(harness.draft.notice == .insertedAtCursorInstead)
        harness.scheduler.runAll()
        #expect(harness.draft.notice == nil)
    }

    @Test func fieldEditOffersNoInsertAtEndAndDiscardJustCloses() {
        let harness = DictationDraftHarness(text: "Field text", stored: Self.fieldEditRecord(text: "A much longer edited field text here", original: "Field text"))
        harness.draft.reloadAndOpen(expanded: false)

        harness.draft.askInsertPlace()
        #expect(harness.draft.question == nil)
        #expect(harness.draft.discardTapped())

        #expect(harness.draft.isOpen == false)
        #expect(harness.draft.hasDraft == false)
        #expect(harness.document.text == "Field text")
        #expect(harness.replacer.replacements.isEmpty)
    }

    @Test func standInReplacerReplacesASelectionOrAWholeTextItStillSees() {
        let selection = DraftTestDocument(text: "Hello old friend")
        selection.select(6..<9)
        let selectionEdit = KeyboardDraftFieldEdit(originalText: "old", isSelection: true, originalCaretUTF16Offset: 0, documentIdentifier: nil)
        var results: [KeyboardFieldTextReplacement] = []
        KeyboardVisibleFieldTextReplacer(document: selection).replace(selectionEdit, with: "dear") { results.append($0) }
        #expect(selection.text == "Hello dear friend")

        let whole = DraftTestDocument(text: "Teh text", caret: 2)
        let wholeEdit = KeyboardDraftFieldEdit(originalText: "Teh text", isSelection: false, originalCaretUTF16Offset: 2, documentIdentifier: nil)
        KeyboardVisibleFieldTextReplacer(document: whole).replace(wholeEdit, with: "The text") { results.append($0) }
        #expect(whole.text == "The text")

        let changed = DraftTestDocument(text: "Teh text!", caret: 2)
        KeyboardVisibleFieldTextReplacer(document: changed).replace(wholeEdit, with: "The text") { results.append($0) }
        #expect(changed.text == "Teh text!")

        let cutShort = DraftTestDocument(text: "Teh text", caret: 0)
        cutShort.afterLimit = 3
        KeyboardVisibleFieldTextReplacer(document: cutShort).replace(wholeEdit, with: "The text") { results.append($0) }
        #expect(cutShort.text == "Teh text")

        #expect(results == [.replaced, .replaced, .mismatch, .mismatch])
    }

    // MARK: - Discard

    @Test func shortDraftDiscardsAtOnceAndALongerOneAsksFirst() {
        let short = DictationDraftHarness()
        short.draft.open()
        short.draft.type("Twelve chars")
        #expect(short.draft.discardTapped())
        #expect(short.draft.hasDraft == false)
        #expect(short.store.record == nil)

        let long = DictationDraftHarness()
        long.draft.open()
        long.draft.type("This draft is long enough to ask.")
        #expect(long.draft.discardTapped() == false)
        #expect(long.draft.question == .discard)
        #expect(long.draft.hasDraft)
        long.draft.dismissQuestion()
        #expect(long.draft.question == nil)
        #expect(long.draft.hasDraft)

        #expect(long.draft.discardTapped() == false)
        long.draft.discard()
        #expect(long.draft.hasDraft == false)
        #expect(long.draft.isOpen == false)
        #expect(long.store.record == nil)
    }

    // MARK: - Kept in the App Group, and the chip that reopens it

    @Test func draftOutlivesTheKeyboardAndComesBackClosedWithAChip() {
        let harness = DictationDraftHarness()
        harness.dictateIntoDraft("Three little words.")
        #expect(harness.draft.chipTitle == nil)

        harness.recreateKeyboard()

        #expect(harness.draft.isOpen == false)
        #expect(harness.draft.draft.text == "Three little words.")
        #expect(harness.draft.chipTitle == "Draft · 3 words")
        harness.draft.open()
        #expect(harness.draft.chipTitle == nil)
    }

    @Test func recordIsTheSharedJSON() throws {
        let fieldEdit = KeyboardDraftFieldEdit(
            originalText: "Field",
            isSelection: true,
            originalCaretUTF16Offset: 2,
            documentIdentifier: UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")
        )
        let record = KeyboardDraftRecord(
            draft: KeyboardDraft(text: "Draft", caret: 3, fieldEdit: fieldEdit),
            updatedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
        let data = try JSONEncoder().encode(record)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(json["text"] as? String == "Draft")
        #expect(json["caretUTF16Offset"] as? Int == 3)
        #expect(json["updatedAt"] as? String == "2027-01-15T08:00:00Z")
        let edit = try #require(json["fieldEdit"] as? [String: Any])
        #expect(edit["originalText"] as? String == "Field")
        #expect(edit["isSelection"] as? Bool == true)
        #expect(edit["originalCaretUTF16Offset"] as? Int == 2)
        #expect(edit["documentIdentifier"] as? String == "6F9619FF-8B86-D011-B42D-00C04FC964FF")
        #expect(try JSONDecoder().decode(KeyboardDraftRecord.self, from: data) == record)

        // Without a field edit there is no key for it.
        let plain = try JSONEncoder().encode(KeyboardDraftRecord(draft: KeyboardDraft(text: "Hi"), updatedAt: .now))
        let plainJSON = try #require(JSONSerialization.jsonObject(with: plain) as? [String: Any])
        #expect(plainJSON["fieldEdit"] == nil)
    }

    @Test func recordReadsWhatOtherWritersMayWrite() throws {
        let fractional = #"{"text":"A","caretUTF16Offset":1,"updatedAt":"2027-01-15T08:00:00.250Z"}"#
        let seconds = #"{"text":"B","caretUTF16Offset":9,"updatedAt":1800000000}"#
        let noCaret = #"{"text":"Cé","updatedAt":"2027-01-15T08:00:00Z"}"#

        let first = try JSONDecoder().decode(KeyboardDraftRecord.self, from: Data(fractional.utf8))
        #expect(abs(first.updatedAt.timeIntervalSince1970 - 1_800_000_000.25) < 0.001)
        let second = try JSONDecoder().decode(KeyboardDraftRecord.self, from: Data(seconds.utf8))
        #expect(second.updatedAt == Date(timeIntervalSince1970: 1_800_000_000))
        // A caret past the end is kept inside the text.
        #expect(second.draft.caret == 1)
        let third = try JSONDecoder().decode(KeyboardDraftRecord.self, from: Data(noCaret.utf8))
        #expect(third.draft.caret == 2)
    }

    @Test func storeKeepsTheDraftUnderItsAppGroupKey() throws {
        let suiteName = "KeyboardDraftTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = KeyboardDraftStore(defaults: defaults)
        let record = KeyboardDraftRecord(draft: KeyboardDraft(text: "Kept", caret: 2), updatedAt: Date(timeIntervalSince1970: 1_800_000_000))

        store.save(record)
        #expect(UserDefaultsKeys.keyboardDraft == "KeyVox.Keyboard.Draft")
        #expect(defaults.data(forKey: "KeyVox.Keyboard.Draft") != nil)
        #expect(store.load() == record)

        // Another writer's JSON as a string reads too.
        defaults.set(#"{"text":"From a string","caretUTF16Offset":4,"updatedAt":"2027-01-15T08:00:00Z"}"#, forKey: "KeyVox.Keyboard.Draft")
        #expect(store.load()?.text == "From a string")

        store.save(nil)
        #expect(defaults.object(forKey: "KeyVox.Keyboard.Draft") == nil)
        #expect(store.load() == nil)
    }

    // MARK: - The draft's view

    @Test func tapInTheTextPlacesTheCaretAtTheNearestCharacter() {
        let view = KeyboardDraftTextView(frame: CGRect(x: 0, y: 0, width: 300, height: 140))
        view.show(text: "Hello world", selection: 11..<11, liveWords: nil, sizeScale: 1)
        view.layoutIfNeeded()

        let start = view.offset(at: CGPoint(x: 2, y: 18))
        let end = view.offset(at: CGPoint(x: 290, y: 18))
        let middle = view.offset(at: CGPoint(x: 46, y: 18))

        #expect(start == 0)
        #expect(end == 11)
        #expect(middle > 0 && middle < 11)
        #expect(view.isCaretShown)

        let caretAtEnd = view.caretFrame
        view.show(text: "Hello world", selection: 0..<0, liveWords: nil, sizeScale: 1)
        view.layoutIfNeeded()
        #expect(view.caretFrame.minX < caretAtEnd.minX)

        view.show(text: "Hello world", selection: 0..<5, liveWords: nil, sizeScale: 1)
        view.layoutIfNeeded()
        #expect(view.isCaretShown == false)
    }

    @Test func actionRowShowsInsertOrReplaceAndStopWhileDictating() {
        let view = KeyboardDraftView(frame: CGRect(x: 0, y: 0, width: 390, height: 200))
        view.apply(KeyboardDraftView.Content(text: "Draft"))
        view.layoutIfNeeded()
        #expect(view.visibleActionButtons.map { $0 === view.insertButton || $0 === view.insertPlacesButton }.filter { $0 }.count == 2)
        #expect(view.visibleActionButtons.contains { $0 === view.expandButton })
        for button in view.visibleActionButtons {
            #expect(view.bounds.contains(button.frame), "\(button.accessibilityLabel ?? "")")
        }

        view.apply(KeyboardDraftView.Content(text: "Draft", editsField: true))
        view.layoutIfNeeded()
        #expect(view.insertButton.isHidden == false)
        #expect(view.insertPlacesButton.isHidden)

        view.apply(KeyboardDraftView.Content(text: "Draft", dictation: .listening))
        view.layoutIfNeeded()
        #expect(view.visibleActionButtons.count == 2)
        #expect(view.insertButton.isHidden)
        #expect(view.cancelDictationButton.isHidden == false)

        view.apply(KeyboardDraftView.Content(text: "Draft", question: .insertPlace))
        view.layoutIfNeeded()
        #expect(view.insertAtEndButton.isHidden == false)
        #expect(view.insertAtCursorButton.isHidden == false)

        view.apply(KeyboardDraftView.Content(text: "Draft", question: .discard))
        view.layoutIfNeeded()
        #expect(view.confirmDiscardButton.isHidden == false)
        #expect(view.keepButton.isHidden == false)
    }

    @Test func draftGrowsTheKeyboardByItsAreaOrToNearlyTheWholeScreen() {
        let portrait = KeyboardDraftGeometry.addedHeight(keyboardHeight: 291, isExpanded: false, isLandscape: false, display: .standard, zoom: .none, screenHeight: 874)
        #expect(portrait == 140)
        let landscape = KeyboardDraftGeometry.addedHeight(keyboardHeight: 200, isExpanded: false, isLandscape: true, display: .standard, zoom: .none, screenHeight: 402)
        #expect(landscape == 80)
        let zoomed = KeyboardDraftGeometry.addedHeight(keyboardHeight: 291, isExpanded: false, isLandscape: false, display: .standard, zoom: KeyboardDisplayZoom(sizeScale: 0.9), screenHeight: 874)
        #expect(abs(zoomed - 126) < 0.001)

        let expanded = KeyboardDraftGeometry.addedHeight(keyboardHeight: 291, isExpanded: true, isLandscape: false, display: .standard, zoom: .none, screenHeight: 874)
        #expect(expanded == 874 - KeyboardDraftGeometry.expandedTopRoom - 291)
        let expandedLandscape = KeyboardDraftGeometry.addedHeight(keyboardHeight: 200, isExpanded: true, isLandscape: true, display: .standard, zoom: .none, screenHeight: 402)
        #expect(expandedLandscape == 402 - KeyboardDraftGeometry.landscapeExpandedTopRoom - 200)
        let pad = KeyboardDraftGeometry.addedHeight(keyboardHeight: 398, isExpanded: true, isLandscape: false, display: .pad, zoom: .none, screenHeight: 1366)
        #expect(pad == 1366 * KeyboardDraftGeometry.padExpandedScreenShare - 398)
        // Never shorter expanded than collapsed.
        let tiny = KeyboardDraftGeometry.addedHeight(keyboardHeight: 300, isExpanded: true, isLandscape: true, display: .standard, zoom: .none, screenHeight: 320)
        #expect(tiny == KeyboardDraftGeometry.landscapeDraftAreaHeight)
    }

    // MARK: - The keyboard

    @Test func keyboardShowsTheDraftOverTheKeysTallerAndTypesIntoIt() throws {
        let store = KeyboardDraftStore()
        store.save(KeyboardDraftRecord(draft: KeyboardDraft(text: "Hi"), updatedAt: .now))
        defer { store.save(nil) }
        KeyboardTestAppGroup.resetDictation()
        let controller = KeyboardViewController(nibName: nil, bundle: nil)
        controller.loadViewIfNeeded()
        controller.viewWillAppear(false)
        let keysHeight = try #require(controller.primaryHeightConstraint?.constant)

        #expect(controller.showsDraft == false)
        #expect(controller.showsDraftChip)
        #expect(controller.rootContainerView?.suggestionBarView.shownDraftChipTitle == "Draft · 1 words")

        controller.presentDraftEditor(expanded: false)
        #expect(controller.showsDraft)
        #expect(controller.draftView?.isHidden == false)
        #expect(controller.rootContainerView?.hidesToolbar == true)
        #expect(controller.primaryHeightConstraint?.constant == keysHeight + KeyboardDraftGeometry.draftAreaHeight)
        #expect(controller.rootHeightConstraint?.isActive == true)

        let activation = KeyboardKeyActivation(
            kind: .character("!"),
            location: .zero,
            keyFrame: .zero,
            timestamp: 0,
            isRepeat: false,
            isHeldKeyChoice: false
        )
        #expect(controller.handleKeyActivation(activation))
        #expect(controller.draftEditor.draft.text == "Hi!")
        #expect(store.load()?.text == "Hi!")

        controller.draftEditor.toggleExpanded()
        #expect(controller.showsExpandedDraft)
        #expect(try #require(controller.primaryHeightConstraint?.constant) > keysHeight + KeyboardDraftGeometry.draftAreaHeight)

        controller.draftEditor.discard()
        #expect(controller.showsDraft == false)
        #expect(controller.primaryHeightConstraint?.constant == keysHeight)
        #expect(controller.rootTopConstraint?.isActive == true)
    }
}

import Foundation
import Testing
@testable import KeyVox_iOS

@MainActor
struct KeyboardFieldTextReplacerTests {
    private typealias Rig = KeyboardFieldEditTestRig

    // MARK: Replacing

    @Test func replacesOnlyThePartThatChangedAndPutsTheCursorWhereTheEditorHadIt() async {
        let original = "Привет, мир! 👨‍👩‍👧 Это длинное сообщение. Café e\u{301}. Конец 🇫🇮."
        let edited = "Привет, мир! 👨‍👩‍👧 Это короткое сообщение 👍🏽. Café e\u{301}. Конец 🇫🇮."
        let caret = 8
        let host = KeyboardFakeHostField(text: original, caretUTF16Offset: caret, contextLimit: .characters(6), moveLatency: 3)
        let editedCaret = edited.range(of: "👍🏽")!.upperBound.utf16Offset(in: edited)

        let outcome = await Rig.replace(
            in: host,
            original: Rig.fieldEdit(original, caretUTF16Offset: caret),
            with: edited,
            caretUTF16Offset: editedCaret
        )

        #expect(outcome == .replaced)
        #expect(KeyboardFieldText.equal(host.text, edited))
        #expect(host.caret == editedCaret)
        // "длинное сообщение" against "короткое сообщение 👍🏽": the changed middle only.
        #expect(host.deleteCount == "длинное сообщение".count)
        #expect(host.insertedTexts.joined() == "короткое сообщение 👍🏽")
    }

    @Test func replacesInAFieldThatShowsOneLineAtATime() async {
        let original = "Hi team,\n\nThe release is on Friday.\nThanks"
        let edited = "Hi team,\n\nThe release moved to Monday.\nThanks!"
        let host = KeyboardFakeHostField(text: original, caretUTF16Offset: 3, contextLimit: .line)

        let outcome = await Rig.replace(in: host, original: Rig.fieldEdit(original, caretUTF16Offset: 3), with: edited)

        #expect(outcome == .replaced)
        #expect(host.text == edited)
    }

    @Test func replacesAnEmptyFieldByTypingTheText() async {
        let host = KeyboardFakeHostField(text: "")

        let outcome = await Rig.replace(in: host, original: Rig.fieldEdit(""), with: "Новый текст")

        #expect(outcome == .replaced)
        #expect(host.text == "Новый текст")
        #expect(host.deleteCount == 0)
    }

    @Test func leavesTheFieldAloneWhenNothingChanged() async {
        let host = KeyboardFakeHostField("Same| text", contextLimit: .characters(4))

        let outcome = await Rig.replace(in: host, original: Rig.fieldEdit("Same text", caretUTF16Offset: 4), with: "Same text")

        #expect(outcome == .unchanged)
        #expect(host.editCount == 0)
        #expect(host.caret == 4)
    }

    @Test func replacesASelectionWithOneInsertAndNoWalking() async {
        let text = "Keep this. Edit ✍️ только это. Keep that."
        let selected = "Edit ✍️ только это."
        let start = text.range(of: selected)!.lowerBound.utf16Offset(in: text)
        let host = KeyboardFakeHostField(text: text, caretUTF16Offset: start, selectionUTF16Length: selected.utf16.count)

        let outcome = await Rig.replace(
            in: host,
            original: Rig.fieldEdit(selected, isSelection: true),
            with: "Edited 🎉 text."
        )

        #expect(outcome == .replaced)
        #expect(host.text == "Keep this. Edited 🎉 text. Keep that.")
        #expect(host.deleteCount == 0)
        #expect(host.insertedTexts == ["Edited 🎉 text."])
        #expect(host.movesRequested.isEmpty)
    }

    @Test func deletesALongTextInBatchesWithPausesBetween() async {
        let original = (0..<120).map { "Line \($0) of a long message that goes on and on.\n" }.joined()
        let edited = "Short now."
        let host = KeyboardFakeHostField(text: original, caretUTF16Offset: 0, contextLimit: .characters(400), moveLatency: 2)
        let timing = KeyboardFieldWalkTiming.host

        let outcome = await Rig.replace(in: host, original: Rig.fieldEdit(original, caretUTF16Offset: 0), with: edited)

        #expect(outcome == .replaced)
        #expect(host.text == edited)
        #expect(original.count > 5_000)
        #expect(host.deleteCount == original.count)
        // The keyboard never deletes more than a batch without pausing.
        #expect(host.maxEditsBetweenPauses <= timing.deleteBatchSize)
        #expect(host.pauseCount >= original.count / timing.deleteBatchSize)
    }

    // MARK: Unsafe: nothing in the field changes

    @Test func anIncompleteReadIsUnsafe() async {
        let original = "Some text that goes on"
        let host = KeyboardFakeHostField(text: original, caretUTF16Offset: 4, contextLimit: .characters(4))
        host.ignoresMoves = true

        let outcome = await Rig.replace(in: host, original: Rig.fieldEdit(original, caretUTF16Offset: 4), with: "Other")

        #expect(outcome == .unsafe(.incompleteRead))
        #expect(host.editCount == 0)
        #expect(host.text == original)
    }

    @Test func aReadThatTimesOutIsUnsafe() async {
        var timing = KeyboardFieldWalkTiming.host
        timing.readTimeout = .milliseconds(60)
        let original = String(repeating: "Many short steps. ", count: 8)
        let host = KeyboardFakeHostField(text: original, caretUTF16Offset: 20, contextLimit: .characters(3), moveLatency: 3)

        let outcome = await Rig.replace(in: host, original: Rig.fieldEdit(original, caretUTF16Offset: 20), with: "x", timing: timing)

        #expect(outcome == .unsafe(.incompleteRead))
        #expect(host.editCount == 0)
        #expect(host.caret == 20)
    }

    @Test func aFieldPastTheCapIsUnsafe() async {
        let original = String(repeating: "abc ", count: 10)
        let grown = String(repeating: "abc ", count: 40)
        let host = KeyboardFakeHostField(text: grown, caretUTF16Offset: 0, contextLimit: .characters(10))

        let fieldGrew = await Rig.replace(in: host, original: Rig.fieldEdit(original), with: "x", maximumUTF16Length: 100)
        let originalTooLong = await Rig.replace(in: host, original: Rig.fieldEdit(grown), with: "x", maximumUTF16Length: 100)

        #expect(fieldGrew == .unsafe(.hitCap))
        #expect(originalTooLong == .unsafe(.hitCap))
        #expect(host.editCount == 0)
        #expect(host.text == grown)
    }

    @Test func contentTheKeyboardCannotSeeIsUnsafe() async {
        // The original held an image.
        let withImage = "Look \u{FFFC} at this"
        let imageHost = KeyboardFakeHostField(text: withImage, caretUTF16Offset: 0)
        let imageOutcome = await Rig.replace(in: imageHost, original: Rig.fieldEdit(withImage), with: "Look at this")

        // The field now holds a mention it did not have.
        let plain = "Hello there, team"
        let mentionHost = KeyboardFakeHostField(text: "Hello \u{FFFC}there, team", caretUTF16Offset: 0)
        let mentionOutcome = await Rig.replace(in: mentionHost, original: Rig.fieldEdit(plain), with: "Hi")

        // A selection with an inline object in it.
        let selectionHost = KeyboardFakeHostField(text: "a\u{FFFC}b", caretUTF16Offset: 0, selectionUTF16Length: 3)
        let selectionOutcome = await Rig.replace(in: selectionHost, original: Rig.fieldEdit("abc", isSelection: true), with: "x")

        #expect(imageOutcome == .unsafe(.containsAttachments))
        #expect(mentionOutcome == .unsafe(.containsAttachments))
        #expect(selectionOutcome == .unsafe(.containsAttachments))
        for host in [imageHost, mentionHost, selectionHost] {
            #expect(host.editCount == 0)
        }
        #expect(imageHost.movesRequested.isEmpty)
    }

    @Test func aFieldThatChangesRightBeforeDeletingIsUnsafe() async {
        let original = "The meeting is on Tuesday at noon."
        let edited = "The meeting is on Thursday at noon."
        // How many moves a read of this field takes; the next one goes to the part that changed.
        let probe = KeyboardFakeHostField(text: original, caretUTF16Offset: 5, contextLimit: .characters(8))
        _ = await Rig.read(probe)
        let readMoves = probe.movesRequested.count

        let host = KeyboardFakeHostField(text: original, caretUTF16Offset: 5, contextLimit: .characters(8))
        host.willApplyMove = { [unowned host] applied in
            guard applied == readMoves else { return }
            // The user's other device, or the app, changes the text in between.
            host.userSets("The meeting is on Monday, at noon.", caretUTF16Offset: 5)
        }

        let outcome = await Rig.replace(in: host, original: Rig.fieldEdit(original, caretUTF16Offset: 5), with: edited)

        #expect(outcome == .unsafe(.contextChanged))
        #expect(host.editCount == 0)
        #expect(host.text == "The meeting is on Monday, at noon.")
    }

    @Test func aFieldOfAnotherLengthIsUnsafe() async {
        let original = "Draft reply"
        let host = KeyboardFakeHostField(text: "Draft reply, sent", caretUTF16Offset: 0)

        let outcome = await Rig.replace(in: host, original: Rig.fieldEdit(original), with: "New reply")

        #expect(outcome == .unsafe(.lengthMismatch))
        #expect(host.editCount == 0)
        #expect(host.caret == 0)
    }

    @Test func aFieldWithOtherTextOfTheSameLengthIsUnsafe() async {
        let original = "Draft reply"
        let host = KeyboardFakeHostField(text: "Other reply", caretUTF16Offset: 3)

        let outcome = await Rig.replace(in: host, original: Rig.fieldEdit(original), with: "New reply")

        #expect(outcome == .unsafe(.textChanged))
        #expect(host.editCount == 0)
        #expect(host.caret == 3)
    }

    @Test func aPrecomposedLetterDoesNotMatchTheSameLetterWithACombiningAccent() async {
        let host = KeyboardFakeHostField(text: "Cafe\u{301}", caretUTF16Offset: 0)

        let outcome = await Rig.replace(in: host, original: Rig.fieldEdit("Café"), with: "Bar")

        #expect(outcome == .unsafe(.lengthMismatch))
        #expect(host.editCount == 0)
    }

    @Test func aSelectionThatIsGoneOrDifferentIsUnsafe() async {
        let selected = "only this"
        let goneHost = KeyboardFakeHostField(text: "Keep only this here", caretUTF16Offset: 9)
        let gone = await Rig.replace(in: goneHost, original: Rig.fieldEdit(selected, isSelection: true), with: "that")

        let otherHost = KeyboardFakeHostField(text: "Keep only that here", caretUTF16Offset: 5, selectionUTF16Length: 9)
        let other = await Rig.replace(in: otherHost, original: Rig.fieldEdit(selected, isSelection: true), with: "that")

        let longerHost = KeyboardFakeHostField(text: "Keep only this here", caretUTF16Offset: 5, selectionUTF16Length: 14)
        let longer = await Rig.replace(in: longerHost, original: Rig.fieldEdit(selected, isSelection: true), with: "that")

        // A selection made since the whole text was read.
        let selectedSinceHost = KeyboardFakeHostField(text: "Keep only this here", caretUTF16Offset: 5, selectionUTF16Length: 4)
        let selectedSince = await Rig.replace(in: selectedSinceHost, original: Rig.fieldEdit("Keep only this here"), with: "x")

        #expect(gone == .unsafe(.textChanged))
        #expect(other == .unsafe(.textChanged))
        #expect(longer == .unsafe(.lengthMismatch))
        #expect(selectedSince == .unsafe(.textChanged))
        for host in [goneHost, otherHost, longerHost, selectedSinceHost] {
            #expect(host.editCount == 0)
            #expect(host.movesRequested.isEmpty)
        }
    }

    // MARK: Failing once begun

    @Test func stopsWhenTheFieldDeletesMoreThanOneCharacterAtATime() async {
        // A field that deletes an inline object whole, which looked like plain text.
        let original = "Hi @Anna Petrova, see you"
        let edited = "Hi, see you"
        let host = KeyboardFakeHostField(text: original, caretUTF16Offset: 0, contextLimit: .characters(30))
        host.charactersRemovedPerDelete = 2

        let outcome = await Rig.replace(in: host, original: Rig.fieldEdit(original), with: edited)

        #expect(outcome == .failed(.deletionDiverged))
        #expect(host.insertedTexts.isEmpty)
    }
}

import Foundation
import Testing
@testable import KeyVox_iOS

@MainActor
struct KeyboardFieldTextReaderTests {
    /// Emoji built from several code points, a flag, a skin tone, Cyrillic, a letter with a
    /// combining accent next to the same letter precomposed, and a line break.
    static let mixedText = "Привет, мир! 👨‍👩‍👧 семья и 🇫🇮 флаг.\nCafé = cafe\u{301}, 👍🏽 ok; ёжик Ёлка — конец."

    @Test func readsTheWholeTextThroughAShortContextAndPutsTheCursorBack() async throws {
        let caret = try #require(Self.mixedText.range(of: "семья")).lowerBound.utf16Offset(in: Self.mixedText)
        let host = KeyboardFakeHostField(text: Self.mixedText, caretUTF16Offset: caret, contextLimit: .characters(5), moveLatency: 3)

        let result = await KeyboardFieldEditTestRig.read(host)

        #expect(result.scope == .wholeText)
        #expect(result.isComplete)
        #expect(result.problem == nil)
        #expect(result.hitCap == false)
        #expect(result.containsAttachments == false)
        #expect(result.canReplace)
        #expect(KeyboardFieldText.equal(result.text, Self.mixedText))
        #expect(result.caretUTF16Offset == caret)
        #expect(host.caret == caret)
        #expect(host.selectionLength == 0)
        #expect(host.hasPendingChanges == false)
        #expect(host.editCount == 0)
        #expect(host.text == Self.mixedText)
    }

    @Test func readsFromEitherEndOfTheField() async {
        for caret in [0, Self.mixedText.utf16.count] {
            let host = KeyboardFakeHostField(text: Self.mixedText, caretUTF16Offset: caret, contextLimit: .characters(7))

            let result = await KeyboardFieldEditTestRig.read(host)

            #expect(result.isComplete)
            #expect(KeyboardFieldText.equal(result.text, Self.mixedText))
            #expect(result.caretUTF16Offset == caret)
            #expect(host.caret == caret)
        }
    }

    @Test func readsAHostThatNeverReportsItsChanges() async {
        let host = KeyboardFakeHostField(
            "Первая строка 🙂\nвторая| строка с é и e\u{301}",
            contextLimit: .characters(4),
            moveLatency: 4,
            reportsUpdates: false
        )
        let caret = host.caret

        let result = await KeyboardFieldEditTestRig.read(host)

        #expect(result.isComplete)
        #expect(KeyboardFieldText.equal(result.text, "Первая строка 🙂\nвторая строка с é и e\u{301}"))
        #expect(result.caretUTF16Offset == caret)
        #expect(host.caret == caret)
    }

    @Test func readsAFieldThatShowsOneLineAtATime() async {
        let text = "First line\nSecond 👋 line\n\nAfter a blank line"
        let caret = text.utf16.count - "line".utf16.count
        let host = KeyboardFakeHostField(text: text, caretUTF16Offset: caret, contextLimit: .line)

        let result = await KeyboardFieldEditTestRig.read(host)

        #expect(result.isComplete)
        #expect(KeyboardFieldText.equal(result.text, text))
        #expect(result.caretUTF16Offset == caret)
        #expect(result.assumedLineBreaks == 3)
        #expect(host.caret == caret)
    }

    @Test func readsAcrossEmptyLinesInAFieldThatShowsOneLineAtATime() async {
        // From one empty line to the next the field shows the same nothing on both sides.
        for text in ["Top\n\n\nBottom", "\n\nTop\n\n\n\nBottom\n\n", "Ends with an empty line\n"] {
            let host = KeyboardFakeHostField(text: text, caretUTF16Offset: text.utf16.count, contextLimit: .line)

            let result = await KeyboardFieldEditTestRig.read(host)

            #expect(result.isComplete, "\(text.debugDescription)")
            #expect(result.text == text)
            #expect(result.caretUTF16Offset == text.utf16.count)
            #expect(host.caret == text.utf16.count)
        }
    }

    @Test func aHostThatDoesNotReportItsMovesIsReadAcrossAFewEmptyLines() async {
        let text = "Top\n\n\nBottom"
        let host = KeyboardFakeHostField(text: text, caretUTF16Offset: 1, contextLimit: .line, reportsUpdates: false)

        let result = await KeyboardFieldEditTestRig.read(host)

        #expect(result.isComplete)
        #expect(result.text == text)
        #expect(host.caret == 1)
    }

    @Test func moreEmptyLinesInARowThanTheProbesCoverLeaveTheReadIncompleteForAHostThatDoesNotReport() async {
        let text = "Top" + String(repeating: "\n", count: KeyboardFieldTextReader.emptyLineProbes + 3) + "Bottom"
        let host = KeyboardFakeHostField(text: text, contextLimit: .line, reportsUpdates: false)

        let result = await KeyboardFieldEditTestRig.read(host)

        #expect(result.isComplete == false)
        #expect(result.canReplace == false)
        #expect(host.editCount == 0)
    }

    @Test func anEmptyFieldThatShowsNothingIsReadWithoutMovingTheCursor() async {
        let host = KeyboardFakeHostField(text: "", contextLimit: .line)

        let result = await KeyboardFieldEditTestRig.read(host)

        #expect(result.isComplete)
        #expect(result.text.isEmpty)
        #expect(host.movesRequested.isEmpty)
    }

    @Test func readsOnlyTheSelectionWithoutMovingTheCursor() async {
        let text = "Keep this. Edit ✍️ только это. Keep that."
        let selected = "Edit ✍️ только это."
        let start = text.range(of: selected)!.lowerBound.utf16Offset(in: text)
        let host = KeyboardFakeHostField(
            text: text,
            caretUTF16Offset: start,
            selectionUTF16Length: selected.utf16.count
        )

        let result = await KeyboardFieldEditTestRig.read(host)

        #expect(result.scope == .selection)
        #expect(result.isComplete)
        #expect(result.text == selected)
        #expect(result.caretUTF16Offset == selected.utf16.count)
        #expect(host.movesRequested.isEmpty)
        #expect(host.selectionLength == selected.utf16.count)
    }

    @Test func readsAnEmptyField() async {
        let host = KeyboardFakeHostField(text: "")

        let result = await KeyboardFieldEditTestRig.read(host)

        #expect(result.isComplete)
        #expect(result.text.isEmpty)
        #expect(result.caretUTF16Offset == 0)
    }

    @Test func stopsAtTheCapAndPutsTheCursorBack() async {
        let text = String(repeating: "Длинный текст. ", count: 20)
        let caret = 100
        let host = KeyboardFakeHostField(text: text, caretUTF16Offset: caret, contextLimit: .characters(9))

        let result = await KeyboardFieldEditTestRig.read(host, maximumUTF16Length: 120)

        #expect(result.hitCap)
        #expect(result.isComplete == false)
        #expect(result.text.isEmpty)
        #expect(result.canReplace == false)
        #expect(host.caret == caret)
    }

    @Test func aSelectionPastTheCapIsNotTaken() async {
        let text = String(repeating: "x", count: 50)
        let host = KeyboardFakeHostField(text: text, caretUTF16Offset: 0, selectionUTF16Length: 50)

        let result = await KeyboardFieldEditTestRig.read(host, maximumUTF16Length: 20)

        #expect(result.scope == .selection)
        #expect(result.hitCap)
        #expect(result.text.isEmpty)
    }

    @Test func aReadThatRunsTooLongStopsAndPutsTheCursorBack() async {
        var timing = KeyboardFieldWalkTiming.host
        timing.readTimeout = .milliseconds(100)
        let text = String(repeating: "Slow host, many short steps. ", count: 10)
        let caret = 40
        let host = KeyboardFakeHostField(text: text, caretUTF16Offset: caret, contextLimit: .characters(3), moveLatency: 3)

        let result = await KeyboardFieldEditTestRig.read(host, timing: timing)

        #expect(result.isComplete == false)
        #expect(result.problem == .timedOut)
        #expect(result.canReplace == false)
        #expect(host.caret == caret)
    }

    @Test func aHostThatDoesNotMoveTheCursorLeavesTheReadIncomplete() async {
        let host = KeyboardFakeHostField("Some| text that goes on", contextLimit: .characters(4))
        host.ignoresMoves = true

        let result = await KeyboardFieldEditTestRig.read(host)

        #expect(result.isComplete == false)
        #expect(result.problem == .noProgress)
    }

    @Test func flagsContentTheKeyboardCannotSee() async {
        let host = KeyboardFakeHostField("Look \u{FFFC} at| this", contextLimit: .characters(4))

        let result = await KeyboardFieldEditTestRig.read(host)

        #expect(result.isComplete)
        #expect(result.containsAttachments)
        #expect(result.canReplace == false)
        #expect(result.text == "Look \u{FFFC} at this")
    }

    @Test func attachmentLikeCharacters() {
        for text in ["a\u{FFFC}b", "a\u{FFFD}b", "a\u{200B}b", "a\u{2060}b", "a\u{FEFF}b", "a\u{F8FF}b", "a\u{FFF9}b"] {
            #expect(KeyboardFieldText.containsAttachments(text), "\(text.unicodeScalars.map { String($0.value, radix: 16) })")
        }
        for text in ["Привет 👋🏽 🇫🇮 e\u{301}", "line\nbreak\ttab", ""] {
            #expect(KeyboardFieldText.containsAttachments(text) == false)
        }
        let stripped = KeyboardFieldText.removingAttachments(from: "a\u{FFFC}b\u{200B}c|d", utf16Offset: 5)
        #expect(stripped.text == "abc|d")
        #expect(stripped.utf16Offset == 3)
    }
}

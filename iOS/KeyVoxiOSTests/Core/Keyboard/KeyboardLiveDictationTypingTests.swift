import Foundation
import Testing
@testable import KeyVox_iOS

struct KeyboardLiveDictationTypingTests {
    private func makeController(_ proxy: LiveTypingDocumentProxy) -> KeyboardTextInputController {
        KeyboardTextInputController(documentProxy: proxy, emitKeypress: {})
    }

    @Test func growingWordsOnlyTypeWhatIsNew() throws {
        let proxy = LiveTypingDocumentProxy(text: "Hello.")
        let controller = makeController(proxy)

        let first = try #require(controller.typeLiveDictationPartial("how are", replacing: nil))
        #expect(proxy.text == "Hello." + first.typedText)
        #expect(first.documentContextBeforeInput == "Hello.")
        proxy.resetCounts()

        let second = try #require(controller.typeLiveDictationPartial("how are you", replacing: first))
        #expect(proxy.text == "Hello." + second.typedText)
        #expect(proxy.deleteCount == 0)
        #expect(proxy.insertedTexts == [" you"])
    }

    @Test func changedWordsDeleteOnlyTheEndThatDiffers() throws {
        let proxy = LiveTypingDocumentProxy(text: "")
        let controller = makeController(proxy)

        let first = try #require(controller.typeLiveDictationPartial("how are you", replacing: nil))
        proxy.resetCounts()
        let second = try #require(controller.typeLiveDictationPartial("how far you", replacing: first))

        #expect(proxy.text == second.typedText)
        #expect(proxy.deleteCount == "are you".count)
        #expect(proxy.insertedTexts == ["far you"])
    }

    @Test func transcriptReplacingTheWordsMatchesAPlainInsertion() throws {
        let cases: [(before: String, after: String)] = [
            ("", ""),
            ("Hello.", ""),
            ("Hello", ""),
            ("Hi ", ""),
            ("Note: ", " and more"),
            ("Dear Sam,", "!"),
        ]
        for item in cases {
            let partials = ["so this is", "so this is the", "so this is a test"]
            let final = "So this is a test of the transcript."

            let plainProxy = LiveTypingDocumentProxy(text: item.before + item.after, caret: item.before.count)
            let plain = makeController(plainProxy).insertTranscriptionWithResult(final)

            let liveProxy = LiveTypingDocumentProxy(text: item.before + item.after, caret: item.before.count)
            let controller = makeController(liveProxy)
            var partial: KeyboardLiveDictationPartial?
            for words in partials {
                partial = try #require(controller.typeLiveDictationPartial(words, replacing: partial))
            }
            let replaced = controller.insertTranscriptionWithResult(final, replacingLivePartial: partial)

            #expect(liveProxy.text == plainProxy.text, "before \(item.before.debugDescription)")
            #expect(liveProxy.caret == plainProxy.caret, "before \(item.before.debugDescription)")
            #expect(replaced == plain, "before \(item.before.debugDescription)")
        }
    }

    @Test func transcriptReplacesOnlyTheEndThatDiffers() throws {
        let proxy = LiveTypingDocumentProxy(text: "")
        let controller = makeController(proxy)
        let partial = try #require(controller.typeLiveDictationPartial("Meet me at noon", replacing: nil))
        proxy.resetCounts()

        _ = controller.insertTranscriptionWithResult("Meet me at noon.", replacingLivePartial: partial)

        #expect(proxy.deleteCount == 0)
        #expect(proxy.text.hasPrefix("Meet me at noon"))
    }

    @Test func movedCursorStopsTheWordsAndTheTranscriptGoesInAtTheCursor() throws {
        let proxy = LiveTypingDocumentProxy(text: "Start. End")
        let controller = makeController(proxy)
        let partial = try #require(controller.typeLiveDictationPartial("some words", replacing: nil))
        let typedDocument = proxy.text
        proxy.caret = 6
        proxy.resetCounts()

        #expect(controller.typeLiveDictationPartial("some words here", replacing: partial) == nil)
        #expect(proxy.text == typedDocument)
        #expect(proxy.deleteCount == 0)
        #expect(controller.isLiveDictationPartialInPlace(partial) == false)
        #expect(controller.removeLiveDictationPartial(partial) == false)
        #expect(proxy.text == typedDocument)

        let insertion = try #require(controller.insertTranscriptionWithResult("Final", replacingLivePartial: partial))
        #expect(proxy.deleteCount == 0)
        #expect(proxy.text == "Start." + insertion.insertedText + String(typedDocument.dropFirst(6)))
    }

    @Test func hostChangingTheTextStopsTheWords() throws {
        let proxy = LiveTypingDocumentProxy(text: "")
        let controller = makeController(proxy)
        let partial = try #require(controller.typeLiveDictationPartial("hello there", replacing: nil))
        proxy.insertText("!")

        #expect(controller.typeLiveDictationPartial("hello there friend", replacing: partial) == nil)
    }

    @Test func selectionStopsTheWords() throws {
        let proxy = LiveTypingDocumentProxy(text: "Some text")
        let controller = makeController(proxy)
        proxy.selection = 0..<4
        #expect(controller.typeLiveDictationPartial("words", replacing: nil) == nil)
        #expect(proxy.text == "Some text")

        proxy.selection = nil
        let partial = try #require(controller.typeLiveDictationPartial("words", replacing: nil))
        proxy.selection = 0..<4
        #expect(controller.typeLiveDictationPartial("words more", replacing: partial) == nil)
    }

    @Test func cancellingRemovesTheWords() throws {
        let proxy = LiveTypingDocumentProxy(text: "Before after", caret: 6)
        let controller = makeController(proxy)
        let partial = try #require(controller.typeLiveDictationPartial("dictated words", replacing: nil))
        #expect(proxy.text != "Before after")

        #expect(controller.removeLiveDictationPartial(partial))
        #expect(proxy.text == "Before after")
        #expect(proxy.caret == 6)
    }

    @Test func emptyTranscriptRemovesTheWords() throws {
        let proxy = LiveTypingDocumentProxy(text: "Before")
        let controller = makeController(proxy)
        let partial = try #require(controller.typeLiveDictationPartial("uh", replacing: nil))

        #expect(controller.insertTranscriptionWithResult("  ", replacingLivePartial: partial) == nil)
        #expect(proxy.text == "Before")
    }

    @Test func hostShowingOnlyTheEndOfTheTextStillMatches() throws {
        let proxy = LiveTypingDocumentProxy(text: "Earlier text.")
        proxy.contextLimit = 30
        let controller = makeController(proxy)
        let long = "this is a much longer dictation than the host hands over"
        let partial = try #require(controller.typeLiveDictationPartial(long, replacing: nil))
        let longer = try #require(controller.typeLiveDictationPartial(long + " in one go", replacing: partial))
        #expect(proxy.text == "Earlier text." + longer.typedText)

        let plainProxy = LiveTypingDocumentProxy(text: "Earlier text.")
        let plain = makeController(plainProxy).insertTranscriptionWithResult(long + " in one go.")
        let replaced = controller.insertTranscriptionWithResult(long + " in one go.", replacingLivePartial: longer)
        #expect(proxy.text == plainProxy.text)
        #expect(replaced == plain)
    }

    @Test func endsWithChecksAsMuchAsTheHostShows() {
        #expect(KeyboardTextInputController.text("abc hello", endsWith: "hello"))
        #expect(KeyboardTextInputController.text("abc hello", endsWith: "hullo") == false)
        #expect(KeyboardTextInputController.text("anything", endsWith: ""))
        // Too little shown to be sure.
        #expect(KeyboardTextInputController.text("llo", endsWith: "hello") == false)
        let words = String(repeating: "word ", count: 10)
        #expect(KeyboardTextInputController.text(String(words.suffix(30)), endsWith: words))
        #expect(KeyboardTextInputController.text(String(words.suffix(30)) + "x", endsWith: words) == false)
    }
}

/// A field with a cursor, an optional selection, and a host that may hand over only the end of the
/// text before the cursor.
private final class LiveTypingDocumentProxy: KeyboardTextDocumentProxying {
    private var characters: [Character]
    var caret: Int
    var selection: Range<Int>?
    var contextLimit: Int?
    private(set) var deleteCount = 0
    private(set) var insertedTexts: [String] = []

    init(text: String, caret: Int? = nil) {
        characters = Array(text)
        self.caret = caret ?? text.count
    }

    var text: String { String(characters) }

    func resetCounts() {
        deleteCount = 0
        insertedTexts = []
    }

    var documentContextBeforeInput: String? {
        let before = String(characters[..<(selection?.lowerBound ?? caret)])
        guard let contextLimit else { return before }
        return String(before.suffix(contextLimit))
    }

    var documentContextAfterInput: String? {
        String(characters[(selection?.upperBound ?? caret)...])
    }

    var hasText: Bool { !characters.isEmpty }

    var selectedText: String? {
        guard let selection else { return nil }
        return String(characters[selection])
    }

    func insertText(_ text: String) {
        insertedTexts.append(text)
        let inserted = Array(text)
        if let selection {
            characters.replaceSubrange(selection, with: inserted)
            caret = selection.lowerBound + inserted.count
            self.selection = nil
        } else {
            characters.insert(contentsOf: inserted, at: caret)
            caret += inserted.count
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

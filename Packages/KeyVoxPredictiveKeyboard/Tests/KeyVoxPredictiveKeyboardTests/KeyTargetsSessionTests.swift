import CoreGraphics
import XCTest
@testable import KeyVoxPredictiveKeyboard

/// When the typing session lets the letter keys' targets follow the typing: for a word tapped out
/// letter by letter at the cursor, after the words before it; not with the cursor inside a word,
/// a selection, a swiped word, or a word not tapped out here; and from a deletion or a cursor move
/// into a word until a word ends, since the user is then after a word the keys did not expect.
final class KeyTargetsSessionTests: XCTestCase {
    func testTheLettersTappedSoFarAndTheWordsBeforeAreWhatTheTargetsAreFor() {
        let typing = Typing()
        typing.tap("so ")
        typing.tap("he")
        XCTAssertEqual(typing.request, KeyTargetsRequest(typedLetters: "he", previousWords: ["so"]))
        typing.space()
        XCTAssertEqual(typing.request, KeyTargetsRequest(typedLetters: "", previousWords: ["he", "so"]))
    }

    /// The owner's example: "п", then "р" the keys gave a touch meant for "о"; deleting it keeps
    /// the keys to their frames for the rest of the word, so "оветрие" types as tapped.
    func testDeletingALetterHoldsTheTargetsBackUntilTheWordEnds() {
        let typing = Typing(language: .russian)
        typing.tap("пр")
        XCTAssertNotNil(typing.request)
        typing.delete(1)
        XCTAssertNil(typing.request)
        typing.tap("оветрие")
        XCTAssertNil(typing.request)
        typing.space()
        XCTAssertEqual(typing.request?.typedLetters, "")
        typing.tap("и")
        XCTAssertEqual(typing.request?.typedLetters, "и")
    }

    func testDeletingAWholeWordHoldsTheTargetsBackForTheWordTypedInItsPlace() {
        let typing = Typing()
        typing.tap("so hrll")
        typing.delete(4)
        XCTAssertNil(typing.request)
        typing.tap("hell")
        XCTAssertNil(typing.request)
    }

    func testDeletingOnlySpacesAndPunctuationBetweenWordsHoldsNothingBack() {
        let typing = Typing()
        typing.tap("so")
        typing.space()
        typing.type(", ")
        typing.delete(2)
        XCTAssertEqual(typing.request?.typedLetters, "")
        typing.tap("we")
        XCTAssertEqual(typing.request?.typedLetters, "we")
    }

    func testDeletingTheSpaceBackIntoAWordHoldsTheTargetsBack() {
        let typing = Typing()
        typing.tap("so")
        typing.space()
        typing.delete(1)
        XCTAssertNil(typing.request)
        typing.tap("me")
        XCTAssertNil(typing.request)
    }

    func testEmptyingTheTextLetsTheTargetsFollowAgain() {
        let typing = Typing()
        typing.tap("hrl")
        typing.delete(1)
        XCTAssertNil(typing.request)
        typing.clear()
        XCTAssertEqual(typing.request?.typedLetters, "")
        typing.tap("he")
        XCTAssertEqual(typing.request?.typedLetters, "he")
    }

    func testAWordNotTappedOutHereHasNoTargets() {
        let typing = Typing()
        typing.tap("so ")
        typing.type("pasted")
        XCTAssertNil(typing.request)
        typing.tap("s")
        XCTAssertNil(typing.request)
    }

    func testTheCursorInsideAWordOrASelectionHasNoTargets() {
        let session = PredictiveTypingSession(language: .english)
        XCTAssertNil(session.keyTargetsRequest(textBeforeCursor: "so he", textAfterCursor: "llo"))
        XCTAssertNil(session.keyTargetsRequest(textBeforeCursor: "so ", selectedText: "hello"))
    }

    func testMovingTheCursorBackIntoAWordHoldsTheTargetsBack() {
        let typing = Typing()
        typing.tap("so he")
        // The cursor moves to the end of "so", "he" now after it.
        typing.session.textDidChange(textBeforeCursor: "so", textAfterCursor: " he")
        XCTAssertNil(typing.session.keyTargetsRequest(textBeforeCursor: "so", textAfterCursor: " he"))
    }

    func testASwipedWordHasNoTargetsAndTheWordTappedAfterItDoes() throws {
        let typing = Typing()
        typing.tap("so ")
        typing.apply(typing.session.swipeEdit(word: "hello", textBeforeCursor: typing.text))
        XCTAssertNil(typing.request)
        let edit = typing.session.swipedWordLetterEdit(letter: "w", textBeforeCursor: typing.text)
        typing.apply(try XCTUnwrap(edit))
        typing.session.recordTap(at: .zero, textBeforeCursor: typing.text)
        XCTAssertEqual(typing.request?.typedLetters, "w")
    }

    func testPickingASuggestionEndsTheWordHeldBack() {
        let typing = Typing()
        typing.tap("hrl")
        typing.delete(1)
        XCTAssertNil(typing.request)
        typing.apply(typing.session.choiceEdit(
            SuggestionBar.Item(text: "hello", kind: .suggestion),
            textBeforeCursor: typing.text
        ))
        XCTAssertEqual(typing.request?.typedLetters, "")
    }

    /// Types into a text as the keyboard does: a tapped letter records its tap and then tells the
    /// session of the change, as every other change does.
    private final class Typing {
        let session: PredictiveTypingSession
        private(set) var text = ""

        init(language: TypingLanguage = .english) {
            session = PredictiveTypingSession(language: language)
        }

        var request: KeyTargetsRequest? {
            session.keyTargetsRequest(textBeforeCursor: text)
        }

        func tap(_ characters: String) {
            for character in characters {
                text.append(character)
                if TypingTextContext.isWordCharacter(character) {
                    session.recordTap(at: .zero, textBeforeCursor: text)
                }
                session.textDidChange(textBeforeCursor: text)
            }
        }

        /// Changes the text without taps, as pasting does.
        func type(_ characters: String) {
            text += characters
            session.textDidChange(textBeforeCursor: text)
        }

        func delete(_ count: Int) {
            for _ in 0..<count {
                text.removeLast()
                session.textDidChange(textBeforeCursor: text)
            }
        }

        func clear() {
            text = ""
            session.textDidChange(textBeforeCursor: text)
        }

        func space() {
            apply(session.wordBoundaryEdit(separator: " ", textBeforeCursor: text, result: nil))
        }

        func apply(_ edit: TextEdit) {
            text = String(text.dropLast(edit.deleteCount)) + edit.insertText
            session.textDidChange(textBeforeCursor: text)
        }
    }
}

import Testing
@testable import KeyVox_iOS

/// While searching emoji, the keys end in the system emoji keyboard's search row: the page key,
/// the emoji key back to the emoji page, space, and done, in place of the page key, the emoji key,
/// space, and return, as measured on the iOS 26.5 simulator (`EmojiLanguageProbeTests`).
struct KeyboardEmojiSearchKeysTests {
    @Test func theLetterPagesSearchRowSwitchesToNumbersAndEndsWithDone() {
        let row = KeyboardSymbolLayout.rows(for: .letters, isEmojiSearch: true).last?.map(\.kind)
        #expect(row == [.numberSymbols, .emoji, .space, .emojiSearchDone])
    }

    @Test func theSymbolPagesSearchRowSwitchesToLettersAndEndsWithDone() {
        for page in [KeyboardSymbolPage.primary, .alternate] {
            let row = KeyboardSymbolLayout.rows(for: page, isEmojiSearch: true).last?.map(\.kind)
            #expect(row == [.abc, .emoji, .space, .emojiSearchDone])
        }
    }

    @Test func theSearchRowKeepsTheLetterRowsWidthsWithDoneForReturn() {
        let searching = KeyboardSymbolLayout.rows(for: .letters, isEmojiSearch: true).last?.map(\.widthUnits)
        let typing = KeyboardSymbolLayout.rows(for: .letters).last?.map(\.widthUnits)
        #expect(searching == typing)
    }

    @Test func aHomeButtonIPhonesSearchRowHasTheGlobeAndTheEmojiKey() {
        let row = KeyboardSymbolLayout.rows(for: .letters, isEmojiSearch: true, showsNextKeyboardKey: true).last?.map(\.kind)
        #expect(row == [.numberSymbols, .nextKeyboard, .emoji, .space, .emojiSearchDone])
    }

    @Test func theOtherRowsStayAsTheyAre() {
        for page in [KeyboardSymbolPage.letters, .primary, .alternate] {
            let searching = KeyboardSymbolLayout.rows(for: page, isEmojiSearch: true)
            let typing = KeyboardSymbolLayout.rows(for: page)
            #expect(Array(searching.dropLast()) == Array(typing.dropLast()))
            #expect(typing.last?.contains { $0.kind == .emoji } == true)
        }
    }
}

import Foundation
import KeyVoxPredictiveKeyboard

/// Returns to the letter page as the system keyboard does: right after a character that
/// belongs inside words in the typing language (`TypingLanguage.textRules`), such as the apostrophe, and otherwise for the space that follows a
/// character typed on a symbol page, such as a comma or a number.
///
/// With the page key working like Shift (`pageKeyTapped(_:on:at:worksLikeShift:)`), a tap on 123
/// opens the number page for one symbol instead: the first symbol, such as "." or "@", space, or
/// return typed on the number page or on the `#+=` page goes in and the letters come back, while
/// digits, which run several to a number, delete, which only corrects, and the keys that switch
/// between the symbol pages leave it open. A second tap, on ABC,
/// within the time Shift's second tap locks caps (`KeyboardLetterCaseController.capsLockTapInterval`)
/// locks the symbol pages instead, and they stay until the user taps ABC; a later second tap goes
/// back to the letters, as a second tap on Shift turns the shift off.
struct KeyboardSymbolPageReturnTracker {
    /// How long the symbol pages stay open.
    enum Hold: Equatable {
        /// As the system keyboard keeps them: until a word character, or a space after a symbol.
        case standard
        /// For one symbol: the first character other than a digit, space, or return typed returns
        /// to the letters.
        case oneKey
        /// Until the user taps ABC.
        case locked
    }

    private(set) var hold = Hold.standard
    private var hasTypedOnSymbolPage = false
    /// When 123 opened the symbol pages for one key, while a second tap may still lock them.
    private var oneKeyTapTimestamp: TimeInterval?

    /// The page to show while `kind` is typed, given that `page` is showing.
    mutating func page(for kind: KeyboardKeyKind, on page: KeyboardSymbolPage) -> KeyboardSymbolPage {
        guard page != .letters else {
            hasTypedOnSymbolPage = false
            return page
        }
        switch hold {
        case .locked:
            return page
        case .oneKey:
            if kind.editsText {
                // As for Shift, a second tap after typing is a tap of its own, never a double tap.
                oneKeyTapTimestamp = nil
            }
            switch kind {
            case let .character(value) where value.allSatisfy(\.isNumber):
                // Numbers run several digits long, such as 12 or 1997, so digits keep the page.
                return page
            case .character, .space, .returnKey:
                leaveSymbolPages()
                return .letters
            default:
                return page
            }
        case .standard:
            break
        }
        switch kind {
        case let .character(value) where value.allSatisfy(KeyboardTypingLanguage.current.textRules.isWordCharacter):
            hasTypedOnSymbolPage = false
            return .letters
        case .character:
            hasTypedOnSymbolPage = true
            return page
        case .space where hasTypedOnSymbolPage:
            hasTypedOnSymbolPage = false
            return .letters
        default:
            return page
        }
    }

    /// Takes a tap on the page key at the start of the bottom row, 123 on the letter page or ABC on
    /// a symbol page, made at `timestamp`, before the keyboard switches the page for it. Returns
    /// true when the tap locks the symbol pages, so the page stays and the tap switches nothing.
    /// With `worksLikeShift` off, the symbol pages keep the system keyboard's way back.
    mutating func pageKeyTapped(
        _ kind: KeyboardKeyKind,
        on page: KeyboardSymbolPage,
        at timestamp: TimeInterval,
        worksLikeShift: Bool
    ) -> Bool {
        guard worksLikeShift else {
            hold = .standard
            oneKeyTapTimestamp = nil
            return false
        }
        switch (kind, page) {
        case (.numberSymbols, .letters):
            hold = .oneKey
            oneKeyTapTimestamp = timestamp
            return false
        case (.abc, _) where page != .letters:
            if hold == .oneKey, let oneKeyTapTimestamp,
               timestamp - oneKeyTapTimestamp <= KeyboardLetterCaseController.capsLockTapInterval {
                hold = .locked
                self.oneKeyTapTimestamp = nil
                return true
            }
            leaveSymbolPages()
            return false
        default:
            return false
        }
    }

    /// The letter page shows again, however it came back: the symbol pages next open as 123 opens them.
    mutating func leaveSymbolPages() {
        hold = .standard
        hasTypedOnSymbolPage = false
        oneKeyTapTimestamp = nil
    }
}

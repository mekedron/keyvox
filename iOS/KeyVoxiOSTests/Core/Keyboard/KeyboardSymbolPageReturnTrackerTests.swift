import Foundation
import Testing
import UIKit
@testable import KeyVox_iOS

/// The way back from the number and symbol pages: the system keyboard's, and, with 123 Works Like
/// Shift on, one symbol per tap on 123, digits staying, and the pages locked by a quick double tap.
struct KeyboardSymbolPageReturnTrackerTests {
    /// The keys as the keyboard takes them: a tap on the page key first, which may lock the pages,
    /// then the way back for the key, then the page switch the key itself makes.
    private struct Keyboard {
        var tracker = KeyboardSymbolPageReturnTracker()
        var page = KeyboardSymbolPage.letters
        var worksLikeShift: Bool

        init(worksLikeShift: Bool) {
            self.worksLikeShift = worksLikeShift
        }

        mutating func tap(_ kind: KeyboardKeyKind, at timestamp: TimeInterval = 0) {
            let isPageKey = (kind == .numberSymbols && page == .letters) || (kind == .abc && page != .letters)
            if isPageKey, tracker.pageKeyTapped(kind, on: page, at: timestamp, worksLikeShift: worksLikeShift) {
                return
            }
            show(tracker.page(for: kind, on: page))
            switch kind {
            case .abc: show(.letters)
            case .numberSymbols: show(.primary)
            case .alternateSymbols: show(.alternate)
            default: break
            }
        }

        /// Shows `newPage`, as setting the keyboard's page does, which tells the tracker once the
        /// letters are back.
        private mutating func show(_ newPage: KeyboardSymbolPage) {
            if newPage == .letters, page != .letters {
                tracker.leaveSymbolPages()
            }
            page = newPage
        }
    }

    // MARK: The setting off

    @Test func withTheSettingOffAPunctuationMarkKeepsThePageUntilTheSpace() {
        var keyboard = Keyboard(worksLikeShift: false)
        keyboard.tap(.numberSymbols)
        keyboard.tap(.character("!"))
        #expect(keyboard.page == .primary)
        keyboard.tap(.space)
        #expect(keyboard.page == .letters)
    }

    @Test func withTheSettingOffAnApostropheReturnsAtOnce() {
        var keyboard = Keyboard(worksLikeShift: false)
        keyboard.tap(.numberSymbols)
        keyboard.tap(.character("'"))
        #expect(keyboard.page == .letters)
    }

    @Test func withTheSettingOffAQuickDoubleTapLocksNothing() {
        var keyboard = Keyboard(worksLikeShift: false)
        keyboard.tap(.numberSymbols, at: 0)
        keyboard.tap(.abc, at: 0.1)
        #expect(keyboard.page == .letters)
        #expect(keyboard.tracker.hold == .standard)
    }

    @Test func withTheSettingOffReturnLeavesThePageAsItIs() {
        var keyboard = Keyboard(worksLikeShift: false)
        keyboard.tap(.numberSymbols)
        keyboard.tap(.character("5"))
        keyboard.tap(.returnKey)
        #expect(keyboard.page == .primary)
    }

    // MARK: One tap

    @Test(arguments: [".", "!", "?", "@", "-", "("])
    func oneTapReturnsAfterTheFirstSymbol(symbol: String) {
        var keyboard = Keyboard(worksLikeShift: true)
        keyboard.tap(.numberSymbols)
        #expect(keyboard.page == .primary)
        #expect(keyboard.tracker.hold == .oneKey)

        keyboard.tap(.character(symbol))

        #expect(keyboard.page == .letters)
        #expect(keyboard.tracker.hold == .standard)
    }

    @Test func digitsKeepThePageUntilASymbol() {
        var keyboard = Keyboard(worksLikeShift: true)
        keyboard.tap(.numberSymbols)
        for digit in ["1", "9", "9", "7"] {
            keyboard.tap(.character(digit))
            #expect(keyboard.page == .primary)
        }
        keyboard.tap(.character("."))
        #expect(keyboard.page == .letters)
    }

    @Test func aSymbolOnTheAlternatePageReturnsToo() {
        var keyboard = Keyboard(worksLikeShift: true)
        keyboard.tap(.numberSymbols)
        keyboard.tap(.alternateSymbols)
        #expect(keyboard.page == .alternate)
        keyboard.tap(.numberSymbols)
        #expect(keyboard.page == .primary)
        keyboard.tap(.alternateSymbols)
        #expect(keyboard.tracker.hold == .oneKey)

        keyboard.tap(.character("#"))

        #expect(keyboard.page == .letters)
    }

    @Test(arguments: [KeyboardKeyKind.space, .returnKey])
    func spaceAndReturnReturnToo(kind: KeyboardKeyKind) {
        var keyboard = Keyboard(worksLikeShift: true)
        keyboard.tap(.numberSymbols)
        keyboard.tap(.character("2"))

        keyboard.tap(kind)

        #expect(keyboard.page == .letters)
    }

    @Test func deleteKeepsThePageForTheSymbol() {
        var keyboard = Keyboard(worksLikeShift: true)
        keyboard.tap(.numberSymbols)
        keyboard.tap(.delete)
        #expect(keyboard.page == .primary)
        #expect(keyboard.tracker.hold == .oneKey)
        keyboard.tap(.character(","))
        #expect(keyboard.page == .letters)
    }

    @Test func aSlowSecondTapGoesBackToTheLetters() {
        var keyboard = Keyboard(worksLikeShift: true)
        keyboard.tap(.numberSymbols, at: 0)

        keyboard.tap(.abc, at: KeyboardLetterCaseController.capsLockTapInterval + 0.1)

        #expect(keyboard.page == .letters)
        #expect(keyboard.tracker.hold == .standard)
    }

    @Test func theNextTapOn123OpensForOneSymbolAgain() {
        var keyboard = Keyboard(worksLikeShift: true)
        keyboard.tap(.numberSymbols, at: 0)
        keyboard.tap(.character("!"), at: 0.1)

        keyboard.tap(.numberSymbols, at: 5)
        keyboard.tap(.character("?"), at: 5.5)

        #expect(keyboard.page == .letters)
    }

    // MARK: Double tap

    @Test func aQuickDoubleTapLocksThePages() {
        var keyboard = Keyboard(worksLikeShift: true)
        keyboard.tap(.numberSymbols, at: 0)

        keyboard.tap(.abc, at: 0.2)

        #expect(keyboard.page == .primary)
        #expect(keyboard.tracker.hold == .locked)
    }

    @Test func lockedPagesStayUntilABC() {
        var keyboard = Keyboard(worksLikeShift: true)
        keyboard.tap(.numberSymbols, at: 0)
        keyboard.tap(.abc, at: 0.2)

        for kind: KeyboardKeyKind in [.character("!"), .space, .character("'"), .returnKey, .alternateSymbols, .character("%"), .numberSymbols] {
            keyboard.tap(kind, at: 1)
            #expect(keyboard.page != .letters)
        }
        #expect(keyboard.tracker.hold == .locked)

        keyboard.tap(.abc, at: 1.1)

        #expect(keyboard.page == .letters)
        #expect(keyboard.tracker.hold == .standard)
    }

    @Test func aQuickTapOnABCAfterTypingDoesNotLock() {
        var keyboard = Keyboard(worksLikeShift: true)
        keyboard.tap(.numberSymbols, at: 0)
        keyboard.tap(.character("3"), at: 0.1)

        keyboard.tap(.abc, at: 0.2)

        // As for Shift, typing between the taps makes the second a tap of its own.
        #expect(keyboard.page == .letters)
        #expect(keyboard.tracker.hold == .standard)
    }

    @Test func theLettersComingBackAnotherWayEndTheLock() {
        var tracker = KeyboardSymbolPageReturnTracker()
        _ = tracker.pageKeyTapped(.numberSymbols, on: .letters, at: 0, worksLikeShift: true)
        let locks = tracker.pageKeyTapped(.abc, on: .primary, at: 0.1, worksLikeShift: true)
        #expect(locks)

        tracker.leaveSymbolPages()

        #expect(tracker.hold == .standard)
    }
}

/// ABC showing the symbol pages locked.
struct KeyboardLockedPageKeyModelTests {
    @Test func onlyABCShowsTheLock() {
        let abc = KeyboardKeyModel(kind: .abc, widthUnits: 1.25).showingSymbolPages(locked: true)
        let alternate = KeyboardKeyModel(kind: .alternateSymbols, widthUnits: 1.45).showingSymbolPages(locked: true)

        #expect(abc.isLockedPageKey)
        #expect(abc.usesSpecialKeyFill == false)
        #expect(abc.attributedTitle().attribute(.underlineStyle, at: 0, effectiveRange: nil) != nil)
        #expect(alternate.isLockedPageKey == false)
        #expect(alternate.usesSpecialKeyFill)
        #expect(abc.showingSymbolPages(locked: false) == KeyboardKeyModel(kind: .abc, widthUnits: 1.25))
    }
}

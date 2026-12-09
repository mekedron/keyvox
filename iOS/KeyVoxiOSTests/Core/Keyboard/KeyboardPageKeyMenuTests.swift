import CoreGraphics
import KeyVoxPredictiveKeyboard
import Testing
import UIKit
@testable import KeyVox_iOS

/// The page key at the start of the bottom row, 123 on the letter page and ABC on the number and
/// symbol pages and in Compact Keys, lists its own page and the emoji keyboard while held, on every
/// bottom row but the emoji search's, with or without the emoji key, the language key, and the
/// globe; the number pad has no page key, and no other key lists them.
struct KeyboardPageKeyMenuTests {
    private static let pages: [(KeyboardSymbolPage, KeyboardKeysMode)] = [
        (.letters, .full), (.primary, .full), (.alternate, .full), (.primary, .compact),
    ]

    private func rows(
        _ page: KeyboardSymbolPage,
        keysMode: KeyboardKeysMode = .full,
        isEmojiSearch: Bool = false,
        showsEmojiKey: Bool = true,
        showsLanguageKey: Bool = false,
        showsNextKeyboardKey: Bool = false,
        keyboardType: UIKeyboardType = .default
    ) -> [[KeyboardKeyModel]] {
        KeyboardSymbolLayout.rows(
            for: page,
            keysMode: keysMode,
            isEmojiSearch: isEmojiSearch,
            showsEmojiKey: showsEmojiKey,
            showsLanguageKey: showsLanguageKey,
            showsNextKeyboardKey: showsNextKeyboardKey,
            fieldKeys: KeyboardFieldKeys(keyboardType: keyboardType, returnKeyType: .default)
        )
    }

    @Test func onlyTheBottomRowsPageKeyListsTheEmojiKeyboard() {
        let fields: [UIKeyboardType] = [.default, .URL, .webSearch, .emailAddress, .twitter]
        for (page, keysMode) in Self.pages {
            for field in fields {
                for showsEmojiKey in [false, true] {
                    for showsLanguageKey in [false, true] {
                        for showsNextKeyboardKey in [false, true] {
                            let comment: Comment = "\(page) \(keysMode) \(field.rawValue) \(showsEmojiKey) \(showsLanguageKey) \(showsNextKeyboardKey)"
                            let rows = rows(
                                page,
                                keysMode: keysMode,
                                showsEmojiKey: showsEmojiKey,
                                showsLanguageKey: showsLanguageKey,
                                showsNextKeyboardKey: showsNextKeyboardKey,
                                keyboardType: field
                            )
                            let pageKey = rows.last?.first
                            let pageKind: KeyboardKeyKind = page == .letters && keysMode == .full ? .numberSymbols : .abc
                            #expect(pageKey?.kind == pageKind, comment)
                            #expect(pageKey?.heldOffer == .emojiKeyboard, comment)
                            #expect(pageKey?.heldOfferKey == nil, comment)
                            let listing = rows.flatMap { $0 }.filter { $0.heldOffer == .emojiKeyboard }
                            #expect(listing.count == 1, comment)
                        }
                    }
                }
            }
        }
    }

    @Test func the123KeyInPlaceOfAlternateSymbolsAndTheAlternateSymbolsKeyListNothing() throws {
        let alternate = rows(.alternate)
        let backToNumbers = try #require(alternate[2].first)
        #expect(backToNumbers.kind == .numberSymbols)
        #expect(backToNumbers.heldOffer != .emojiKeyboard)

        let alternateSymbols = try #require(rows(.primary)[2].first)
        #expect(alternateSymbols.kind == .alternateSymbols)
        #expect(alternateSymbols.heldOffer != .emojiKeyboard)
    }

    @Test func theEmojiSearchsPageKeyListsNothing() {
        for page in [KeyboardSymbolPage.letters, .primary, .alternate] {
            for showsNextKeyboardKey in [false, true] {
                let keys = rows(page, isEmojiSearch: true, showsNextKeyboardKey: showsNextKeyboardKey).flatMap { $0 }
                #expect(keys.contains { $0.heldOffer == .emojiKeyboard } == false, "\(page) \(showsNextKeyboardKey)")
            }
        }
    }

    @Test func theNumberPadHasNoPageKeyToHold() {
        for keyboardType in [UIKeyboardType.numberPad, .decimalPad] {
            for showsNextKeyboardKey in [false, true] {
                let keys = rows(.numberPad, showsNextKeyboardKey: showsNextKeyboardKey, keyboardType: keyboardType).flatMap { $0 }
                #expect(keys.contains { $0.heldOffer == .emojiKeyboard } == false)
            }
        }
    }

    @Test func turningTheEmojiKeyOffKeepsTheEmojiSearchsWayBackToTheEmojiPage() {
        for page in [KeyboardSymbolPage.letters, .primary, .alternate] {
            for showsNextKeyboardKey in [false, true] {
                let comment: Comment = "\(page) \(showsNextKeyboardKey)"
                let typing = rows(page, showsEmojiKey: false, showsNextKeyboardKey: showsNextKeyboardKey).last ?? []
                #expect(typing.contains { $0.kind == .emoji } == false, comment)
                let searching = rows(page, isEmojiSearch: true, showsEmojiKey: false, showsNextKeyboardKey: showsNextKeyboardKey)
                let searchingWithKey = rows(page, isEmojiSearch: true, showsNextKeyboardKey: showsNextKeyboardKey)
                #expect(searching == searchingWithKey, comment)
                #expect(searching.last?.contains { $0.kind == .emoji } == true, comment)
            }
        }
    }

    @Test func heldThePageKeyListsItsPageOverTheKeyThenTheEmojiKeyboard() throws {
        let menu = KeyboardPageKeyMenu(pageKey: .numberSymbols, title: "123")
        let offer = menu.offer
        #expect(offer.characters == ["123", KeyboardPageKeyMenu.emojiSymbolName])
        #expect(offer.direction == .centered)
        #expect(offer.ownIndex == 0)
        #expect(menu.symbolCells == [KeyboardPageKeyMenu.emojiSymbolName])
        #expect(menu.key(at: 0) == .numberSymbols)
        #expect(menu.key(at: 1) == .emoji)
        #expect(menu.key(at: 2) == nil)
        #expect(KeyboardPageKeyMenu(pageKey: .abc, title: "ABC").key(at: 0) == .abc)

        // The page key sits at the keyboard's left edge: its cell starts the list, the emoji
        // keyboard's to its right.
        let keyFrame = CGRect(x: 0, y: 168, width: 44, height: 48)
        let layout = HeldKeyPopupLayout(
            offer: offer,
            keyFrame: keyFrame,
            bounds: CGRect(x: 0, y: 0, width: 394, height: 216),
            metrics: HeldKeyPopupLayout.Metrics(
                cellWidth: keyFrame.width + KeyboardStyle.heldKeyPopupWebEndingCellWidthAddition,
                cellHeight: KeyboardStyle.heldKeyPopupCellHeight,
                padding: KeyboardStyle.heldKeyPopupPadding,
                gapAboveKey: KeyboardStyle.heldKeyPopupGapAboveKey,
                closingDistance: KeyboardStyle.heldKeyPopupClosingDistance
            )
        )
        let cells = try #require(layout.rows.last)
        #expect(cells.map(\.character) == ["123", KeyboardPageKeyMenu.emojiSymbolName])
        #expect(layout.firstCell == cells[0])
        #expect(cells[1].frame.minX >= cells[0].frame.maxX)
        #expect(layout.frame.minX >= 0)
        #expect(layout.frame.maxY <= keyFrame.minY)
    }

    @MainActor
    @Test func theEmojiCellIsTheEmojiKeysOwnFace() throws {
        let emojiKey = KeyboardKeyModel(kind: .emoji, widthUnits: 1)
        #expect(emojiKey.systemImageName == KeyboardPageKeyMenu.emojiSymbolName)
        #expect(UIImage(systemName: KeyboardPageKeyMenu.emojiSymbolName) != nil)
    }
}

/// The page key on the key grid: a tap presses it the moment the finger lifts, as it always has;
/// held, it lists its page and the emoji keyboard, and the finger picks one by sliding and lifting,
/// or closes the list by sliding far below it.
@MainActor
struct KeyboardKeyGridPageKeyTests {
    /// Long enough for a held key's popup to open.
    private static let pastHold: Duration = .milliseconds(550)

    @MainActor
    private final class Recorder {
        var activations: [KeyboardKeyActivation] = []
    }

    @MainActor
    private struct Fixture {
        let grid: KeyboardKeyGridView
        let pageKey: KeyboardKeyView
        let session: KeyboardKeyTouchSession
        let recorder: Recorder
        /// Keeps the finger's identifier alive while the test runs.
        let touch: NSObject

        /// Moves the finger by `right` and `down` from where it landed, as the grid follows a finger
        /// on an open list.
        func move(right: CGFloat, down: CGFloat = 0) {
            let location = CGPoint(x: session.activationLocation.x + right, y: session.activationLocation.y + down)
            session.location = location
            guard session === grid.heldKeyTouchSession, grid.heldKeyController.hasOpened else { return }
            grid.followHeldKey(to: location)
        }

        func lift() {
            grid.touchSessions[ObjectIdentifier(touch)] = nil
            grid.endPageKey(session)
        }

        var pressed: [KeyboardKeyKind] {
            recorder.activations.map(\.kind)
        }

        var isListShowing: Bool {
            grid.heldKeyPopupView.isHidden == false && grid.heldKeyPopupView.superview != nil
        }

        /// How far the finger slides to reach the next cell of the open list.
        var cellPitch: CGFloat {
            guard let cells = grid.pageKeyPopup?.layout.rows.last, cells.count > 1 else { return 0 }
            return cells[1].frame.midX - cells[0].frame.midX
        }
    }

    private func pressPageKey(
        on page: KeyboardSymbolPage = .letters,
        keysMode: KeyboardKeysMode = .full,
        isEmojiSearch: Bool = false,
        showsEmojiKey: Bool = true,
        showsNextKeyboardKey: Bool = false
    ) throws -> Fixture {
        let grid = KeyboardKeyGridView(frame: CGRect(x: 0, y: 0, width: 394, height: 216))
        // Whatever languages the device has, no language key shares the page key's side.
        grid.showsLanguageKey = false
        grid.setLayout(
            symbolPage: page,
            keysMode: keysMode,
            isEmojiSearch: isEmojiSearch,
            showsEmojiKey: showsEmojiKey,
            showsNextKeyboardKey: showsNextKeyboardKey,
            fieldKeys: .standard
        )
        grid.showPage()
        grid.layoutIfNeeded()
        let pageKind: KeyboardKeyKind = page == .letters && keysMode == .full ? .numberSymbols : .abc
        // The bottom row's first key, the last key of its kind on the page.
        let pageKey = try #require(grid.keyViews.last { $0.model.kind == pageKind })
        let recorder = Recorder()
        grid.onKeyActivated = { activation in
            recorder.activations.append(activation)
            return true
        }
        let center = pageKey.convert(CGPoint(x: pageKey.bounds.midX, y: pageKey.bounds.midY), to: grid)
        let session = KeyboardKeyTouchSession(keyView: pageKey, location: center, timestamp: 0)
        let touch = NSObject()
        grid.touchSessions[ObjectIdentifier(touch)] = session
        grid.beginPageKeyHold(for: session)
        return Fixture(grid: grid, pageKey: pageKey, session: session, recorder: recorder, touch: touch)
    }

    @Test func aTapPressesThePageKeyAsItLifts() throws {
        let finger = try pressPageKey()

        #expect(finger.pressed.isEmpty)
        finger.move(right: 3, down: 2)
        finger.lift()

        #expect(finger.pressed == [.numberSymbols])
        #expect(finger.recorder.activations.first?.isHeldKeyChoice == false)
        #expect(finger.isListShowing == false)
        #expect(finger.grid.heldKeyTouchSession == nil)
    }

    @Test func heldTheListOpensOverTheKeyWithItsOwnPageSelected() async throws {
        let finger = try pressPageKey()

        try await Task.sleep(for: Self.pastHold)

        #expect(finger.isListShowing)
        let popup = try #require(finger.grid.pageKeyPopup)
        #expect(popup.layout.rows.last?.map(\.character) == ["123", KeyboardPageKeyMenu.emojiSymbolName])
        #expect(finger.grid.heldKeyController.selectedCell == popup.layout.firstCell)
        #expect(popup.layout.firstCell.character == "123")
        // Over the key, its emoji cell no farther than a key and a bit from the key's own.
        let keyFrame = finger.pageKey.convert(finger.pageKey.bounds, to: finger.grid)
        #expect(popup.layout.frame.maxY <= keyFrame.minY)
        #expect(popup.layout.firstCell.frame.minX <= keyFrame.midX && keyFrame.midX <= popup.layout.firstCell.frame.maxX)
        #expect(finger.cellPitch <= keyFrame.width + KeyboardStyle.heldKeyPopupWebEndingCellWidthAddition + 0.001)
        #expect(finger.pressed.isEmpty)
    }

    @Test func liftingOnTheOwnPageSwitchesThePageAsATapDoes() async throws {
        let finger = try pressPageKey()
        try await Task.sleep(for: Self.pastHold)

        finger.move(right: 4, down: -10)
        finger.lift()

        #expect(finger.pressed == [.numberSymbols])
        #expect(finger.recorder.activations.first?.isHeldKeyChoice == true)
        #expect(finger.isListShowing == false)
    }

    @Test func slidingToTheEmojiKeyboardAndLiftingOpensIt() async throws {
        let finger = try pressPageKey()
        try await Task.sleep(for: Self.pastHold)

        finger.move(right: finger.cellPitch * 0.75, down: -20)
        #expect(finger.grid.heldKeyController.selectedCell?.character == KeyboardPageKeyMenu.emojiSymbolName)
        finger.lift()

        #expect(finger.pressed == [.emoji])
        // A pick from the list, which the keyboard never reads as a tap meant for a letter.
        #expect(finger.recorder.activations.first?.isHeldKeyChoice == true)
        #expect(finger.isListShowing == false)
        #expect(finger.grid.pageKeyPopup == nil)
    }

    @Test func slidingBackToTheOwnPagePicksItAgain() async throws {
        let finger = try pressPageKey()
        try await Task.sleep(for: Self.pastHold)

        finger.move(right: finger.cellPitch)
        finger.move(right: 2)
        finger.lift()

        #expect(finger.pressed == [.numberSymbols])
    }

    @Test func slidingFarBelowClosesTheListAndPicksNothing() async throws {
        let finger = try pressPageKey()
        try await Task.sleep(for: Self.pastHold)

        finger.move(right: finger.cellPitch, down: 200)
        #expect(finger.isListShowing == false)
        // Coming back up does not open it again.
        finger.move(right: finger.cellPitch)
        finger.lift()

        #expect(finger.pressed.isEmpty)
    }

    @Test func abcOnTheNumberAndSymbolPagesListsTheEmojiKeyboardToo() async throws {
        for page in [KeyboardSymbolPage.primary, .alternate] {
            let toEmoji = try pressPageKey(on: page)
            try await Task.sleep(for: Self.pastHold)
            #expect(toEmoji.grid.pageKeyPopup?.layout.firstCell.character == "ABC", "\(page)")
            toEmoji.move(right: toEmoji.cellPitch)
            toEmoji.lift()
            #expect(toEmoji.pressed == [.emoji], "\(page)")

            let toLetters = try pressPageKey(on: page)
            try await Task.sleep(for: Self.pastHold)
            toLetters.lift()
            #expect(toLetters.pressed == [.abc], "\(page)")
        }
    }

    @Test func compactKeysABCListsTheEmojiKeyboard() async throws {
        let finger = try pressPageKey(on: .primary, keysMode: .compact)
        try await Task.sleep(for: Self.pastHold)

        #expect(finger.grid.pageKeyPopup?.layout.firstCell.character == "ABC")
        finger.move(right: finger.cellPitch)
        finger.lift()

        #expect(finger.pressed == [.emoji])
    }

    @Test func withoutTheEmojiKeyTheListIsStillAShortSlide() async throws {
        let finger = try pressPageKey(showsEmojiKey: false)
        #expect(finger.grid.keyViews.contains { $0.model.kind == .emoji } == false)
        try await Task.sleep(for: Self.pastHold)

        // The page key stands alone before the space bar, as wide as return, but its list's cells
        // are as wide as beside the emoji key.
        let keyWidth = finger.pageKey.bounds.width
        #expect(finger.cellPitch > 0)
        #expect(finger.cellPitch < keyWidth)
        finger.move(right: finger.cellPitch)
        finger.lift()

        #expect(finger.pressed == [.emoji])
    }

    @Test func besideTheSystemsGlobeTheListStillOpensFromThePageKey() async throws {
        let finger = try pressPageKey(showsNextKeyboardKey: true)
        let row = try #require(finger.pageKey.superview as? UIStackView)
        let kinds = row.arrangedSubviews.compactMap { ($0 as? KeyboardKeyView)?.model.kind }
        #expect(Array(kinds.prefix(2)) == [.numberSymbols, .nextKeyboard])
        try await Task.sleep(for: Self.pastHold)

        finger.move(right: finger.cellPitch)
        finger.lift()

        #expect(finger.pressed == [.emoji])
    }

    @Test func theEmojiSearchsPageKeyIsOnlyAKey() async throws {
        let finger = try pressPageKey(isEmojiSearch: true)
        try await Task.sleep(for: Self.pastHold)

        #expect(finger.isListShowing == false)
        #expect(finger.grid.heldKeyTouchSession == nil)
        #expect(finger.pageKey.model.heldOffer != .emojiKeyboard)
    }

    @Test func aListAnotherFingerClosedPicksNothing() async throws {
        let finger = try pressPageKey()
        try await Task.sleep(for: Self.pastHold)
        finger.move(right: finger.cellPitch)

        // A finger landing on a letter key takes the held-key popup over.
        finger.grid.cancelHeldKey()
        finger.lift()

        #expect(finger.pressed.isEmpty)
        #expect(finger.isListShowing == false)
    }

    @Test func lettingGoOfEveryKeyClosesTheList() async throws {
        let finger = try pressPageKey()
        try await Task.sleep(for: Self.pastHold)

        finger.grid.resetInteractionState()

        #expect(finger.isListShowing == false)
        #expect(finger.grid.heldKeyTouchSession == nil)
    }
}

import KeyVoxPredictiveKeyboard
import UIKit

/// The page key at the start of the bottom row, 123 on the letter page and ABC on the number and
/// symbol pages and in Compact Keys, while held.
///
/// A tap switches the page as it always has, the moment the finger lifts. Held, the key lists its
/// own page and the emoji keyboard in the held-key popup, as the language key lists the languages
/// (`KeyboardPageKeyMenu`): the key's own title starts selected over the key, the finger slides to
/// the emoji keyboard's face beside it, and lifting there opens the emoji keyboard as the emoji key
/// does, so it stays a hold away when the user keeps the emoji key off the bottom row. Lifting on
/// the key's own title switches the page as a tap does, and lifting after closing the list by
/// sliding far below it does nothing. The emoji search's page key and the number pad, which has
/// none, list nothing (`KeyboardSymbolLayout`).
extension KeyboardKeyGridView {
    /// The list a finger holding the page key opened, with the list's place on screen.
    struct PageKeyPopup {
        weak var session: KeyboardKeyTouchSession?
        let menu: KeyboardPageKeyMenu
        let layout: HeldKeyPopupLayout
    }

    /// Starts timing a finger on the page key, to list its page and the emoji keyboard once it has
    /// stayed long enough; a key that lists nothing is left as a plain key.
    func beginPageKeyHold(for session: KeyboardKeyTouchSession) {
        guard let keyView = session.keyView, pageKeyMenu(for: keyView) != nil else { return }
        cancelHeldKey()
        pageKeyPopup = nil
        // Fingers that have started to split or join the keyboard open no list.
        guard splitGestureDetector.hasStarted == false else { return }
        heldKeyTouchSession = session
        heldKeyController.begin(followsMovement: true) { [weak self, weak session] in
            guard let self, let session, let keyView = session.keyView,
                  let menu = self.pageKeyMenu(for: keyView) else { return nil }
            self.endSplitGestureWatchForTyping()
            let layout = self.openHeldKeyPopup(
                menu.offer,
                from: keyView,
                cellWidth: self.pageKeyMenuCellWidth(for: keyView),
                symbolCells: menu.symbolCells
            )
            self.pageKeyPopup = PageKeyPopup(session: session, menu: menu, layout: layout)
            return (layout, self.convert(session.location, to: self.popupContainerView ?? self))
        }
    }

    /// Ends the page key's finger: a tap presses the key, and a finger that held the key presses
    /// what it lifted on, the key or the emoji key.
    func endPageKey(_ session: KeyboardKeyTouchSession) {
        guard let kind = session.kind else { return }
        let popup = pageKeyPopup?.session === session ? pageKeyPopup : nil
        if popup != nil {
            pageKeyPopup = nil
        }
        guard session === heldKeyTouchSession else {
            // A list another finger closed picks nothing.
            if popup == nil {
                deliver(kind, from: session)
            }
            return
        }
        let chosenCell = heldKeyController.selectedCell
        let outcome = heldKeyController.end()
        heldKeyTouchSession = nil
        heldKeyPopupView.dismiss()
        switch outcome {
        case .notOpened:
            deliver(kind, from: session)
        case .chose:
            guard let popup, let chosenCell,
                  let index = popup.layout.rows.last?.firstIndex(of: chosenCell),
                  let key = popup.menu.key(at: index) else { return }
            // A pick from the list, never a tap meant for the letter above the key.
            deliver(key, from: session, isHeldKeyChoice: true)
        case .closed:
            break
        }
    }

    /// The list `keyView` opens while held, or nil for a key that opens none: only the page key of
    /// a bottom row that offers the emoji keyboard beside its page.
    private func pageKeyMenu(for keyView: KeyboardKeyView) -> KeyboardPageKeyMenu? {
        guard keyView.model.heldOffer == .emojiKeyboard else { return nil }
        return KeyboardPageKeyMenu(pageKey: keyView.model.kind, title: keyView.model.title)
    }

    /// How wide each cell of the list is: as wide as the page key beside the emoji key, plus what the
    /// language key's cells add, so the emoji keyboard is a short slide away even from a page key
    /// standing alone before the space bar, as wide as return.
    private func pageKeyMenuCellWidth(for keyView: KeyboardKeyView) -> CGFloat {
        let pairedWidth = KeyboardLayoutGeometry.BottomRowLayout.widths(
            rowWidth: bounds.width,
            keyCount: 4,
            bottomRow: .standard,
            isLandscape: KeyboardScreenShape.isWide(self)
        )?.first ?? keyView.bounds.width
        return min(keyView.bounds.width, pairedWidth) + KeyboardStyle.heldKeyPopupWebEndingCellWidthAddition
    }
}

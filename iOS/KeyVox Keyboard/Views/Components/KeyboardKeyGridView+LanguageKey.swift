import KeyVoxPredictiveKeyboard
import UIKit

/// The language key beside the space bar, while the keyboard has more than one typing language
/// (`KeyboardLanguageSwitching`).
///
/// A tap switches to the next language, as a key press the keyboard handles, so a tap on its top
/// edge meant for a letter can still type that letter. Held, the key lists the languages by their
/// short codes, as a held letter lists its accents (`KeyboardLanguageKeyMenu`): the language the
/// keyboard types in starts selected over the key, the finger slides to another, and lifting there
/// switches to it. Lifting on the language already in use, or after closing the list by sliding far
/// below it, switches nothing.
extension KeyboardKeyGridView {
    /// The language list a finger holding the language key opened, with the list's place on screen.
    struct LanguageKeyPopup {
        weak var session: KeyboardKeyTouchSession?
        let menu: KeyboardLanguageKeyMenu
        let layout: HeldKeyPopupLayout
    }

    /// Starts timing a finger on the language key, to list the languages once it has stayed long
    /// enough.
    func beginLanguageKeyHold(for session: KeyboardKeyTouchSession) {
        cancelHeldKey()
        languageKeyPopup = nil
        // Fingers that have started to split or join the keyboard open no list.
        guard splitGestureDetector.hasStarted == false else { return }
        heldKeyTouchSession = session
        heldKeyController.begin(followsMovement: true) { [weak self, weak session] in
            guard let self, let session, let keyView = session.keyView,
                  keyView.model.kind == .typingLanguage else { return nil }
            let menu = KeyboardLanguageKeyMenu.current
            guard menu.codes.count > 1 else { return nil }
            self.endSplitGestureWatchForTyping()
            let layout = self.openHeldKeyPopup(menu.offer, from: keyView)
            self.languageKeyPopup = LanguageKeyPopup(session: session, menu: menu, layout: layout)
            return (layout, self.convert(session.location, to: self.popupContainerView ?? self))
        }
    }

    /// Ends the language key's finger: a tap switches to the next language, and a finger that held
    /// the key switches to the language it lifted on.
    func endLanguageKey(_ session: KeyboardKeyTouchSession) {
        let popup = languageKeyPopup?.session === session ? languageKeyPopup : nil
        if popup != nil {
            languageKeyPopup = nil
        }
        guard session === heldKeyTouchSession else {
            // A list another finger closed picks nothing.
            if popup == nil {
                deliver(.typingLanguage, from: session)
            }
            return
        }
        let chosenCell = heldKeyController.selectedCell
        let outcome = heldKeyController.end()
        heldKeyTouchSession = nil
        heldKeyPopupView.dismiss()
        switch outcome {
        case .notOpened:
            deliver(.typingLanguage, from: session)
        case .chose:
            guard let popup, let chosenCell,
                  let index = popup.layout.rows.last?.firstIndex(of: chosenCell),
                  let offset = popup.menu.offset(toLanguageAt: index),
                  offset != 0 else { return }
            onTypingLanguagePicked?(offset)
        case .closed:
            break
        }
    }
}

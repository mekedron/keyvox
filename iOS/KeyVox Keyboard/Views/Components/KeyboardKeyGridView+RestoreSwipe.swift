import UIKit

/// Shift on the key grid with the restore swipe: while the keyboard has words delete just deleted to
/// put back (`onRestoreSwipe`), a finger sliding right from Shift puts them back instead of pressing
/// it (`KeyboardRestoreSwipeTracker`). Shift's tap comes as its finger lifts, so the swipe has no
/// press to undo: a finger that swiped lifts without touching the shift state, and lifting, the
/// system taking the touch, or another finger landing ends the swipe, keeping what it put back.
/// While the keyboard watches the finger, it stays on Shift rather than sliding onto the letter
/// beside it, until it moves clearly up or down first or the keyboard cannot take the swipe; then it
/// is a press of Shift as always. With nothing to put back, Shift is never watched.
///
/// On the number and symbol pages the key in Shift's place, #+= on the number page and 123 on the
/// #+= page, swipes the same way, so words deleted after ending a sentence with "." or "!" come back
/// without going to the letters first. Its tap, too, comes as its finger lifts and switches the
/// page; a finger that swiped switches nothing. Holding #+= still opens Compact Keys: a finger held
/// still opens them, which lets every key go and ends the watch, and a finger that starts the swipe
/// first no longer opens them.
extension KeyboardKeyGridView {
    /// Whether `keyView` stands in Shift's place at the start of the third row: Shift, or on the
    /// number and symbol pages #+= or the 123 that goes back from the #+= page, never the page key
    /// at the start of the bottom row.
    func isInShiftPlace(_ keyView: KeyboardKeyView) -> Bool {
        switch keyView.model.kind {
        case .shift, .alternateSymbols:
            return true
        case .numberSymbols:
            return symbolPage == .alternate && keyView.model.heldOffer != .emojiKeyboard
        default:
            return false
        }
    }

    /// A finger landed on Shift, or on the key in its place: watches it for a restore swipe while the
    /// keyboard has words to put back, asking it now.
    func pressShiftKey(_ session: KeyboardKeyTouchSession) {
        // VoiceOver's double tap is the only press there, as for the delete swipe.
        guard UIAccessibility.isVoiceOverRunning == false, onRestoreSwipe?(.armed) == true else { return }
        session.restoreSwipe = KeyboardRestoreSwipeTracker(
            origin: session.location,
            distances: restoreSwipeDistances
        )
    }

    /// Follows a finger on Shift to `location`: starts its swipe once it slides far enough right and
    /// hands on each change in the words it puts back. Returns true while the move is the swipe's,
    /// watched or swiping, and false once the finger is a press of Shift, free to slide onto another
    /// key as any key's finger is.
    func followShiftKey(_ session: KeyboardKeyTouchSession, to location: CGPoint) -> Bool {
        guard session.restoreSwipe != nil else { return false }
        switch session.restoreSwipe?.move(to: location) {
        case let .began(words)?:
            guard onRestoreSwipe?(.began(words: words)) == true else {
                // The keyboard cannot take the swipe now: the finger stays a press.
                session.restoreSwipe = nil
                return false
            }
            if session.kind == .alternateSymbols {
                // A swiping finger on #+= no longer holds it for Compact Keys.
                compactKeysHoldController.cancel()
            }
            return true
        case let .words(words)?:
            _ = onRestoreSwipe?(.words(words))
            return true
        case nil:
            switch session.restoreSwipe?.phase {
            case .watching?, .swiping?:
                return true
            case .ended(swiped: let swiped)?:
                return swiped
            case .pressing?, nil:
                return false
            }
        }
    }

    /// A finger on Shift lifted, or the system took its touch: ends its restore swipe, or the watch
    /// for one, keeping what it put back. Returns whether it swiped, so its lift presses nothing.
    @discardableResult
    func releaseShiftKey(_ session: KeyboardKeyTouchSession) -> Bool {
        let hasSwiped = session.restoreSwipe?.hasSwiped ?? false
        stopRestoreSwipe(of: session)
        return hasSwiped
    }

    /// Ends every restore swipe and watch, keeping what the swipes put back, as when another finger
    /// lands or every key lets go.
    func stopRestoreSwipes() {
        for session in touchSessions.values {
            stopRestoreSwipe(of: session)
        }
    }

    /// Ends `session`'s restore swipe, or its watch for one, telling the keyboard once.
    func stopRestoreSwipe(of session: KeyboardKeyTouchSession) {
        guard session.restoreSwipe?.stop() == true else { return }
        _ = onRestoreSwipe?(.ended)
    }
}

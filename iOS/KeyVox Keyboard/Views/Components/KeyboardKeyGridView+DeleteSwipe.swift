import UIKit

/// The delete key on the key grid: its press deletes as the finger lands and repeats while held,
/// and, where the keyboard lets it (`onDeleteSwipe`), a finger sliding left from it before the hold
/// repeats deletes whole words instead (`KeyboardDeleteSwipeTracker`), the keyboard putting back
/// what the press deleted. The swipe never repeats, types nothing on lift, and plays no press haptic;
/// lifting, the system taking the touch, or another finger landing ends it, keeping what it deleted.
/// A delete finger never swipes words or moves the cursor, since only letter keys swipe and only the
/// space bar becomes the trackpad.
extension KeyboardKeyGridView {
    /// A finger landed on delete: deletes now and repeats while held, and watches the finger for a
    /// delete swipe while the keyboard allows one, asking before the press deletes.
    func pressDeleteKey(_ session: KeyboardKeyTouchSession) {
        // VoiceOver's double tap is the only press there, as for swipe typing.
        if UIAccessibility.isVoiceOverRunning == false, onDeleteSwipe?(.armed) == true {
            session.deleteSwipe = KeyboardDeleteSwipeTracker(origin: session.location)
        }
        var isRepeat = false
        deleteRepeatController.begin { [weak self, weak session] granularity in
            guard let self, let session else { return false }
            defer { isRepeat = true }
            if isRepeat {
                // A hold repeats as it always has, and its finger no longer swipes.
                self.stopDeleteSwipe(of: session)
            }
            if case let .words(count) = granularity, self.onDeleteWords?(count) == true {
                return true
            }
            return self.deliver(.delete, from: session, isRepeat: isRepeat)
        }
    }

    /// Follows a finger on delete to `location`: starts its swipe once it slides far enough left,
    /// ending the hold before it repeats, and hands on each change in the words it deletes.
    func followDeleteKey(_ session: KeyboardKeyTouchSession, to location: CGPoint) {
        guard let change = session.deleteSwipe?.move(to: location) else { return }
        switch change {
        case let .began(words):
            guard onDeleteSwipe?(.began(words: words)) == true else {
                // The keyboard cannot take the swipe now: the finger stays a press.
                session.deleteSwipe = nil
                return
            }
            deleteRepeatController.cancel()
        case let .words(words):
            _ = onDeleteSwipe?(.words(words))
        }
    }

    /// A finger on delete lifted, or the system took its touch: the hold stops repeating and a swipe
    /// ends, keeping what it deleted. A lifted press plays its haptic; a swipe plays none.
    func releaseDeleteKey(_ session: KeyboardKeyTouchSession, lifted: Bool) {
        deleteRepeatController.cancel()
        let hasSwiped = session.deleteSwipe?.hasSwiped ?? false
        stopDeleteSwipe(of: session)
        if lifted, hasSwiped == false {
            onDeleteKeyUp?()
        }
    }

    /// Ends every delete swipe and watch, keeping what the swipes deleted, as when another finger
    /// lands or every key lets go.
    func stopDeleteSwipes() {
        for session in touchSessions.values {
            stopDeleteSwipe(of: session)
        }
    }

    /// Ends `session`'s delete swipe, or its watch for one, telling the keyboard once.
    func stopDeleteSwipe(of session: KeyboardKeyTouchSession) {
        guard session.deleteSwipe?.stop() == true else { return }
        _ = onDeleteSwipe?(.ended)
    }
}

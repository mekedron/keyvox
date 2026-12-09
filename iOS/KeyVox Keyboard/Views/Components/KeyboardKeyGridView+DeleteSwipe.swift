import UIKit

/// The delete key on the key grid: its press deletes as the finger lands and repeats while held,
/// and, where the keyboard lets it (`onDeleteSwipe`), a finger sliding left from it before the hold
/// repeats deletes whole words instead (`KeyboardDeleteSwipeTracker`), the keyboard putting back
/// what the press deleted. A finger sliding left stops its hold deleting halfway to the swipe, even
/// once the hold repeats. The swipe never repeats, types nothing on lift, and plays no press haptic;
/// lifting, the system taking the touch, or another finger landing ends it, keeping what it deleted.
/// A delete finger never swipes words or moves the cursor, since only letter keys swipe and only the
/// space bar becomes the trackpad.
extension KeyboardKeyGridView {
    /// A finger landed on delete: deletes and repeats while held, and watches the finger for a delete
    /// swipe while the keyboard allows one, asking before the press deletes. A finger that may swipe
    /// deletes its first character only a moment later, or as it lifts, and not while it slides left,
    /// so a swipe usually starts with nothing deleted; any other deletes now.
    func pressDeleteKey(_ session: KeyboardKeyTouchSession) {
        // VoiceOver's double tap is the only press there, as for swipe typing.
        if UIAccessibility.isVoiceOverRunning == false, onDeleteSwipe?(.armed) == true {
            session.deleteSwipe = KeyboardDeleteSwipeTracker(
                origin: session.location,
                distances: deleteSwipeDistances
            )
            waitToPressDelete(session, previousLeftward: nil)
            return
        }
        beginDeleteRepeat(session)
    }

    /// Deletes a character now and repeats while the finger holds.
    private func beginDeleteRepeat(_ session: KeyboardKeyTouchSession) {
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

    /// Looks at the waiting press again after `KeyboardDeleteSwipeTracker.pressDelay`.
    private func waitToPressDelete(_ session: KeyboardKeyTouchSession, previousLeftward: CGFloat?) {
        pendingDeletePress?.timer.invalidate()
        let timer = Timer(timeInterval: KeyboardDeleteSwipeTracker.pressDelay, repeats: false) { [weak self, weak session] _ in
            guard let self, let session else { return }
            self.lookAtPendingDeletePress(of: session)
        }
        pendingDeletePress = (session, timer, previousLeftward)
        RunLoop.main.add(timer, forMode: .common)
    }

    /// The waiting press deletes and starts repeating, unless its finger is sliding left toward a
    /// swipe, when it looks again a moment later. A finger the grid already let go of deletes nothing.
    private func lookAtPendingDeletePress(of session: KeyboardKeyTouchSession) {
        guard let pending = pendingDeletePress, pending.session === session else { return }
        pendingDeletePress = nil
        // The press deletes now, not when its finger landed a moment ago.
        touchEventTimestamp = CACurrentMediaTime()
        guard touchSessions.values.contains(where: { $0 === session }) else { return }
        guard let tracker = session.deleteSwipe,
              tracker.pressDeletes(at: session.location, previousLeftward: pending.leftward) == false else {
            beginDeleteRepeat(session)
            return
        }
        waitToPressDelete(session, previousLeftward: tracker.leftward(at: session.location))
    }

    /// Forgets `session`'s waiting press, deleting nothing. Returns whether it was waiting.
    @discardableResult
    private func cancelPendingDeletePress(of session: KeyboardKeyTouchSession) -> Bool {
        guard let pending = pendingDeletePress, pending.session === session else { return false }
        pending.timer.invalidate()
        pendingDeletePress = nil
        return true
    }

    /// Follows a finger on delete to `location`: stops its hold deleting once it slides partway left,
    /// starts its swipe once it slides far enough, and hands on each change in the words it deletes.
    func followDeleteKey(_ session: KeyboardKeyTouchSession, to location: CGPoint) {
        guard let tracker = session.deleteSwipe else { return }
        if tracker.stopsHold(at: location) {
            // A finger sliding left means to swipe, not to hold: its hold stops deleting, or never
            // begins to repeat or deletes at all, even once it can no longer swipe.
            cancelPendingDeletePress(of: session)
            deleteRepeatController.cancel()
        }
        guard let change = session.deleteSwipe?.move(to: location) else { return }
        switch change {
        case let .began(words):
            guard onDeleteSwipe?(.began(words: words)) == true else {
                // The keyboard cannot take the swipe now: the finger becomes a press after all,
                // deleting now and repeating while it holds.
                session.deleteSwipe = nil
                cancelPendingDeletePress(of: session)
                beginDeleteRepeat(session)
                return
            }
            deleteRepeatController.cancel()
        case let .words(words):
            _ = onDeleteSwipe?(.words(words))
        }
    }

    /// A finger on delete lifted, or the system took its touch: the hold stops repeating and a swipe
    /// ends, keeping what it deleted. A press still waiting deletes its character as its finger
    /// lifts. A lifted press plays its haptic; a swipe, or a slide that stopped the press, plays none.
    func releaseDeleteKey(_ session: KeyboardKeyTouchSession, lifted: Bool) {
        let pressWaited = cancelPendingDeletePress(of: session)
        deleteRepeatController.cancel()
        let hasSwiped = session.deleteSwipe?.hasSwiped ?? false
        let slidAway = session.deleteSwipe?.stopsHold(at: session.location) ?? false
        stopDeleteSwipe(of: session)
        guard lifted, hasSwiped == false else { return }
        if pressWaited {
            _ = deliver(.delete, from: session, isRepeat: false)
        }
        if pressWaited || slidAway == false {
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

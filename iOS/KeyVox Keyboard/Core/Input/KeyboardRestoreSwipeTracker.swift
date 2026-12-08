import CoreGraphics

/// What a finger on Shift tells the keyboard about a restore swipe (`KeyboardRestoreSwipeTracker`).
nonisolated enum KeyboardRestoreSwipeEvent: Equatable {
    /// The finger landed on Shift. The keyboard answers whether the finger may slide right to put
    /// back words: only while it has deleted words to put back and the text before the cursor is
    /// still as that deletion left it. Shift's own tap comes, as always, when the finger lifts.
    case armed
    /// The finger slid far enough right: the swipe puts back `words` words, the last deleted first.
    /// The keyboard answers false, changing nothing, when it cannot take the swipe now, and the
    /// finger stays a press of Shift.
    case began(words: Int)
    /// The swipe puts back `words` words now, one more each step farther right and one fewer each
    /// step back left.
    case words(Int)
    /// The finger is done: it lifted, the system took its touch, or another finger landed. What the
    /// swipe put back stays.
    case ended
}

/// Follows a finger that landed on Shift while the keyboard has deleted words to put back: the
/// delete swipe's travel (`KeyboardDeleteSwipeTracker`) mirrored, toward the right. A slide right,
/// mostly sideways, past the start distance puts back one word at once and one more for every word
/// distance farther right, and takes one away again for every step the finger comes back left, so
/// none is back where it landed. A finger that moves clearly up or down first never swipes. Both
/// distances are the delete swipe's, as the user set them (`KeyboardDeleteSwipeDistances`).
nonisolated struct KeyboardRestoreSwipeTracker: Equatable {
    /// The delete swipe's tracker, fed the finger's moves mirrored across where it landed, so a
    /// slide right reads as a slide left and both swipes share their distances.
    private var mirrored: KeyboardDeleteSwipeTracker

    init(origin: CGPoint, distances: KeyboardDeleteSwipeDistances = .standard) {
        mirrored = KeyboardDeleteSwipeTracker(origin: origin, distances: distances)
    }

    /// Where the finger landed.
    var origin: CGPoint {
        mirrored.origin
    }

    var phase: KeyboardDeleteSwipeTracker.Phase {
        mirrored.phase
    }

    /// How many words the swipe puts back now.
    var words: Int {
        mirrored.words
    }

    /// Whether the finger swiped, so its lift is not a press of Shift.
    var hasSwiped: Bool {
        mirrored.hasSwiped
    }

    /// Follows the finger to `location`; returns the start of the swipe, or a change in the words it
    /// puts back.
    mutating func move(to location: CGPoint) -> KeyboardDeleteSwipeTracker.Change? {
        mirrored.move(to: CGPoint(x: 2 * origin.x - location.x, y: location.y))
    }

    /// Ends the watch or the swipe for good. Returns false when it had already ended.
    mutating func stop() -> Bool {
        mirrored.stop()
    }
}

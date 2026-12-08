import CoreGraphics
import Foundation

/// What a finger on the delete key tells the keyboard about a delete swipe (`KeyboardDeleteSwipeTracker`).
nonisolated enum KeyboardDeleteSwipeEvent: Equatable {
    /// The finger landed on delete and its press is about to delete. The keyboard answers whether
    /// the finger may slide left to delete words, reading the text the press is about to change.
    case armed
    /// The finger slid far enough left: the swipe takes over from the press, deleting `words` whole
    /// words. The keyboard answers false, changing nothing, when it cannot take the swipe now, and
    /// the finger stays a press.
    case began(words: Int)
    /// The swipe deletes `words` words now, one more each step farther left and one fewer each step
    /// back right.
    case words(Int)
    /// The finger is done: it lifted, the system took its touch, its hold began to repeat, or
    /// another finger landed. What the swipe deleted stays deleted.
    case ended
}

/// Follows a finger that landed on the delete key: a slide left, mostly sideways, past
/// `startDistance` turns the press into a delete swipe, which deletes one word at once and one more
/// for every `wordDistance` farther left, and gives one back for every step the finger comes back
/// right, all of them back where it started. A finger that moves clearly up or down first never
/// swipes, and once the swipe has started the finger may drift up and down as it likes. Halfway to
/// the swipe, a held delete stops deleting (`stopsHold(at:)`). Both distances are the user's
/// (`KeyboardDeleteSwipeDistances`).
nonisolated struct KeyboardDeleteSwipeTracker: Equatable {
    /// How far back past a word's step the finger comes before the word is given back, so a finger
    /// resting on a step does not delete and give back the same word over and over.
    static let returnSlack: CGFloat = 8
    /// The most words one swipe deletes, far more than a slide across the keyboard reaches.
    static let maximumWords = 100
    /// How long a finger that may swipe stays on delete before its press deletes its first
    /// character, too short to notice, so a swipe that sets off at once starts with nothing deleted.
    /// A finger that lifts sooner deletes it as it lifts.
    static let pressDelay: TimeInterval = 0.08
    /// How far left the finger has slid for its press to keep waiting while it goes on sliding.
    static let pressLeanDistance: CGFloat = 6
    /// How much farther left than at the last look the finger has gone to count as still sliding.
    static let pressSlideStep: CGFloat = 2

    enum Phase: Equatable {
        /// The finger may still slide far enough left to start the swipe.
        case watching
        /// The finger moved clearly up or down first, so it stays a press and never swipes.
        case pressing
        /// The finger is swiping.
        case swiping
        /// The watch or the swipe ended, as the finger lifted, the system took its touch, its hold
        /// began to repeat, or another finger landed; nothing follows.
        case ended(swiped: Bool)
    }

    enum Change: Equatable {
        case began(words: Int)
        case words(Int)
    }

    /// Where the finger landed.
    let origin: CGPoint
    /// How far left the finger slides before the swipe takes over from the press and deletes its
    /// first word, and how far up or down it moves first to stay a press.
    let startDistance: CGFloat
    /// How much farther left each further word takes.
    let wordDistance: CGFloat
    private(set) var phase = Phase.watching
    /// How many words the swipe deletes now.
    private(set) var words = 0
    /// Whether the finger moved clearly up or down before it could swipe, so it stays a hold for
    /// good, even once the watch ends.
    private(set) var movedUpOrDownFirst = false

    init(origin: CGPoint, distances: KeyboardDeleteSwipeDistances = .standard) {
        self.origin = origin
        startDistance = CGFloat(distances.start)
        wordDistance = CGFloat(distances.word)
    }

    /// How far left the finger slides before its hold stops deleting: half the way to the swipe, and
    /// at least 10 points, so a finger heading for a swipe stops repeating on the way while one that
    /// rolls a little as it holds keeps repeating.
    var holdStopDistance: CGFloat {
        min(startDistance, max(10, startDistance / 2))
    }

    /// Whether the finger at `location` slid far enough left, more sideways than up or down, that a
    /// held delete stops deleting, whether or not it has begun to repeat or can still swipe. A
    /// finger that moved clearly up or down first stays a hold wherever it goes.
    func stopsHold(at location: CGPoint) -> Bool {
        guard movedUpOrDownFirst == false else { return false }
        let leftward = origin.x - location.x
        return leftward >= holdStopDistance && leftward > abs(location.y - origin.y)
    }

    /// How far left of where it landed the finger at `location` is.
    func leftward(at location: CGPoint) -> CGFloat {
        origin.x - location.x
    }

    /// Whether the waiting press of the finger now at `location` deletes its first character now:
    /// yes unless the finger is sliding left toward a swipe, past `pressLeanDistance` and, after the
    /// first look, at least `pressSlideStep` farther than it was then (`previousLeftward`). A finger
    /// that rolled a little and stopped, moved up or down first, or can no longer swipe deletes.
    func pressDeletes(at location: CGPoint, previousLeftward: CGFloat?) -> Bool {
        guard phase == .watching else { return true }
        let leftward = leftward(at: location)
        guard leftward >= Self.pressLeanDistance, leftward > abs(location.y - origin.y) else { return true }
        guard let previousLeftward else { return false }
        return leftward - previousLeftward < Self.pressSlideStep
    }

    /// Whether the finger swiped, so its lift is not a press of delete.
    var hasSwiped: Bool {
        phase == .swiping || phase == .ended(swiped: true)
    }

    /// Follows the finger to `location`; returns the start of the swipe, or a change in the words it
    /// deletes.
    mutating func move(to location: CGPoint) -> Change? {
        let leftward = origin.x - location.x
        let vertical = abs(location.y - origin.y)
        switch phase {
        case .watching:
            if leftward >= startDistance, leftward > vertical {
                phase = .swiping
                words = words(forTravel: leftward, from: 0)
                return .began(words: words)
            }
            if vertical >= startDistance, vertical >= leftward {
                phase = .pressing
                movedUpOrDownFirst = true
            }
            return nil
        case .swiping:
            let newWords = words(forTravel: leftward, from: words)
            guard newWords != words else { return nil }
            words = newWords
            return .words(newWords)
        case .pressing, .ended:
            return nil
        }
    }

    /// Ends the watch or the swipe for good. Returns false when it had already ended.
    mutating func stop() -> Bool {
        switch phase {
        case .watching, .pressing:
            phase = .ended(swiped: false)
            return true
        case .swiping:
            phase = .ended(swiped: true)
            return true
        case .ended:
            return false
        }
    }

    /// The words a swipe that deleted `current` deletes once the finger is `leftward` points left of
    /// where it landed: a word for each step it has reached, and one fewer only once the finger is
    /// `returnSlack` back past that word's step.
    func words(forTravel leftward: CGFloat, from current: Int) -> Int {
        var words = min(max(current, 0), Self.maximumWords)
        while words < Self.maximumWords, leftward >= travel(toWord: words + 1) {
            words += 1
        }
        while words > 0, leftward < travel(toWord: words) - Self.returnSlack {
            words -= 1
        }
        return words
    }

    /// How far left the finger slides for the swipe to delete its `word`th word.
    func travel(toWord word: Int) -> CGFloat {
        startDistance + CGFloat(word - 1) * wordDistance
    }
}

import CoreGraphics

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
/// swipes, and once the swipe has started the finger may drift up and down as it likes.
nonisolated struct KeyboardDeleteSwipeTracker: Equatable {
    /// How far left the finger slides before the swipe takes over from the press and deletes its
    /// first word; farther than a tap's finger rolls, short enough for a quick flick.
    static let startDistance: CGFloat = 16
    /// How much farther left each further word takes, about four fifths of an iPhone letter key's
    /// pitch, so a slide across the letters deletes about ten words.
    static let wordDistance: CGFloat = 32
    /// How far back past a word's step the finger comes before the word is given back, so a finger
    /// resting on a step does not delete and give back the same word over and over.
    static let returnSlack: CGFloat = 8
    /// The most words one swipe deletes, far more than a slide across the keyboard reaches.
    static let maximumWords = 100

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
    private(set) var phase = Phase.watching
    /// How many words the swipe deletes now.
    private(set) var words = 0

    init(origin: CGPoint) {
        self.origin = origin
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
            if leftward >= Self.startDistance, leftward > vertical {
                phase = .swiping
                words = Self.words(forTravel: leftward, from: 0)
                return .began(words: words)
            }
            if vertical >= Self.startDistance, vertical >= leftward {
                phase = .pressing
            }
            return nil
        case .swiping:
            let newWords = Self.words(forTravel: leftward, from: words)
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
    static func words(forTravel leftward: CGFloat, from current: Int) -> Int {
        var words = min(max(current, 0), maximumWords)
        while words < maximumWords, leftward >= travel(toWord: words + 1) {
            words += 1
        }
        while words > 0, leftward < travel(toWord: words) - returnSlack {
            words -= 1
        }
        return words
    }

    /// How far left the finger slides for the swipe to delete its `word`th word.
    static func travel(toWord word: Int) -> CGFloat {
        startDistance + CGFloat(word - 1) * wordDistance
    }
}

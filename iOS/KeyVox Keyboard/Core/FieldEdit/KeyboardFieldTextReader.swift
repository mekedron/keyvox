import Foundation

/// Reads a field's whole text, or only its selection, for Edit Field.
///
/// A keyboard sees only the text around the cursor (`documentContextBeforeInput` and
/// `documentContextAfterInput`), and a host shows as much of it as it likes: a text view a few
/// hundred characters, a web view only the current line. So the reader walks the cursor. It moves to
/// the end of what the field shows after the cursor, again and again, until the field shows nothing
/// more after it and a one-character probe does not move it. Then it jumps back to where the cursor
/// was, walks to the start the same way, and jumps back again, so the cursor ends where it began.
/// Every step is checked against the text read so far; a step the host does not follow, a field
/// that stops agreeing with itself, or a read that runs past `readTimeout` leaves the result
/// incomplete, and the cursor is moved back by what was walked.
///
/// A field that shows one line at a time shows nothing on either side of the cursor on an empty
/// line, so a probe from one empty line to the next changes nothing it shows. The host's report of
/// the move tells such a probe from one at the field's end, where moves do nothing. A host that
/// reports nothing gets up to `emptyLineProbes` probes: those before one that shows a change crossed
/// empty lines, and probes that never show one met the end. For such a host, more empty lines in a row
/// than that, or empty lines at the field's start or end, look like the end, and the jump back then
/// finds the field elsewhere, which leaves the read incomplete.
///
/// A selection is not walked: moving the cursor would drop it. The selected text is read as the
/// host reports it, and Insert replaces it in one `insertText`.
@MainActor
final class KeyboardFieldTextReader {
    /// The longest text Edit Field takes, in UTF-16 code units, the units the field counts in.
    nonisolated static let maximumUTF16Length = 50_000
    /// How many one-character probes go past a place where the field shows nothing at all.
    static let emptyLineProbes = 4

    struct Result: Equatable {
        enum Scope: Equatable {
            case wholeText
            case selection
        }

        /// Why a read is incomplete.
        enum Problem: Equatable {
            /// The read ran past the timing's `readTimeout`.
            case timedOut
            /// A move the host did not follow.
            case noProgress
            /// The field showed text that does not fit what was read before.
            case inconsistent
            /// The cursor did not come back to where it was.
            case caretNotRestored
            case cancelled
        }

        var scope: Scope
        /// The field's whole text or the selected text; empty when the read stopped at the cap, and
        /// the part read so far when it is otherwise incomplete.
        var text: String
        /// Where the cursor sat in `text`, in UTF-16 code units; the end of a selection.
        var caretUTF16Offset: Int
        /// Whether the whole text was read and the cursor is back where it was.
        var isComplete: Bool
        /// Whether the text holds characters that stand for content the keyboard cannot see, such as
        /// an image or a mention in a rich-text editor (`KeyboardFieldText.isAttachmentLike(_:)`).
        var containsAttachments: Bool
        /// Whether the read stopped at `maximumUTF16Length`.
        var hitCap: Bool
        var problem: Problem?
        /// How many line breaks the reader took for granted where a field that shows one line at a
        /// time showed none: crossing into the next line shows nothing of the break itself.
        var assumedLineBreaks: Int = 0

        /// Whether Insert may later replace this text in the field rather than insert next to it.
        var canReplace: Bool {
            isComplete && !hitCap && !containsAttachments
        }
    }

    let walker: KeyboardFieldWalker
    let maximumUTF16Length: Int

    init(walker: KeyboardFieldWalker, maximumUTF16Length: Int = KeyboardFieldTextReader.maximumUTF16Length) {
        self.walker = walker
        self.maximumUTF16Length = maximumUTF16Length
    }

    func read() async -> Result {
        let start = walker.read()
        if start.before.isEmpty, start.after.isEmpty, start.hasSelection == false, walker.proxy.hasText == false {
            return Result(
                scope: .wholeText,
                text: "",
                caretUTF16Offset: 0,
                isComplete: true,
                containsAttachments: false,
                hitCap: false,
                problem: nil
            )
        }
        if let selected = start.selected, selected.isEmpty == false {
            let hitCap = selected.utf16.count > maximumUTF16Length
            return Result(
                scope: .selection,
                text: hitCap ? "" : selected,
                caretUTF16Offset: hitCap ? 0 : selected.utf16.count,
                isComplete: !hitCap,
                containsAttachments: KeyboardFieldText.containsAttachments(selected),
                hitCap: hitCap,
                problem: nil
            )
        }
        var walk = Walk(start: start, deadline: walker.now() + walker.timing.readTimeout)
        return await read(&walk)
    }

    // MARK: Walking

    /// What a walk has read and how far it has moved the cursor.
    private struct Walk {
        let start: KeyboardFieldContext
        let deadline: ContinuousClock.Instant
        /// The text after the cursor's place, in order.
        var after = ""
        /// The text before the cursor's place, last piece first.
        var beforePieces: [String] = []
        var beforeLength = 0
        /// How far the cursor is from where it began, in UTF-16 code units, by the moves made.
        var offset = 0
        var assumedLineBreaks = 0

        var before: String {
            beforePieces.reversed().joined()
        }

        var length: Int {
            after.utf16.count + beforeLength
        }
    }

    private enum Direction {
        case forward
        case backward

        var sign: Int {
            self == .forward ? 1 : -1
        }
    }

    /// The outcome of one step.
    private enum Step {
        /// The cursor moved over `text`, given in reading order.
        case moved(String, KeyboardFieldContext)
        /// The cursor is at the field's end in that direction.
        case edge
        case failed(Result.Problem)
    }

    private func read(_ walk: inout Walk) async -> Result {
        // Forward to the end.
        var context = walk.start
        walkForward: while true {
            if let problem = interruption(walk) {
                return await stop(walk, problem: problem)
            }
            switch await step(.forward, from: context, walk: &walk) {
            case .moved(let text, let next):
                walk.after += text
                context = next
                if walk.length > maximumUTF16Length {
                    return await stop(walk, hitCap: true)
                }
            case .edge:
                break walkForward
            case .failed(let problem):
                return await stop(walk, problem: problem)
            }
        }

        // Back to where the cursor was.
        let forwardDistance = walk.offset
        if forwardDistance != 0 {
            let settled = await walker.move(by: -forwardDistance)
            walk.offset -= forwardDistance
            guard let back = await confirmed(settled.context, before: walk.start.before, after: walk.after) else {
                return await stop(walk, problem: .inconsistent)
            }
            context = back
        } else {
            context = walker.read()
        }

        // Backward to the start.
        walkBackward: while true {
            if let problem = interruption(walk) {
                return await stop(walk, problem: problem)
            }
            switch await step(.backward, from: context, walk: &walk) {
            case .moved(let text, let next):
                walk.beforePieces.append(text)
                walk.beforeLength += text.utf16.count
                context = next
                if walk.length > maximumUTF16Length {
                    return await stop(walk, hitCap: true)
                }
            case .edge:
                break walkBackward
            case .failed(let problem):
                return await stop(walk, problem: problem)
            }
        }

        // Forward again to where the cursor was.
        if walk.offset != 0 {
            let settled = await walker.move(by: -walk.offset)
            walk.offset = 0
            guard await confirmed(settled.context, before: walk.before, after: walk.after) != nil else {
                return result(walk, isComplete: false, problem: .caretNotRestored)
            }
        }
        return result(walk, isComplete: true, problem: nil)
    }

    /// Moves the cursor over what the field shows in `direction`, or, where it shows nothing, one
    /// character further to see whether the field goes on.
    private func step(_ direction: Direction, from context: KeyboardFieldContext, walk: inout Walk) async -> Step {
        let visible = direction == .forward ? context.after : context.before
        guard visible.isEmpty == false else {
            return await probe(direction, from: context, walk: &walk)
        }
        let distance = visible.utf16.count
        var settled = await walker.move(by: direction.sign * distance)
        guard settled.changed || settled.hostReported else {
            return .failed(walker.isCancelled ? .cancelled : .noProgress)
        }
        walk.offset += direction.sign * distance
        if follows(settled.context, over: visible, direction) == false {
            // The host may still be catching up with the move.
            settled = await walker.settle(
                from: settled.context,
                updatesAtStart: walker.hostUpdates,
                timeout: walker.timing.stepTimeout
            )
            guard follows(settled.context, over: visible, direction) else { return .failed(.inconsistent) }
        }
        return .moved(visible, settled.context)
    }

    /// Whether the field after a move over `text` shows it on the side the cursor came from.
    private func follows(_ context: KeyboardFieldContext, over text: String, _ direction: Direction) -> Bool {
        guard context.hasSelection == false else { return false }
        switch direction {
        case .forward:
            return context.before.isEmpty == false && KeyboardFieldText.agreeBefore(context.before, text)
        case .backward:
            return context.after.isEmpty == false && KeyboardFieldText.agreeAfter(context.after, text)
        }
    }

    /// Moves one UTF-16 code unit past a side that shows nothing. A field that does not follow is at
    /// its end. One that does shows what the cursor passed on the side it came from, or, in a field
    /// that shows one line at a time, nothing at all, as it crossed a line break.
    ///
    /// Where the field shows nothing on either side, a probe can cross an empty line without showing
    /// a change. A host that reports its moves tells: a probe it reports crossed an empty line, and
    /// one it does not report met the end. For a host that has reported nothing, the reader probes up
    /// to `emptyLineProbes` times and takes the probes before one that shows a change as empty lines
    /// crossed, and probes that never show one as the end.
    private func probe(_ direction: Direction, from context: KeyboardFieldContext, walk: inout Walk) async -> Step {
        let showsNothing = context.before.isEmpty && context.after.isEmpty
        var crossed = 0
        var unconfirmed = 0
        while true {
            let settled = await walker.move(by: direction.sign, timeout: walker.timing.edgeTimeout)
            if walker.isCancelled {
                return .failed(.cancelled)
            }
            if settled.changed {
                return passing(direction, from: context, to: settled.context, emptyLines: crossed + unconfirmed, walk: &walk)
            }
            guard showsNothing else { return .edge }
            if settled.hostReported {
                crossed += unconfirmed + 1
                unconfirmed = 0
                if walker.now() >= walk.deadline {
                    return .failed(.timedOut)
                }
                continue
            }
            if walker.hostUpdates > 0 || unconfirmed + 1 >= Self.emptyLineProbes {
                guard crossed > 0 else { return .edge }
                walk.assumedLineBreaks += crossed
                walk.offset += direction.sign * crossed
                return .moved(String(repeating: "\n", count: crossed), settled.context)
            }
            unconfirmed += 1
        }
    }

    /// A probe that showed a change, after crossing `emptyLines` empty lines that showed none: what
    /// the cursor passed is on the side it came from, or, where that side shows nothing, a line break.
    private func passing(
        _ direction: Direction,
        from context: KeyboardFieldContext,
        to next: KeyboardFieldContext,
        emptyLines: Int,
        walk: inout Walk
    ) -> Step {
        guard next.hasSelection == false else { return .failed(.inconsistent) }
        let crossed = String(repeating: "\n", count: emptyLines)
        walk.assumedLineBreaks += emptyLines
        let passed: String
        let text: String
        switch direction {
        case .forward:
            if let character = next.before.last {
                passed = String(character)
                guard KeyboardFieldText.agreeBefore(next.before, context.before + crossed + passed) else {
                    return .failed(.inconsistent)
                }
            } else {
                passed = "\n"
                walk.assumedLineBreaks += 1
            }
            text = crossed + passed
        case .backward:
            if let character = next.after.first {
                passed = String(character)
                guard KeyboardFieldText.agreeAfter(next.after, passed + crossed + context.after) else {
                    return .failed(.inconsistent)
                }
            } else {
                passed = "\n"
                walk.assumedLineBreaks += 1
            }
            text = passed + crossed
        }
        walk.offset += direction.sign * text.utf16.count
        return .moved(text, next)
    }

    /// The field once it shows the cursor between `before` and `after`, waiting once more for a host
    /// that is still catching up; nil when it does not.
    private func confirmed(_ context: KeyboardFieldContext, before: String, after: String) async -> KeyboardFieldContext? {
        if KeyboardFieldText.context(context, sitsBetween: before, and: after) {
            return context
        }
        let settled = await walker.settle(
            from: context,
            updatesAtStart: walker.hostUpdates,
            timeout: walker.timing.stepTimeout
        )
        return KeyboardFieldText.context(settled.context, sitsBetween: before, and: after) ? settled.context : nil
    }

    private func interruption(_ walk: Walk) -> Result.Problem? {
        if walker.isCancelled {
            return .cancelled
        }
        if walker.now() >= walk.deadline {
            return .timedOut
        }
        return nil
    }

    /// Ends an incomplete read, moving the cursor back by what was walked.
    private func stop(_ walk: Walk, problem: Result.Problem? = nil, hitCap: Bool = false) async -> Result {
        if walk.offset != 0 {
            _ = await walker.move(by: -walk.offset)
        }
        var result = result(walk, isComplete: false, problem: problem)
        if hitCap {
            result.hitCap = true
            result.text = ""
            result.caretUTF16Offset = 0
        }
        return result
    }

    private func result(_ walk: Walk, isComplete: Bool, problem: Result.Problem?) -> Result {
        let before = walk.before
        let text = before + walk.after
        return Result(
            scope: .wholeText,
            text: text,
            caretUTF16Offset: before.utf16.count,
            isComplete: isComplete,
            containsAttachments: KeyboardFieldText.containsAttachments(text),
            hitCap: false,
            problem: problem,
            assumedLineBreaks: walk.assumedLineBreaks
        )
    }
}

import Foundation

/// The text around the cursor as the field shows it to the keyboard.
struct KeyboardFieldContext: Equatable {
    var before: String
    var after: String
    var selected: String?

    var hasSelection: Bool {
        selected?.isEmpty == false
    }
}

/// How the keyboard paces itself against a host that applies cursor moves and edits after the call
/// returns, on its own side of the process boundary.
struct KeyboardFieldWalkTiming: Equatable {
    /// How often the field is read while waiting for it to follow a move or an edit.
    var pollInterval: Duration
    /// The longest wait for a move or a batch of edits to show in the field.
    var stepTimeout: Duration
    /// How long a changed field has to stay the same before it counts as the host's answer when the
    /// host has not reported the change itself.
    var quietInterval: Duration
    /// How long the one-character probe past a side of the cursor that shows nothing waits before
    /// that side counts as the field's edge.
    var edgeTimeout: Duration
    /// The longest a whole read may take.
    var readTimeout: Duration
    /// How many characters are deleted between pauses, how long each pause lets the host and the
    /// keyboard's own touches catch up, and how many batches go by between checks that the field
    /// follows the deletes.
    var deleteBatchSize: Int
    var batchPause: Duration
    var batchesPerCheck: Int
    /// The most characters typed in one `insertText` call.
    var insertChunkLength: Int

    /// The pacing on a phone, where a host answers a move within a few frames.
    static let host = KeyboardFieldWalkTiming(
        pollInterval: .milliseconds(10),
        stepTimeout: .milliseconds(700),
        quietInterval: .milliseconds(50),
        edgeTimeout: .milliseconds(300),
        readTimeout: .seconds(20),
        deleteBatchSize: 100,
        batchPause: .milliseconds(8),
        batchesPerCheck: 10,
        insertChunkLength: 2_000
    )
}

/// Moves the cursor through a field and waits for the host to show where it went. A host applies a
/// cursor move after the call returns, so the text the proxy reports right after a move can still be
/// the old text. The walker waits until the field changes and the host reports it
/// (`hostDidUpdate()`, from `textDidChange(_:)` and `selectionDidChange(_:)`), or the changed field
/// stays the same for `quietInterval`, or the move times out.
@MainActor
final class KeyboardFieldWalker {
    let proxy: any KeyboardTextDocumentProxying
    let timing: KeyboardFieldWalkTiming
    private let sleeper: @MainActor (Duration) async -> Void
    private let clock: @MainActor () -> ContinuousClock.Instant
    /// How many times the host has reported a change of the text or the selection.
    private(set) var hostUpdates = 0
    /// Set to stop a walk at its next step.
    var isCancelled = false

    init(
        proxy: any KeyboardTextDocumentProxying,
        timing: KeyboardFieldWalkTiming = .host,
        sleep: @escaping @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) },
        now: @escaping @MainActor () -> ContinuousClock.Instant = { ContinuousClock.now }
    ) {
        self.proxy = proxy
        self.timing = timing
        sleeper = sleep
        clock = now
    }

    /// The host reported a change of the field's text or selection.
    func hostDidUpdate() {
        hostUpdates &+= 1
    }

    func now() -> ContinuousClock.Instant {
        clock()
    }

    func read() -> KeyboardFieldContext {
        KeyboardFieldContext(
            before: proxy.documentContextBeforeInput ?? "",
            after: proxy.documentContextAfterInput ?? "",
            selected: proxy.selectedText
        )
    }

    /// The field after a move, and whether the host reported a change while it settled.
    struct Settled: Equatable {
        var context: KeyboardFieldContext
        var hostReported: Bool
        var changed: Bool
    }

    /// Moves the cursor by `offset` UTF-16 code units, the unit `adjustTextPosition` counts, and
    /// returns the field once it shows the move, or as it is when the move times out.
    func move(by offset: Int, timeout: Duration? = nil) async -> Settled {
        let start = read()
        guard offset != 0 else { return Settled(context: start, hostReported: false, changed: false) }
        let updatesAtStart = hostUpdates
        proxy.adjustTextPosition(byCharacterOffset: offset)
        return await settle(from: start, updatesAtStart: updatesAtStart, timeout: timeout ?? timing.stepTimeout)
    }

    /// Waits until the field differs from `start` and the host has reported a change or the field
    /// has stayed the same for `quietInterval`; or, for text that looks the same after the move, until
    /// the host has reported a change and the field has stayed the same for twice that; or until
    /// `timeout`. Returns the field as it is then.
    func settle(
        from start: KeyboardFieldContext,
        updatesAtStart: Int,
        timeout: Duration
    ) async -> Settled {
        let deadline = now() + timeout
        var last = read()
        var lastChange = now()
        while true {
            let reported = hostUpdates != updatesAtStart
            let changed = last != start
            let quiet = now() - lastChange
            if changed, reported || quiet >= timing.quietInterval {
                return Settled(context: last, hostReported: reported, changed: true)
            }
            if reported, !changed, quiet >= timing.quietInterval * 2 {
                return Settled(context: last, hostReported: true, changed: false)
            }
            if now() >= deadline || isCancelled {
                return Settled(context: last, hostReported: reported, changed: changed)
            }
            await sleeper(timing.pollInterval)
            let current = read()
            if current != last {
                last = current
                lastChange = now()
            }
        }
    }

    /// Waits for a field that has just been edited to settle: until the host has reported the edits
    /// and the field has stayed the same for `quietInterval`, or `stepTimeout` passes.
    func settleAfterEdits(updatesAtStart: Int) async -> KeyboardFieldContext {
        let deadline = now() + timing.stepTimeout
        var last = read()
        var lastChange = now()
        while now() < deadline, !isCancelled {
            if hostUpdates != updatesAtStart, now() - lastChange >= timing.quietInterval {
                return last
            }
            await sleeper(timing.pollInterval)
            let current = read()
            if current != last {
                last = current
                lastChange = now()
            }
        }
        return last
    }

    /// Lets the host and the keyboard's own touches catch up between batches of edits.
    func pause() async {
        await sleeper(timing.batchPause)
    }
}

/// Field text compared and cut by UTF-16 code units, the units the host and `adjustTextPosition`
/// count in. Unlike `String` comparison, these never treat a precomposed letter as equal to the same
/// letter with a combining mark, which have different lengths in the field.
enum KeyboardFieldText {
    static func equal(_ lhs: String, _ rhs: String) -> Bool {
        lhs.utf16.elementsEqual(rhs.utf16)
    }

    static func hasPrefix(_ text: String, _ prefix: String) -> Bool {
        let prefixUnits = prefix.utf16
        guard prefixUnits.count <= text.utf16.count else { return false }
        return text.utf16.prefix(prefixUnits.count).elementsEqual(prefixUnits)
    }

    static func hasSuffix(_ text: String, _ suffix: String) -> Bool {
        let suffixUnits = suffix.utf16
        guard suffixUnits.count <= text.utf16.count else { return false }
        return text.utf16.suffix(suffixUnits.count).elementsEqual(suffixUnits)
    }

    /// Whether two views of the text before one place agree: the shorter is the end of the longer.
    static func agreeBefore(_ lhs: String, _ rhs: String) -> Bool {
        lhs.utf16.count <= rhs.utf16.count ? hasSuffix(rhs, lhs) : hasSuffix(lhs, rhs)
    }

    /// Whether two views of the text after one place agree: the shorter is the start of the longer.
    static func agreeAfter(_ lhs: String, _ rhs: String) -> Bool {
        lhs.utf16.count <= rhs.utf16.count ? hasPrefix(rhs, lhs) : hasPrefix(lhs, rhs)
    }

    /// Whether the field around the cursor can be the place between `before` and `after`: nothing
    /// is selected, each side it shows agrees with the text expected there, and a side shows nothing
    /// only at the field's end or, in a field that shows one line at a time, at a line break.
    static func context(_ context: KeyboardFieldContext, sitsBetween before: String, and after: String) -> Bool {
        guard context.hasSelection == false,
              agreeBefore(context.before, before),
              agreeAfter(context.after, after) else { return false }
        if context.before.isEmpty, let last = before.unicodeScalars.last, isLineBreak(last) == false {
            return false
        }
        if context.after.isEmpty, let first = after.unicodeScalars.first, isLineBreak(first) == false {
            return false
        }
        return true
    }

    static func isLineBreak(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029:
            return true
        default:
            return false
        }
    }

    /// The characters a field may show for content the keyboard cannot see: an image, a file, a
    /// mention or another inline object (U+FFFC), text that could not be decoded (U+FFFD),
    /// interlinear annotations (U+FFF9 to U+FFFB), the invisible markers rich editors put around such
    /// objects (zero-width space, word joiner, zero-width no-break space), and private-use code
    /// points, which editors use for icons.
    static func isAttachmentLike(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0xFFFC, 0xFFFD, 0xFFF9...0xFFFB, 0x200B, 0x2060, 0xFEFF:
            return true
        case 0xE000...0xF8FF, 0xF0000...0xFFFFD, 0x100000...0x10FFFD:
            return true
        default:
            return false
        }
    }

    static func containsAttachments(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: isAttachmentLike)
    }

    /// `text` without the characters that stand for content the keyboard cannot see, and where
    /// `utf16Offset` lands once they are gone.
    static func removingAttachments(from text: String, utf16Offset: Int) -> (text: String, utf16Offset: Int) {
        guard containsAttachments(text) else { return (text, utf16Offset) }
        var scalars = String.UnicodeScalarView()
        var offset = 0
        var removedBeforeOffset = 0
        for scalar in text.unicodeScalars {
            let length = UTF16.width(scalar)
            if isAttachmentLike(scalar) {
                if offset + length <= utf16Offset {
                    removedBeforeOffset += length
                }
            } else {
                scalars.append(scalar)
            }
            offset += length
        }
        return (String(scalars), max(0, utf16Offset - removedBeforeOffset))
    }

    /// How many characters two texts share at their start and at their end, with characters
    /// compared by their exact Unicode scalars; the two never overlap.
    static func commonAffixLengths(_ old: [Character], _ new: [Character]) -> (prefix: Int, suffix: Int) {
        let limit = min(old.count, new.count)
        var prefix = 0
        while prefix < limit, sameScalars(old[prefix], new[prefix]) {
            prefix += 1
        }
        var suffix = 0
        while suffix < limit - prefix,
              sameScalars(old[old.count - 1 - suffix], new[new.count - 1 - suffix]) {
            suffix += 1
        }
        return (prefix, suffix)
    }

    private static func sameScalars(_ lhs: Character, _ rhs: Character) -> Bool {
        lhs.unicodeScalars.elementsEqual(rhs.unicodeScalars)
    }

    /// `text` cut into pieces of at most `length` characters.
    static func chunks(_ text: String, length: Int) -> [String] {
        guard length > 0, text.count > length else { return text.isEmpty ? [] : [text] }
        var pieces: [String] = []
        var start = text.startIndex
        while start < text.endIndex {
            let end = text.index(start, offsetBy: length, limitedBy: text.endIndex) ?? text.endIndex
            pieces.append(String(text[start..<end]))
            start = end
        }
        return pieces
    }
}

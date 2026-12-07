import Foundation
@testable import KeyVox_iOS

/// A field as a host shows it to the keyboard. Cursor moves and edits apply a few ticks after they
/// are made, as they do across the process boundary; each one applied is reported as
/// `textDidChange`/`selectionDidChange` would report it; and only a limited stretch of text around
/// the cursor shows. Moves count in UTF-16 code units and land on character boundaries, and each
/// delete removes one character, as hosts do.
///
/// Time is virtual: `sleep(_:)` advances the clock by a tick and applies what is due.
@MainActor
final class KeyboardFakeHostField: KeyboardTextDocumentProxying {
    enum ContextLimit: Equatable {
        /// At most this many characters on each side of the cursor.
        case characters(Int)
        /// The current line, as a web view shows it.
        case line
    }

    private(set) var text: String
    /// The cursor, or the start of the selection, in UTF-16 code units.
    private(set) var caret: Int
    private(set) var selectionLength: Int

    var contextLimit: ContextLimit
    /// How many ticks a cursor move or an edit takes to apply.
    var moveLatency: Int
    var editLatency: Int
    /// Whether applied moves and edits are reported through `onHostUpdate`.
    var reportsUpdates: Bool
    /// Whether moves are dropped, as by a host that does not let the keyboard move the cursor.
    var ignoresMoves = false
    /// How many characters one delete removes; more than one stands for an inline object, such as a
    /// mention, that a field deletes whole.
    var charactersRemovedPerDelete = 1
    var onHostUpdate: (() -> Void)?
    /// Called right before a move applies, with how many moves have applied before it.
    var willApplyMove: ((Int) -> Void)?

    private(set) var movesRequested: [Int] = []
    private(set) var deleteCount = 0
    private(set) var insertedTexts: [String] = []
    /// The most edits made in a row without the keyboard pausing, by `sleep(_:)`.
    private(set) var maxEditsBetweenPauses = 0
    private(set) var pauseCount = 0
    var editCount: Int { deleteCount + insertedTexts.count }

    private var editsSincePause = 0
    private var shownBefore: String?
    private var shownAfter: String?
    private var shownSelection: String?
    private var pending: [(due: Int, apply: () -> Void)] = []
    private var tick = 0
    private var appliedMoves = 0
    private var boundaryCache: [Int]?
    private let start = ContinuousClock.now
    private var elapsed: Duration = .zero

    init(
        text: String,
        caretUTF16Offset: Int? = nil,
        selectionUTF16Length: Int = 0,
        contextLimit: ContextLimit = .characters(12),
        moveLatency: Int = 2,
        editLatency: Int = 1,
        reportsUpdates: Bool = true
    ) {
        self.text = text
        caret = caretUTF16Offset ?? text.utf16.count
        selectionLength = selectionUTF16Length
        self.contextLimit = contextLimit
        self.moveLatency = moveLatency
        self.editLatency = editLatency
        self.reportsUpdates = reportsUpdates
        publish(reporting: false)
    }

    /// A field holding `text` with the cursor right before the first `marker`, which is removed.
    convenience init(
        _ textWithCaret: String,
        marker: Character = "|",
        contextLimit: ContextLimit = .characters(12),
        moveLatency: Int = 2,
        editLatency: Int = 1,
        reportsUpdates: Bool = true
    ) {
        let index = textWithCaret.firstIndex(of: marker)!
        let caret = textWithCaret[..<index].utf16.count
        var text = textWithCaret
        text.remove(at: index)
        self.init(
            text: text,
            caretUTF16Offset: caret,
            contextLimit: contextLimit,
            moveLatency: moveLatency,
            editLatency: editLatency,
            reportsUpdates: reportsUpdates
        )
    }

    // MARK: Clock

    var now: ContinuousClock.Instant {
        start + elapsed
    }

    func sleep(_ duration: Duration) {
        elapsed += duration
        tick += 1
        pauseCount += 1
        editsSincePause = 0
        while let first = pending.first, first.due <= tick {
            pending.removeFirst()
            first.apply()
        }
    }

    var hasPendingChanges: Bool {
        pending.isEmpty == false
    }

    // MARK: KeyboardTextDocumentProxying

    var documentContextBeforeInput: String? { shownBefore }
    var documentContextAfterInput: String? { shownAfter }
    var hasText: Bool { text.isEmpty == false }
    var selectedText: String? { shownSelection }

    func insertText(_ string: String) {
        noteEdit()
        insertedTexts.append(string)
        schedule(after: editLatency) { [unowned self] in applyInsert(string) }
    }

    func deleteBackward() {
        noteEdit()
        deleteCount += 1
        schedule(after: editLatency) { [unowned self] in applyDelete() }
    }

    func adjustTextPosition(byCharacterOffset offset: Int) {
        movesRequested.append(offset)
        schedule(after: moveLatency) { [unowned self] in applyMove(offset) }
    }

    // MARK: The user

    /// Changes the field at once, as the user typing in it would, without telling the keyboard.
    func userSets(_ newText: String, caretUTF16Offset: Int? = nil, selectionUTF16Length: Int = 0) {
        text = newText
        caret = min(caretUTF16Offset ?? newText.utf16.count, newText.utf16.count)
        selectionLength = selectionUTF16Length
        boundaryCache = nil
        publish(reporting: false)
    }

    // MARK: Applying

    private func noteEdit() {
        editsSincePause += 1
        maxEditsBetweenPauses = max(maxEditsBetweenPauses, editsSincePause)
    }

    private func schedule(after latency: Int, _ apply: @escaping () -> Void) {
        let due = max(tick + latency, pending.last?.due ?? 0)
        if due <= tick, pending.isEmpty {
            apply()
        } else {
            pending.append((due, apply))
        }
    }

    private func applyMove(_ offset: Int) {
        willApplyMove?(appliedMoves)
        appliedMoves += 1
        guard ignoresMoves == false else { return }
        let oldCaret = caret
        let oldSelectionLength = selectionLength
        let base = offset > 0 ? caret + selectionLength : caret
        let target = min(max(0, base + offset), text.utf16.count)
        caret = snap(target, forward: offset > 0)
        selectionLength = 0
        // A move that changes nothing, as at the field's end, is not reported.
        publish(reporting: caret != oldCaret || selectionLength != oldSelectionLength)
    }

    private func applyDelete() {
        if selectionLength > 0 {
            removeUnits(caret..<(caret + selectionLength))
            selectionLength = 0
        } else {
            for _ in 0..<charactersRemovedPerDelete where caret > 0 {
                let end = String.Index(utf16Offset: caret, in: text)
                let start = text.index(before: end)
                removeUnits(text[..<start].utf16.count..<caret)
            }
        }
        publish(reporting: true)
    }

    private func applyInsert(_ string: String) {
        let start = String.Index(utf16Offset: caret, in: text)
        let end = String.Index(utf16Offset: caret + selectionLength, in: text)
        text.replaceSubrange(start..<end, with: string)
        caret += string.utf16.count
        selectionLength = 0
        boundaryCache = nil
        publish(reporting: true)
    }

    private func removeUnits(_ range: Range<Int>) {
        let start = String.Index(utf16Offset: range.lowerBound, in: text)
        let end = String.Index(utf16Offset: range.upperBound, in: text)
        text.removeSubrange(start..<end)
        if caret > range.lowerBound {
            caret = max(range.lowerBound, caret - range.count)
        }
        boundaryCache = nil
    }

    private func snap(_ offset: Int, forward: Bool) -> Int {
        let boundaries = characterBoundaries()
        var low = 0
        var high = boundaries.count - 1
        while low < high {
            let middle = (low + high) / 2
            if boundaries[middle] < offset {
                low = middle + 1
            } else {
                high = middle
            }
        }
        let next = boundaries[low]
        guard next != offset, forward == false, low > 0 else { return next }
        return boundaries[low - 1]
    }

    private func characterBoundaries() -> [Int] {
        if let boundaryCache {
            return boundaryCache
        }
        var boundaries = [0]
        var offset = 0
        for character in text {
            offset += character.utf16.count
            boundaries.append(offset)
        }
        boundaryCache = boundaries
        return boundaries
    }

    private func publish(reporting: Bool) {
        let caretIndex = String.Index(utf16Offset: caret, in: text)
        let selectionEnd = String.Index(utf16Offset: caret + selectionLength, in: text)
        let before = text[..<caretIndex]
        let after = text[selectionEnd...]
        let shownBeforeText: String
        let shownAfterText: String
        switch contextLimit {
        case .characters(let count):
            shownBeforeText = String(before.suffix(count))
            shownAfterText = String(after.prefix(count))
        case .line:
            if let lineBreak = before.lastIndex(where: \.isNewline) {
                shownBeforeText = String(before[before.index(after: lineBreak)...])
            } else {
                shownBeforeText = String(before)
            }
            shownAfterText = String(after.prefix(while: { $0.isNewline == false }))
        }
        shownBefore = shownBeforeText.isEmpty ? nil : shownBeforeText
        shownAfter = shownAfterText.isEmpty ? nil : shownAfterText
        shownSelection = selectionLength > 0 ? String(text[caretIndex..<selectionEnd]) : nil
        if reporting, reportsUpdates {
            onHostUpdate?()
        }
    }
}

/// Edit Field's pieces wired to a fake host field.
@MainActor
enum KeyboardFieldEditTestRig {
    static func walker(
        for host: KeyboardFakeHostField,
        timing: KeyboardFieldWalkTiming = .host
    ) -> KeyboardFieldWalker {
        let walker = KeyboardFieldWalker(
            proxy: host,
            timing: timing,
            sleep: { [unowned host] in host.sleep($0) },
            now: { [unowned host] in host.now }
        )
        host.onHostUpdate = { [unowned walker] in walker.hostDidUpdate() }
        return walker
    }

    static func read(
        _ host: KeyboardFakeHostField,
        timing: KeyboardFieldWalkTiming = .host,
        maximumUTF16Length: Int = KeyboardFieldTextReader.maximumUTF16Length
    ) async -> KeyboardFieldTextReader.Result {
        let reader = KeyboardFieldTextReader(
            walker: walker(for: host, timing: timing),
            maximumUTF16Length: maximumUTF16Length
        )
        return await reader.read()
    }

    static func replace(
        in host: KeyboardFakeHostField,
        original: KeyboardDraftRecord.FieldEdit,
        with newText: String,
        caretUTF16Offset: Int? = nil,
        timing: KeyboardFieldWalkTiming = .host,
        maximumUTF16Length: Int = KeyboardFieldTextReader.maximumUTF16Length
    ) async -> KeyboardFieldTextReplacer.Outcome {
        let replacer = KeyboardFieldTextReplacer(
            walker: walker(for: host, timing: timing),
            maximumUTF16Length: maximumUTF16Length
        )
        return await replacer.replace(original, with: newText, caretUTF16Offset: caretUTF16Offset)
    }

    /// The field edit a read of `text` with the cursor at `caretUTF16Offset` makes.
    static func fieldEdit(_ text: String, caretUTF16Offset: Int? = nil, isSelection: Bool = false) -> KeyboardDraftRecord.FieldEdit {
        KeyboardDraftRecord.FieldEdit(
            originalText: text,
            isSelection: isSelection,
            originalCaretUTF16Offset: caretUTF16Offset ?? text.utf16.count,
            documentIdentifier: nil
        )
    }
}

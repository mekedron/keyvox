import UIKit
import KeyVoxPredictiveKeyboard
import KeyVoxTextComposition

struct KeyboardTextInsertionResult: Equatable {
    let sourceText: String
    let insertedText: String
    let documentContextBeforeInput: String?
}

/// A dictation's words typed into the field while it records, for Type While Speaking.
struct KeyboardLiveDictationPartial: Equatable {
    /// The text before the cursor when the first words went in, which their spacing and
    /// capitalization follow.
    let documentContextBeforeInput: String?
    /// The words as they stand in the field, ending at the cursor.
    let typedText: String
}

protocol KeyboardTextDocumentProxying: AnyObject {
    var documentContextBeforeInput: String? { get }
    var documentContextAfterInput: String? { get }
    var hasText: Bool { get }
    var selectedText: String? { get }
    func insertText(_ text: String)
    func deleteBackward()
    func adjustTextPosition(byCharacterOffset offset: Int)
    /// Whether the field removes a space next to a selection the delete key deletes.
    var deletesSelectionSmartly: Bool { get }
}

extension KeyboardTextDocumentProxying {
    var deletesSelectionSmartly: Bool { false }
}

final class KeyboardTextDocumentProxyAdapter: KeyboardTextDocumentProxying {
    private let proxyProvider: () -> UITextDocumentProxy?

    init(proxyProvider: @escaping () -> UITextDocumentProxy?) {
        self.proxyProvider = proxyProvider
    }

    var documentContextBeforeInput: String? {
        proxyProvider()?.documentContextBeforeInput
    }

    var documentContextAfterInput: String? {
        proxyProvider()?.documentContextAfterInput
    }

    var hasText: Bool {
        proxyProvider()?.hasText ?? false
    }

    var selectedText: String? {
        proxyProvider()?.selectedText
    }

    /// Text views and fields delete smartly when set to, and by default unless their keyboard is one
    /// that turns it off, as measured with `Tools/AppleKeyboardBaseline`.
    var deletesSelectionSmartly: Bool {
        guard let proxy = proxyProvider(), let type = proxy.smartInsertDeleteType else { return false }
        switch type {
        case .yes:
            return true
        case .no:
            return false
        case .default:
            switch proxy.keyboardType ?? .default {
            case .asciiCapable, .URL, .numberPad, .phonePad, .emailAddress, .decimalPad, .asciiCapableNumberPad:
                return false
            default:
                return true
            }
        @unknown default:
            return false
        }
    }

    func insertText(_ text: String) {
        proxyProvider()?.insertText(text)
    }

    func deleteBackward() {
        proxyProvider()?.deleteBackward()
    }

    func adjustTextPosition(byCharacterOffset offset: Int) {
        proxyProvider()?.adjustTextPosition(byCharacterOffset: offset)
    }
}

/// Every edit the keyboard makes to the field goes through here. Each one calls `willEdit` before
/// it reads or changes the text and `didEdit` once the text is as it leaves it.
final class KeyboardTextInputController {
    private struct PendingSelectionDeletion {
        let documentContextBeforeInput: String
    }

    private let documentProxy: any KeyboardTextDocumentProxying
    private let emitKeypress: () -> Void
    private let shouldPreserveLeadingCapitalization: (String) -> Bool
    private let isPeriodShortcutEnabled: () -> Bool
    private let willEdit: () -> Void
    private let didEdit: () -> Void

    private var emptyContextDeleteAttempts = 0
    private var lastDeleteTimestamp: TimeInterval = 0
    private var pendingSelectionDeletion: PendingSelectionDeletion?

    init(
        documentProxy: any KeyboardTextDocumentProxying,
        emitKeypress: @escaping () -> Void,
        shouldPreserveLeadingCapitalization: @escaping (String) -> Bool = { _ in false },
        isPeriodShortcutEnabled: @escaping () -> Bool = { true },
        willEdit: @escaping () -> Void = {},
        didEdit: @escaping () -> Void = {}
    ) {
        self.documentProxy = documentProxy
        self.emitKeypress = emitKeypress
        self.shouldPreserveLeadingCapitalization = shouldPreserveLeadingCapitalization
        self.isPeriodShortcutEnabled = isPeriodShortcutEnabled
        self.willEdit = willEdit
        self.didEdit = didEdit
    }

    /// Deletes `words` whole words before the cursor, each with the spaces after it, for a held
    /// delete key, and calls `onFinish` once they are gone. Returns false, without calling it,
    /// when there is a selection or no text in view before the cursor.
    func deleteWordsBackward(_ words: Int, onFinish: @escaping () -> Void) -> Bool {
        willEdit()
        guard documentProxy.selectedText?.isEmpty ?? true,
              let context = documentProxy.documentContextBeforeInput,
              context.isEmpty == false else {
            return false
        }
        pendingSelectionDeletion = nil
        emitKeypress()
        deleteWords(words, endingText: context) { [weak self] in
            self?.didEdit()
            onFinish()
        }
        return true
    }

    /// Some hosts, web views among them, show the keyboard only the text since the start of a
    /// line, and nothing once that is deleted, until the next edit. When the words run past
    /// what is shown, one more character is deleted, which always belongs to the next word, so
    /// the host shows the text before it, and the rest of the words go once it does.
    private func deleteWords(_ words: Int, endingText context: String, onFinish: @escaping () -> Void) {
        let span = KeyboardWordDeletion.span(ofWords: words, endingText: context)
        for _ in 0..<span.characterCount {
            documentProxy.deleteBackward()
        }
        let remainingWords = words - span.wordCount
        guard remainingWords > 0,
              documentProxy.documentContextBeforeInput?.isEmpty ?? true,
              documentProxy.hasText else {
            onFinish()
            return
        }
        documentProxy.deleteBackward()
        waitForShownText { [weak self] context in
            guard let self, let context else {
                onFinish()
                return
            }
            self.deleteWords(remainingWords, endingText: context, onFinish: onFinish)
        }
    }

    private func waitForShownText(checks: Int = 10, then continuation: @escaping (String?) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { [weak self] in
            guard let self else { return }
            if let context = self.documentProxy.documentContextBeforeInput, context.isEmpty == false {
                continuation(context)
            } else if checks > 1 {
                self.waitForShownText(checks: checks - 1, then: continuation)
            } else {
                continuation(nil)
            }
        }
    }

    /// - Parameters:
    ///   - typesExactly: Whether a character types exactly as shown, as one picked from a held
    ///     key's popup does, instead of becoming a curly quote.
    ///   - emitsKeypress: Whether a deletion plays the keypress haptic now.
    @discardableResult
    func handleKeyActivation(
        _ kind: KeyboardKeyKind,
        typesExactly: Bool = false,
        emitsKeypress: Bool = true,
        symbolPage: inout KeyboardSymbolPage
    ) -> Bool {
        willEdit()
        defer { didEdit() }
        switch kind {
        case let .character(value):
            pendingSelectionDeletion = nil
            documentProxy.insertText(
                typesExactly ? value : KeyboardTypingLanguage.current.quotes.text(for: value, after: documentProxy.documentContextBeforeInput)
            )
            return true
        case .delete:
            let selectedTextBeforeDeletion = documentProxy.selectedText
            let contextBeforeDeletion = documentProxy.documentContextBeforeInput
            let now = Date().timeIntervalSince1970
            let isNewDeleteSession = now - lastDeleteTimestamp > 0.5
            if isNewDeleteSession {
                emptyContextDeleteAttempts = 0
            }
            lastDeleteTimestamp = now
            
            let proxySeemsEmpty = (documentProxy.documentContextBeforeInput?.isEmpty ?? true) &&
                                  (documentProxy.selectedText?.isEmpty ?? true) &&
                                  !documentProxy.hasText

            if !proxySeemsEmpty {
                emptyContextDeleteAttempts = 0
                pendingSelectionDeletion = makePendingSelectionDeletion(
                    selectedText: selectedTextBeforeDeletion,
                    documentContextBeforeInput: contextBeforeDeletion
                )
                if emitsKeypress {
                    emitKeypress()
                }
                if selectedTextBeforeDeletion?.isEmpty == false, documentProxy.deletesSelectionSmartly {
                    pendingSelectionDeletion = nil
                    deleteSelectionSmartly()
                    return true
                }
                documentProxy.deleteBackward()
                return true
            } else {
                pendingSelectionDeletion = nil
                if emptyContextDeleteAttempts < 3 {
                    if emptyContextDeleteAttempts == 0 && isNewDeleteSession && emitsKeypress {
                        emitKeypress()
                    }
                    emptyContextDeleteAttempts += 1
                    documentProxy.deleteBackward()
                    return true
                } else {
                    return false
                }
            }
        case .space:
            let contextBeforeInput = contextAfterCorrectingPendingSelectionDeletion(
                documentProxy.documentContextBeforeInput
            )
            pendingSelectionDeletion = nil
            emitKeypress()
            if handleDoubleSpacePeriodInsertionIfNeeded(contextBeforeInput: contextBeforeInput) {
                return true
            }
            documentProxy.insertText(" ")
            return true
        case .returnKey:
            pendingSelectionDeletion = nil
            emitKeypress()
            documentProxy.insertText("\n")
            return true
        case .abc:
            pendingSelectionDeletion = nil
            emitKeypress()
            symbolPage = .letters
            return true
        case .alternateSymbols:
            emitKeypress()
            symbolPage = .alternate
            return true
        case .numberSymbols:
            emitKeypress()
            symbolPage = .primary
            return true
        case .restoreFullKeyboard, .shift, .emoji, .emojiSearchDone, .nextKeyboard:
            return false
        }
    }

    /// Deletes the selection, and the space next to it a field that deletes smartly removes with it
    /// (`KeyboardSmartDeletion`). Deleting the selection itself lets the field remove that space
    /// without the text the keyboard reads around the cursor showing it, so every later edit lands
    /// a character off; typing a space over the selection and deleting it, then the space the field
    /// would remove, keeps that text in step with the field.
    private func deleteSelectionSmartly() {
        documentProxy.insertText(" ")
        documentProxy.deleteBackward()
        switch KeyboardSmartDeletion.removedSpace(
            textBefore: documentProxy.documentContextBeforeInput ?? "",
            textAfter: documentProxy.documentContextAfterInput ?? ""
        ) {
        case .before:
            documentProxy.deleteBackward()
        case .after:
            documentProxy.adjustTextPosition(byCharacterOffset: 1)
            documentProxy.deleteBackward()
        case nil:
            break
        }
    }

    /// Applies a typing-session edit at the cursor: deletes around it, then inserts.
    func apply(_ edit: TextEdit) {
        willEdit()
        defer { didEdit() }
        pendingSelectionDeletion = nil
        if edit.deleteAfterCount > 0 {
            let following = (documentProxy.documentContextAfterInput ?? "").prefix(edit.deleteAfterCount)
            documentProxy.adjustTextPosition(byCharacterOffset: following.utf16.count)
        }
        // Only the end of the replaced text that the edit changes is deleted and typed again, so an
        // edit that keeps the start of a field never empties it: Gmail's message body dropped the
        // space after "I'm" when the edit deleted "Im" whole first.
        let replaced = (documentProxy.documentContextBeforeInput ?? "").suffix(edit.deleteCount)
        let keptCount = edit.deleteAfterCount == 0 && replaced.count == edit.deleteCount
            ? zip(replaced, edit.insertText).prefix { $0 == $1 }.count
            : 0
        for _ in 0..<(edit.deleteCount - keptCount + edit.deleteAfterCount) {
            documentProxy.deleteBackward()
        }
        let inserted = edit.insertText.dropFirst(keptCount)
        if inserted.isEmpty == false {
            documentProxy.insertText(String(inserted))
        }
    }

    @discardableResult
    func insertTranscription(_ text: String) -> Bool {
        insertTranscriptionWithResult(text) != nil
    }

    /// Inserts a dictation's transcript at the cursor, spaced and capitalized for the text before
    /// it. With `partial`, the words Type While Speaking typed for the same dictation, the
    /// transcript replaces them, spaced and capitalized for the text before them as if they had
    /// never been typed, deleting and typing only the end that differs. A partial no longer at the
    /// cursor is left as it is, and the transcript goes in at the cursor.
    func insertTranscriptionWithResult(
        _ text: String,
        replacingLivePartial partial: KeyboardLiveDictationPartial? = nil
    ) -> KeyboardTextInsertionResult? {
        willEdit()
        defer { didEdit() }
        let replacedPartial = partial.flatMap { isLiveDictationPartialInPlace($0) ? $0 : nil }
        let cleanedText = text.replacingOccurrences(
            of: #"[\r\n]+$"#,
            with: "",
            options: .regularExpression
        )
        guard !cleanedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            if let replacedPartial {
                pendingSelectionDeletion = nil
                replaceTypedText(replacedPartial.typedText, with: "")
            }
            return nil
        }

        let contextBeforeInput = documentProxy.documentContextBeforeInput
        let compositionContextBeforeInput: String?
        if let replacedPartial {
            compositionContextBeforeInput = Self.context(
                contextBeforeInput ?? "",
                before: replacedPartial
            )
        } else {
            compositionContextBeforeInput = contextAfterCorrectingPendingSelectionDeletion(
                contextBeforeInput
            )
        }
        let contextAfterInput = documentProxy.documentContextAfterInput
        let followingCharacter = contextAfterInput?.first
        let followingNonWhitespaceCharacter = contextAfterInput?.first(where: {
            $0.isWhitespace == false
        })
        pendingSelectionDeletion = nil
        let preparedText = preparedTranscriptionText(
            cleanedText,
            documentContextBeforeInput: compositionContextBeforeInput
        )
        let punctuationResolution = TerminalPunctuationCompositionPolicy.resolve(
            text: preparedText,
            followingCharacter: followingCharacter,
            followingNonWhitespaceCharacter: followingNonWhitespaceCharacter,
            followingText: contextAfterInput
        )
        let insertionText = TrailingSeparatorCompositionPolicy.applyIfNeeded(
            to: punctuationResolution.text,
            followingCharacter: followingCharacter
        )
        if let replacedPartial {
            replaceTypedText(replacedPartial.typedText, with: insertionText)
        } else {
            documentProxy.insertText(insertionText)
        }
        if punctuationResolution.shouldReplaceFollowingPunctuation {
            documentProxy.adjustTextPosition(byCharacterOffset: 1)
            documentProxy.deleteBackward()
        }
        return KeyboardTextInsertionResult(
            sourceText: cleanedText,
            insertedText: insertionText,
            documentContextBeforeInput: compositionContextBeforeInput
        )
    }

    /// The least of a partial the text before the cursor must show for the partial to count as in
    /// place, when the host hands over less than the whole partial.
    static let liveDictationPartialMinimumCheckedLength = 24

    /// Types `text`, the words of a dictation so far, at the cursor in place of `partial`, the
    /// words typed before, deleting and typing only the end that differs. The words are spaced
    /// and capitalized for the text before the first of them, as the transcript will be. Returns
    /// the words now in the field, or nil, changing nothing, when there is a selection or the
    /// text before the cursor no longer ends with `partial`.
    func typeLiveDictationPartial(
        _ text: String,
        replacing partial: KeyboardLiveDictationPartial?
    ) -> KeyboardLiveDictationPartial? {
        willEdit()
        defer { didEdit() }
        let anchor: String?
        let previousText: String
        if let partial {
            guard isLiveDictationPartialInPlace(partial) else { return nil }
            anchor = partial.documentContextBeforeInput
            previousText = partial.typedText
        } else {
            guard documentProxy.selectedText?.isEmpty ?? true else { return nil }
            anchor = contextAfterCorrectingPendingSelectionDeletion(documentProxy.documentContextBeforeInput)
            previousText = ""
        }
        pendingSelectionDeletion = nil
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let typedText = words.isEmpty ? "" : preparedTranscriptionText(words, documentContextBeforeInput: anchor)
        replaceTypedText(previousText, with: typedText)
        return KeyboardLiveDictationPartial(documentContextBeforeInput: anchor, typedText: typedText)
    }

    /// Deletes the words Type While Speaking typed when they are still at the cursor, returning
    /// whether they were.
    @discardableResult
    func removeLiveDictationPartial(_ partial: KeyboardLiveDictationPartial) -> Bool {
        willEdit()
        defer { didEdit() }
        guard isLiveDictationPartialInPlace(partial) else { return false }
        pendingSelectionDeletion = nil
        replaceTypedText(partial.typedText, with: "")
        return true
    }

    /// Whether `partial` still ends at the cursor with nothing selected.
    func isLiveDictationPartialInPlace(_ partial: KeyboardLiveDictationPartial) -> Bool {
        guard documentProxy.selectedText?.isEmpty ?? true else { return false }
        return Self.text(documentProxy.documentContextBeforeInput ?? "", endsWith: partial.typedText)
    }

    /// Whether `context`, the text before the cursor, ends with `typedText`. Hosts hand over only
    /// the end of a long text, so a shorter context only has to match the end of the words, and
    /// at least `liveDictationPartialMinimumCheckedLength` of them.
    static func text(_ context: String, endsWith typedText: String) -> Bool {
        guard !typedText.isEmpty else { return true }
        if context.count >= typedText.count {
            return context.hasSuffix(typedText)
        }
        return context.count >= liveDictationPartialMinimumCheckedLength && typedText.hasSuffix(context)
    }

    /// The text before `partial`, from the text before the cursor when it shows all of it, or as
    /// it was when the partial's first words went in.
    private static func context(_ context: String, before partial: KeyboardLiveDictationPartial) -> String? {
        guard context.count >= partial.typedText.count else {
            return partial.documentContextBeforeInput
        }
        return String(context.dropLast(partial.typedText.count))
    }

    /// Turns `oldText`, which ends at the cursor, into `newText`, deleting and typing only the end
    /// that differs.
    private func replaceTypedText(_ oldText: String, with newText: String) {
        let keptCount = zip(oldText, newText).prefix { $0 == $1 }.count
        for _ in 0..<(oldText.count - keptCount) {
            documentProxy.deleteBackward()
        }
        let inserted = newText.dropFirst(keptCount)
        if !inserted.isEmpty {
            documentProxy.insertText(String(inserted))
        }
    }

    func preparedTranscriptionText(
        _ text: String,
        documentContextBeforeInput: String?
    ) -> String {
        let capitalizationNormalizedText = KeyboardInsertionCapitalizationCoordinator
            .normalizeLeadingCapitalizationIfNeeded(
                text: text,
                documentContextBeforeInput: documentContextBeforeInput,
                shouldPreserveLeadingCapitalization: shouldPreserveLeadingCapitalization
            )
        #if DEBUG
        logNormalizationStage(
            "capitalizationNormalized",
            input: text,
            output: capitalizationNormalizedText
        )
        #endif
        let insertionText = KeyboardInsertionSpacingCoordinator.applySmartLeadingSeparatorIfNeeded(
            to: capitalizationNormalizedText,
            documentContextBeforeInput: documentContextBeforeInput
        )
        #if DEBUG
        logNormalizationStage(
            "spacingNormalized",
            input: capitalizationNormalizedText,
            output: insertionText
        )
        #endif
        return insertionText
    }

    #if DEBUG
    private func logNormalizationStage(_ stage: String, input: String, output: String) {
        print(
            "[KVXKeyboardInsert] \(stage) changed=\(input != output) "
                + "inputLength=\(input.count) outputLength=\(output.count)"
        )
    }
    #endif

    var selectedText: String? {
        documentProxy.selectedText
    }

    var documentContextBeforeInput: String? {
        documentProxy.documentContextBeforeInput
    }

    func currentTextMatchesUntouchedInsertion(
        _ text: String,
        documentContextBeforeInsertion: String?
    ) -> Bool {
        guard text.isEmpty == false else {
            return false
        }

        guard let currentContext = documentProxy.documentContextBeforeInput else {
            return false
        }

        guard currentContext.hasSuffix(text) else {
            return false
        }

        let visiblePrefix = String(currentContext.dropLast(text.count))
        guard visiblePrefix.isEmpty == false else {
            return documentContextBeforeInsertion?.isEmpty ?? true
        }

        guard let documentContextBeforeInsertion else {
            return false
        }

        return documentContextBeforeInsertion.hasSuffix(visiblePrefix)
    }

    func replaceSelectedText(_ selectedText: String, with text: String) -> Bool {
        willEdit()
        defer { didEdit() }
        guard selectedText.isEmpty == false,
              let currentSelectedText = documentProxy.selectedText,
              currentSelectedText == selectedText else {
            return false
        }

        pendingSelectionDeletion = nil
        documentProxy.insertText(text)
        return true
    }

    func replaceUntouchedInsertion(
        _ currentText: String,
        with replacementText: String,
        documentContextBeforeInsertion: String?
    ) -> Bool {
        willEdit()
        defer { didEdit() }
        guard currentTextMatchesUntouchedInsertion(
            currentText,
            documentContextBeforeInsertion: documentContextBeforeInsertion
        ) else {
            return false
        }

        pendingSelectionDeletion = nil
        for _ in currentText {
            documentProxy.deleteBackward()
        }
        documentProxy.insertText(replacementText)
        return true
    }

    func adjustCursorPosition(by offset: Int) {
        guard offset != 0 else { return }
        willEdit()
        defer { didEdit() }

        pendingSelectionDeletion = nil
        let step = offset > 0 ? 1 : -1
        for _ in 0..<abs(offset) {
            documentProxy.adjustTextPosition(byCharacterOffset: step)
        }
    }


    /// A space typed over selected text replaces it, so it is never the second space.
    /// - Parameter contextBeforeInput: The text before the cursor, corrected for a deleted
    ///   selection the field has not reported yet, so a space that went with the selection
    ///   does not count as the first space.
    private func handleDoubleSpacePeriodInsertionIfNeeded(contextBeforeInput: String?) -> Bool {
        guard isPeriodShortcutEnabled(),
              documentProxy.selectedText?.isEmpty ?? true,
              let context = contextBeforeInput else {
            return false
        }

        guard shouldInsertPeriodAfterDoubleSpace(context: context) else {
            return false
        }

        documentProxy.deleteBackward()
        documentProxy.insertText(". ")
        return true
    }

    private func shouldInsertPeriodAfterDoubleSpace(context: String) -> Bool {
        guard context.last == " " else {
            return false
        }

        let contentBeforeTrailingSpace = context.dropLast()
        guard let previousCharacter = contentBeforeTrailingSpace.last else {
            return false
        }

        let whitespaceAndNewlines = CharacterSet.whitespacesAndNewlines
        let punctuation = CharacterSet.punctuationCharacters

        guard let scalar = previousCharacter.unicodeScalars.first else {
            return false
        }

        if whitespaceAndNewlines.contains(scalar) || punctuation.contains(scalar) {
            return false
        }

        return true
    }

    private func makePendingSelectionDeletion(
        selectedText: String?,
        documentContextBeforeInput: String?
    ) -> PendingSelectionDeletion? {
        guard let selectedText,
              selectedText.isEmpty == false,
              let documentContextBeforeInput,
              let trailingCharacter = documentContextBeforeInput.last,
              isHorizontalWhitespace(trailingCharacter) else {
            return nil
        }

        return PendingSelectionDeletion(
            documentContextBeforeInput: documentContextBeforeInput
        )
    }

    private func contextAfterCorrectingPendingSelectionDeletion(
        _ currentContext: String?
    ) -> String? {
        guard let pendingSelectionDeletion,
              currentContext == pendingSelectionDeletion.documentContextBeforeInput else {
            return currentContext
        }

        return String(pendingSelectionDeletion.documentContextBeforeInput.dropLast())
    }

    private func isHorizontalWhitespace(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy(CharacterSet.whitespaces.contains)
    }
}

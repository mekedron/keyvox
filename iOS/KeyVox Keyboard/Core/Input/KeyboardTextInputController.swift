import UIKit
import KeyVoxPredictiveKeyboard
import KeyVoxTextComposition

struct KeyboardTextInsertionResult: Equatable {
    let sourceText: String
    let insertedText: String
    let documentContextBeforeInput: String?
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
/// it reads or changes the text and `didEdit` once the text is as it leaves it. It remembers what
/// delete took (`deletedText`), from the text it already reads before deleting, until any other
/// edit, so a swipe right from Shift can put it back.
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
    /// The host's identifier for the field's document as the keyboard last read it, which tells one
    /// field from another whose text reads the same.
    private let documentIdentifier: () -> UUID?

    private var emptyContextDeleteAttempts = 0
    private var lastDeleteTimestamp: TimeInterval = 0
    private var pendingSelectionDeletion: PendingSelectionDeletion?
    /// The text the keyboard deleted last, for a swipe right from Shift to put back: what delete's
    /// presses, its hold, and the delete swipe took from text the keyboard could read before the
    /// cursor. Typing, any other edit, a selection deleted, or the cursor moved forgets it.
    private(set) var deletedText: KeyboardDeletedText?

    init(
        documentProxy: any KeyboardTextDocumentProxying,
        emitKeypress: @escaping () -> Void,
        shouldPreserveLeadingCapitalization: @escaping (String) -> Bool = { _ in false },
        isPeriodShortcutEnabled: @escaping () -> Bool = { true },
        willEdit: @escaping () -> Void = {},
        didEdit: @escaping () -> Void = {},
        documentIdentifier: @escaping () -> UUID? = { nil }
    ) {
        self.documentProxy = documentProxy
        self.emitKeypress = emitKeypress
        self.shouldPreserveLeadingCapitalization = shouldPreserveLeadingCapitalization
        self.isPeriodShortcutEnabled = isPeriodShortcutEnabled
        self.willEdit = willEdit
        self.didEdit = didEdit
        self.documentIdentifier = documentIdentifier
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

    /// The text before the cursor, for a delete swipe (`KeyboardDeleteSwipeSession`).
    var textBeforeCursor: String? {
        documentProxy.documentContextBeforeInput
    }

    /// Deletes `count` characters before the cursor, the end of a word a delete swipe read there.
    /// The swipe remembers what it took itself (`rememberDeletion`), read back from the text.
    func deleteCharactersBackward(_ count: Int) {
        willEdit()
        defer { didEdit() }
        pendingSelectionDeletion = nil
        for _ in 0..<max(count, 0) {
            documentProxy.deleteBackward()
        }
    }

    /// Types `text` at the cursor exactly as given, with no smart quotes or spacing, as a delete
    /// swipe puts back what it deleted and a swipe from Shift puts back what the keyboard deleted
    /// before. What is put back is no longer remembered as deleted; text that is not how the
    /// remembered text starts forgets it all.
    func insertExactly(_ text: String) {
        willEdit()
        defer { didEdit() }
        pendingSelectionDeletion = nil
        deletedText = deletedText?.puttingBack(text)
        documentProxy.insertText(text)
    }

    func rememberDeletion(_ deleted: String, from before: String, leaving after: String) {
        remember(deleted, from: before, leaving: Substring(after))
    }

    /// Adds `deleted`, the end of `before`, the text before the cursor, deleted to leave `after`, to
    /// what is remembered, or starts remembering anew when it does not follow on from it.
    private func remember(_ deleted: String, from before: some StringProtocol, leaving after: Substring) {
        deletedText = KeyboardDeletedText.recording(
            deleted,
            from: before,
            leaving: after,
            in: documentIdentifier(),
            onto: deletedText
        )
    }

    /// The text the keyboard deleted last, for a swipe from Shift to put back, while the same field
    /// has the keyboard, nothing is selected, and the text before the cursor still reads as that
    /// deletion left it. Otherwise another field took the keyboard, or the host changed the text or
    /// the cursor moved since, so it is forgotten and nothing is put back. Reads the field only
    /// while something is remembered.
    func restorableDeletedText() -> KeyboardDeletedText? {
        guard let deletedText else { return nil }
        guard deletedText.document == documentIdentifier(),
              documentProxy.selectedText?.isEmpty ?? true,
              deletedText.matches(textBeforeCursor: documentProxy.documentContextBeforeInput ?? "") else {
            self.deletedText = nil
            return nil
        }
        return deletedText
    }

    /// Forgets the text deleted last, as when another field takes the keyboard or it goes away.
    func forgetDeletedText() {
        deletedText = nil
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
        remember(
            String(context.suffix(span.characterCount)),
            from: context,
            leaving: context.dropLast(span.characterCount)
        )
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
            deletedText = nil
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

            // Read just above; nothing changed the field since.
            let proxySeemsEmpty = (contextBeforeDeletion?.isEmpty ?? true) &&
                                  (selectedTextBeforeDeletion?.isEmpty ?? true) &&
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
                if selectedTextBeforeDeletion?.isEmpty == false {
                    // A selection deleted is not put back by the swipe from Shift.
                    deletedText = nil
                    if documentProxy.deletesSelectionSmartly {
                        pendingSelectionDeletion = nil
                        deleteSelectionSmartly()
                        return true
                    }
                } else if let contextBeforeDeletion, let deletedCharacter = contextBeforeDeletion.last {
                    // The press deletes the last character shown before the cursor. With nothing
                    // shown, it deletes nothing the keyboard can see and what is remembered stays:
                    // anything it did delete leaves the text reading differently, which forgets
                    // what is remembered once that is read.
                    remember(
                        String(deletedCharacter),
                        from: contextBeforeDeletion,
                        leaving: contextBeforeDeletion.dropLast()
                    )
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
            deletedText = nil
            emitKeypress()
            if handleDoubleSpacePeriodInsertionIfNeeded(contextBeforeInput: contextBeforeInput) {
                return true
            }
            documentProxy.insertText(" ")
            return true
        case .returnKey:
            pendingSelectionDeletion = nil
            deletedText = nil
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
        case .restoreFullKeyboard, .shift, .emoji, .emojiSearchDone, .nextKeyboard, .typingLanguage:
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
    /// - Parameter remembersDeletion: Whether an edit that only deletes text before the cursor, as
    ///   delete pressed right after a swipe deletes the swiped word, is remembered for a swipe from
    ///   Shift to put back. Every other edit forgets what is remembered.
    func apply(_ edit: TextEdit, remembersDeletion: Bool = false) {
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
        let context = documentProxy.documentContextBeforeInput ?? ""
        let replaced = context.suffix(edit.deleteCount)
        let keptCount = edit.deleteAfterCount == 0 && replaced.count == edit.deleteCount
            ? zip(replaced, edit.insertText).prefix { $0 == $1 }.count
            : 0
        if remembersDeletion, edit.insertText.isEmpty, edit.deleteAfterCount == 0,
           replaced.count == edit.deleteCount {
            remember(String(replaced), from: context, leaving: context.dropLast(edit.deleteCount))
        } else {
            deletedText = nil
        }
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

    func insertTranscriptionWithResult(_ text: String) -> KeyboardTextInsertionResult? {
        willEdit()
        defer { didEdit() }
        let cleanedText = text.replacingOccurrences(
            of: #"[\r\n]+$"#,
            with: "",
            options: .regularExpression
        )
        guard !cleanedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        let contextBeforeInput = documentProxy.documentContextBeforeInput
        let compositionContextBeforeInput = contextAfterCorrectingPendingSelectionDeletion(
            contextBeforeInput
        )
        let contextAfterInput = documentProxy.documentContextAfterInput
        let followingCharacter = contextAfterInput?.first
        let followingNonWhitespaceCharacter = contextAfterInput?.first(where: {
            $0.isWhitespace == false
        })
        pendingSelectionDeletion = nil
        deletedText = nil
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
        documentProxy.insertText(insertionText)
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
        deletedText = nil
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
        deletedText = nil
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
        deletedText = nil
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

/// A delete swipe deletes words from the field and puts them back through the controller, so its
/// edits call the same `willEdit` and `didEdit` hooks as every other.
extension KeyboardTextInputController: KeyboardDeleteSwipeText {}

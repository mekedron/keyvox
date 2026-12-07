import KeyVoxPredictiveKeyboard
import UIKit

/// The keyboard's draft: dictated text goes into the keyboard's own draft, which the user fixes
/// there with the full keyboard, and only then puts into the field, once, with Insert. The field
/// is never touched before then, so moving its cursor breaks nothing.
///
/// The keyboard grows taller by the draft's text, and its toolbar's row becomes the draft's action
/// row: the microphone dictates more at the caret, ⤢ grows the draft to nearly the whole screen,
/// ✕ discards it, and Insert puts it in at the field's cursor, or in place of its selection,
/// composed for the text around it (E1); ▾, or a long press on Insert, offers Insert at End. The
/// keys type into the draft, return starting a new line; the space bar slides between languages
/// and the emoji page types into it too. The draft is plain typing: no suggestions or
/// autocorrection, only the letter case following the draft's sentences.
///
/// The draft is kept in the App Group, so it outlives the keyboard and can go into another app's
/// field; the keyboard comes back with it closed and a chip in the suggestion bar that reopens it.
extension KeyboardViewController {
    /// Opens the draft as the draft store holds it, expanded or not: for the toolbar's Edit Field
    /// (`KeyboardDraftPresenting`), which has just written a field's text there.
    func presentDraftEditor(expanded: Bool) {
        draftEditor.reloadAndOpen(expanded: expanded)
        prepareKeysForDraft()
        updateUI()
    }

    /// Builds the draft over the keys, once per controller; it stays mounted and hidden while the
    /// keys show alone.
    func ensureDraftView() {
        guard draftView == nil, let rootContainerView else { return }
        let draftView = KeyboardDraftView()
        draftView.translatesAutoresizingMaskIntoConstraints = false
        draftView.isHidden = true
        view.addSubview(draftView)
        // The action row ends where the toolbar's row ends, over it.
        let bottom = draftView.bottomAnchor.constraint(
            equalTo: rootContainerView.topAnchor,
            constant: KeyboardStyle.topPadding + KeyboardStyle.buttonSize
        )
        NSLayoutConstraint.activate([
            draftView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            draftView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            draftView.topAnchor.constraint(equalTo: view.topAnchor),
            bottom,
        ])
        draftViewBottomConstraint = bottom
        self.draftView = draftView
        KeyboardPresentationViewRegistry.register(draftView, mountedBy: self)
    }

    func bindDraftView() {
        guard let draftView else { return }
        draftView.onMicrophone = { [weak self] in
            self?.handleMicTap()
        }
        draftView.onCancelDictation = { [weak self] in
            self?.handleCancelTap()
        }
        draftView.onExpand = { [weak self] in
            self?.interactionHaptics.emitLightIfEnabled()
            self?.draftEditor.toggleExpanded()
        }
        draftView.onDiscard = { [weak self] in
            self?.discardDraft()
        }
        draftView.onConfirmDiscard = { [weak self] in
            self?.interactionHaptics.emitWarningIfEnabled()
            self?.draftEditor.discard()
            self?.restoreKeysForField()
        }
        draftView.onDismissQuestion = { [weak self] in
            self?.draftEditor.dismissQuestion()
        }
        draftView.onInsert = { [weak self] in
            self?.insertDraft(atEnd: false)
        }
        draftView.onInsertPlaces = { [weak self] in
            self?.interactionHaptics.emitLightIfEnabled()
            self?.draftEditor.askInsertPlace()
        }
        draftView.onInsertAtCursor = { [weak self] in
            self?.insertDraft(atEnd: false)
        }
        draftView.onInsertAtEnd = { [weak self] in
            self?.insertDraft(atEnd: true)
        }
        draftView.textView.onTap = { [weak self] offset in
            self?.draftEditor.placeCaret(at: offset)
            self?.synchronizeDraftLetterCase()
        }
        draftView.textView.onDoubleTap = { [weak self] offset in
            self?.draftEditor.selectWord(at: offset)
            self?.synchronizeDraftLetterCase()
        }
    }

    func unbindDraftView() {
        draftDeleteRepeatController.cancel()
        guard let draftView else { return }
        draftView.onMicrophone = nil
        draftView.onCancelDictation = nil
        draftView.onExpand = nil
        draftView.onDiscard = nil
        draftView.onConfirmDiscard = nil
        draftView.onDismissQuestion = nil
        draftView.onInsert = nil
        draftView.onInsertPlaces = nil
        draftView.onInsertAtCursor = nil
        draftView.onInsertAtEnd = nil
        draftView.textView.onTap = nil
        draftView.textView.onDoubleTap = nil
    }

    /// Shows the draft as the editor holds it, with the dictation going into it.
    func applyDraftContent() {
        guard showsDraft, let draftView else { return }
        let actionRowHeight = layoutKeysMode.toolbarButtonHeight(isLandscape: isLandscape, display: display, zoom: displayZoom)
        draftView.actionRowHeight = actionRowHeight
        draftViewBottomConstraint?.constant = KeyboardStyle.topPadding * displayZoom.sizeScale + actionRowHeight
        let draft = draftEditor.draft
        let dictation = fullScreenDictation.dictatesIntoDraft
            ? KeyboardDictationOnlyStatus.resolve(state: keyboardState)
            : nil
        draftView.apply(KeyboardDraftView.Content(
            text: draft.text,
            selection: draft.selection,
            liveWords: draftEditor.liveWords,
            isExpanded: draftEditor.isExpanded,
            editsField: draftEditor.editsField,
            dictation: dictation,
            question: draftEditor.question,
            canInsert: !awaitsFieldState && (draftEditor.editsField || !draft.isBlank),
            notice: draftEditor.notice?.title,
            sizeScale: displayZoom.sizeScale
        ))
        if dictation != nil {
            refreshLiveDictationWords(force: true)
        }
    }

    /// Whether the suggestion bar shows the chip that reopens the draft, a notice about it, or
    /// the words while the microphone is held.
    var showsDraftChip: Bool {
        !showsDraft && (draftEditor.chipTitle != nil || draftEditor.notice != nil || fullScreenDictation.isHolding)
    }

    func applyDraftChip() {
        let suggestionBar = rootContainerView?.suggestionBarView
        if showsDraft {
            suggestionBar?.showDraftChip(nil)
        } else if fullScreenDictation.isHolding {
            let words = heldWords ?? ""
            suggestionBar?.showDraftChip(
                words.isEmpty ? String(localized: "Listening…", comment: "Suggestion bar while the microphone is held to dictate, before any words are recognized.") : words,
                isNotice: true
            )
        } else if let notice = draftEditor.notice {
            suggestionBar?.showDraftChip(notice.title, isNotice: true)
        } else {
            suggestionBar?.showDraftChip(showsDraft ? nil : draftEditor.chipTitle)
        }
    }

    func openDraftFromChip() {
        guard draftEditor.hasDraft else { return }
        interactionHaptics.emitLightIfEnabled()
        draftEditor.open()
        prepareKeysForDraft()
        updateUI()
    }

    // MARK: - Dictation into the draft

    /// A dictation's transcript goes into the draft at its caret, composed for the draft's text
    /// around it as an insertion into a field is (E1), and the draft shows.
    func insertIntoDraft(_ transcript: String) {
        let wasOpen = draftEditor.isOpen
        draftEditor.insertDictation(transcript) { [textInputController] text, before, after in
            textInputController.composedDictationText(text, before: before, after: after)
        }
        if !wasOpen, draftEditor.isOpen {
            prepareKeysForDraft()
        }
        emitDelayedTranscriptionLandingHapticIfNeeded()
        synchronizeDraftLetterCase()
        updateUI()
    }

    // MARK: - Keys

    /// Takes a key while the draft shows: characters, space, return, and delete type into the
    /// draft, and while dictating into it a key ends the dictation and acts once the text is in.
    /// Returns nil for the keys that work as on the letter keys: shift and the page keys.
    func handleDraftActivation(_ activation: KeyboardKeyActivation) -> Bool? {
        let kind = activation.kind
        switch kind {
        case .character, .space, .returnKey, .delete:
            break
        default:
            return nil
        }
        if !activation.isRepeat, fullScreenDictation.keyTapped(kind) {
            if kind != .delete {
                keypressHaptics.emitKeypressIfEnabled()
            }
            updateUI()
            return true
        }
        switch kind {
        case let .character(value):
            updateSymbolPage(for: kind)
            if KeyboardTypingLanguage.current.accentKey?.isMark(value) == true, applyAccentMark(value) == true {
                return true
            }
            draftEditor.type(value)
            if value.first?.isLetter == true {
                letterCaseController.consumeTypedLetter()
                applyLetterCase()
            }
        case .space:
            updateSymbolPage(for: kind)
            keypressHaptics.emitKeypressIfEnabled()
            draftEditor.type(" ")
        case .returnKey:
            keypressHaptics.emitKeypressIfEnabled()
            draftEditor.type("\n")
        case .delete:
            // The delete key's press plays its haptic when the finger lifts; repeats play theirs now.
            if activation.isRepeat {
                keypressHaptics.emitKeypressIfEnabled()
            }
            guard draftEditor.deleteBackward() else { return false }
        default:
            return nil
        }
        synchronizeDraftLetterCase()
        return true
    }

    /// Types a key released after a dictation into the draft.
    func typeIntoDraft(_ kind: KeyboardKeyKind) {
        switch kind {
        case let .character(value):
            draftEditor.type(value)
        case .space:
            draftEditor.type(" ")
        case .returnKey:
            draftEditor.type("\n")
        case .delete:
            draftEditor.deleteBackward()
        default:
            break
        }
        synchronizeDraftLetterCase()
    }

    /// Matches the letter case to the draft's text before the caret, by the user's
    /// auto-capitalization setting rather than the field's.
    func synchronizeDraftLetterCase() {
        guard showsDraft || draftEditor.isOpen else { return }
        letterCaseController.synchronize(
            textBeforeCursor: draftEditor.draft.textBeforeSelection,
            autocapitalization: appSettingsStore.isAutoCapitalizationEnabled ? .sentences : .none,
            language: KeyboardTypingLanguage.current
        )
        applyLetterCase()
    }

    // MARK: - Insert and discard

    /// Insert: the draft goes in at the field's cursor, or in place of its selection, composed for
    /// the text around it (E1), or at the end of the field's text; a draft read from the field
    /// replaces the text it was read from, or goes in at the cursor with a notice when the field
    /// no longer holds that text. Then the draft is removed and the keys show.
    func insertDraft(atEnd: Bool) {
        guard !awaitsFieldState, !fullScreenDictation.isRunning, draftEditor.isOpen else { return }
        fullScreenDictation.noteFieldEdited()
        draftInserter.insert(at: atEnd ? .end : .cursor) { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .nothing:
                return
            case .replaceFailed:
                self.interactionHaptics.emitWarningIfEnabled()
                self.updateUI()
            case .inserted, .replaced, .insertedAtCursorInstead:
                self.interactionHaptics.emitSuccessIfEnabled()
                self.restoreKeysForField()
            }
        }
    }

    private func discardDraft() {
        if draftEditor.discardTapped() {
            interactionHaptics.emitLightIfEnabled()
            restoreKeysForField()
        } else {
            interactionHaptics.emitWarningIfEnabled()
        }
    }

    // MARK: - Pages

    /// The draft takes prose: a field's number pad gives way to the letters.
    private func prepareKeysForDraft() {
        leaveEmojiSearch()
        if symbolPage == .numberPad {
            holdsOpeningNumberPage = false
            symbolPage = .letters
        }
        synchronizeDraftLetterCase()
    }

    /// The keys show for the field again: its number pad, its letter case and suggestions.
    private func restoreKeysForField() {
        if !awaitsFieldState {
            if fieldOpensNumberPad {
                applyOpeningLayout(prefersNumberPage: typingTraits.prefersNumberPage, opensNumberPad: true)
            }
            handleTypingContextChange()
        }
        updateUI()
    }
}

/// Replace for the draft, through Edit Field's replacer on the keyboard view controller, which it
/// does not keep.
final class KeyboardDraftFieldReplacer: KeyboardFieldTextReplacing {
    weak var controller: KeyboardViewController?

    func replace(
        _ fieldEdit: KeyboardDraftRecord.FieldEdit,
        with text: String,
        caretUTF16Offset: Int?,
        completion: @escaping (KeyboardFieldTextReplacer.Outcome) -> Void
    ) {
        Task { @MainActor [weak controller] in
            guard let controller else {
                completion(.unsafe(.cancelled))
                return
            }
            completion(await controller.replaceFieldText(for: fieldEdit, with: text, caretUTF16Offset: caretUTF16Offset))
        }
    }
}

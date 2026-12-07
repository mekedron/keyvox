import UIKit

/// Full-Screen Dictation, which the user turns on in the KeyVox app's Keyboard settings. While it
/// is on, the toolbar microphone covers the whole keyboard, at its height, with an opaque panel
/// that records at once and shows the big stop button, which sends the text to the keyboard's
/// draft, between cancel and ✓, which inserts the text into the field at once, over waves that
/// follow the voice; the latest lines of the words recorded so far; and a row of keys: the globe
/// where the keyboard shows one, space, delete, and return. The panel goes once the dictation
/// ends, showing the keys as they were, or the draft with the text.
///
/// `KeyboardFullScreenDictation` decides what shows and where the text goes; this extension shows
/// the panel and hands it the keyboard's events. The draft is in `KeyboardViewController+Draft`.
extension KeyboardViewController {
    /// How often the words recorded so far are read while dictating.
    static let dictationOnlyLivePreviewReadInterval: CFTimeInterval = 0.25

    /// Builds the panel over the keys, once per controller; it stays mounted and hidden while the
    /// keys show.
    func ensureDictationOnlyView() {
        guard dictationOnlyView == nil else { return }
        let dictationOnlyView = KeyboardDictationOnlyView()
        dictationOnlyView.translatesAutoresizingMaskIntoConstraints = false
        dictationOnlyView.isHidden = true
        view.addSubview(dictationOnlyView)
        NSLayoutConstraint.activate([
            dictationOnlyView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            dictationOnlyView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            dictationOnlyView.topAnchor.constraint(equalTo: view.topAnchor),
            dictationOnlyView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        self.dictationOnlyView = dictationOnlyView
        KeyboardPresentationViewRegistry.register(dictationOnlyView, mountedBy: self)
    }

    func bindDictationOnlyView() {
        guard let dictationOnlyView else { return }
        dictationOnlyView.onMicrophone = { [weak self] in
            self?.handlePanelStopTap()
        }
        dictationOnlyView.onInsert = { [weak self] in
            self?.handlePanelInsertTap()
        }
        dictationOnlyView.onCancel = { [weak self] in
            self?.handleCancelTap()
        }
        dictationOnlyView.onSpace = { [weak self] in
            self?.typeDictationOnlyKey(.space)
        }
        dictationOnlyView.onReturn = { [weak self] in
            self?.typeDictationOnlyKey(.returnKey)
        }
        dictationOnlyView.onDeleteBegan = { [weak self] in
            self?.beginDictationOnlyDelete()
        }
        dictationOnlyView.onDeleteEnded = { [weak self] in
            self?.endDictationOnlyDelete()
        }
        dictationOnlyView.nextKeyboardKey.addTarget(
            self,
            action: #selector(handleInputModeList(from:with:)),
            for: .allTouchEvents
        )
    }

    func unbindDictationOnlyView() {
        dictationOnlyDeleteRepeatController.cancel()
        guard let dictationOnlyView else { return }
        dictationOnlyView.onMicrophone = nil
        dictationOnlyView.onInsert = nil
        dictationOnlyView.onCancel = nil
        dictationOnlyView.onSpace = nil
        dictationOnlyView.onReturn = nil
        dictationOnlyView.onDeleteBegan = nil
        dictationOnlyView.onDeleteEnded = nil
        dictationOnlyView.nextKeyboardKey.removeTarget(
            self,
            action: #selector(handleInputModeList(from:with:)),
            for: .allTouchEvents
        )
    }

    /// Hands Full-Screen Dictation the keyboard's setting.
    func configureFullScreenDictation() {
        fullScreenDictation.configure(KeyboardFullScreenDictation.Settings(
            isEnabled: appSettingsStore.isFullScreenDictationEnabled
        ))
    }

    /// Wires Full-Screen Dictation and the draft to the keyboard, once per controller.
    func bindFullScreenDictation() {
        fullScreenDictation.readField = { [weak self] in
            guard let self, !self.awaitsFieldState else { return nil }
            let proxy = self.textDocumentProxy
            return KeyboardFieldSnapshot(
                before: proxy.documentContextBeforeInput ?? "",
                after: proxy.documentContextAfterInput ?? "",
                selected: proxy.selectedText ?? "",
                documentIdentifier: proxy.documentIdentifier
            )
        }
        fullScreenDictation.onChange = { [weak self] in
            self?.updateUI()
        }
        fullScreenDictation.onKeysReleased = { [weak self] keys, destination in
            self?.typeReleasedKeys(keys, into: destination)
        }
        draftEditor.onChange = { [weak self] in
            self?.updateUI()
        }
    }

    /// Attaches the indicator's frames to whichever surface shows, since frames come only while
    /// their view is on screen.
    func attachIndicatorDriver() {
        guard isPresentationBound else { return }
        let frameView: UIView?
        if showsDictationPanel {
            frameView = dictationOnlyView
        } else if showsDraft {
            frameView = draftView
        } else {
            frameView = rootContainerView?.logoBarView
        }
        guard let frameView else { return }
        indicatorDriver.attach(to: frameView)
    }

    /// Hands the indicator's frame to the panel, with the words recorded so far.
    func applyDictationOnlyTimelineState(_ timelineState: AudioIndicatorTimelineState) {
        dictationOnlyView?.applyTimelineState(timelineState)
        refreshLiveDictationWords()
    }

    func applyDictationOnlyContent() {
        guard showsDictationPanel, let dictationOnlyView else { return }
        dictationOnlyView.apply(KeyboardDictationOnlyView.Content(
            status: KeyboardDictationOnlyStatus.resolve(state: keyboardState),
            showsCancel: keyboardState.showsCancelButton,
            showsInsert: keyboardState == .recording,
            // Only where the system shows no globe of its own under the keyboard.
            showsNextKeyboardKey: showsNextKeyboardKey,
            returnKey: typingTraits.fieldKeys.returnKey,
            isReturnKeyEnabled: isReturnKeyEnabled,
            sizeScale: displayZoom.sizeScale
        ))
        refreshLiveDictationWords(force: true)
    }

    /// Reads the words recorded so far, from the keyboard's own dictation or from the containing
    /// app's, at most every `dictationOnlyLivePreviewReadInterval` unless forced, and shows them
    /// on the panel, or in the draft while dictating into it.
    func refreshLiveDictationWords(force: Bool = false) {
        let isDictatingIntoDraft = showsDraft && fullScreenDictation.dictatesIntoDraft
        let isHolding = fullScreenDictation.isHolding
        guard keyboardState == .recording || keyboardState == .transcribing,
              showsDictationPanel || isDictatingIntoDraft || isHolding else {
            dictationOnlyView?.applyLivePreview(nil)
            if heldWords != nil {
                heldWords = nil
                applyDraftChip()
            }
            return
        }
        guard let text = readLiveDictationWords(force: force) else { return }
        if showsDictationPanel {
            dictationOnlyView?.applyLivePreview(text)
        } else if isHolding {
            // Push to talk: the words show in the suggestion bar over the keys.
            heldWords = text
            applyDraftChip()
        } else {
            fullScreenDictation.liveWordsRead(text)
        }
    }

    /// The words recorded so far, from the keyboard's own dictation or from the containing app's,
    /// read at most every `dictationOnlyLivePreviewReadInterval` unless forced; nil when not read
    /// this time.
    private func readLiveDictationWords(force: Bool) -> String? {
        let now = CACurrentMediaTime()
        guard force || now - dictationOnlyLivePreviewReadAt >= Self.dictationOnlyLivePreviewReadInterval else {
            return nil
        }
        dictationOnlyLivePreviewReadAt = now
        let text = dictationController.isDictatingInKeyboard
            ? standaloneDictation.currentLivePreview
            : KeyVoxIPCBridge.liveDictationPreview()
        return text ?? ""
    }

    /// The host reported a change of the field's text or selection, or the keyboard caught up with
    /// the field after Edit Field's walk: a dictation from the panel checks whether the cursor or
    /// the field changed under it.
    func noteFieldChangeForDictation() {
        guard !awaitsFieldState else { return }
        if fullScreenDictation.fieldChanged() {
            updateUI()
        }
    }

    /// The field can be read again after the keyboard appeared: a transcript that arrived before
    /// then goes in.
    func insertDeferredTranscript() {
        guard let pendingTranscript = deferredTranscript else { return }
        deferredTranscript = nil
        insertTranscript(pendingTranscript)
    }

    // MARK: - The panel's buttons and keys

    /// The panel's big stop button: the text goes into the draft.
    private func handlePanelStopTap() {
        if fullScreenDictation.stopTapped() != .ignored {
            interactionHaptics.emitMediumIfEnabled()
        }
        updateUI()
    }

    /// The panel's → Draft: the text goes into the draft, to fix before inserting it.
    private func handlePanelInsertTap() {
        if fullScreenDictation.draftTapped() != .ignored {
            interactionHaptics.emitMediumIfEnabled()
        }
        updateUI()
    }

    /// Space or return on the panel. While dictating, typing ends the dictation as with the
    /// system's dictation, and the key acts once the text is in.
    private func typeDictationOnlyKey(_ kind: KeyboardKeyKind) {
        dismissRescuedDictation()
        if fullScreenDictation.keyTapped(kind) {
            keypressHaptics.emitKeypressIfEnabled()
            updateUI()
            return
        }
        var page = symbolPage
        guard textInputController.handleKeyActivation(kind, symbolPage: &page) else { return }
        handleTypingContextChange()
    }

    /// Types the keys tapped while dictating, in order, where the dictation's text went, once it
    /// is in or the dictation ended without any.
    private func typeReleasedKeys(_ keys: [KeyboardKeyKind], into destination: KeyboardFullScreenDictation.Destination) {
        if destination == .draft {
            for key in keys {
                typeIntoDraft(key)
            }
            return
        }
        // Text that went into the field and waits for the field to be read comes first.
        guard !awaitsFieldState else { return }
        var page = symbolPage
        fullScreenDictation.noteFieldEdited()
        for key in keys {
            _ = textInputController.handleKeyActivation(key, emitsKeypress: false, symbolPage: &page)
        }
        handleTypingContextChange()
    }

    /// Deletes as the keys' held delete does; the press plays its haptic when the finger lifts,
    /// repeats as they delete. While dictating, a press is one delete, which ends the dictation
    /// and deletes once the text is in.
    private func beginDictationOnlyDelete() {
        dismissRescuedDictation()
        if fullScreenDictation.keyTapped(.delete) {
            updateUI()
            return
        }
        var isRepeat = false
        dictationOnlyDeleteRepeatController.begin { [weak self] granularity in
            guard let self else { return false }
            defer { isRepeat = true }
            if case let .words(count) = granularity {
                return self.handleDeleteWords(count)
            }
            var page = self.symbolPage
            let didDelete = self.textInputController.handleKeyActivation(
                .delete,
                emitsKeypress: isRepeat,
                symbolPage: &page
            )
            if didDelete {
                self.handleTypingContextChange()
            }
            return didDelete
        }
    }

    private func endDictationOnlyDelete() {
        dictationOnlyDeleteRepeatController.cancel()
        keypressHaptics.emitKeypressIfEnabled()
    }
}

/// A transcript that arrived before the field could be read, kept until it can.
struct KeyboardDeferredTranscript: Equatable {
    let text: String
    let artifactID: UUID?
    let styleIdentifier: String?
}

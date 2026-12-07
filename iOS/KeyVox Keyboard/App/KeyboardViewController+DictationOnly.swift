import UIKit

/// Dictation First, which the user picks in the KeyVox app's Keyboard settings: the keyboard opens
/// on a dictation screen with, in the keys' place, a big microphone over waves that follow the
/// voice, the words recorded so far under it, and a row with the keyboard key, the globe, space,
/// delete, and return. Its microphone starts and stops dictation through the same
/// `KeyboardDictationController` paths as the toolbar's, and the dictation goes into the text the
/// same way. `KeyboardDictationFirstMode` decides when the full keyboard shows instead.
///
/// Type While Speaking types the words recorded so far into the field as they come, and the
/// transcript replaces them once it is ready.
extension KeyboardViewController {
    /// How long the status says Done after a dictation went in.
    static let dictationOnlyConfirmationDuration: TimeInterval = 1.6
    /// How often the words recorded so far are read while dictating.
    static let dictationOnlyLivePreviewReadInterval: CFTimeInterval = 0.25

    /// Builds the dictation-only view beside the keys, once per controller; it stays mounted and
    /// hidden while the keys show.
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
            self?.handleDictationOnlyMicrophoneTap()
        }
        dictationOnlyView.onShowKeyboard = { [weak self] in
            self?.showKeyboardFromDictation()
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
        dictationOnlyView.onShowKeyboard = nil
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

    /// Attaches the indicator's frames to whichever keyboard shows, since frames come only while
    /// their view is on screen.
    func attachIndicatorDriver() {
        guard isPresentationBound else { return }
        let frameView: UIView? = isDictationOnly ? dictationOnlyView : rootContainerView?.logoBarView
        guard let frameView else { return }
        indicatorDriver.attach(to: frameView)
    }

    /// Hands the indicator's frame to the dictation-only keyboard, with the words recorded so far.
    func applyDictationOnlyTimelineState(_ timelineState: AudioIndicatorTimelineState) {
        dictationOnlyView?.applyTimelineState(timelineState)
        refreshDictationOnlyLivePreview()
    }

    func applyDictationOnlyContent(toolbarMode: KeyboardToolbarMode) {
        guard isDictationOnly, let dictationOnlyView else { return }
        let status = KeyboardDictationOnlyStatus.resolve(
            state: keyboardState,
            warningText: toolbarMode.warningText,
            showsInsertedConfirmation: dictationOnlyInsertedAt.map {
                Date().timeIntervalSince($0) < Self.dictationOnlyConfirmationDuration
            } ?? false
        )
        dictationOnlyView.apply(KeyboardDictationOnlyView.Content(
            status: status,
            isMicrophoneEnabled: toolbarMode == .branded || toolbarMode == .fullAccessWarning,
            showsCancel: keyboardState.showsCancelButton,
            showsNextKeyboardKey: showsNextKeyboardKey,
            returnKey: typingTraits.fieldKeys.returnKey,
            isReturnKeyEnabled: isReturnKeyEnabled,
            isLandscape: isLandscape,
            sizeScale: displayZoom.sizeScale
        ))
        refreshDictationOnlyLivePreview(force: true)
    }

    /// Reads the words recorded so far, from the keyboard's own dictation or from the containing
    /// app's, at most every `dictationOnlyLivePreviewReadInterval` unless forced.
    func refreshDictationOnlyLivePreview(force: Bool = false) {
        guard isDictationOnly, let dictationOnlyView else { return }
        guard keyboardState == .recording || keyboardState == .transcribing,
              appSettingsStore.isDictationLivePreviewEnabled else {
            dictationOnlyView.applyLivePreview(nil)
            return
        }
        guard let text = readLiveDictationWords(force: force) else { return }
        dictationOnlyView.applyLivePreview(text)
        typeLiveWords(text)
    }

    /// Types the words recorded so far while the full keyboard shows, once per indicator frame
    /// while recording.
    func refreshLiveTyping() {
        guard keyboardState == .recording,
              !isLiveTypingAbandoned,
              let text = readLiveDictationWords(force: false) else { return }
        typeLiveWords(text)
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

    // MARK: - Type While Speaking

    /// Types `text`, the words recorded so far, into the field in place of the words typed before,
    /// while recording with Type While Speaking on. Once the words typed before are no longer at
    /// the cursor, because the user moved it, selected text, or the host changed the text, it
    /// stops for this dictation, and the transcript goes in at the cursor as usual.
    func typeLiveWords(_ text: String) {
        guard keyboardState == .recording, !isLiveTypingAbandoned else { return }
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Words only grow while recording; a pass with none keeps the words typed before.
        guard !words.isEmpty, words != liveTypingWords else { return }
        guard appSettingsStore.isDictationTypeWhileSpeakingEnabled else { return }
        guard let partial = textInputController.typeLiveDictationPartial(words, replacing: liveTypingPartial) else {
            isLiveTypingAbandoned = true
            liveTypingPartial = nil
            return
        }
        liveTypingPartial = partial
        liveTypingWords = words
        handleTypingContextChange()
    }

    /// Removes the typed words of a dictation that ended without a transcript: cancelled, with no
    /// speech, failed, or carried on in the background after the keyboard went away. A finished
    /// dictation's transcript replaced them before the state changed.
    func noteLiveTypingStateChange() {
        switch keyboardState {
        case .recording, .transcribing:
            return
        default:
            removeLiveTypingPartial()
        }
    }

    /// Deletes the words typed while speaking when they are still at the cursor, and forgets them.
    func removeLiveTypingPartial() {
        guard let liveTypingPartial else {
            forgetLiveTyping()
            return
        }
        let didRemove = textInputController.removeLiveDictationPartial(liveTypingPartial)
        forgetLiveTyping()
        if didRemove {
            handleTypingContextChange()
        }
    }

    /// Starts over for the next dictation, without changing the text.
    func forgetLiveTyping() {
        liveTypingPartial = nil
        liveTypingWords = ""
        isLiveTypingAbandoned = false
    }

    // MARK: - Screens

    /// Shows the full keyboard in place of the dictation screen.
    func showKeyboardFromDictation() {
        interactionHaptics.emitLightIfEnabled()
        dictationFirstMode.showKeyboard()
        isDictationOnly = dictationFirstMode.showsDictation
    }

    /// Shows the full keyboard once the user selects text, to edit it, unless they are dictating.
    /// Hosts without Full Access may not say what is selected, which changes nothing.
    func noteSelectionForDictationFirst() {
        guard dictationFirstMode.showsDictation, !awaitsFieldState, isPresentationBound else { return }
        dictationFirstMode.selectionChanged(
            selectedText: textDocumentProxy.selectedText,
            isDictating: keyboardState.isDictating
        )
        isDictationOnly = dictationFirstMode.showsDictation
    }

    /// Shows Done for a moment after a dictation went in.
    func noteDictationOnlyInsertion() {
        guard isDictationOnly else { return }
        dictationOnlyInsertedAt = Date()
        dictationOnlyConfirmationAction?.cancel()
        let action = DispatchWorkItem { [weak self] in
            self?.dictationOnlyInsertedAt = nil
            self?.updateUI()
        }
        dictationOnlyConfirmationAction = action
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.dictationOnlyConfirmationDuration, execute: action)
        updateUI()
    }

    private func handleDictationOnlyMicrophoneTap() {
        switch currentToolbarMode() {
        case .branded:
            dictationOnlyInsertedAt = nil
            handleMicTap()
        case .fullAccessWarning:
            interactionHaptics.emitMediumIfEnabled()
            setFullAccessInstructionsPresented(true)
        case .hidden, .dictationModelWarning, .dictationModelActionWarning, .microphoneWarning:
            interactionHaptics.emitWarningIfEnabled()
        }
    }

    private func typeDictationOnlyKey(_ kind: KeyboardKeyKind) {
        dismissRescuedDictation()
        var page = symbolPage
        guard textInputController.handleKeyActivation(kind, symbolPage: &page) else { return }
        handleTypingContextChange()
    }

    /// Deletes as the keys' held delete does; the press plays its haptic when the finger lifts,
    /// repeats as they delete.
    private func beginDictationOnlyDelete() {
        dismissRescuedDictation()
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

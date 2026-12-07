import UIKit

/// Full-Screen Dictation, which the user picks in the KeyVox app's Keyboard settings: the toolbar
/// microphone covers the whole keyboard, at its height, with a panel that records at once and
/// shows a big stop button over waves that follow the voice and the latest lines of the words
/// recorded so far. With Open on Dictation Screen the keyboard opens on the panel's dictation
/// screen, whose row of keys holds the key that brings back the keyboard, the globe, space,
/// delete, and return.
///
/// `KeyboardFullScreenDictation` runs the session and decides what the panel shows; this
/// extension shows it and hands it the keyboard's events. With Type While Speaking the words
/// recorded so far are typed into the field as they come, and the transcript replaces them once
/// it is ready.
extension KeyboardViewController {
    /// How long the status says Done after a dictation went in.
    static let dictationOnlyConfirmationDuration: TimeInterval = 1.6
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

    /// Hands the session the keyboard's settings and the screen to show from them.
    func configureFullScreenDictation() {
        fullScreenDictation.configure(KeyboardFullScreenDictation.Settings(
            isEnabled: appSettingsStore.isFullScreenDictationEnabled,
            typesWhileSpeaking: appSettingsStore.isDictationTypeWhileSpeakingEnabled,
            opensOnDictationScreen: appSettingsStore.isDictationOnlyKeyboardEnabled
        ))
    }

    /// Wires the session to the keyboard, once per controller.
    func bindFullScreenDictation() {
        fullScreenDictation.onChange = { [weak self] in
            self?.updateUI()
        }
        fullScreenDictation.onTextChanged = { [weak self] in
            self?.handleTypingContextChange()
        }
    }

    /// Attaches the indicator's frames to whichever keyboard shows, since frames come only while
    /// their view is on screen.
    func attachIndicatorDriver() {
        guard isPresentationBound else { return }
        let frameView: UIView? = showsDictationPanel ? dictationOnlyView : rootContainerView?.logoBarView
        guard let frameView else { return }
        indicatorDriver.attach(to: frameView)
    }

    /// Hands the indicator's frame to the panel, with the words recorded so far.
    func applyDictationOnlyTimelineState(_ timelineState: AudioIndicatorTimelineState) {
        dictationOnlyView?.applyTimelineState(timelineState)
        refreshDictationOnlyLivePreview()
    }

    func applyDictationOnlyContent(toolbarMode: KeyboardToolbarMode) {
        guard showsDictationPanel, let dictationOnlyView else { return }
        let isSession = fullScreenDictation.showsSession
        let status = fullScreenDictation.notice ?? KeyboardDictationOnlyStatus.resolve(
            state: keyboardState,
            warningText: toolbarMode.warningText,
            showsInsertedConfirmation: dictationOnlyInsertedAt.map {
                Date().timeIntervalSince($0) < Self.dictationOnlyConfirmationDuration
            } ?? false
        )
        dictationOnlyView.apply(KeyboardDictationOnlyView.Content(
            mode: isSession ? .session : .home,
            status: status,
            isMicrophoneEnabled: toolbarMode == .branded || toolbarMode == .fullAccessWarning,
            showsCancel: isSession && fullScreenDictation.notice == nil && keyboardState.showsCancelButton,
            // While dictating, only where the system shows no globe of its own under the keyboard.
            showsNextKeyboardKey: showsNextKeyboardKey,
            returnKey: typingTraits.fieldKeys.returnKey,
            isReturnKeyEnabled: isReturnKeyEnabled,
            sizeScale: displayZoom.sizeScale
        ))
        refreshDictationOnlyLivePreview(force: true)
    }

    /// Reads the words recorded so far, from the keyboard's own dictation or from the containing
    /// app's, at most every `dictationOnlyLivePreviewReadInterval` unless forced, shows them on
    /// the panel, and hands them to Type While Speaking.
    func refreshDictationOnlyLivePreview(force: Bool = false) {
        guard showsDictationPanel, let dictationOnlyView else { return }
        guard keyboardState == .recording || keyboardState == .transcribing,
              appSettingsStore.isDictationLivePreviewEnabled else {
            dictationOnlyView.applyLivePreview(nil)
            return
        }
        guard let text = readLiveDictationWords(force: force) else { return }
        dictationOnlyView.applyLivePreview(text)
        fullScreenDictation.liveWordsRead(text)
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

    // MARK: - The field

    /// The field can be read again after the keyboard appeared: a dictation kept from before is
    /// picked up, with the transcript of one finished in the background, and a transcript that
    /// arrived before the field could be read goes in.
    func resumeFullScreenDictation() {
        let rescued = rescuedDictationStore.dictation
        let pendingTranscript = deferredTranscript
        deferredTranscript = nil
        let ending = fullScreenDictation.fieldArrived(
            rescuedTranscript: rescued?.text,
            hasPendingTranscript: pendingTranscript != nil
        )
        if let ending, let rescued {
            finishRescuedSession(ending, rescued: rescued)
        }
        if let pendingTranscript {
            insertTranscript(pendingTranscript)
        }
    }

    /// The text, the selection, or the field changed.
    func noteFieldChangeForDictation() {
        fullScreenDictation.fieldChanged()
        noteSelectionForDictationScreen()
    }

    /// A session waiting for its transcript took the rescued dictation, which then is offered no
    /// more; one the field no longer matches stays offered.
    func finishRescuedSession(
        _ ending: KeyboardDictationSessionController.Ending,
        rescued: KeyboardRescuedDictationStore.Dictation
    ) {
        switch ending {
        case .inserted(let insertion):
            rescuedDictationStore.clear()
            didInsertDictation(insertion, artifactID: rescued.artifactID, styleIdentifier: rescued.styleIdentifier)
        case .nothingInserted:
            rescuedDictationStore.clear()
            handleTypingContextChange()
        case .stoppedWithoutInserting:
            break
        }
    }

    // MARK: - Screens

    /// Shows the keyboard in place of the dictation screen.
    func showKeyboardFromDictation() {
        interactionHaptics.emitLightIfEnabled()
        fullScreenDictation.showKeyboard()
        updateUI()
    }

    /// Shows the keyboard once the user selects text, to edit it, while the dictation screen
    /// shows. Hosts without Full Access may not say what is selected, which changes nothing.
    func noteSelectionForDictationScreen() {
        guard fullScreenDictation.panelMode.showsDictationScreen, !awaitsFieldState, isPresentationBound else { return }
        fullScreenDictation.selectionChanged(selectedText: textDocumentProxy.selectedText)
        updateUI()
    }

    /// Shows Done for a moment after a dictation went in.
    func noteDictationOnlyInsertion() {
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
        let toolbarMode = currentToolbarMode()
        switch toolbarMode {
        case .branded:
            dictationOnlyInsertedAt = nil
            handleMicTap()
        case .fullAccessWarning:
            interactionHaptics.emitMediumIfEnabled()
            setFullAccessInstructionsPresented(true)
        case .dictationModelWarning, .dictationModelActionWarning, .microphoneWarning:
            interactionHaptics.emitWarningIfEnabled()
            if let warningText = toolbarMode.warningText {
                fullScreenDictation.startBlocked(reason: warningText)
            }
        case .hidden:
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

/// A transcript that arrived before the field could be read, kept until it can.
struct KeyboardDeferredTranscript: Equatable {
    let text: String
    let artifactID: UUID?
    let styleIdentifier: String?
}

import UIKit

/// Dictation sessions and Full-Screen Dictation, which the user turns on in the KeyVox app's
/// Keyboard settings. While Full-Screen Dictation is on, the toolbar microphone covers the whole
/// keyboard, at its height, with an opaque panel that records at once and shows a big stop button
/// with cancel beside it over waves that follow the voice, the latest lines of the words recorded
/// so far, and a row of keys: the globe where the keyboard shows one, space, delete, and return.
/// The panel goes once the dictation ends, showing the keys as they were.
///
/// `KeyboardDictationSessionCoordinator` runs each dictation as a session and owns what happens
/// to the text, Type While Speaking included, with or without the panel;
/// `KeyboardFullScreenDictation` decides what the panel shows. This extension shows it and hands
/// both the keyboard's events.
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
            self?.handleMicTap()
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

    /// Hands the sessions and the panel the keyboard's settings: sessions run while Full-Screen
    /// Dictation or Type While Speaking is on, the panel only with Full-Screen Dictation.
    func configureDictationSessions() {
        let isFullScreenEnabled = appSettingsStore.isFullScreenDictationEnabled
        let typesWhileSpeaking = appSettingsStore.isDictationTypeWhileSpeakingEnabled
        dictationSessions.configure(KeyboardDictationSessionCoordinator.Settings(
            runsSessions: isFullScreenEnabled || typesWhileSpeaking,
            typesWhileSpeaking: typesWhileSpeaking
        ))
        fullScreenDictation.configure(KeyboardFullScreenDictation.Settings(isEnabled: isFullScreenEnabled))
    }

    /// Wires the sessions and the panel to the keyboard, once per controller.
    func bindDictationSessions() {
        fullScreenDictation.onChange = { [weak self] in
            self?.updateUI()
        }
        dictationSessions.onTextChanged = { [weak self] in
            self?.handleTypingContextChange()
        }
        dictationSessions.onKeysReleased = { [weak self] keys in
            self?.typeReleasedSessionKeys(keys)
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
        refreshLiveDictationWords()
    }

    func applyDictationOnlyContent() {
        guard showsDictationPanel, let dictationOnlyView else { return }
        let notice = fullScreenDictation.notice
        dictationOnlyView.apply(KeyboardDictationOnlyView.Content(
            status: notice ?? KeyboardDictationOnlyStatus.resolve(state: keyboardState),
            showsCancel: notice == nil && keyboardState.showsCancelButton,
            // Only where the system shows no globe of its own under the keyboard.
            showsNextKeyboardKey: showsNextKeyboardKey,
            returnKey: typingTraits.fieldKeys.returnKey,
            isReturnKeyEnabled: isReturnKeyEnabled,
            sizeScale: displayZoom.sizeScale
        ))
        refreshLiveDictationWords(force: true)
    }

    /// Reads the words recorded so far, from the keyboard's own dictation or from the containing
    /// app's, at most every `dictationOnlyLivePreviewReadInterval` unless forced, shows them on
    /// the panel, and hands them to the session for Type While Speaking, with or without the
    /// panel.
    func refreshLiveDictationWords(force: Bool = false) {
        let showsWords = showsDictationPanel ? dictationOnlyView : nil
        guard keyboardState == .recording || keyboardState == .transcribing,
              showsWords != nil || dictationSessions.typesWhileSpeaking else {
            showsWords?.applyLivePreview(nil)
            return
        }
        guard let text = readLiveDictationWords(force: force) else { return }
        showsWords?.applyLivePreview(text)
        dictationSessions.liveWordsRead(text)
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

    /// The field can be read again after the keyboard appeared: a session kept from before is
    /// picked up, with the transcript of one finished in the background, and a transcript that
    /// arrived before the field could be read goes in.
    func resumeDictationSession() {
        let rescued = rescuedDictationStore.dictation
        let pendingTranscript = deferredTranscript
        deferredTranscript = nil
        let ending = dictationSessions.fieldArrived(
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
        dictationSessions.fieldChanged()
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

    // MARK: - The panel's keys

    /// Space or return on the panel. While dictating, typing ends the dictation as with the
    /// system's dictation, and the key acts once the text is in.
    private func typeDictationOnlyKey(_ kind: KeyboardKeyKind) {
        dismissRescuedDictation()
        if dictationSessions.keyTapped(kind) {
            keypressHaptics.emitKeypressIfEnabled()
            updateUI()
            return
        }
        var page = symbolPage
        guard textInputController.handleKeyActivation(kind, symbolPage: &page) else { return }
        handleTypingContextChange()
    }

    /// Types the keys tapped on the panel while dictating, in order, once the dictation's text is
    /// in or it ended without any.
    private func typeReleasedSessionKeys(_ keys: [KeyboardKeyKind]) {
        var page = symbolPage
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
        if dictationSessions.keyTapped(.delete) {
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

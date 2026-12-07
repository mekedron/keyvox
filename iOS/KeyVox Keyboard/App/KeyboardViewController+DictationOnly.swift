import UIKit

/// The dictation-only keyboard, which the user picks in the KeyVox app's Keyboard settings: in the
/// keys' place a big microphone over waves that follow the voice, the words recorded so far under
/// it, and a row with the globe, space, delete, and return. Its microphone starts and stops
/// dictation through the same `KeyboardDictationController` paths as the toolbar's, and the
/// dictation goes into the text the same way.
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
        let now = CACurrentMediaTime()
        guard force || now - dictationOnlyLivePreviewReadAt >= Self.dictationOnlyLivePreviewReadInterval else {
            return
        }
        dictationOnlyLivePreviewReadAt = now
        let text = dictationController.isDictatingInKeyboard
            ? standaloneDictation.currentLivePreview
            : KeyVoxIPCBridge.liveDictationPreview()
        dictationOnlyView.applyLivePreview(text)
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

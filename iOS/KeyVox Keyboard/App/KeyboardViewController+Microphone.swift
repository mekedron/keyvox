import UIKit

/// The toolbar microphone's gestures (`KeyboardMicRecording`): hold to record with the keyboard
/// showing and the words so far in the toolbar, slide up to lock, slide left to cancel, and tap
/// for the hands-free panel over the keyboard. Text goes in at the cursor, as any dictation does,
/// or onto the clipboard with the panel's Copy.
extension KeyboardViewController {
    /// How often the words recorded so far are read while dictating.
    static let liveWordsReadInterval: CFTimeInterval = 0.25

    func bindMicRecording() {
        micRecording.onChange = { [weak self] in
            self?.updateUI()
        }
        micRecording.onEvent = { [weak self] event in
            guard let self else { return }
            switch event {
            case .held:
                self.interactionHaptics.emitLightIfEnabled()
            case .locked:
                self.interactionHaptics.emitSuccessIfEnabled()
            case .cancelled:
                self.interactionHaptics.emitWarningIfEnabled()
            }
        }
    }

    // MARK: - The toolbar microphone

    func addMicTargets(to logoBarView: KeyboardLogoBarView) {
        logoBarView.addTarget(self, action: #selector(handleMicTouchDown(_:event:)), for: .touchDown)
        logoBarView.addTarget(self, action: #selector(handleMicTouchMoved(_:event:)), for: [.touchDragInside, .touchDragOutside])
        logoBarView.addTarget(self, action: #selector(handleMicTouchUp(_:event:)), for: [.touchUpInside, .touchUpOutside])
        logoBarView.addTarget(self, action: #selector(handleMicTouchCancel), for: .touchCancel)
    }

    func removeMicTargets(from logoBarView: KeyboardLogoBarView) {
        logoBarView.removeTarget(self, action: nil, for: .allEvents)
    }

    @objc func handleMicTouchDown(_ sender: UIControl, event: UIEvent) {
        prepareDictationNow()
        guard keyboardState == .idle, !dictationChangeController.isApplyingChange else { return }
        finishPendingSwipe()
        endSwipedWordDeletion()
        interactionHaptics.emitMediumIfEnabled()
        micRecording.micPressed(at: location(of: event, in: sender))
    }

    @objc func handleMicTouchMoved(_ sender: UIControl, event: UIEvent) {
        micRecording.micMoved(to: location(of: event, in: sender))
    }

    @objc func handleMicTouchUp(_ sender: UIControl, event: UIEvent) {
        guard !micRecording.micReleased() else { return }
        // A press the gesture did not take, as while a dictation or Speak runs, is a plain tap.
        if sender.bounds.insetBy(dx: -24, dy: -24).contains(location(of: event, in: sender)) {
            handleMicTap()
        }
    }

    @objc func handleMicTouchCancel() {
        micRecording.micTouchCancelled()
    }

    private func location(of event: UIEvent, in view: UIView) -> CGPoint {
        event.touches(for: view)?.first?.location(in: view) ?? CGPoint(x: view.bounds.midX, y: view.bounds.midY)
    }

    // MARK: - The panel

    /// Builds the panel over the keys, once per controller; it stays mounted and hidden.
    func ensureHandsFreeView() -> KeyboardHandsFreeView {
        if let handsFreeView {
            return handsFreeView
        }
        let handsFreeView = KeyboardHandsFreeView()
        handsFreeView.translatesAutoresizingMaskIntoConstraints = false
        handsFreeView.isHidden = true
        view.addSubview(handsFreeView)
        NSLayoutConstraint.activate([
            handsFreeView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            handsFreeView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            handsFreeView.topAnchor.constraint(equalTo: view.topAnchor),
            handsFreeView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        handsFreeView.onCancel = { [weak self] in
            self?.interactionHaptics.emitWarningIfEnabled()
            self?.micRecording.cancelTapped()
        }
        handsFreeView.onStop = { [weak self] in
            self?.interactionHaptics.emitMediumIfEnabled()
            self?.micRecording.stopTapped()
        }
        handsFreeView.onCopy = { [weak self] in
            self?.interactionHaptics.emitMediumIfEnabled()
            self?.micRecording.copyTapped()
        }
        handsFreeView.onPause = { [weak self] in
            self?.interactionHaptics.emitLightIfEnabled()
            self?.micRecording.pauseTapped()
        }
        handsFreeView.onResume = { [weak self] in
            self?.interactionHaptics.emitLightIfEnabled()
            self?.micRecording.resumeTapped()
        }
        handsFreeView.nextKeyboardKey.addTarget(
            self,
            action: #selector(handleInputModeList(from:with:)),
            for: .allTouchEvents
        )
        self.handsFreeView = handsFreeView
        KeyboardPresentationViewRegistry.register(handsFreeView, mountedBy: self)
        return handsFreeView
    }

    /// Hands the toolbar whether the microphone is held; before the toolbar applies its state.
    func prepareMicRecordingUI() {
        rootContainerView?.showsMicHoldStrip = isPresentationBound && micRecording.showsHoldStrip
    }

    /// Shows the panel or the toolbar's words, after the toolbar applied its state.
    func applyMicRecordingUI() {
        let showsPanel = isPresentationBound && micRecording.showsPanel
        if showsPanel {
            let handsFreeView = ensureHandsFreeView()
            handsFreeView.apply(KeyboardHandsFreeView.Content(
                phase: handsFreePhase,
                showsNextKeyboardKey: showsNextKeyboardKey,
                sizeScale: displayZoom.sizeScale
            ))
            if handsFreeView.isHidden {
                handsFreeView.isHidden = false
                view.bringSubviewToFront(handsFreeView)
                liveWords = ""
                handsFreeView.applyLivePreview("")
            }
        } else if handsFreeView?.isHidden == false {
            handsFreeView?.isHidden = true
        }
        // The panel is clear over the keyboard's background, so the keys go out of sight under it.
        // Alpha rather than hiding keeps the microphone's touch, which may still be down after a
        // lock, reaching it.
        rootContainerView?.alpha = showsPanel ? 0 : 1
        rootContainerView?.accessibilityElementsHidden = showsPanel
        if micRecording.showsHoldStrip || showsPanel {
            refreshLiveWords(force: true)
        } else {
            liveWords = ""
        }
        attachIndicatorDriver()
    }

    private var handsFreePhase: KeyboardHandsFreeView.Phase {
        switch keyboardState {
        case .recording:
            if micRecording.isStopping { return .transcribing }
            return micRecording.isPaused ? .paused : .listening
        case .transcribing:
            return .transcribing
        default:
            return micRecording.isStopping ? .transcribing : .starting
        }
    }

    /// Attaches the indicator's frames to the panel or the toolbar's microphone, whichever shows,
    /// since frames come only while their view is on screen.
    func attachIndicatorDriver() {
        guard isPresentationBound else { return }
        let frameView: UIView? = micRecording.showsPanel ? handsFreeView : rootContainerView?.logoBarView
        guard let frameView, frameView !== attachedIndicatorView else { return }
        attachedIndicatorView = frameView
        indicatorDriver.attach(to: frameView)
    }

    /// Moves the waves with the voice, flat while paused, and reads the words so far now and then.
    func applyMicRecordingTimelineState(_ timelineState: AudioIndicatorTimelineState) {
        guard micRecording.showsHoldStrip || micRecording.showsPanel else { return }
        let level = micRecording.isPaused ? 0 : timelineState.displayedLevel
        rootContainerView?.micHoldStripView.applyLevel(level)
        handsFreeView?.applyLevel(level)
        refreshLiveWords(force: false)
    }

    /// Reads the words recorded so far, from the keyboard's own dictation or from the containing
    /// app's, at most every `liveWordsReadInterval` unless forced, and shows them.
    private func refreshLiveWords(force: Bool) {
        let now = CACurrentMediaTime()
        if force || now - liveWordsReadAt >= Self.liveWordsReadInterval {
            liveWordsReadAt = now
            let text = dictationController.isDictatingInKeyboard
                ? standaloneDictation.currentLivePreview
                : KeyVoxIPCBridge.liveDictationPreview()
            liveWords = text ?? liveWords
        }
        rootContainerView?.micHoldStripView.apply(
            words: liveWords,
            cancelProgress: micRecording.cancelProgress,
            lockProgress: micRecording.lockProgress
        )
        handsFreeView?.applyLivePreview(liveWords)
    }

    // MARK: - The transcript

    /// Inserts a dictation's transcript at the cursor, or copies it when the panel's Copy stopped
    /// the dictation.
    func deliverTranscript(_ text: String, artifactID: UUID?, styleIdentifier: String?) {
        micRecording.deliver(text, insert: { text in
            insertDictation(text, artifactID: artifactID, styleIdentifier: styleIdentifier)
        }, copy: { text in
            UIPasteboard.general.string = text
            interactionHaptics.emitSuccessIfEnabled()
        })
    }
}

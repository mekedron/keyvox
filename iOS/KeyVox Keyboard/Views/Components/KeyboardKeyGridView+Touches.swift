import KeyVoxPredictiveKeyboard
import UIKit

/// Multi-finger key handling.
///
/// Each finger is followed separately. A character types when its finger lifts, or as
/// soon as another finger lands (rollover), so overlapping two-thumb taps always type in
/// the order they landed. Delete repeats while held, as the system keyboard's does, even once
/// the finger slides off it, or, slid left first, deletes whole words
/// (`KeyboardKeyGridView+DeleteSwipe`); a finger sliding right from Shift, or from the key in its
/// place on the number and symbol pages, #+= or 123, puts back what delete just deleted
/// (`KeyboardKeyGridView+RestoreSwipe`); a held space bar becomes a cursor
/// trackpad, and so does a short slide along it where the user chose that
/// (`KeyboardSpaceBarSlide`), or else a swipe across it, from one end toward the other, switches
/// the typing language; the language key beside it switches the language too, or, held, lists the
/// languages to pick from (`KeyboardKeyGridView+LanguageKey`); holding the page key, 123 or ABC,
/// lists its page and the emoji keyboard (`KeyboardKeyGridView+PageKey`); holding the
/// alternate-symbols key opens Compact Keys, holding a key that offers more characters, such as
/// accented letters, opens their popup, where the finger picks one, and the globe's finger is the
/// system's, which moves on to the next keyboard or, held, lists them. Where the keyboard may
/// split, two fingers spreading apart or pinching together split or join it and type nothing
/// (`KeyboardKeyGridView+Split`).
extension KeyboardKeyGridView {
    func configureTouchRouter() {
        touchRouter.onTouchesBegan = { [weak self] touches, event in
            self?.handleTouchesBegan(touches, event: event)
        }
        touchRouter.onTouchesMoved = { [weak self] touches, event in
            self?.handleTouchesMoved(touches, event: event)
        }
        touchRouter.onTouchesEnded = { [weak self] touches, event in
            self?.handleTouchesEnded(touches, event: event)
        }
        touchRouter.onTouchesCancelled = { [weak self] touches, event in
            self?.handleTouchesCancelled(touches, event: event)
        }
        addGestureRecognizer(touchRouter)
    }

    func cancelAllTouches() {
        cancelSwipeTracking()
        let hadTrackpad = spaceTrackpadController.cancel()
        trackpadOriginKeyView = nil
        compactKeysHoldController.cancel()
        deleteRepeatController.cancel()
        stopDeleteSwipes()
        stopRestoreSwipes()
        cancelHeldKey()
        touchSessions.removeAll()
        heldBackCharacters.removeAll()
        splitGestureDetector.suspendUntilFingersLift()
        popupOwnerKeyView = nil
        popupView.dismiss()
        if hadTrackpad {
            onSpaceTrackpadEvent?(.cancelled)
        }
    }

    private func handleTouchesBegan(_ touches: Set<UITouch>, event: UIEvent) {
        guard isKeyboardEnabled else { return }
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            touchEventTimestamp = touch.timestamp
            let location = touch.location(in: self)
            // A finger landing ends a delete or restore swipe under way, keeping what it did.
            stopDeleteSwipes()
            stopRestoreSwipes()
            // A finger landing types the taps it settles and ends a swipe under way, so their
            // letters and word go in before this key.
            typeUndecidedTouches()
            if beginSplitGestureWatch(for: touch) {
                holdBackPendingCharacters()
            } else {
                typeHeldBackCharacters()
                endSwipes()
                typePendingCharacters()
            }

            // A greyed-out return key takes no taps, as the system keyboard's does, and while the
            // space bar is a trackpad no other finger presses a key. A letter key near a neighbor
            // may give the touch to it (`KeyboardKeyGridView+KeyTargets`).
            let keyTargets = landingKeyTargets
            let hitKey = targetedKeyView(at: location, targets: keyTargets).flatMap {
                isEnabled($0) && spaceTrackpadController.isActive == false ? $0 : nil
            }
            let session = KeyboardKeyTouchSession(
                keyView: hitKey,
                location: location,
                timestamp: touch.timestamp
            )
            session.keyTargets = keyTargets
            touchSessions[ObjectIdentifier(touch)] = session
            beginSwipeTracking(session, for: touch, onKey: hitKey)
            guard let hitKey else { continue }
            KeyboardPerformanceLog.shared.markUntilIdle(.keyDown, since: touch.timestamp)
            setVisualState(.pressed, for: hitKey)
            onKeyTouchDown?(activation(hitKey.model.kind, from: session))

            switch hitKey.model.kind {
            case .character:
                showPopup(for: hitKey)
                beginHeldKey(for: session)
            case .delete:
                pressDeleteKey(session)
            case .shift:
                pressShiftKey(session)
            case .space:
                trackpadOriginKeyView = hitKey
                trackpadActivationFeedback.prepare()
                spaceTrackpadController.configuration = KeyboardSpaceTrackpadConfiguration(
                    cursorDistances: spaceCursorDistances
                )
                spaceTrackpadController.begin(
                    onSpaceKey: allowsSpaceTrackpad,
                    location: location,
                    startsOnSlide: allowsSpaceCursorSlide
                ) { [weak self] in
                    self?.activateSpaceTrackpad()
                }
            case .alternateSymbols:
                // In Shift's place, it puts back what delete deleted as Shift does.
                pressShiftKey(session)
                compactKeysHoldController.begin(onCompactKeysTrigger: true) { [weak self] in
                    // Compact Keys opening means the fingers are typing, so a character held back
                    // for the split gesture goes in before the keys change.
                    self?.endSplitGestureWatchForTyping()
                    return self?.onCompactKeysRequested?() ?? false
                }
            case .nextKeyboard:
                onNextKeyboardTouch?(touch.view ?? self, event)
            case .typingLanguage:
                beginLanguageKeyHold(for: session)
            case .numberSymbols, .abc:
                if isInShiftPlace(hitKey) {
                    // 123 on the #+= page, in Shift's place, puts back what delete deleted.
                    pressShiftKey(session)
                }
                beginPageKeyHold(for: session)
            default:
                break
            }
        }
    }

    private func handleTouchesMoved(_ touches: Set<UITouch>, event: UIEvent) {
        let timestamp = ProcessInfo.processInfo.systemUptime
        for touch in touches {
            guard let session = touchSessions[ObjectIdentifier(touch)] else { continue }
            touchEventTimestamp = touch.timestamp
            let location = touch.location(in: self)
            session.location = location
            if followSplitGesture(of: touch) {
                // The fingers split or joined the keyboard, and every key they held let go.
                return
            }
            if followSwipe(session, for: touch, event: event) {
                continue
            }
            if followShiftKey(session, to: location) {
                continue
            }
            switch session.kind {
            case .delete:
                followDeleteKey(session, to: location)
            case .nextKeyboard:
                // Stays on the globe, the system's to follow into its list of keyboards.
                onNextKeyboardTouch?(touch.view ?? self, event)
            case .space:
                let update = spaceTrackpadController.update(
                    location: location,
                    isStillOnSpaceKey: spaceTrackpadController.isActive
                        || keyView(at: location)?.model.kind == .space
                )
                if spaceTrackpadController.isActive, let movementDelta = update.movementDelta {
                    KeyboardPerformanceLog.shared.markUntilIdle(.trackpadMove, since: touch.timestamp)
                    onSpaceTrackpadEvent?(.moved(movementDelta, timestamp: timestamp))
                }
            case .alternateSymbols:
                compactKeysHoldController.update(
                    isStillOnCompactKeysTrigger: keyView(at: location, hitSlop: 0)?.model.kind
                        == .alternateSymbols
                )
            default:
                if session === heldKeyTouchSession, heldKeyController.hasOpened {
                    followHeldKey(to: location)
                    continue
                }
                guard session.hasTyped == false,
                      spaceTrackpadController.isActive == false,
                      let hitKey = targetedKeyView(at: location, targets: session.keyTargets),
                      isEnabled(hitKey),
                      hitKey !== session.keyView,
                      hitKey.model.isSpecialKey == false || session.kind.map(Self.isCharacter) == false else {
                    continue
                }
                if let previousKey = session.keyView {
                    setVisualState(.normal, for: previousKey)
                }
                session.keyView = hitKey
                session.activationLocation = location
                setVisualState(.pressed, for: hitKey)
                if case .character = hitKey.model.kind {
                    // A finger whose swipe trail shows has left its first key: no popup follows it.
                    if session.showsTrail == false {
                        showPopup(for: hitKey)
                    }
                    beginHeldKey(for: session)
                } else {
                    dismissPopup(ownedBy: popupOwnerKeyView)
                    if session === heldKeyTouchSession {
                        cancelHeldKey()
                    }
                }
            }
        }
    }

    /// The places a finger that slid across the space bar from `start` to `end` switches the typing
    /// language by (`KeyboardSpaceLanguageSlide`), or nil when it types a space: never while the
    /// keyboard has one language or the slide moves the cursor instead, and in the emoji search as
    /// on the letter keys.
    func spaceLanguageSlideOffset(
        from start: CGPoint,
        to end: CGPoint,
        spaceBarWidth: CGFloat,
        trackpadWasActive: Bool
    ) -> Int? {
        guard allowsSpaceLanguageSlide else { return nil }
        return KeyboardSpaceLanguageSlide.offset(
            from: start,
            to: end,
            spaceBarWidth: spaceBarWidth,
            trackpadWasActive: trackpadWasActive
        )
    }

    private func handleTouchesEnded(_ touches: Set<UITouch>, event: UIEvent) {
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            touchEventTimestamp = touch.timestamp
            endSplitGestureWatch(for: touch)
            guard let session = touchSessions.removeValue(forKey: ObjectIdentifier(touch)) else {
                continue
            }
            if let keyView = session.keyView, isStillPressed(keyView) == false {
                setVisualState(.normal, for: keyView)
            }
            dismissPopup(ownedBy: session.keyView)
            if followSwipeLift(session, for: touch) {
                continue
            }
            if session.kind == .typingLanguage {
                endLanguageKey(session)
                continue
            }
            if session.keyView?.model.heldOffer == .emojiKeyboard {
                endPageKey(session)
                continue
            }
            if session === heldKeyTouchSession {
                deliverHeldKey(from: session)
                continue
            }
            if releaseShiftKey(session) {
                // A swipe from Shift presses nothing as it lifts.
                continue
            }

            switch session.kind {
            case .delete:
                releaseDeleteKey(session, lifted: true)
            case .nextKeyboard:
                onNextKeyboardTouch?(touch.view ?? self, event)
            case .alternateSymbols:
                if compactKeysHoldController.end() == false {
                    deliver(.alternateSymbols, from: session)
                }
            case .space:
                let wasTrackpadActive = spaceTrackpadController.end()
                trackpadOriginKeyView = nil
                if wasTrackpadActive {
                    updateAllKeyStates()
                    onSpaceTrackpadEvent?(.ended)
                } else if let offset = spaceLanguageSlideOffset(
                    from: session.activationLocation,
                    to: touch.location(in: self),
                    spaceBarWidth: session.keyView?.bounds.width ?? 0,
                    trackpadWasActive: wasTrackpadActive
                ) {
                    onSpaceLanguageSlide?(offset)
                } else {
                    deliver(.space, from: session)
                }
            case let .some(kind):
                guard session.hasTyped == false else { continue }
                deliver(kind, from: session)
            case .none:
                continue
            }
        }
    }

    private func handleTouchesCancelled(_ touches: Set<UITouch>, event: UIEvent) {
        for touch in touches {
            endSplitGestureWatch(for: touch)
            guard let session = touchSessions.removeValue(forKey: ObjectIdentifier(touch)) else {
                continue
            }
            if allowsSwipeTyping {
                swipeGate.touchCancelled(ObjectIdentifier(touch))
            }
            if session.isSwipe {
                swipeTrailView.cancel()
                continue
            }
            if session.showsTrail {
                swipeTrailView.cancel()
            }
            if let keyView = session.keyView, isStillPressed(keyView) == false {
                setVisualState(.normal, for: keyView)
            }
            dismissPopup(ownedBy: session.keyView)
            if session === heldKeyTouchSession {
                cancelHeldKey()
            }
            releaseShiftKey(session)
            switch session.kind {
            case .delete:
                releaseDeleteKey(session, lifted: false)
            case .nextKeyboard:
                onNextKeyboardTouch?(touch.view ?? self, event)
            case .alternateSymbols:
                compactKeysHoldController.cancel()
            case .space:
                let wasTrackpadActive = spaceTrackpadController.cancel()
                trackpadOriginKeyView = nil
                if wasTrackpadActive {
                    updateAllKeyStates()
                    onSpaceTrackpadEvent?(.cancelled)
                }
            default:
                break
            }
        }
    }

    /// Types every character still held down, in the order the fingers landed, before a
    /// new finger's key counts.
    private func typePendingCharacters() {
        for character in settlePendingCharacters() {
            type(character)
        }
    }

    /// Settles every character still held down as typed, in the order the fingers landed, and
    /// returns what each types: its key, or what its finger picked from a held key's popup.
    func settlePendingCharacters() -> [HeldBackCharacter] {
        let pending = touchSessions.values
            .filter(\.isPendingCharacter)
            .sorted { $0.timestamp < $1.timestamp }
        return pending.compactMap { session in
            session.hasTyped = true
            if session === heldKeyTouchSession {
                return settleHeldKey(from: session)
            }
            return session.kind.map { HeldBackCharacter(kind: $0, session: session, isHeldKeyChoice: false) }
        }
    }

    func type(_ character: HeldBackCharacter) {
        deliver(character.kind, from: character.session, isHeldKeyChoice: character.isHeldKeyChoice)
    }

    @discardableResult
    func deliver(
        _ kind: KeyboardKeyKind,
        from session: KeyboardKeyTouchSession,
        isRepeat: Bool = false,
        isHeldKeyChoice: Bool = false
    ) -> Bool {
        if case .character = kind {
            onCharacterKeyTyped?()
        }
        if allowsSwipeTyping, kind.editsText {
            swipeGate.recordTap(at: ProcessInfo.processInfo.systemUptime)
        }
        recordTiming(of: kind, isRepeat: isRepeat)
        return onKeyActivated?(activation(kind, from: session, isRepeat: isRepeat, isHeldKeyChoice: isHeldKeyChoice)) ?? false
    }

    private func activation(
        _ kind: KeyboardKeyKind,
        from session: KeyboardKeyTouchSession,
        isRepeat: Bool = false,
        isHeldKeyChoice: Bool = false
    ) -> KeyboardKeyActivation {
        let place = typedPlace(of: session)
        return KeyboardKeyActivation(
            kind: kind,
            location: place.location,
            keyFrame: place.keyFrame,
            timestamp: session.timestamp,
            isRepeat: isRepeat,
            isHeldKeyChoice: isHeldKeyChoice
        )
    }

    /// Times a key's press from the touch that made it, or a held delete key's repeat from now,
    /// until it shows (`KeyboardPerformanceLog`), and a key that changes the text until the
    /// suggestion bar follows it.
    private func recordTiming(of kind: KeyboardKeyKind, isRepeat: Bool) {
        let log = KeyboardPerformanceLog.shared
        let timestamp = isRepeat ? CACurrentMediaTime() : touchEventTimestamp
        if kind.editsText {
            log.noteKeystroke(at: timestamp)
        }
        guard isRepeat == false else {
            if kind == .delete {
                log.markUntilIdle(.deleteRepeat, since: timestamp)
            }
            return
        }
        let timing: KeyboardPerformanceLog.Kind
        switch kind {
        case .character: timing = .letterKeyUp
        case .space: timing = .spaceKeyUp
        case .delete: timing = .deleteKeyUp
        case .shift: timing = .shiftKeyUp
        case .numberSymbols, .abc, .alternateSymbols: timing = .pageKeyUp
        case .returnKey, .emoji, .emojiSearchDone, .restoreFullKeyboard, .nextKeyboard, .typingLanguage:
            timing = .otherKeyUp
        }
        log.markUntilIdle(timing, since: timestamp)
    }

    /// Starts timing the finger on its key when the key offers characters when held.
    private func beginHeldKey(for session: KeyboardKeyTouchSession) {
        cancelHeldKey()
        // Fingers that have started to split or join the keyboard open no held key's popup. A held
        // key is the key under the finger, whichever neighbor took its touch.
        guard splitGestureDetector.hasStarted == false,
              let keyView = heldKeyView(for: session),
              let offerKey = keyView.model.heldOfferKey,
              let offer = heldKeyController.offer(forKey: offerKey) else {
            return
        }
        heldKeyTouchSession = session
        heldKeyController.begin(followsMovement: offer.direction == .centered) { [weak self, weak keyView, weak session] in
            guard let self, let keyView, let session else { return nil }
            // A popup opening means the fingers are typing, so a character held back for the
            // split gesture goes in first, and the key offers what it shows after it: a letter
            // typed at the start of a sentence leaves this key in lowercase.
            self.endSplitGestureWatchForTyping()
            self.pressHeldKey(keyView, for: session)
            let offer = keyView.model.heldOfferKey.flatMap(self.heldKeyController.offer(forKey:)) ?? offer
            let layout = self.openHeldKeyPopup(offer, from: keyView)
            self.endSwipeCandidacy(of: session)
            return (layout, self.convert(session.location, to: self.popupContainerView ?? self))
        }
    }

    /// Shows the popup in place of the key's bubble and returns its layout.
    /// - Parameters:
    ///   - cellWidth: How wide each cell is, or nil for cells as wide as the key's own offers take.
    ///   - symbolCells: The cells whose text names an SF Symbol, drawn as the symbol.
    func openHeldKeyPopup(
        _ offer: HeldKeyCharacters.Offer,
        from keyView: KeyboardKeyView,
        cellWidth: CGFloat? = nil,
        symbolCells: Set<String> = []
    ) -> HeldKeyPopupLayout {
        let container = popupContainerView ?? self
        let isLandscape = KeyboardScreenShape.isWide(self)
        // The web endings are wider than a character, so their cells are wider than the key.
        let cellWidth = cellWidth ?? (offer.direction == .centered
            ? keyView.bounds.width + KeyboardStyle.heldKeyPopupWebEndingCellWidthAddition
            : keyView.bounds.width + KeyboardStyle.keySpacing - KeyboardStyle.heldKeyPopupCellWidthReduction)
        let metrics = HeldKeyPopupLayout.Metrics(
            cellWidth: cellWidth,
            cellHeight: KeyboardStyle.heldKeyPopupCellHeight,
            padding: KeyboardStyle.heldKeyPopupPadding,
            gapAboveKey: isLandscape ? KeyboardStyle.landscapeHeldKeyPopupGapAboveKey : KeyboardStyle.heldKeyPopupGapAboveKey,
            closingDistance: isLandscape
                ? KeyboardStyle.landscapeHeldKeyPopupClosingDistance
                : KeyboardStyle.heldKeyPopupClosingDistance
        )
        let layout = HeldKeyPopupLayout(
            offer: offer,
            keyFrame: keyView.convert(keyView.bounds, to: container),
            bounds: container.bounds,
            metrics: metrics
        )
        dismissPopup(ownedBy: popupOwnerKeyView)
        heldKeyPopupView.present(layout, in: container, symbolCells: symbolCells)
        onHeldKeyPopupOpened?()
        return layout
    }

    /// Moves the held key's selection with its finger at `location`, or closes the popup once the
    /// finger has gone far enough below it.
    func followHeldKey(to location: CGPoint) {
        let container = popupContainerView ?? self
        switch heldKeyController.update(location: convert(location, to: container)) {
        case .unchanged:
            break
        case let .selected(cell):
            heldKeyPopupView.select(cell)
        case .closed:
            heldKeyPopupView.dismiss()
        }
    }

    /// Types what the held key's finger picked: the key itself when the popup never opened,
    /// the character it lifted on, or nothing once it closed the popup.
    private func deliverHeldKey(from session: KeyboardKeyTouchSession) {
        if let character = settleHeldKey(from: session) {
            type(character)
        }
    }

    /// Ends the held key and returns what its finger picked: the key itself when the popup never
    /// opened, the character it was on, or nothing once it closed the popup.
    private func settleHeldKey(from session: KeyboardKeyTouchSession) -> HeldBackCharacter? {
        let outcome = heldKeyController.end()
        heldKeyTouchSession = nil
        heldKeyPopupView.dismiss()
        switch outcome {
        case .notOpened:
            return session.kind.map { HeldBackCharacter(kind: $0, session: session, isHeldKeyChoice: false) }
        case let .chose(character):
            return HeldBackCharacter(kind: .character(character), session: session, isHeldKeyChoice: true)
        case .closed:
            return nil
        }
    }

    func cancelHeldKey() {
        heldKeyController.cancel()
        heldKeyTouchSession = nil
        heldKeyPopupView.dismiss()
    }

    private func activateSpaceTrackpad() {
        guard trackpadOriginKeyView != nil else { return }
        trackpadActivationFeedback.impactOccurred()
        trackpadActivationFeedback.prepare()
        dismissPopup(ownedBy: popupOwnerKeyView)
        releaseKeysBesideTrackpad()
        updateAllKeyStates()
        onSpaceTrackpadEvent?(.began)
    }

    /// Lets go of every key other fingers were already holding, so none of them types, repeats, or
    /// opens a popup while the space bar is a trackpad; the globe's touch stays with the system.
    private func releaseKeysBesideTrackpad() {
        cancelHeldKey()
        deleteRepeatController.cancel()
        stopDeleteSwipes()
        stopRestoreSwipes()
        compactKeysHoldController.cancel()
        for (id, session) in touchSessions where session.kind != .space && session.kind != .nextKeyboard {
            // The swipe gate lets go of them too, or it would count them as fingers still down.
            swipeGate.touchCancelled(id)
            if session.showsTrail {
                swipeTrailView.cancel()
            }
        }
        touchSessions = touchSessions.filter { _, session in
            session.kind == .space || session.kind == .nextKeyboard
        }
    }

    func showPopup(for keyView: KeyboardKeyView) {
        // Fingers that have started to split or join the keyboard show no bubbles.
        guard splitGestureDetector.hasStarted == false,
              keyView.model.allowsPopup, let text = keyView.model.popupText else {
            dismissPopup(ownedBy: popupOwnerKeyView)
            return
        }
        popupOwnerKeyView = keyView
        popupView.present(text: text, from: keyView, in: popupContainerView ?? self)
    }

    func dismissPopup(ownedBy keyView: KeyboardKeyView?) {
        guard let keyView, keyView === popupOwnerKeyView else { return }
        popupOwnerKeyView = nil
        popupView.dismiss()
    }

    private func isStillPressed(_ keyView: KeyboardKeyView) -> Bool {
        touchSessions.values.contains { $0.keyView === keyView }
    }

    nonisolated private static func isCharacter(_ kind: KeyboardKeyKind) -> Bool {
        if case .character = kind { return true }
        return false
    }
}

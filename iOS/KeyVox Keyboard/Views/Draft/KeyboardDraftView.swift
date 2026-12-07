import UIKit

/// The keyboard's draft, over the keys: the draft's text in a box that takes the room the keyboard
/// grew by, and under it, in the toolbar's place, a row of actions: the microphone that dictates
/// more at the caret, ⤢ that grows the draft to nearly the whole screen and back, ✕ that discards
/// it, and Insert, with ▾ for Insert at End. While dictating into the draft the row shows stop,
/// the status over a thin strip of waves, and cancel; it asks before discarding a longer draft,
/// and where Insert puts it after ▾. A draft read from the field by Edit Field replaces that text
/// (Replace), with no Insert at End.
final class KeyboardDraftView: UIView {
    struct Content: Equatable {
        var text = ""
        var selection: Range<Int> = 0..<0
        var liveWords: String?
        var isExpanded = false
        /// Whether Insert replaces the text the draft was read from (Replace).
        var editsField = false
        /// The dictation going into the draft, while one runs.
        var dictation: KeyboardDictationOnlyStatus?
        var question: KeyboardDraftEditor.Question?
        /// Whether Insert can put the draft in now.
        var canInsert = true
        /// A short notice over the bottom of the text, for a moment.
        var notice: String?
        var sizeScale: CGFloat = 1
    }

    private enum Metrics {
        static let horizontalInset: CGFloat = KeyboardStyle.horizontalPadding
        static let topInset: CGFloat = 8
        static let gap: CGFloat = 8
        static let spacing: CGFloat = KeyboardStyle.keySpacing
        static let iconWidth: CGFloat = 46
        static let insertWidth: CGFloat = 86
        static let menuWidth: CGFloat = 34
        static let statusFontSize: CGFloat = 13
    }

    var onMicrophone: (() -> Void)?
    var onCancelDictation: (() -> Void)?
    var onExpand: (() -> Void)?
    var onDiscard: (() -> Void)?
    var onInsert: (() -> Void)?
    var onInsertPlaces: (() -> Void)?
    var onInsertAtCursor: (() -> Void)?
    var onInsertAtEnd: (() -> Void)?
    var onConfirmDiscard: (() -> Void)?
    var onDismissQuestion: (() -> Void)?

    let textView = KeyboardDraftTextView()
    /// The height of the action row, the toolbar's buttons' height.
    var actionRowHeight: CGFloat = KeyboardStyle.buttonSize {
        didSet {
            guard actionRowHeight != oldValue else { return }
            setNeedsLayout()
        }
    }

    let microphoneButton = KeyboardDictationOnlyKeyButton(look: .special)
    let expandButton = KeyboardDictationOnlyKeyButton(look: .special)
    let discardButton = KeyboardDictationOnlyKeyButton(look: .special)
    let insertButton = KeyboardDictationOnlyKeyButton(look: .action)
    let insertPlacesButton = KeyboardDictationOnlyKeyButton(look: .action)
    let cancelDictationButton = KeyboardDictationOnlyKeyButton(look: .special)
    let insertAtCursorButton = KeyboardDictationOnlyKeyButton(look: .special)
    let insertAtEndButton = KeyboardDictationOnlyKeyButton(look: .special)
    let keepButton = KeyboardDictationOnlyKeyButton(look: .special)
    let confirmDiscardButton = KeyboardDictationOnlyKeyButton(look: .action)
    let dismissPlacesButton = KeyboardDictationOnlyKeyButton(look: .special)
    private let statusLabel = UILabel()
    private let questionLabel = UILabel()
    private let noticeLabel = KeyboardDraftNoticeLabel()
    private let waveformView = KeyboardDictationWaveformView()

    private(set) var content = Content()
    private var level: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        addSubview(textView)
        waveformView.isUserInteractionEnabled = false
        statusLabel.textAlignment = .center
        statusLabel.adjustsFontSizeToFitWidth = true
        statusLabel.minimumScaleFactor = 0.7
        questionLabel.adjustsFontSizeToFitWidth = true
        questionLabel.minimumScaleFactor = 0.7
        questionLabel.text = String(localized: "Discard this draft?", comment: "Question on the keyboard's draft before discarding a longer draft.")
        for view in [waveformView, statusLabel, questionLabel, noticeLabel] as [UIView] {
            addSubview(view)
        }
        noticeLabel.isHidden = true

        configure(microphoneButton, symbol: "mic.fill", label: String(localized: "Dictate more", comment: "VoiceOver label for the microphone on the keyboard's draft, which dictates more text into the draft at its caret."), action: #selector(handleMicrophone))
        configure(expandButton, symbol: nil, label: nil, action: #selector(handleExpand))
        configure(discardButton, symbol: "xmark", label: String(localized: "Discard draft", comment: "VoiceOver label for the button on the keyboard's draft that throws the draft away."), action: #selector(handleDiscard))
        configure(insertButton, symbol: nil, label: nil, action: #selector(handleInsert))
        configure(insertPlacesButton, symbol: "chevron.down", label: String(localized: "More insert options", comment: "VoiceOver label for the small arrow beside Insert on the keyboard's draft, which offers Insert at End."), action: #selector(handleInsertPlaces))
        configure(cancelDictationButton, symbol: "xmark", label: String(localized: "Cancel recording", comment: "VoiceOver label for the keyboard button that cancels dictation."), action: #selector(handleCancelDictation))
        configure(insertAtCursorButton, title: String(localized: "At Cursor", comment: "Button on the keyboard's draft, after the arrow beside Insert, that inserts the draft at the text field's cursor."), action: #selector(handleInsertAtCursor))
        insertAtCursorButton.accessibilityLabel = String(localized: "Insert at cursor", comment: "VoiceOver label for the button on the keyboard's draft that inserts the draft at the text field's cursor.")
        configure(insertAtEndButton, title: String(localized: "At End", comment: "Button on the keyboard's draft, after the arrow beside Insert, that inserts the draft at the end of the text field's text."), action: #selector(handleInsertAtEnd))
        insertAtEndButton.accessibilityLabel = String(localized: "Insert at end", comment: "VoiceOver label for the button on the keyboard's draft that inserts the draft at the end of the text field's text.")
        configure(dismissPlacesButton, symbol: "xmark", label: String(localized: "Close", comment: "VoiceOver label for the button that closes the insert options on the keyboard's draft."), action: #selector(handleDismissQuestion))
        configure(keepButton, title: String(localized: "Keep", comment: "Button that keeps the keyboard's draft instead of discarding it."), action: #selector(handleDismissQuestion))
        configure(confirmDiscardButton, title: String(localized: "Discard", comment: "Button that confirms discarding the keyboard's draft."), action: #selector(handleConfirmDiscard))

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleInsertLongPress(_:)))
        insertButton.addGestureRecognizer(longPress)

        applyContent()
        applyColors()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, KeyboardThemeTrait.self]) { (self: Self, _: UITraitCollection) in
            self.applyColors()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(_ content: Content) {
        guard content != self.content else { return }
        let rowChanged = content.dictation != self.content.dictation
            || content.question != self.content.question
            || content.editsField != self.content.editsField
            || content.sizeScale != self.content.sizeScale
        self.content = content
        applyContent()
        if rowChanged {
            setNeedsLayout()
        }
    }

    /// Moves the strip of waves with the voice while dictating into the draft.
    func applyTimelineState(_ state: AudioIndicatorTimelineState) {
        level = state.displayedLevel
        applyMotion()
    }

    /// The buttons that show in the action row, from the leading edge.
    var visibleActionButtons: [KeyboardDictationOnlyKeyButton] {
        rowButtons.filter { !$0.isHidden }.sorted { $0.frame.minX < $1.frame.minX }
    }

    private var rowButtons: [KeyboardDictationOnlyKeyButton] {
        [microphoneButton, expandButton, discardButton, insertButton, insertPlacesButton, cancelDictationButton,
         insertAtCursorButton, insertAtEndButton, keepButton, confirmDiscardButton, dismissPlacesButton]
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = content.sizeScale
        let inset = Metrics.horizontalInset
        let width = bounds.width
        let rowHeight = actionRowHeight
        let rowY = bounds.maxY - rowHeight
        let textTop = Metrics.topInset * scale
        textView.frame = CGRect(
            x: inset,
            y: textTop,
            width: max(0, width - inset * 2),
            height: max(0, rowY - Metrics.gap * scale - textTop)
        )

        if let notice = content.notice {
            noticeLabel.font = .systemFont(ofSize: 13 * scale, weight: .semibold)
            noticeLabel.text = notice
            let maxWidth = max(0, textView.frame.width - 16 * scale)
            let size = noticeLabel.sizeThatFits(CGSize(width: maxWidth, height: .greatestFiniteMagnitude))
            let noticeWidth = min(maxWidth, size.width)
            noticeLabel.frame = CGRect(
                x: textView.frame.midX - noticeWidth / 2,
                y: max(textView.frame.minY, textView.frame.maxY - size.height - 6 * scale),
                width: noticeWidth,
                height: size.height
            )
        }

        let spacing = Metrics.spacing * scale
        let iconWidth = Metrics.iconWidth * scale
        func place(_ views: [UIView], from x: CGFloat, widths: [CGFloat]) -> CGFloat {
            var x = x
            for (view, viewWidth) in zip(views, widths) {
                view.frame = CGRect(x: x, y: rowY, width: viewWidth, height: rowHeight)
                x += viewWidth + spacing
            }
            return x
        }
        let trailing = width - inset

        if content.dictation != nil {
            // Stop, the status over the waves, and cancel.
            _ = place([microphoneButton], from: inset, widths: [iconWidth])
            cancelDictationButton.frame = CGRect(x: trailing - iconWidth, y: rowY, width: iconWidth, height: rowHeight)
            let middle = CGRect(
                x: microphoneButton.frame.maxX + spacing,
                y: rowY,
                width: max(0, cancelDictationButton.frame.minX - spacing - microphoneButton.frame.maxX - spacing),
                height: rowHeight
            )
            statusLabel.font = .systemFont(ofSize: Metrics.statusFontSize * scale, weight: .semibold)
            let statusHeight = ceil(statusLabel.font.lineHeight)
            statusLabel.frame = CGRect(x: middle.minX, y: middle.minY, width: middle.width, height: statusHeight)
            waveformView.frame = CGRect(x: middle.minX, y: middle.minY + statusHeight, width: middle.width, height: max(0, middle.height - statusHeight))
            return
        }
        switch content.question {
        case .discard:
            let buttonWidth = 86 * scale
            confirmDiscardButton.frame = CGRect(x: trailing - buttonWidth, y: rowY, width: buttonWidth, height: rowHeight)
            keepButton.frame = CGRect(x: confirmDiscardButton.frame.minX - spacing - buttonWidth, y: rowY, width: buttonWidth, height: rowHeight)
            questionLabel.font = .systemFont(ofSize: 15 * scale, weight: .semibold)
            questionLabel.frame = CGRect(x: inset + 4, y: rowY, width: max(0, keepButton.frame.minX - spacing - inset - 4), height: rowHeight)
        case .insertPlace:
            dismissPlacesButton.frame = CGRect(x: trailing - iconWidth, y: rowY, width: iconWidth, height: rowHeight)
            let room = dismissPlacesButton.frame.minX - spacing - inset
            let buttonWidth = max(0, (room - spacing) / 2)
            _ = place([insertAtCursorButton, insertAtEndButton], from: inset, widths: [buttonWidth, buttonWidth])
        case nil:
            _ = place([microphoneButton, expandButton, discardButton], from: inset, widths: [iconWidth, iconWidth, iconWidth])
            let menuWidth = content.editsField ? 0 : Metrics.menuWidth * scale
            if !content.editsField {
                insertPlacesButton.frame = CGRect(x: trailing - menuWidth, y: rowY, width: menuWidth, height: rowHeight)
            }
            let insertWidth = Metrics.insertWidth * scale
            let insertMaxX = content.editsField ? trailing : trailing - menuWidth - 2 * scale
            insertButton.frame = CGRect(x: insertMaxX - insertWidth, y: rowY, width: insertWidth, height: rowHeight)
        }
    }

    private func applyContent() {
        textView.show(text: content.text, selection: content.selection, liveWords: content.liveWords, sizeScale: content.sizeScale)
        let isDictating = content.dictation != nil
        let question = isDictating ? nil : content.question
        for button in rowButtons {
            button.isHidden = true
        }
        statusLabel.isHidden = !isDictating
        waveformView.isHidden = !isDictating
        noticeLabel.isHidden = content.notice == nil
        noticeLabel.accessibilityLabel = content.notice
        questionLabel.isHidden = question != .discard
        if let status = content.dictation {
            microphoneButton.isHidden = false
            cancelDictationButton.isHidden = false
            let isListening = status == .listening
            microphoneButton.look = isListening ? .action : .special
            microphoneButton.setSymbol(isListening ? "stop.fill" : "mic.fill")
            microphoneButton.accessibilityLabel = isListening
                ? String(localized: "Stop dictation", comment: "VoiceOver label for the big button of the dictation-only keyboard while it records; tapping it stops recording and inserts the text.")
                : String(localized: "Dictate more", comment: "VoiceOver label for the microphone on the keyboard's draft, which dictates more text into the draft at its caret.")
            microphoneButton.isEnabled = isListening
            statusLabel.text = status.title
            statusLabel.textColor = status.isWarning ? .systemRed : KeyboardStyle.secondaryLabelColor
        } else {
            switch question {
            case .discard:
                keepButton.isHidden = false
                confirmDiscardButton.isHidden = false
            case .insertPlace:
                insertAtCursorButton.isHidden = false
                insertAtEndButton.isHidden = false
                dismissPlacesButton.isHidden = false
                insertAtCursorButton.isEnabled = content.canInsert
                insertAtEndButton.isEnabled = content.canInsert
            case nil:
                for button in [microphoneButton, expandButton, discardButton, insertButton] {
                    button.isHidden = false
                }
                insertPlacesButton.isHidden = content.editsField
                microphoneButton.look = .special
                microphoneButton.setSymbol("mic.fill")
                microphoneButton.isEnabled = true
                microphoneButton.accessibilityLabel = String(localized: "Dictate more", comment: "VoiceOver label for the microphone on the keyboard's draft, which dictates more text into the draft at its caret.")
                expandButton.setSymbol(content.isExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                expandButton.accessibilityLabel = content.isExpanded
                    ? String(localized: "Make draft smaller", comment: "VoiceOver label for the button that shrinks the keyboard's expanded draft back to its usual size.")
                    : String(localized: "Make draft bigger", comment: "VoiceOver label for the button that grows the keyboard's draft to nearly the whole screen.")
                discardButton.accessibilityLabel = content.editsField
                    ? String(localized: "Close without changes", comment: "VoiceOver label for the button on the keyboard's draft of a text field's text that closes it, leaving the text field as it was.")
                    : String(localized: "Discard draft", comment: "VoiceOver label for the button on the keyboard's draft that throws the draft away.")
                let title = content.editsField
                    ? String(localized: "Replace", comment: "Button on the keyboard's draft of a text field's text that puts the edited text back in the text field in place of the original.")
                    : String(localized: "Insert", comment: "Button on the keyboard's draft that inserts the draft into the text field at the cursor.")
                insertButton.setTitle(title)
                insertButton.accessibilityLabel = title
                insertButton.isEnabled = content.canInsert
                insertPlacesButton.isEnabled = content.canInsert
            }
        }
        applyMotion()
    }

    private func applyMotion() {
        let mode: KeyboardDictationWaveformView.Mode
        switch content.dictation {
        case .listening:
            mode = .listening
        case .transcribing:
            mode = .transcribing
        default:
            mode = .resting
        }
        waveformView.apply(mode: mode, level: mode == .listening ? level : 0)
    }

    private func applyColors() {
        questionLabel.textColor = KeyboardStyle.labelColor
    }

    private func configure(_ button: KeyboardDictationOnlyKeyButton, symbol: String?, label: String?, action: Selector) {
        button.setSymbol(symbol)
        button.setTitle(nil)
        button.accessibilityLabel = label
        button.accessibilityTraits = .button
        button.addTarget(self, action: action, for: .touchUpInside)
        addSubview(button)
    }

    private func configure(_ button: KeyboardDictationOnlyKeyButton, title: String, action: Selector) {
        configure(button, symbol: nil, label: title, action: action)
        button.setTitle(title)
    }

    @objc private func handleMicrophone() { onMicrophone?() }
    @objc private func handleCancelDictation() { onCancelDictation?() }
    @objc private func handleExpand() { onExpand?() }
    @objc private func handleDiscard() { onDiscard?() }
    @objc private func handleInsert() { onInsert?() }
    @objc private func handleInsertPlaces() { onInsertPlaces?() }
    @objc private func handleInsertAtCursor() { onInsertAtCursor?() }
    @objc private func handleInsertAtEnd() { onInsertAtEnd?() }
    @objc private func handleConfirmDiscard() { onConfirmDiscard?() }
    @objc private func handleDismissQuestion() { onDismissQuestion?() }

    @objc private func handleInsertLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began, !content.editsField, content.canInsert else { return }
        onInsertPlaces?()
    }
}

/// A short notice on the draft: a capsule of text over the bottom of the draft's text.
final class KeyboardDraftNoticeLabel: UILabel {
    private let padding = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)

    override init(frame: CGRect) {
        super.init(frame: frame)
        numberOfLines = 2
        textAlignment = .center
        textColor = .label
        backgroundColor = .secondarySystemBackground
        layer.cornerCurve = .continuous
        layer.cornerRadius = 10
        clipsToBounds = true
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: padding))
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let inner = super.sizeThatFits(CGSize(width: size.width - padding.left - padding.right, height: size.height))
        return CGSize(width: ceil(inner.width + padding.left + padding.right), height: ceil(inner.height + padding.top + padding.bottom))
    }
}

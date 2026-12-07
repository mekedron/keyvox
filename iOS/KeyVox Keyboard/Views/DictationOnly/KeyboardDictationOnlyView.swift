import UIKit

/// Full-Screen Dictation's panel, which covers the whole keyboard at the keyboard's height while a
/// dictation of the toolbar's microphone runs, in a solid fill so nothing behind it shows through.
/// The status sits at the top; on one line over waves that follow the voice sit cancel, the big
/// stop button, which sends the text to the draft, and ✓, which inserts it into the field, the
/// two small circles on either side; under them the latest lines of the words recorded so far;
/// and along the bottom a row with the globe where the keyboard must show one, space, delete, and
/// return. While dictating, a key of the row ends the dictation as ✓ does and acts once the text
/// is in.
///
/// Every measurement follows the panel's height, so it fits the keyboard upright, on its side,
/// under Display Zoom, and on iPad.
final class KeyboardDictationOnlyView: UIView {
    /// What the view shows, set as a whole by the controller on each UI update.
    struct Content: Equatable {
        var status: KeyboardDictationOnlyStatus = .starting
        var showsCancel = false
        /// Whether ✓ shows, while recording.
        var showsInsert = false
        var showsNextKeyboardKey = false
        var returnKey = KeyboardReturnKeyStyle.standard
        var isReturnKeyEnabled = true
        var sizeScale: CGFloat = 1
    }

    private enum Metrics {
        static let horizontalInset: CGFloat = 6
        static let topInset: CGFloat = 8
        static let bottomInset: CGFloat = 4
        static let statusHeight: CGFloat = 20
        static let gap: CGFloat = 6
        static let keySpacing: CGFloat = KeyboardStyle.keySpacing
        static let sideKeyWidth: CGFloat = 52
        static let returnKeyWidth: CGFloat = 76
        static let previewFontSize: CGFloat = 17
        static let statusFontSize: CGFloat = 14
        /// The microphone symbol's size against the microphone's diameter.
        static let microphoneSymbolRatio: CGFloat = 0.38
        /// The cancel symbol's size against the cancel button's diameter.
        static let cancelSymbolRatio: CGFloat = 0.36
        /// How much bigger the microphone grows at the loudest voice.
        static let microphoneLevelGrowth: CGFloat = 0.1
    }

    var onMicrophone: (() -> Void)?
    var onCancel: (() -> Void)?
    var onInsert: (() -> Void)?
    var onSpace: (() -> Void)?
    var onReturn: (() -> Void)?
    var onDeleteBegan: (() -> Void)?
    var onDeleteEnded: (() -> Void)?

    /// The controller sends this key's touches to the system's keyboard switcher.
    let nextKeyboardKey = KeyboardDictationOnlyKeyButton(look: .special)

    private let statusLabel = UILabel()
    private let cancelButton = UIControl()
    private let cancelImageView = UIImageView()
    private let insertButton = UIControl()
    private let insertImageView = UIImageView()
    private let waveformView = KeyboardDictationWaveformView()
    private let microphoneButton = UIControl()
    private let microphoneImageView = UIImageView()
    private let activityIndicator = UIActivityIndicatorView(style: .medium)
    private let previewLabel = UILabel()
    private let spaceKey = KeyboardDictationOnlyKeyButton(look: .character)
    private let deleteKey = KeyboardDictationOnlyKeyButton(look: .special)
    private let returnKey = KeyboardDictationOnlyKeyButton(look: .special)

    private(set) var content = Content()
    private var livePreview = ""
    private var level: CGFloat = 0
    /// How many lines of words fit under the microphone, from the last layout.
    private var previewLineCount = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        configureSubviews()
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

    /// The cancel button's frame, for tests of the layout.
    var cancelFrame: CGRect { cancelButton.frame }
    /// ✓'s frame, for tests of the layout.
    var insertFrame: CGRect { insertButton.frame }
    var showsInsertButton: Bool { !insertButton.isHidden }
    /// The stop button's frame without its growth with the voice, for tests of the layout.
    var microphoneFrame: CGRect {
        let center = microphoneButton.center
        let size = microphoneButton.bounds.size
        return CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
    }

    /// The keys along the bottom that show, from the leading edge.
    var visibleRowKeys: [UIView] {
        [nextKeyboardKey, spaceKey, deleteKey, returnKey].filter { !$0.isHidden }
    }

    func apply(_ content: Content) {
        guard content != self.content else { return }
        let statusChanged = content.status != self.content.status
        let layoutChanged = content.showsNextKeyboardKey != self.content.showsNextKeyboardKey
            || content.sizeScale != self.content.sizeScale
        self.content = content
        if statusChanged, !content.status.showsLivePreview {
            livePreview = ""
        }
        applyContent()
        if layoutChanged {
            setNeedsLayout()
        }
    }

    /// Shows the words recorded so far while listening or transcribing.
    func applyLivePreview(_ text: String?) {
        let text = content.status.showsLivePreview ? (text ?? "") : ""
        guard text != livePreview else { return }
        livePreview = text
        applyPreviewText()
    }

    /// Moves the waves and the microphone with the voice, once per screen frame while dictating.
    func applyTimelineState(_ state: AudioIndicatorTimelineState) {
        level = state.displayedLevel
        applyMotion()
    }

    private func configureSubviews() {
        statusLabel.textAlignment = .center
        statusLabel.adjustsFontSizeToFitWidth = true
        statusLabel.minimumScaleFactor = 0.75

        cancelButton.isAccessibilityElement = true
        cancelButton.accessibilityTraits = .button
        cancelButton.accessibilityLabel = String(localized: "Cancel recording", comment: "VoiceOver label for the keyboard button that cancels dictation.")
        cancelButton.layer.cornerCurve = .circular
        cancelButton.addTarget(self, action: #selector(handleCancel), for: .touchUpInside)
        cancelButton.addTarget(self, action: #selector(handleCancelHighlight), for: [.touchDown, .touchDragEnter, .touchUpInside, .touchUpOutside, .touchDragExit, .touchCancel])
        cancelImageView.image = UIImage(systemName: "xmark")
        cancelImageView.contentMode = .center
        cancelImageView.isUserInteractionEnabled = false
        cancelButton.addSubview(cancelImageView)

        insertButton.isAccessibilityElement = true
        insertButton.accessibilityTraits = .button
        insertButton.accessibilityLabel = String(localized: "Stop and edit in draft", comment: "VoiceOver label for the small draft button beside the big stop button on the keyboard's dictation panel; tapping it stops recording and puts the text in the keyboard's draft to fix before inserting it.")
        insertButton.layer.cornerCurve = .circular
        insertButton.addTarget(self, action: #selector(handleInsert), for: .touchUpInside)
        insertButton.addTarget(self, action: #selector(handleInsertHighlight), for: [.touchDown, .touchDragEnter, .touchUpInside, .touchUpOutside, .touchDragExit, .touchCancel])
        insertImageView.image = UIImage(systemName: "square.and.pencil")
        insertImageView.contentMode = .center
        insertImageView.isUserInteractionEnabled = false
        insertButton.addSubview(insertImageView)

        microphoneButton.isAccessibilityElement = true
        microphoneButton.accessibilityTraits = .button
        microphoneButton.layer.cornerCurve = .circular
        microphoneButton.addTarget(self, action: #selector(handleMicrophone), for: .touchUpInside)
        microphoneButton.addTarget(self, action: #selector(handleMicrophoneHighlight), for: [.touchDown, .touchDragEnter])
        microphoneButton.addTarget(self, action: #selector(handleMicrophoneHighlight), for: [.touchUpInside, .touchUpOutside, .touchDragExit, .touchCancel])
        microphoneImageView.contentMode = .center
        microphoneImageView.isUserInteractionEnabled = false
        activityIndicator.hidesWhenStopped = true
        activityIndicator.isUserInteractionEnabled = false
        microphoneButton.addSubview(microphoneImageView)
        microphoneButton.addSubview(activityIndicator)

        previewLabel.textAlignment = .center
        previewLabel.lineBreakMode = .byWordWrapping
        previewLabel.isUserInteractionEnabled = false

        nextKeyboardKey.setSymbol("globe")
        nextKeyboardKey.accessibilityLabel = KeyboardKeyModel(kind: .nextKeyboard, widthUnits: 1).accessibilityLabel
        spaceKey.accessibilityLabel = KeyboardKeyModel(kind: .space, widthUnits: 1).accessibilityLabel
        spaceKey.addTarget(self, action: #selector(handleSpace), for: .touchUpInside)
        deleteKey.setSymbol("delete.left")
        deleteKey.accessibilityLabel = KeyboardKeyModel(kind: .delete, widthUnits: 1).accessibilityLabel
        deleteKey.addTarget(self, action: #selector(handleDeleteBegan), for: .touchDown)
        deleteKey.addTarget(self, action: #selector(handleDeleteEnded), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        returnKey.addTarget(self, action: #selector(handleReturn), for: .touchUpInside)

        for view in [waveformView, statusLabel, microphoneButton, cancelButton, insertButton, previewLabel, nextKeyboardKey, spaceKey, deleteKey, returnKey] as [UIView] {
            addSubview(view)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = content.sizeScale
        let inset = Metrics.horizontalInset * scale
        let width = bounds.width
        let gap = Metrics.gap * scale

        // The row of keys along the bottom: the globe where the keyboard must show one, space,
        // delete, and return.
        let rowHeight = KeyboardDictationOnlyLayout.keyRowHeight(height: bounds.height / scale) * scale
        let rowY = bounds.maxY - Metrics.bottomInset * scale - rowHeight
        let spacing = Metrics.keySpacing * scale
        let sideKeyWidth = Metrics.sideKeyWidth * scale
        let returnKeyWidth = Metrics.returnKeyWidth * scale
        var x = inset
        nextKeyboardKey.isHidden = !content.showsNextKeyboardKey
        if content.showsNextKeyboardKey {
            nextKeyboardKey.frame = CGRect(x: x, y: rowY, width: sideKeyWidth, height: rowHeight)
            x += sideKeyWidth + spacing
        }
        let returnX = width - inset - returnKeyWidth
        let deleteX = returnX - spacing - sideKeyWidth
        returnKey.frame = CGRect(x: returnX, y: rowY, width: returnKeyWidth, height: rowHeight)
        deleteKey.frame = CGRect(x: deleteX, y: rowY, width: sideKeyWidth, height: rowHeight)
        spaceKey.frame = CGRect(x: x, y: rowY, width: max(0, deleteX - spacing - x), height: rowHeight)
        let bottom = rowY - gap

        // The status along the top.
        let statusY = Metrics.topInset * scale
        let statusHeight = Metrics.statusHeight * scale
        statusLabel.frame = CGRect(x: inset * 2, y: statusY, width: max(0, width - inset * 4), height: statusHeight)
        statusLabel.font = .systemFont(ofSize: Metrics.statusFontSize * scale, weight: .semibold)

        // The stop button with cancel on its left, and the latest lines of words under it,
        // centered in the room between.
        let top = statusY + statusHeight + gap
        let room = max(0, bottom - top)
        let previewFont = UIFont.systemFont(ofSize: Metrics.previewFontSize * scale, weight: .regular)
        let diameter = KeyboardDictationOnlyLayout.microphoneDiameter(room: room / scale) * scale
        previewLineCount = KeyboardDictationOnlyLayout.previewLineCount(
            room: max(0, room - diameter - gap),
            lineHeight: previewFont.lineHeight
        )
        let previewHeight = ceil(previewFont.lineHeight * CGFloat(previewLineCount))
        let contentHeight = diameter + gap + previewHeight
        let microphoneY = top + max(0, (room - contentHeight) / 2)
        let microphoneFrame = CGRect(x: (width - diameter) / 2, y: microphoneY, width: diameter, height: diameter)
        // The transform grows the microphone with the voice; its frame is set without it.
        let transform = microphoneButton.transform
        microphoneButton.transform = .identity
        microphoneButton.frame = microphoneFrame
        microphoneButton.transform = transform
        microphoneButton.layer.cornerRadius = diameter / 2
        microphoneImageView.frame = microphoneButton.bounds
        activityIndicator.center = CGPoint(x: diameter / 2, y: diameter / 2)
        microphoneImageView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(
            pointSize: diameter * Metrics.microphoneSymbolRatio,
            weight: .semibold
        )

        let unscaledDiameter = diameter / scale
        let cancelDiameter = KeyboardDictationOnlyLayout.cancelDiameter(microphoneDiameter: unscaledDiameter) * scale
        let cancelGap = KeyboardDictationOnlyLayout.cancelGap(microphoneDiameter: unscaledDiameter) * scale
        cancelButton.frame = CGRect(
            x: max(inset, microphoneFrame.minX - cancelGap - cancelDiameter),
            y: microphoneFrame.midY - cancelDiameter / 2,
            width: cancelDiameter,
            height: cancelDiameter
        )
        cancelButton.layer.cornerRadius = cancelDiameter / 2
        cancelImageView.frame = cancelButton.bounds
        cancelImageView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(
            pointSize: cancelDiameter * Metrics.cancelSymbolRatio,
            weight: .bold
        )
        insertButton.frame = CGRect(
            x: min(width - inset - cancelDiameter, microphoneFrame.maxX + cancelGap),
            y: microphoneFrame.midY - cancelDiameter / 2,
            width: cancelDiameter,
            height: cancelDiameter
        )
        insertButton.layer.cornerRadius = cancelDiameter / 2
        insertImageView.frame = insertButton.bounds
        insertImageView.preferredSymbolConfiguration = cancelImageView.preferredSymbolConfiguration

        waveformView.frame = CGRect(
            x: inset,
            y: microphoneFrame.midY - diameter * 0.75,
            width: width - inset * 2,
            height: diameter * 1.5
        )
        previewLabel.font = previewFont
        previewLabel.numberOfLines = max(previewLineCount, 1)
        previewLabel.frame = CGRect(
            x: inset * 3,
            y: microphoneFrame.maxY + gap,
            width: max(0, width - inset * 6),
            height: previewHeight
        )
        applyPreviewText()
    }

    private func applyContent() {
        let status = content.status
        statusLabel.text = status.title
        statusLabel.textColor = status.isWarning ? .systemRed : KeyboardStyle.secondaryLabelColor
        cancelButton.isHidden = !content.showsCancel
        insertButton.isHidden = !content.showsInsert

        microphoneButton.alpha = microphoneRestingAlpha
        if status == .listening {
            microphoneImageView.image = UIImage(systemName: "stop.fill")
            microphoneButton.accessibilityLabel = String(localized: "Stop and insert", comment: "VoiceOver label for the big stop button on the keyboard's dictation panel while it records; tapping it stops recording and inserts the text into the text field at the cursor.")
        } else {
            microphoneImageView.image = UIImage(systemName: "mic.fill")
            microphoneButton.accessibilityLabel = String(localized: "Dictate", comment: "VoiceOver label for the big microphone button of the dictation-only keyboard, which starts dictating.")
        }
        let isBusy = status == .transcribing || status == .starting
        microphoneImageView.isHidden = isBusy
        if isBusy {
            activityIndicator.startAnimating()
        } else {
            activityIndicator.stopAnimating()
        }

        let returnStyle = content.returnKey
        returnKey.look = returnStyle.isAction ? .action : .special
        returnKey.setSymbol(returnStyle.systemImageName ?? "return.left")
        returnKey.accessibilityLabel = returnStyle.accessibilityLabel
        returnKey.isEnabled = content.isReturnKeyEnabled

        applyPreviewText()
        applyMotion()
    }

    /// The latest lines of the words recorded so far that fit under the microphone.
    private func applyPreviewText() {
        guard !livePreview.isEmpty, previewLineCount > 0 else {
            previewLabel.text = nil
            previewLabel.accessibilityLabel = nil
            return
        }
        previewLabel.text = KeyboardDictationPreviewText.latestLines(
            of: livePreview,
            width: previewLabel.bounds.width,
            lineCount: previewLineCount,
            font: previewLabel.font
        )
        previewLabel.textColor = content.status == .transcribing
            ? KeyboardStyle.secondaryLabelColor
            : KeyboardStyle.labelColor
        previewLabel.accessibilityLabel = livePreview
    }

    private func applyMotion() {
        let mode: KeyboardDictationWaveformView.Mode
        switch content.status {
        case .listening:
            mode = .listening
        case .transcribing:
            mode = .transcribing
        default:
            mode = .resting
        }
        waveformView.apply(mode: mode, level: mode == .listening ? level : 0)
        let growth = mode == .listening ? 1 + Metrics.microphoneLevelGrowth * min(max(level, 0), 1) : 1
        microphoneButton.transform = CGAffineTransform(scaleX: growth, y: growth)
    }

    private func applyColors() {
        backgroundColor = KeyboardStyle.dictationPanelBackgroundColor
        microphoneButton.backgroundColor = KeyboardStyle.microphoneBackgroundColor
        microphoneImageView.tintColor = KeyboardStyle.microphoneForegroundColor
        activityIndicator.color = KeyboardStyle.microphoneForegroundColor
        cancelButton.backgroundColor = KeyboardStyle.microphoneBackgroundColor
        cancelImageView.tintColor = KeyboardStyle.cancelButtonIconColor
        insertButton.backgroundColor = KeyboardStyle.microphoneBackgroundColor
        insertImageView.tintColor = KeyboardStyle.insertButtonIconColor
    }

    @objc private func handleMicrophone() {
        onMicrophone?()
    }

    @objc private func handleMicrophoneHighlight() {
        microphoneButton.alpha = microphoneButton.isHighlighted ? 0.75 : microphoneRestingAlpha
    }

    @objc private func handleCancelHighlight() {
        cancelButton.alpha = cancelButton.isHighlighted ? 0.6 : 1
    }

    /// Faded after a dictation that could not start.
    private var microphoneRestingAlpha: CGFloat {
        content.status.isWarning ? 0.45 : 1
    }

    @objc private func handleCancel() {
        onCancel?()
    }

    @objc private func handleInsert() {
        onInsert?()
    }

    @objc private func handleInsertHighlight() {
        insertButton.alpha = insertButton.isHighlighted ? 0.6 : 1
    }

    @objc private func handleSpace() {
        onSpace?()
    }

    @objc private func handleReturn() {
        onReturn?()
    }

    @objc private func handleDeleteBegan() {
        onDeleteBegan?()
    }

    @objc private func handleDeleteEnded() {
        onDeleteEnded?()
    }
}

/// The words recorded so far as the panel shows them: the latest lines that fit, starting at a
/// word, with an ellipsis where earlier words were left out.
enum KeyboardDictationPreviewText {
    static let ellipsis = "\u{2026}"

    static func latestLines(of text: String, width: CGFloat, lineCount: Int, font: UIFont) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        guard !text.isEmpty, width > 0, lineCount > 0 else { return text }
        let maximumHeight = ceil(font.lineHeight * CGFloat(lineCount)) + 1
        func fits(_ candidate: String) -> Bool {
            let rect = (candidate as NSString).boundingRect(
                with: CGSize(width: width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin],
                attributes: [.font: font],
                context: nil
            )
            return ceil(rect.height) <= maximumHeight
        }
        if fits(text) {
            return text
        }
        // The earliest word the rest of the text fits from.
        let wordStarts = text.indices.filter { index in
            index != text.startIndex && text[text.index(before: index)] == " " && text[index] != " "
        }
        var low = 0
        var high = wordStarts.count - 1
        var best: String?
        while low <= high {
            let middle = (low + high) / 2
            let candidate = ellipsis + text[wordStarts[middle]...]
            if fits(candidate) {
                best = candidate
                high = middle - 1
            } else {
                low = middle + 1
            }
        }
        if let best {
            return best
        }
        // The last word alone is too long: its end, as much as fits.
        var count = text.count
        var lowCount = 0
        while lowCount < count {
            let middle = (lowCount + count + 1) / 2
            if fits(ellipsis + text.suffix(middle)) {
                lowCount = middle
            } else {
                count = middle - 1
            }
        }
        return ellipsis + text.suffix(lowCount)
    }
}

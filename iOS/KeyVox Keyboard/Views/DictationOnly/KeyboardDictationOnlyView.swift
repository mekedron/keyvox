import UIKit

/// Full-Screen Dictation's panel, which covers the whole keyboard at the keyboard's height. The
/// status sits at the top, one big microphone sits over waves that follow the voice, and under it
/// the latest lines of the words recorded so far.
///
/// - While a dictation runs (`Mode.session`) it shows only cancel, the stop button, the waves,
///   the status, and the words, with the globe where the keyboard must show one: no key edits the
///   text while the dictation does.
/// - As the dictation screen (`Mode.home`) a row of keys along the bottom holds the key that
///   brings back the keyboard, the globe where the keyboard shows it, space, delete, and return.
///
/// Every measurement follows the panel's height, so it fits the keyboard upright, on its side,
/// under Display Zoom, and on iPad.
final class KeyboardDictationOnlyView: UIView {
    enum Mode: Equatable {
        case home
        case session
    }

    /// What the view shows, set as a whole by the controller on each UI update.
    struct Content: Equatable {
        var mode = Mode.home
        var status: KeyboardDictationOnlyStatus = .ready
        var isMicrophoneEnabled = true
        var showsCancel = false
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
        static let cancelSize: CGFloat = KeyboardStyle.cancelButtonSize
        static let previewFontSize: CGFloat = 17
        static let statusFontSize: CGFloat = 14
        /// The microphone symbol's size against the microphone's diameter.
        static let microphoneSymbolRatio: CGFloat = 0.38
        /// How much bigger the microphone grows at the loudest voice.
        static let microphoneLevelGrowth: CGFloat = 0.1
    }

    var onMicrophone: (() -> Void)?
    var onShowKeyboard: (() -> Void)?
    var onCancel: (() -> Void)?
    var onSpace: (() -> Void)?
    var onReturn: (() -> Void)?
    var onDeleteBegan: (() -> Void)?
    var onDeleteEnded: (() -> Void)?

    /// The controller sends this key's touches to the system's keyboard switcher.
    let nextKeyboardKey = KeyboardDictationOnlyKeyButton(look: .special)

    private let statusLabel = UILabel()
    private let cancelButton = KeyboardCancelButton()
    private let waveformView = KeyboardDictationWaveformView()
    private let microphoneButton = UIControl()
    private let microphoneImageView = UIImageView()
    private let activityIndicator = UIActivityIndicatorView(style: .medium)
    private let previewLabel = UILabel()
    private let keyboardKey = KeyboardDictationOnlyKeyButton(look: .special)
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
        // Touches land only where something is drawn; the clear-but-touchable fill keeps taps
        // between the controls from falling through to the host.
        backgroundColor = KeyboardStyle.touchableClearColor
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

    func apply(_ content: Content) {
        guard content != self.content else { return }
        let statusChanged = content.status != self.content.status
        let layoutChanged = content.mode != self.content.mode
            || content.showsNextKeyboardKey != self.content.showsNextKeyboardKey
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

        cancelButton.translatesAutoresizingMaskIntoConstraints = true
        cancelButton.addTarget(self, action: #selector(handleCancel), for: .touchUpInside)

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

        keyboardKey.setSymbol("keyboard")
        keyboardKey.accessibilityLabel = String(localized: "Show keyboard", comment: "VoiceOver label for the key on the dictation screen of the keyboard that brings back the keyboard's letter keys.")
        keyboardKey.addTarget(self, action: #selector(handleShowKeyboard), for: .touchUpInside)
        nextKeyboardKey.setSymbol("globe")
        nextKeyboardKey.accessibilityLabel = KeyboardKeyModel(kind: .nextKeyboard, widthUnits: 1).accessibilityLabel
        spaceKey.accessibilityLabel = KeyboardKeyModel(kind: .space, widthUnits: 1).accessibilityLabel
        spaceKey.addTarget(self, action: #selector(handleSpace), for: .touchUpInside)
        deleteKey.setSymbol("delete.left")
        deleteKey.accessibilityLabel = KeyboardKeyModel(kind: .delete, widthUnits: 1).accessibilityLabel
        deleteKey.addTarget(self, action: #selector(handleDeleteBegan), for: .touchDown)
        deleteKey.addTarget(self, action: #selector(handleDeleteEnded), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        returnKey.addTarget(self, action: #selector(handleReturn), for: .touchUpInside)

        for view in [waveformView, statusLabel, cancelButton, microphoneButton, previewLabel, keyboardKey, nextKeyboardKey, spaceKey, deleteKey, returnKey] as [UIView] {
            addSubview(view)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = content.sizeScale
        let isSession = content.mode == .session
        let inset = Metrics.horizontalInset * scale
        let width = bounds.width
        let gap = Metrics.gap * scale

        // The row of keys along the bottom: all of them on the dictation screen, only the globe,
        // where the keyboard must show one, while dictating.
        let rowHeight = KeyboardDictationOnlyLayout.keyRowHeight(height: bounds.height / scale) * scale
        let rowY = bounds.maxY - Metrics.bottomInset * scale - rowHeight
        let spacing = Metrics.keySpacing * scale
        let sideKeyWidth = Metrics.sideKeyWidth * scale
        let returnKeyWidth = Metrics.returnKeyWidth * scale
        var x = inset
        for key in [keyboardKey, spaceKey, deleteKey, returnKey] {
            key.isHidden = isSession
        }
        if !isSession {
            keyboardKey.frame = CGRect(x: x, y: rowY, width: sideKeyWidth, height: rowHeight)
            x += sideKeyWidth + spacing
        }
        nextKeyboardKey.isHidden = !content.showsNextKeyboardKey
        if content.showsNextKeyboardKey {
            nextKeyboardKey.frame = CGRect(x: x, y: rowY, width: sideKeyWidth, height: rowHeight)
            x += sideKeyWidth + spacing
        }
        if !isSession {
            let returnX = width - inset - returnKeyWidth
            let deleteX = returnX - spacing - sideKeyWidth
            returnKey.frame = CGRect(x: returnX, y: rowY, width: returnKeyWidth, height: rowHeight)
            deleteKey.frame = CGRect(x: deleteX, y: rowY, width: sideKeyWidth, height: rowHeight)
            spaceKey.frame = CGRect(x: x, y: rowY, width: max(0, deleteX - spacing - x), height: rowHeight)
        }
        let showsKeyRow = !isSession || content.showsNextKeyboardKey
        let bottom = showsKeyRow ? rowY - gap : bounds.maxY - Metrics.bottomInset * scale

        // The status along the top, with cancel at its leading edge while dictating.
        let statusY = Metrics.topInset * scale
        let statusHeight = Metrics.statusHeight * scale
        let cancelSize = Metrics.cancelSize * scale
        cancelButton.frame = CGRect(
            x: inset + 4 * scale,
            y: statusY + (statusHeight - cancelSize) / 2,
            width: cancelSize,
            height: cancelSize
        )
        let statusInset = inset + cancelSize + 12 * scale
        statusLabel.frame = CGRect(x: statusInset, y: statusY, width: max(0, width - statusInset * 2), height: statusHeight)
        statusLabel.font = .systemFont(ofSize: Metrics.statusFontSize * scale, weight: .semibold)

        // The microphone, and while dictating the latest lines of words under it, centered in the
        // room between.
        let top = statusY + statusHeight + gap
        let room = max(0, bottom - top)
        let previewFont = UIFont.systemFont(ofSize: Metrics.previewFontSize * scale, weight: .regular)
        let diameter = KeyboardDictationOnlyLayout.microphoneDiameter(room: room / scale) * scale
        if isSession {
            previewLineCount = KeyboardDictationOnlyLayout.previewLineCount(
                room: max(0, room - diameter - gap),
                lineHeight: previewFont.lineHeight
            )
        } else {
            previewLineCount = 0
        }
        let previewHeight = ceil(previewFont.lineHeight * CGFloat(previewLineCount))
        let contentHeight = diameter + (previewLineCount > 0 ? gap + previewHeight : 0)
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
        waveformView.frame = CGRect(
            x: inset,
            y: microphoneFrame.midY - diameter * 0.75,
            width: width - inset * 2,
            height: diameter * 1.5
        )
        previewLabel.font = previewFont
        previewLabel.numberOfLines = max(previewLineCount, 1)
        previewLabel.isHidden = previewLineCount == 0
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

        microphoneButton.isEnabled = content.isMicrophoneEnabled
        microphoneButton.alpha = microphoneRestingAlpha
        let symbolName: String
        switch status {
        case .listening:
            symbolName = "stop.fill"
            microphoneButton.accessibilityLabel = String(localized: "Stop dictation", comment: "VoiceOver label for the big button of the dictation-only keyboard while it records; tapping it stops recording and inserts the text.")
        case .speaking:
            symbolName = "speaker.wave.2.fill"
            microphoneButton.accessibilityLabel = String(localized: "Pause speaking", comment: "VoiceOver label for the big button of the dictation-only keyboard while KeyVox reads copied text aloud.")
        default:
            symbolName = "mic.fill"
            microphoneButton.accessibilityLabel = String(localized: "Dictate", comment: "VoiceOver label for the big microphone button of the dictation-only keyboard, which starts dictating.")
        }
        microphoneImageView.image = UIImage(systemName: symbolName)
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
        microphoneButton.backgroundColor = KeyboardStyle.microphoneBackgroundColor
        microphoneImageView.tintColor = KeyboardStyle.microphoneForegroundColor
        activityIndicator.color = KeyboardStyle.microphoneForegroundColor
    }

    @objc private func handleMicrophone() {
        onMicrophone?()
    }

    @objc private func handleMicrophoneHighlight() {
        microphoneButton.alpha = microphoneButton.isHighlighted ? 0.75 : microphoneRestingAlpha
    }

    /// Faded while dictation cannot run.
    private var microphoneRestingAlpha: CGFloat {
        content.isMicrophoneEnabled && !content.status.isWarning ? 1 : 0.45
    }

    @objc private func handleShowKeyboard() {
        onShowKeyboard?()
    }

    @objc private func handleCancel() {
        onCancel?()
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

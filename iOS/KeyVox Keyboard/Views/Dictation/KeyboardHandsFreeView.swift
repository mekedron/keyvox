import UIKit

/// Hands-free dictation's panel, which covers the whole keyboard at its height in a solid fill.
/// The status sits at the top, with the globe at the top left where the keyboard must show one and
/// Copy at the top right. On one line over waves that follow the voice: the round cancel button on
/// the left, the big center button, and the round button on the right. While listening the center
/// button stops and inserts and the right one pauses; while paused the center one resumes and the
/// right one stops and inserts. The latest lines of the words so far sit under them.
///
/// Every measurement follows the panel's height, so it fits the keyboard upright, on its side,
/// under Display Zoom, and on iPad.
final class KeyboardHandsFreeView: UIView {
    enum Phase: Equatable {
        case starting
        case listening
        case paused
        case transcribing
    }

    /// What the view shows, set as a whole by the controller on each UI update.
    struct Content: Equatable {
        var phase = Phase.starting
        var showsNextKeyboardKey = false
        var sizeScale: CGFloat = 1
    }

    private enum Metrics {
        static let inset: CGFloat = 8
        static let topInset: CGFloat = 8
        static let topRowHeight: CGFloat = 32
        static let gap: CGFloat = 8
        static let statusFontSize: CGFloat = 14
        static let previewFontSize: CGFloat = 17
        static let largestCenterDiameter: CGFloat = 84
        static let smallestCenterDiameter: CGFloat = 44
        static let smallestSideDiameter: CGFloat = 34
        static let maximumPreviewLineCount = 4
        static let centerSymbolRatio: CGFloat = 0.38
        static let sideSymbolRatio: CGFloat = 0.36
        /// How much bigger the center button grows at the loudest voice.
        static let centerLevelGrowth: CGFloat = 0.1
    }

    var onCancel: (() -> Void)?
    var onStop: (() -> Void)?
    var onPause: (() -> Void)?
    var onResume: (() -> Void)?
    var onCopy: (() -> Void)?

    /// The controller sends this key's touches to the system's keyboard switcher.
    let nextKeyboardKey = UIButton(type: .system)

    private let statusLabel = UILabel()
    private let copyButton = UIButton(type: .system)
    private let waveformView = KeyboardDictationWaveformView()
    private let cancelButton = KeyboardRoundButton()
    private let centerButton = KeyboardRoundButton()
    private let trailingButton = KeyboardRoundButton()
    private let activityIndicator = UIActivityIndicatorView(style: .medium)
    private let previewLabel = UILabel()

    private(set) var content = Content()
    private var livePreview = ""
    private var level: CGFloat = 0
    /// How many lines of words fit under the buttons, from the last layout.
    private var previewLineCount = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityViewIsModal = true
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
        let layoutChanged = content.showsNextKeyboardKey != self.content.showsNextKeyboardKey
            || content.sizeScale != self.content.sizeScale
        self.content = content
        applyContent()
        if layoutChanged {
            setNeedsLayout()
        }
    }

    /// Shows the words recorded so far.
    func applyLivePreview(_ text: String) {
        guard text != livePreview else { return }
        livePreview = text
        applyPreviewText()
    }

    /// Moves the waves and the center button with the voice, once per screen frame.
    func applyLevel(_ level: CGFloat) {
        self.level = level
        applyMotion()
    }

    // MARK: - For tests

    var centerSymbolName: String? { centerButton.symbolName }
    var trailingSymbolName: String? { trailingButton.symbolName }
    var showsTrailingButton: Bool { !trailingButton.isHidden }
    var showsCopyButton: Bool { !copyButton.isHidden }

    func tapCenter() { handleCenter() }
    func tapTrailing() { handleTrailing() }

    // MARK: - Layout

    private func configureSubviews() {
        statusLabel.textAlignment = .center
        statusLabel.adjustsFontSizeToFitWidth = true
        statusLabel.minimumScaleFactor = 0.75

        nextKeyboardKey.setImage(UIImage(systemName: "globe"), for: .normal)
        nextKeyboardKey.accessibilityLabel = KeyboardKeyModel(kind: .nextKeyboard, widthUnits: 1).accessibilityLabel

        var copyConfiguration = UIButton.Configuration.plain()
        copyConfiguration.image = UIImage(systemName: "doc.on.doc")
        copyConfiguration.imagePadding = 4
        copyConfiguration.title = String(localized: "Copy", comment: "Small button on the keyboard's hands-free dictation panel that stops recording and copies the text to the clipboard instead of inserting it.")
        copyConfiguration.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8)
        copyButton.configuration = copyConfiguration
        copyButton.backgroundColor = KeyboardStyle.touchableClearColor
        copyButton.accessibilityLabel = String(localized: "Stop and copy", comment: "VoiceOver label for the Copy button on the keyboard's hands-free dictation panel, which stops recording and copies the text to the clipboard instead of inserting it.")
        copyButton.addTarget(self, action: #selector(handleCopy), for: .touchUpInside)

        cancelButton.symbolName = "xmark"
        cancelButton.accessibilityLabel = String(localized: "Cancel recording", comment: "VoiceOver label for the keyboard button that cancels dictation.")
        cancelButton.addTarget(self, action: #selector(handleCancel), for: .touchUpInside)
        centerButton.addTarget(self, action: #selector(handleCenter), for: .touchUpInside)
        trailingButton.addTarget(self, action: #selector(handleTrailing), for: .touchUpInside)

        activityIndicator.hidesWhenStopped = true
        activityIndicator.isUserInteractionEnabled = false
        centerButton.addSubview(activityIndicator)

        previewLabel.textAlignment = .center
        previewLabel.lineBreakMode = .byWordWrapping
        previewLabel.isUserInteractionEnabled = false

        for view in [waveformView, statusLabel, nextKeyboardKey, copyButton, cancelButton, centerButton, trailingButton, previewLabel] as [UIView] {
            addSubview(view)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = content.sizeScale
        let inset = Metrics.inset * scale
        let width = bounds.width
        let gap = Metrics.gap * scale

        // The top row: the globe, the status, and Copy.
        let topY = Metrics.topInset * scale
        let topHeight = Metrics.topRowHeight * scale
        nextKeyboardKey.isHidden = !content.showsNextKeyboardKey
        nextKeyboardKey.frame = CGRect(x: inset, y: topY, width: topHeight * 1.4, height: topHeight)
        let copySize = copyButton.sizeThatFits(CGSize(width: width / 3, height: topHeight))
        copyButton.frame = CGRect(
            x: width - inset - copySize.width,
            y: topY,
            width: copySize.width,
            height: topHeight
        )
        let statusInset = max(copySize.width, topHeight * 1.4) + inset * 2
        statusLabel.frame = CGRect(x: statusInset, y: topY, width: max(0, width - statusInset * 2), height: topHeight)
        statusLabel.font = .systemFont(ofSize: Metrics.statusFontSize * scale, weight: .semibold)

        // The buttons, with the latest lines of words under them, centered in the room below.
        let top = topY + topHeight + gap
        let room = max(0, bounds.height - top - inset)
        let previewFont = UIFont.systemFont(ofSize: Metrics.previewFontSize * scale, weight: .regular)
        let diameter = min(max(room / scale * 0.45, Metrics.smallestCenterDiameter), Metrics.largestCenterDiameter) * scale
        previewLineCount = min(
            max(Int(max(0, room - diameter - gap) / previewFont.lineHeight), 1),
            Metrics.maximumPreviewLineCount
        )
        let previewHeight = ceil(previewFont.lineHeight * CGFloat(previewLineCount))
        let contentHeight = diameter + gap + previewHeight
        let centerY = top + max(0, (room - contentHeight) / 2) + diameter / 2

        // The transform grows the center button with the voice; its frame is set without it.
        let transform = centerButton.transform
        centerButton.transform = .identity
        centerButton.frame = CGRect(x: (width - diameter) / 2, y: centerY - diameter / 2, width: diameter, height: diameter)
        centerButton.transform = transform
        centerButton.symbolPointSize = diameter * Metrics.centerSymbolRatio
        activityIndicator.center = CGPoint(x: diameter / 2, y: diameter / 2)

        let sideDiameter = max(diameter * 0.55, Metrics.smallestSideDiameter * scale)
        let sideGap = max(diameter * 0.45, 18 * scale)
        cancelButton.frame = CGRect(
            x: max(inset, centerButton.center.x - diameter / 2 - sideGap - sideDiameter),
            y: centerY - sideDiameter / 2,
            width: sideDiameter,
            height: sideDiameter
        )
        trailingButton.frame = CGRect(
            x: min(width - inset - sideDiameter, centerButton.center.x + diameter / 2 + sideGap),
            y: centerY - sideDiameter / 2,
            width: sideDiameter,
            height: sideDiameter
        )
        cancelButton.symbolPointSize = sideDiameter * Metrics.sideSymbolRatio
        trailingButton.symbolPointSize = sideDiameter * Metrics.sideSymbolRatio

        waveformView.frame = CGRect(x: inset, y: centerY - diameter * 0.75, width: width - inset * 2, height: diameter * 1.5)
        previewLabel.font = previewFont
        previewLabel.numberOfLines = previewLineCount
        previewLabel.frame = CGRect(
            x: inset * 2,
            y: centerY + diameter / 2 + gap,
            width: max(0, width - inset * 4),
            height: previewHeight
        )
        applyPreviewText()
    }

    // MARK: - Content

    private func applyContent() {
        let phase = content.phase
        switch phase {
        case .starting:
            statusLabel.text = String(localized: "Starting…", comment: "Status on the keyboard's hands-free dictation panel while the microphone turns on.")
        case .listening:
            statusLabel.text = String(localized: "Listening", comment: "Status on the keyboard's hands-free dictation panel while it records.")
        case .paused:
            statusLabel.text = String(localized: "Recording paused", comment: "Status on the keyboard's hands-free dictation panel while recording is paused; what is said while paused is left out.")
        case .transcribing:
            statusLabel.text = String(localized: "Transcribing…", comment: "Status on the keyboard's hands-free dictation panel while the recording is turned into text.")
        }

        let stopLabel = String(localized: "Stop and insert", comment: "VoiceOver label for the stop button on the keyboard's hands-free dictation panel; it stops recording and inserts the text at the cursor.")
        let isBusy = phase == .starting || phase == .transcribing
        if phase == .paused {
            centerButton.symbolName = "play.fill"
            centerButton.accessibilityLabel = String(localized: "Resume recording", comment: "VoiceOver label for the button on the keyboard's hands-free dictation panel that resumes a paused recording.")
            trailingButton.symbolName = "stop.fill"
            trailingButton.accessibilityLabel = stopLabel
        } else {
            centerButton.symbolName = isBusy ? nil : "stop.fill"
            centerButton.accessibilityLabel = stopLabel
            trailingButton.symbolName = "pause.fill"
            trailingButton.accessibilityLabel = String(localized: "Pause recording", comment: "VoiceOver label for the button on the keyboard's hands-free dictation panel that pauses recording; what is said while paused is left out.")
        }
        centerButton.isEnabled = !isBusy
        trailingButton.isHidden = isBusy
        copyButton.isHidden = phase == .transcribing
        copyButton.isEnabled = phase != .starting
        if isBusy {
            activityIndicator.startAnimating()
        } else {
            activityIndicator.stopAnimating()
        }
        applyPreviewText()
        applyMotion()
    }

    /// The latest lines of the words so far that fit.
    private func applyPreviewText() {
        guard !livePreview.isEmpty else {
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
        previewLabel.textColor = content.phase == .listening ? KeyboardStyle.labelColor : KeyboardStyle.secondaryLabelColor
        previewLabel.accessibilityLabel = livePreview
    }

    private func applyMotion() {
        let mode: KeyboardDictationWaveformView.Mode
        switch content.phase {
        case .listening:
            mode = .listening
        case .transcribing:
            mode = .transcribing
        case .starting, .paused:
            mode = .resting
        }
        waveformView.apply(mode: mode, level: mode == .listening ? level : 0)
        let growth = mode == .listening ? 1 + Metrics.centerLevelGrowth * min(max(level, 0), 1) : 1
        centerButton.transform = CGAffineTransform(scaleX: growth, y: growth)
    }

    private func applyColors() {
        // See-through, so the panel sits on the keyboard's own background, the system's glass with
        // its rounded corners on iOS 26 and later; the keys under it are hidden while it shows.
        // Not fully clear, as a keyboard only receives touches on pixels that aren't.
        backgroundColor = KeyboardStyle.touchableClearColor
        statusLabel.textColor = KeyboardStyle.secondaryLabelColor
        nextKeyboardKey.tintColor = KeyboardStyle.labelColor
        copyButton.tintColor = KeyboardStyle.microphoneForegroundColor
        activityIndicator.color = KeyboardStyle.microphoneForegroundColor
        cancelButton.iconColor = KeyboardStyle.cancelButtonIconColor
        centerButton.iconColor = KeyboardStyle.microphoneForegroundColor
        trailingButton.iconColor = KeyboardStyle.microphoneForegroundColor
    }

    // MARK: - Actions

    @objc private func handleCancel() {
        onCancel?()
    }

    @objc private func handleCenter() {
        content.phase == .paused ? onResume?() : onStop?()
    }

    @objc private func handleTrailing() {
        content.phase == .paused ? onStop?() : onPause?()
    }

    @objc private func handleCopy() {
        onCopy?()
    }
}

/// A round button of the hands-free panel: an SF Symbol on a circle in the theme's microphone
/// color.
final class KeyboardRoundButton: UIControl {
    private let imageView = UIImageView()

    var symbolName: String? {
        didSet { updateImage() }
    }

    var symbolPointSize: CGFloat = 17 {
        didSet {
            guard symbolPointSize != oldValue else { return }
            updateImage()
        }
    }

    var iconColor: UIColor = .label {
        didSet { imageView.tintColor = iconColor }
    }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.6 : (isEnabled ? 1 : 0.85) }
    }

    override var isEnabled: Bool {
        didSet { alpha = isEnabled ? 1 : 0.85 }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityTraits = .button
        layer.cornerCurve = .circular
        imageView.contentMode = .center
        imageView.isUserInteractionEnabled = false
        addSubview(imageView)
        backgroundColor = KeyboardStyle.microphoneBackgroundColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        imageView.frame = bounds
    }

    private func updateImage() {
        imageView.image = symbolName.flatMap { UIImage(systemName: $0) }
        imageView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: symbolPointSize, weight: .bold)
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

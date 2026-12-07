import UIKit

/// What the toolbar shows in place of its buttons while the microphone is held: small waves that
/// follow the voice, the latest words so far, cut from the head, and the hints beside the
/// microphone, "‹ Cancel" for sliding left and a lock with an arrow for sliding up. Each hint
/// fills in as the finger slides toward it.
final class KeyboardMicHoldStripView: UIView {
    private enum Metrics {
        static let waveWidth: CGFloat = 40
        static let spacing: CGFloat = 8
        static let fontSize: CGFloat = 16
        static let hintFontSize: CGFloat = 13
    }

    private let waveformView = KeyboardDictationWaveformView()
    private let wordsLabel = UILabel()
    private let cancelHintLabel = UILabel()
    private let lockHintView = UIImageView()
    private let lockArrowView = UIImageView()

    private var cancelProgress: CGFloat = 0
    private var lockProgress: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        wordsLabel.lineBreakMode = .byTruncatingHead
        wordsLabel.font = .systemFont(ofSize: Metrics.fontSize)
        cancelHintLabel.text = String(localized: "‹ Cancel", comment: "Hint in the keyboard's toolbar while the microphone is held: sliding left cancels the recording.")
        cancelHintLabel.font = .systemFont(ofSize: Metrics.hintFontSize, weight: .medium)
        cancelHintLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        lockHintView.image = UIImage(systemName: "lock")
        lockHintView.contentMode = .center
        lockArrowView.image = UIImage(systemName: "chevron.up")
        lockArrowView.contentMode = .center
        lockHintView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        lockArrowView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 9, weight: .bold)
        for view in [waveformView, wordsLabel, cancelHintLabel, lockHintView, lockArrowView] as [UIView] {
            addSubview(view)
        }
        isAccessibilityElement = true
        accessibilityLabel = String(localized: "Recording. Release to insert, slide left to cancel, slide up to lock.", comment: "VoiceOver description of the keyboard's toolbar while the microphone is held to record.")
        applyColors()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, KeyboardThemeTrait.self]) { (self: Self, _: UITraitCollection) in
            self.applyColors()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The words so far, as shown, for tests.
    var words: String? { wordsLabel.text }

    func apply(words: String, cancelProgress: CGFloat, lockProgress: CGFloat) {
        wordsLabel.text = words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? String(localized: "Listening…", comment: "Shown in the keyboard's toolbar while the microphone is held, before any words are recognized.")
            : words.trimmingCharacters(in: .whitespacesAndNewlines)
        self.cancelProgress = cancelProgress
        self.lockProgress = lockProgress
        applyColors()
        setNeedsLayout()
    }

    func applyLevel(_ level: CGFloat) {
        waveformView.apply(mode: .listening, level: level)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let height = bounds.height
        let lockWidth: CGFloat = 18
        let lockX = bounds.maxX - lockWidth
        // The lock rises as the finger slides up.
        let rise = min(height * 0.2, 6) * lockProgress
        lockArrowView.frame = CGRect(x: lockX, y: height * 0.12 - rise, width: lockWidth, height: height * 0.3)
        lockHintView.frame = CGRect(x: lockX, y: height * 0.4 - rise, width: lockWidth, height: height * 0.45)
        let hintSize = cancelHintLabel.sizeThatFits(CGSize(width: bounds.width / 3, height: height))
        // The hint slides left with the finger.
        let hintShift = 12 * cancelProgress
        cancelHintLabel.frame = CGRect(
            x: lockX - Metrics.spacing - hintSize.width - hintShift,
            y: (height - hintSize.height) / 2,
            width: hintSize.width,
            height: hintSize.height
        )
        let waveWidth = min(Metrics.waveWidth, bounds.width / 5)
        waveformView.frame = CGRect(x: 0, y: height * 0.15, width: waveWidth, height: height * 0.7)
        let wordsX = waveformView.frame.maxX + Metrics.spacing
        wordsLabel.frame = CGRect(
            x: wordsX,
            y: 0,
            width: max(0, cancelHintLabel.frame.minX - Metrics.spacing - wordsX),
            height: height
        )
    }

    private func applyColors() {
        wordsLabel.textColor = KeyboardStyle.labelColor.withAlphaComponent(1 - 0.6 * cancelProgress)
        let hintColor = KeyboardStyle.secondaryLabelColor
        cancelHintLabel.textColor = cancelProgress > 0.5 ? KeyboardStyle.cancelButtonIconColor : hintColor
        let lockColor = lockProgress > 0.5 ? KeyboardStyle.microphoneForegroundColor : hintColor
        lockHintView.tintColor = lockColor
        lockArrowView.tintColor = lockColor
    }
}

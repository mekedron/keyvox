import UIKit

/// A suggestion bar slot that shows a word. A word that fits is centered between the slot's side
/// insets; a word too long for them is moved where `KeyboardSuggestionTitlePlacement` puts it,
/// showing its end, with its beginning faded out toward the slot's leading edge and hidden past it.
///
/// The word is a plain label the button lays out itself rather than a `UIButton.Configuration`
/// title: the bar retitles its slots as the typing changes, at nearly every key press, and setting
/// a configuration rebuilds and lays out the whole button each time, which on a phone cost more
/// than the rest of the bar's update.
final class KeyboardSuggestionWordButton: UIButton {
    /// How far in from the slot's leading edge a word too long for its slot reaches full strength.
    private static let fadeLength: CGFloat = 12

    private let sideInset: CGFloat
    private let wordLabel = UILabel()
    /// The word's size, measured once per word and font.
    private var wordSize: CGSize = .zero
    /// The word and weight shown, so showing the same word again changes nothing.
    private var shownWord: (text: String, weight: UIFont.Weight)?
    /// Called as the button's highlight or enabled state changes, to recolor it.
    var onStateChange: ((KeyboardSuggestionWordButton) -> Void)?
    /// Fades the word out toward the slot's leading edge, set only while the word is too long.
    private lazy var fadeMask: CAGradientLayer = {
        let mask = CAGradientLayer()
        mask.startPoint = CGPoint(x: 0, y: 0.5)
        mask.endPoint = CGPoint(x: 1, y: 0.5)
        mask.colors = [UIColor.clear.cgColor, UIColor.clear.cgColor, UIColor.black.cgColor, UIColor.black.cgColor]
        return mask
    }()

    /// - Parameter sideInset: The room the slot keeps on each side of a word that fits.
    init(sideInset: CGFloat) {
        self.sideInset = sideInset
        super.init(frame: .zero)
        wordLabel.isUserInteractionEnabled = false
        wordLabel.lineBreakMode = .byClipping
        wordLabel.textAlignment = .natural
        addSubview(wordLabel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            onStateChange?(self)
        }
    }

    override var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            onStateChange?(self)
        }
    }

    /// The word shown, if any.
    var word: String? { shownWord?.text }

    /// Shows `text` at `pointSize` in `weight`, or nothing when nil; showing the word already
    /// shown does nothing.
    func setWord(_ text: String?, pointSize: CGFloat, weight: UIFont.Weight) {
        guard let text else {
            guard shownWord != nil else { return }
            shownWord = nil
            wordLabel.text = nil
            wordSize = .zero
            setNeedsLayout()
            return
        }
        if let shownWord, shownWord.text == text, shownWord.weight == weight { return }
        shownWord = (text, weight)
        wordLabel.font = .systemFont(ofSize: pointSize, weight: weight)
        wordLabel.text = text
        wordSize = wordLabel.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude))
        setNeedsLayout()
    }

    /// The word's color.
    var wordColor: UIColor? {
        get { wordLabel.textColor }
        set {
            guard wordLabel.textColor != newValue else { return }
            wordLabel.textColor = newValue
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = max(traitCollection.displayScale, 1)
        func aligned(_ value: CGFloat) -> CGFloat { (value * scale).rounded() / scale }
        let height = min(wordSize.height, bounds.height)
        let originY = aligned((bounds.height - height) / 2)
        guard shownWord != nil,
              let placement = KeyboardSuggestionTitlePlacement(
                  wordWidth: wordSize.width,
                  slotWidth: bounds.width,
                  sideInset: sideInset,
                  fadeLength: Self.fadeLength
              ) else {
            wordLabel.layer.mask = nil
            wordLabel.frame = CGRect(
                x: aligned((bounds.width - wordSize.width) / 2),
                y: originY,
                width: wordSize.width,
                height: height
            )
            return
        }
        wordLabel.frame = CGRect(x: aligned(placement.originX), y: originY, width: wordSize.width, height: height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fadeMask.frame = wordLabel.bounds
        fadeMask.locations = [0, placement.fadeStartX, placement.fadeEndX, wordSize.width].map {
            NSNumber(value: Double(min(max($0 / wordSize.width, 0), 1)))
        }
        CATransaction.commit()
        wordLabel.layer.mask = fadeMask
    }
}

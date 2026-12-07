import UIKit

/// The draft's text, in a rounded box drawn like the keys, many lines that scroll, with a blinking
/// caret, the selection highlighted, and the words of a dictation going into the draft in gray at
/// the caret. It is never first responder, as nothing in a keyboard may be: a tap places the caret
/// at the nearest place between two characters and a double tap selects the word there
/// (`onTap`, `onDoubleTap`), and the keyboard's keys type into the draft.
final class KeyboardDraftTextView: UIView {
    var onTap: ((Int) -> Void)?
    var onDoubleTap: ((Int) -> Void)?

    static let fontSize: CGFloat = 17
    private static let caretWidth: CGFloat = 2
    private static let textInset = UIEdgeInsets(top: 8, left: 6, bottom: 8, right: 6)

    private let fillView = UIView()
    // TextKit 1, so a point maps to a character the same way every time.
    private let textView = UITextView(usingTextLayoutManager: false)
    private let placeholderLabel = UILabel()
    private let caretView = UIView()

    private(set) var text = ""
    private(set) var selection: Range<Int> = 0..<0
    private(set) var liveWords: String?
    private var sizeScale: CGFloat = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        fillView.isUserInteractionEnabled = false
        fillView.layer.cornerRadius = KeyboardStyle.keyCornerRadius
        fillView.layer.cornerCurve = .continuous
        fillView.layer.borderWidth = KeyboardStyle.keyBorderWidth
        addSubview(fillView)

        textView.isEditable = false
        textView.isSelectable = false
        textView.isScrollEnabled = true
        textView.backgroundColor = .clear
        textView.textContainerInset = Self.textInset
        textView.textContainer.lineFragmentPadding = 0
        textView.alwaysBounceVertical = false
        textView.showsHorizontalScrollIndicator = false
        textView.isAccessibilityElement = true
        textView.accessibilityTraits = .staticText
        addSubview(textView)

        placeholderLabel.text = String(
            localized: "Dictate or type, then insert",
            comment: "Placeholder in the keyboard's empty draft, which takes dictation and typing before the text goes into the text field."
        )
        placeholderLabel.isUserInteractionEnabled = false
        placeholderLabel.numberOfLines = 0
        textView.addSubview(placeholderLabel)

        caretView.isUserInteractionEnabled = false
        caretView.layer.cornerRadius = Self.caretWidth / 2
        textView.addSubview(caretView)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        // The first tap of a double tap places the caret at once, which the word then replaces.
        textView.addGestureRecognizer(tap)
        textView.addGestureRecognizer(doubleTap)

        applyColors()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, KeyboardThemeTrait.self]) { (self: Self, _: UITraitCollection) in
            self.applyColors()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Shows the draft: its text, the caret or the selection, and the words of a dictation going
    /// in at the caret.
    func show(text: String, selection: Range<Int>, liveWords: String?, sizeScale: CGFloat) {
        let fontChanged = sizeScale != self.sizeScale
        guard fontChanged || text != self.text || selection != self.selection || liveWords != self.liveWords else {
            return
        }
        let caretMoved = selection != self.selection || liveWords != self.liveWords || text != self.text
        self.text = text
        self.selection = selection
        self.liveWords = liveWords
        self.sizeScale = sizeScale
        applyText()
        if caretMoved {
            layoutIfNeeded()
            scrollCaretIntoView()
            restartBlinking()
        }
    }

    /// The UTF-16 offset in the draft's text nearest `point`, in this view's coordinates: the
    /// place between two characters closest to it.
    func offset(at point: CGPoint) -> Int {
        let layoutManager = textView.layoutManager
        let container = textView.textContainer
        layoutManager.ensureLayout(for: container)
        let textPoint = convert(point, to: textView)
        let containerPoint = CGPoint(
            x: textPoint.x - textView.textContainerInset.left,
            y: textPoint.y - textView.textContainerInset.top
        )
        var fraction: CGFloat = 0
        let index = layoutManager.characterIndex(
            for: containerPoint,
            in: container,
            fractionOfDistanceBetweenInsertionPoints: &fraction
        )
        let length = (text as NSString).length
        guard length > 0 else { return 0 }
        // Past the last character of a line: after it, unless that is the line's break.
        var offset = fraction > 0.5 ? index + 1 : index
        if offset > 0, offset <= length, (text as NSString).character(at: offset - 1) == 0x0A, fraction > 0.5 {
            offset -= 1
        }
        return KeyboardDraft.snapped(offset, in: text)
    }

    /// The caret's frame in this view's coordinates, for tests and scrolling.
    var caretFrame: CGRect {
        convert(caretView.frame, from: textView)
    }

    var isCaretShown: Bool { !caretView.isHidden }

    override func layoutSubviews() {
        super.layoutSubviews()
        fillView.frame = bounds
        textView.frame = bounds
        let inset = textView.textContainerInset
        let size = placeholderLabel.sizeThatFits(CGSize(width: bounds.width - inset.left - inset.right, height: .greatestFiniteMagnitude))
        placeholderLabel.frame = CGRect(x: inset.left, y: inset.top, width: bounds.width - inset.left - inset.right, height: size.height)
        positionCaret()
    }

    // MARK: - Drawing

    private var font: UIFont {
        .systemFont(ofSize: Self.fontSize * sizeScale)
    }

    /// Where the caret sits in the shown text: after the dictation's words when they show.
    private var shownCaret: Int {
        selection.upperBound + (shownLiveWords.map { ($0 as NSString).length } ?? 0)
    }

    /// The dictation's words as shown, with a space before them where the text before needs one.
    private var shownLiveWords: String? {
        guard let liveWords, !liveWords.isEmpty else { return nil }
        let before = (text as NSString).substring(to: selection.upperBound)
        let needsSpace = before.last.map { !$0.isWhitespace } ?? false
        return needsSpace ? " " + liveWords : liveWords
    }

    private func applyText() {
        let attributed = NSMutableAttributedString(
            string: text,
            attributes: [.font: font, .foregroundColor: KeyboardStyle.labelColor]
        )
        if !selection.isEmpty {
            attributed.addAttribute(
                .backgroundColor,
                value: KeyboardStyle.draftSelectionColor,
                range: NSRange(location: selection.lowerBound, length: selection.count)
            )
        }
        if let shownLiveWords {
            attributed.insert(
                NSAttributedString(string: shownLiveWords, attributes: [
                    .font: font,
                    .foregroundColor: KeyboardStyle.secondaryLabelColor,
                ]),
                at: selection.upperBound
            )
        }
        textView.attributedText = attributed
        textView.accessibilityValue = text
        placeholderLabel.font = font
        placeholderLabel.isHidden = !text.isEmpty || shownLiveWords != nil
        setNeedsLayout()
    }

    private func positionCaret() {
        caretView.isHidden = !selection.isEmpty
        guard selection.isEmpty else { return }
        let rect = caretRect(at: shownCaret)
        caretView.frame = CGRect(x: rect.minX, y: rect.minY, width: Self.caretWidth, height: rect.height)
    }

    /// The caret's rectangle at `offset` of the shown text, in the text view's coordinates.
    private func caretRect(at offset: Int) -> CGRect {
        let layoutManager = textView.layoutManager
        let container = textView.textContainer
        layoutManager.ensureLayout(for: container)
        let inset = textView.textContainerInset
        let lineHeight = font.lineHeight
        let storageLength = textView.textStorage.length
        guard storageLength > 0 else {
            return CGRect(x: inset.left, y: inset.top, width: Self.caretWidth, height: lineHeight)
        }
        let rect: CGRect
        if offset >= storageLength {
            let lastCharacter = (textView.textStorage.string as NSString).character(at: storageLength - 1)
            let extra = layoutManager.extraLineFragmentRect
            if lastCharacter == 0x0A, extra.height > 0 {
                // After a line break the caret starts the empty line below.
                rect = CGRect(x: extra.minX, y: extra.minY, width: 0, height: extra.height)
            } else {
                let glyph = layoutManager.glyphIndexForCharacter(at: storageLength - 1)
                let glyphRect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
                rect = CGRect(x: glyphRect.maxX, y: glyphRect.minY, width: 0, height: glyphRect.height)
            }
        } else {
            let glyph = layoutManager.glyphIndexForCharacter(at: offset)
            let glyphRect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
            rect = CGRect(x: glyphRect.minX, y: glyphRect.minY, width: 0, height: glyphRect.height)
        }
        let height = max(rect.height, lineHeight)
        return CGRect(
            x: min(rect.minX + inset.left, textView.bounds.width - inset.right),
            y: rect.minY + inset.top,
            width: Self.caretWidth,
            height: height
        )
    }

    private func scrollCaretIntoView() {
        let rect = caretRect(at: shownCaret).insetBy(dx: 0, dy: -Self.textInset.bottom)
        textView.scrollRectToVisible(rect, animated: false)
    }

    private func restartBlinking() {
        caretView.layer.removeAllAnimations()
        caretView.alpha = 1
        let blink = CAKeyframeAnimation(keyPath: "opacity")
        blink.values = [1, 1, 0, 0]
        blink.keyTimes = [0, 0.5, 0.55, 1]
        blink.duration = 1
        blink.beginTime = CACurrentMediaTime() + 0.5
        blink.repeatCount = .infinity
        caretView.layer.add(blink, forKey: "blink")
    }

    private func applyColors() {
        fillView.backgroundColor = KeyboardStyle.keyTintColor(KeyboardStyle.keyFillColor)
        fillView.layer.borderColor = KeyboardStyle.keyBorderColor.resolvedColor(with: traitCollection).cgColor
        caretView.backgroundColor = KeyboardStyle.draftCaretColor
        placeholderLabel.textColor = KeyboardStyle.secondaryLabelColor
        applyText()
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        onTap?(offset(at: recognizer.location(in: self)))
    }

    @objc private func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        onDoubleTap?(offset(at: recognizer.location(in: self)))
    }
}

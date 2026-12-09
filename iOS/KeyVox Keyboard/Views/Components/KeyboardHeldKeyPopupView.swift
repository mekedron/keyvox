import KeyVoxPredictiveKeyboard
import UIKit

/// A held key's popup: its characters in their cells, the one the finger is on highlighted.
final class KeyboardHeldKeyPopupView: UIView {
    private let highlightView = UIView()
    /// One label per cell, kept for the next popup instead of being made again.
    private var labels: [UILabel] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isHidden = true
        highlightView.backgroundColor = KeyboardStyle.heldKeyPopupHighlightColor
        highlightView.layer.cornerRadius = KeyboardStyle.heldKeyPopupHighlightCornerRadius
        addSubview(highlightView)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, KeyboardThemeTrait.self]) { (self: Self, _: UITraitCollection) in
            self.setNeedsLayout()
            self.layoutIfNeeded()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = KeyboardStyle.heldKeyPopupCornerRadius
        layer.backgroundColor = KeyboardStyle.popupFillColor.resolvedColor(with: traitCollection).cgColor
        layer.borderColor = KeyboardStyle.popupBorderColor.resolvedColor(with: traitCollection).cgColor
        layer.borderWidth = KeyboardStyle.popupBorderWidth
        layer.shadowColor = KeyboardStyle.popupShadowColor.cgColor
        layer.shadowOpacity = KeyboardStyle.popupShadowOpacity
        layer.shadowRadius = KeyboardStyle.popupShadowRadius
        layer.shadowOffset = KeyboardStyle.popupShadowOffset
        // The fill is opaque, so the shadow takes the popup's rounded shape, given here to save
        // tracing it every frame.
        let cornerRadius = min(KeyboardStyle.heldKeyPopupCornerRadius, bounds.width / 2, bounds.height / 2)
        layer.shadowPath = CGPath(roundedRect: bounds, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    }

    /// Shows `layout`'s cells over `container`, the key's own selected.
    /// - Parameter symbolCells: The cells whose text names an SF Symbol, drawn as the symbol in the
    ///   characters' size and color instead of as text, as the page key's list draws the emoji key's
    ///   face (`KeyboardPageKeyMenu`).
    func present(_ layout: HeldKeyPopupLayout, in container: UIView, symbolCells: Set<String> = []) {
        frame = layout.frame
        if superview !== container {
            removeFromSuperview()
            container.addSubview(self)
        }
        let cells = layout.rows.flatMap { $0 }
        while labels.count < cells.count {
            let label = UILabel()
            // A language's code with its region, such as `FR CA`, shrinks to fit its cell.
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.6
            labels.append(label)
            addSubview(label)
        }
        for (index, label) in labels.enumerated() {
            label.isHidden = index >= cells.count
            guard index < cells.count else { continue }
            // Each character is drawn as a key showing it would draw it, a little smaller.
            let character = cells[index].character
            let keyFont = KeyboardKeyModel(kind: .character(character), widthUnits: 1).titleFont
            let font = keyFont.withSize(keyFont.pointSize * KeyboardStyle.heldKeyPopupFontScale)
            // Set each time, since a symbol's attributed text replaces the label's own style.
            label.font = font
            label.textColor = KeyboardStyle.popupLabelColor
            label.textAlignment = .center
            if symbolCells.contains(character),
               let symbol = UIImage(systemName: character, withConfiguration: UIImage.SymbolConfiguration(font: font)) {
                // A symbol in the text is drawn in the text's color, in every appearance and theme.
                let text = NSMutableAttributedString(attachment: NSTextAttachment(image: symbol))
                let centered = NSMutableParagraphStyle()
                centered.alignment = .center
                text.addAttributes(
                    [.font: font, .foregroundColor: KeyboardStyle.popupLabelColor, .paragraphStyle: centered],
                    range: NSRange(location: 0, length: text.length)
                )
                label.attributedText = text
            } else {
                label.text = character
            }
            label.frame = convert(cells[index].frame, from: container)
        }
        select(layout.firstCell)
        isHidden = false
        setNeedsLayout()
    }

    func select(_ cell: HeldKeyPopupLayout.Cell) {
        guard let container = superview else { return }
        highlightView.frame = convert(cell.frame, from: container)
            .insetBy(dx: KeyboardStyle.heldKeyPopupHighlightInset, dy: 0)
    }

    /// Hides the popup, keeping it in place for the next held key instead of removing it.
    func dismiss() {
        isHidden = true
    }

    /// Redraws the bubble in the keyboard's current look at the next layout pass, before the
    /// next frame; the keyboard asks on every update, so it is not laid out right away.
    func refreshAppearance() {
        setNeedsLayout()
    }
}

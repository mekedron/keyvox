import UIKit

/// The bubble over a pressed key. It shows at every key press, so it is laid out by hand rather
/// than with Auto Layout, and a key showing the title the bubble already holds, as a letter
/// typed twice does, sets and measures nothing again.
final class KeyboardKeyPopupView: UIView {
    private let titleLabel = UILabel()
    /// The title the label holds and the size it takes.
    private var shownTitle: NSAttributedString?
    private var shownTitleSize = CGSize.zero
    /// Whether the bubble's colors and shadow are set for the current look, and the size its
    /// shadow's shape was made for: a press sets them again only when the look or the size changed.
    private var hasAppliedLook = false
    private var shadowPathSize: CGSize?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        alpha = 0
        observeBorderAppearanceChanges()

        titleLabel.font = KeyboardStyle.popupFont
        titleLabel.textColor = KeyboardStyle.popupLabelColor
        titleLabel.textAlignment = .center
        addSubview(titleLabel)
    }

    private func observeBorderAppearanceChanges() {
        registerForTraitChanges([UITraitUserInterfaceStyle.self, KeyboardThemeTrait.self]) { (self: Self, _: UITraitCollection) in
            self.hasAppliedLook = false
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
        layoutTitle()
        applyLookIfNeeded()
    }

    private func applyLookIfNeeded() {
        if hasAppliedLook == false {
            hasAppliedLook = true
            applyLook()
        }
        guard shadowPathSize != bounds.size else { return }
        shadowPathSize = bounds.size
        // The fill is opaque, so the shadow is the shape of the bubble's rounded corners (circular,
        // as the layer draws them); giving it that shape saves tracing the bubble every frame.
        let cornerRadius = min(KeyboardStyle.popupCornerRadius, bounds.width / 2, bounds.height / 2)
        layer.shadowPath = CGPath(
            roundedRect: bounds,
            cornerWidth: cornerRadius,
            cornerHeight: cornerRadius,
            transform: nil
        )
    }

    private func applyLook() {
        let resolvedFillColor = KeyboardStyle.popupFillColor.resolvedColor(with: traitCollection)
        let resolvedBorderColor = KeyboardStyle.popupBorderColor.resolvedColor(with: traitCollection)

        layer.cornerRadius = KeyboardStyle.popupCornerRadius
        layer.backgroundColor = resolvedFillColor.cgColor
        layer.borderColor = resolvedBorderColor.cgColor
        layer.borderWidth = KeyboardStyle.popupBorderWidth

        layer.shadowColor = KeyboardStyle.popupShadowColor.cgColor
        layer.shadowOpacity = KeyboardStyle.popupShadowOpacity
        layer.shadowRadius = KeyboardStyle.popupShadowRadius
        layer.shadowOffset = KeyboardStyle.popupShadowOffset
    }

    /// Centers the title at the size it takes, within the content insets, at whole pixels, as the
    /// constraints the bubble had laid it out: the title stays centered and gives way to the
    /// insets only before the bubble is first sized.
    private func layoutTitle() {
        let insets = KeyboardStyle.popupContentInsets
        let size = CGSize(
            width: min(shownTitleSize.width, max(bounds.width - insets.left - insets.right, 0)),
            height: min(shownTitleSize.height, max(bounds.height - insets.top - insets.bottom, 0))
        )
        let scale = max(window?.screen.scale ?? traitCollection.displayScale, 1)
        titleLabel.frame = CGRect(
            x: ((bounds.width - size.width) / 2 * scale).rounded() / scale,
            y: ((bounds.height - size.height) / 2 * scale).rounded() / scale,
            width: size.width,
            height: size.height
        )
    }

    func present(text: String, from keyView: KeyboardKeyView, in container: UIView) {
        let title = keyView.model.attributedTitle(for: text)
        if title != shownTitle {
            titleLabel.attributedText = title
            shownTitle = title
            shownTitleSize = titleLabel.sizeThatFits(
                CGSize(
                    width: CGFloat.greatestFiniteMagnitude,
                    height: CGFloat.greatestFiniteMagnitude
                )
            )
        }

        let keyFrame = keyView.convert(keyView.bounds, to: container)
        let contentInsets = KeyboardStyle.popupContentInsets
        let labelSize = shownTitleSize
        let popupSize = CGSize(
            width: max(
                keyFrame.width * KeyboardStyle.popupWidthMultiplier,
                labelSize.width + contentInsets.left + contentInsets.right
            ),
            height: max(
                keyFrame.height * KeyboardStyle.popupHeightMultiplier,
                labelSize.height + contentInsets.top + contentInsets.bottom
            )
        )
        let popupY = max(0, keyFrame.minY - popupSize.height - 2)
        let minX = KeyboardStyle.popupMinEdgeInset
        let maxX = max(minX, container.bounds.width - popupSize.width - KeyboardStyle.popupMinEdgeInset)
        let popupFrame = CGRect(
            x: min(max(minX, keyFrame.midX - popupSize.width / 2), maxX),
            y: popupY,
            width: popupSize.width,
            height: popupSize.height
        )
        frame = pixelAlignedFrame(for: popupFrame)

        if superview !== container {
            removeFromSuperview()
            container.addSubview(self)
        }

        setNeedsLayout()
        layoutIfNeeded()

        isHidden = false
        alpha = 1
        transform = .identity
    }

    /// Hides the bubble, keeping it in place for the next key instead of removing it.
    func dismiss() {
        guard superview != nil, isHidden == false else { return }
        isHidden = true
    }

    private func pixelAlignedFrame(for rect: CGRect) -> CGRect {
        let scale = window?.screen.scale ?? UIScreen.main.scale
        let safeScale = max(scale, 1)

        return CGRect(
            x: (rect.origin.x * safeScale).rounded() / safeScale,
            y: (rect.origin.y * safeScale).rounded() / safeScale,
            width: (rect.size.width * safeScale).rounded() / safeScale,
            height: (rect.size.height * safeScale).rounded() / safeScale
        )
    }

    /// Redraws the bubble in the keyboard's current look at the next layout pass, before the
    /// next frame; the keyboard asks on every update, so it is not laid out right away.
    func refreshAppearance() {
        setNeedsLayout()
    }

}

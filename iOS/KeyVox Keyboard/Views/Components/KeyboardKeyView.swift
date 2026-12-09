import UIKit

final class KeyboardKeyView: UIView {
    enum VisualState {
        case normal
        case pressed
        case trackpadActive
        case disabled
    }

    private let backgroundView = UIView()
    private let tintOverlay = UIView()
    /// Two labels taking turns: a letter switching case shows the label that already holds the
    /// other case instead of laying out new text, so switching case only shows and hides labels.
    private let titleLabels = [UILabel(), UILabel()]
    private var visibleTitleLabel: UILabel { titleLabels.first { $0.isHidden == false } ?? titleLabels[0] }
    private let imageView = UIImageView()
    /// The letters under a number pad digit, laid out by hand under the raised title.
    private let subtitleLabel = UILabel()
    /// How far above the key's middle the title sits: raised over a number pad digit's letters.
    private var titleCenterOffset: CGFloat = 0
    /// The size the background's border and shadow paths were made for.
    private var pathSize: CGSize?
    /// The language the space bar switched to, added the first time it shows.
    private var languageCodeLabel: KeyboardLanguageCodeLabel?
    private lazy var borderRenderer = KeyboardRoundedBorderRenderer(containerView: backgroundView)

    private(set) var model: KeyboardKeyModel
    private(set) var visualState: VisualState = .normal
    private var widthUnits: CGFloat
    private var isTrackpadModeActive = false

    /// Everything the key's look follows; `apply` changes nothing when it is unchanged.
    private struct Appearance: Equatable {
        let model: KeyboardKeyModel
        let state: VisualState
        let isTrackpadModeActive: Bool
        let userInterfaceStyle: UIUserInterfaceStyle
    }

    private var appliedAppearance: Appearance?
    /// The label color and glyph alpha the key's labels show, set again only when they change: a
    /// press and its release change the key's fill and border but neither of these.
    private var appliedForegroundColor: UIColor?
    private var appliedGlyphAlpha: CGFloat?
    private var appliedFillColor: UIColor?
    private var appliedBorderColor: UIColor?
    private var appliedPressedShadow: Bool?

    /// The keys' tinted fills, made once: `KeyboardStyle.keyTintColor` makes a new dynamic color
    /// each call, which made every press set and resolve the key's colors anew.
    private enum Tints {
        static let keyFillColor = KeyboardStyle.keyTintColor(KeyboardStyle.keyFillColor)
        static let keyPressedFillColor = KeyboardStyle.keyTintColor(KeyboardStyle.keyPressedFillColor)
        static let keyDisabledFillColor = KeyboardStyle.keyTintColor(KeyboardStyle.keyDisabledFillColor)
        static let specialKeyFillColor = KeyboardStyle.keyTintColor(KeyboardStyle.specialKeyFillColor)
        static let specialKeyPressedFillColor = KeyboardStyle.keyTintColor(KeyboardStyle.specialKeyPressedFillColor)
        static let specialKeyDisabledFillColor = KeyboardStyle.keyTintColor(KeyboardStyle.specialKeyDisabledFillColor)
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: widthUnits * KeyboardStyle.keyUnitWidth, height: KeyboardStyle.keyHeight)
    }

    init(model: KeyboardKeyModel) {
        self.model = model
        self.widthUnits = model.widthUnits
        super.init(frame: .zero)
        configureView()
        observeBorderAppearanceChanges()
        // Not on screen yet, so there is nothing to animate.
        apply(model: model, state: .normal, animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// How much the Display Zoom shrinks the keyboard's sizes, below 1 under Display Zoom; a number
    /// pad key shows its letters by the size it shows at, which the zoom changes.
    var displayZoomScale: CGFloat = 1 {
        didSet {
            guard displayZoomScale != oldValue else { return }
            setNeedsLayout()
        }
    }

    override func layoutSubviews() {
        layoutSubtitle()
        super.layoutSubviews()
        layoutContent()
        // The paths follow the key's size, not its title, which changes far more often.
        guard pathSize != bounds.size else { return }
        pathSize = bounds.size
        updateBorderPath()
        updateShadowPath()
    }

    /// Lays the key out by hand, as constraints would, since every key is laid out as the keyboard
    /// appears: the background fills the key, and the title and the symbol take the size they need,
    /// centered by their alignment rects, the title no closer than 6 points to the key's sides and
    /// raised by `titleCenterOffset`, each at whole pixels. The language code keeps its constraints.
    /// Anything that changes what the title or the symbol shows asks for layout again.
    private func layoutContent() {
        let size = bounds.size
        // Placed by its bounds and center, which a pressed key's scale leaves alone.
        backgroundView.bounds = CGRect(origin: .zero, size: size)
        backgroundView.center = CGPoint(x: size.width / 2, y: size.height / 2)
        tintOverlay.frame = CGRect(origin: .zero, size: size)
        for titleLabel in titleLabels where titleLabel.isHidden == false || titleLabel.attributedText != nil {
            let fitting = titleLabel.intrinsicContentSize
            let width = min(fitting.width, max(size.width - Self.titleSideInset * 2, 0))
            titleLabel.frame = titleLabel.frame(forAlignmentRect: pixelAligned(CGRect(
                x: (size.width - width) / 2,
                y: (size.height - fitting.height) / 2 + titleCenterOffset,
                width: width,
                height: fitting.height
            )))
        }
        let imageSize = imageView.intrinsicContentSize
        if imageView.image != nil, imageSize.width >= 0, imageSize.height >= 0 {
            imageView.frame = imageView.frame(forAlignmentRect: pixelAligned(CGRect(
                x: (size.width - imageSize.width) / 2,
                y: (size.height - imageSize.height) / 2,
                width: imageSize.width,
                height: imageSize.height
            )))
        }
    }

    /// `rect`, in the key's coordinates, with its origin on the screen's pixels, rounded where the
    /// window has them, as Auto Layout rounds a view's frame; sizes stay as the views give them. A
    /// title exactly half a pixel off center may land a pixel from where Auto Layout put it.
    private func pixelAligned(_ rect: CGRect) -> CGRect {
        let scale = max(window?.screen.scale ?? traitCollection.displayScale, 1)
        let origin = window.map { convert(CGPoint.zero, to: $0) } ?? .zero
        func aligned(_ value: CGFloat, _ offset: CGFloat) -> CGFloat {
            ((value + offset) * scale).rounded() / scale - offset
        }
        return CGRect(
            x: aligned(rect.minX, origin.x),
            y: aligned(rect.minY, origin.y),
            width: rect.width,
            height: rect.height
        )
    }

    /// The least room between the title and the key's sides; a longer title shrinks to fit.
    private static let titleSideInset: CGFloat = 6

    func apply(
        model: KeyboardKeyModel,
        state: VisualState,
        isTrackpadModeActive: Bool = false,
        animated: Bool = true
    ) {
        let appearance = Appearance(
            model: model,
            state: state,
            isTrackpadModeActive: isTrackpadModeActive,
            userInterfaceStyle: traitCollection.userInterfaceStyle
        )
        // Keys are applied again whenever the keyboard updates; one that looks the same is left alone.
        guard appearance != appliedAppearance else { return }
        let previousModel = appliedAppearance?.model
        let previousStyle = appliedAppearance?.userInterfaceStyle
        let isNewModel = previousModel != model
        appliedAppearance = appearance
        self.model = model
        self.visualState = state
        self.isTrackpadModeActive = isTrackpadModeActive
        if isNewModel {
            accessibilityLabel = model.accessibilityLabel
            if widthUnits != model.widthUnits {
                widthUnits = model.widthUnits
                invalidateIntrinsicContentSize()
            }
            // A letter changing case keeps its font and has no symbol, so only its title changes.
            let titleFont = model.titleFont
            if previousModel == nil || visibleTitleLabel.font != titleFont {
                titleLabels.forEach { $0.font = titleFont }
            }
            showTitle(model.systemImageName == nil ? model.attributedTitle() : nil)
            subtitleLabel.attributedText = model.subtitle.map { subtitle in
                NSAttributedString(string: subtitle, attributes: [
                    .font: KeyboardStyle.numberPadSubtitleFont,
                    .kern: KeyboardStyle.numberPadSubtitleKerning,
                ])
            }
            setNeedsLayout()
            if previousModel == nil || previousModel?.systemImageName != model.systemImageName {
                imageView.image = model.systemImageName.flatMap { name in
                    UIImage(systemName: name, withConfiguration: KeyboardStyle.keySymbolConfiguration)
                }
                imageView.isHidden = model.systemImageName == nil
            }
        }

        let colors = colorsForCurrentState(model: model, state: state)
        // The colors are made once (`Tints`), so the same color is the same object; each is set
        // again only when it changes, or when a theme or appearance change can change what it shows.
        let appearanceChanged = appearance.userInterfaceStyle != previousStyle
        if colors.fill !== appliedFillColor || appearanceChanged {
            appliedFillColor = colors.fill
            tintOverlay.backgroundColor = colors.fill
        }
        let borderColor = isTrackpadModeActive ? UIColor.clear : colors.border
        if borderColor !== appliedBorderColor || appearanceChanged {
            appliedBorderColor = borderColor
            borderRenderer.strokeColor = borderColor.resolvedColor(with: traitCollection).cgColor
        }
        if colors.foreground !== appliedForegroundColor || appearanceChanged {
            appliedForegroundColor = colors.foreground
            titleLabels.forEach { $0.textColor = colors.foreground }
            subtitleLabel.textColor = colors.foreground
            languageCodeLabel?.setColor(colors.foreground)
            imageView.tintColor = colors.foreground
        }

        let isPressedShadow = state == .pressed
        if isPressedShadow != appliedPressedShadow || appearanceChanged {
            appliedPressedShadow = isPressedShadow
            let shadow = isPressedShadow ? KeyboardStyle.pressedKeyShadow : KeyboardStyle.keyShadow
            backgroundView.layer.shadowColor = shadow.color.cgColor
            backgroundView.layer.shadowOpacity = shadow.opacity
            backgroundView.layer.shadowRadius = shadow.radius
            backgroundView.layer.shadowOffset = shadow.offset
        }

        let transform: CGAffineTransform
        switch state {
        case .normal:
            transform = .identity
        case .pressed:
            transform = CGAffineTransform(scaleX: 0.985, y: 0.96)
        case .trackpadActive:
            transform = .identity
        case .disabled:
            transform = .identity
        }

        let applyBackgroundTransform = {
            self.backgroundView.transform = transform
        }
        if backgroundView.transform == transform {
            // Nothing to move, and starting an animation is not free.
        } else if animated {
            UIView.animate(withDuration: 0.08, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                applyBackgroundTransform()
            }
        } else {
            applyBackgroundTransform()
        }
        let titleAlpha: CGFloat = isTrackpadModeActive ? 0 : 1
        guard titleAlpha != appliedGlyphAlpha else { return }
        appliedGlyphAlpha = titleAlpha
        let applyGlyphVisibility = {
            self.titleLabels.forEach { $0.alpha = titleAlpha }
            self.subtitleLabel.alpha = titleAlpha
            self.imageView.alpha = titleAlpha
        }
        if animated {
            UIView.animate(withDuration: 0.18, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                applyGlyphVisibility()
            }
        } else {
            applyGlyphVisibility()
        }
    }

    func resetVisualState() {
        layer.removeAllAnimations()
        backgroundView.layer.removeAllAnimations()
        titleLabels.forEach { $0.layer.removeAllAnimations() }
        subtitleLabel.layer.removeAllAnimations()
        imageView.layer.removeAllAnimations()
        isTrackpadModeActive = false
        apply(model: model, state: .normal, isTrackpadModeActive: false, animated: false)
    }

    private func configureView() {
        translatesAutoresizingMaskIntoConstraints = false
        isAccessibilityElement = true
        backgroundColor = .clear

        backgroundView.layer.cornerRadius = KeyboardStyle.keyCornerRadius
        backgroundView.layer.masksToBounds = false

        tintOverlay.layer.cornerRadius = KeyboardStyle.keyCornerRadius
        tintOverlay.clipsToBounds = true
        tintOverlay.isUserInteractionEnabled = false

        for (index, titleLabel) in titleLabels.enumerated() {
            titleLabel.textAlignment = .center
            titleLabel.adjustsFontSizeToFitWidth = true
            titleLabel.minimumScaleFactor = 0.7
            titleLabel.isUserInteractionEnabled = false
            titleLabel.isHidden = index > 0
        }

        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = false

        subtitleLabel.textAlignment = .center
        subtitleLabel.isUserInteractionEnabled = false
        subtitleLabel.isHidden = true

        addSubview(backgroundView)
        backgroundView.addSubview(tintOverlay)
        titleLabels.forEach(addSubview)
        addSubview(subtitleLabel)
        addSubview(imageView)
        _ = borderRenderer
    }

    /// Shows the short code of the language the keyboard types in at the key's bottom right, or
    /// nothing when `code` is nil; VoiceOver, which reads the key as one item, reads the language's
    /// full name as the key's value while the code shows.
    func showLanguageCode(_ code: String?, name: String?) {
        accessibilityValue = code == nil ? nil : name
        guard code != nil || languageCodeLabel != nil else { return }
        let label = languageCodeLabel ?? makeLanguageCodeLabel()
        label.show(code: code)
    }

    private func makeLanguageCodeLabel() -> KeyboardLanguageCodeLabel {
        let label = KeyboardLanguageCodeLabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setColor(titleLabels[0].textColor ?? KeyboardStyle.keyLabelColor)
        addSubview(label)
        NSLayoutConstraint.activate([
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -KeyboardStyle.languageCodeTrailingInset),
            label.lastBaselineAnchor.constraint(equalTo: bottomAnchor, constant: -KeyboardStyle.languageCodeBaselineInset),
        ])
        languageCodeLabel = label
        return label
    }

    /// Shows `title`, in the label already holding it if one does, otherwise in the label not
    /// showing, so the title it replaces stays ready for the next switch back.
    private func showTitle(_ title: NSAttributedString?) {
        let current = visibleTitleLabel
        guard current.attributedText != title else { return }
        let label = titleLabels.first { $0 !== current && $0.attributedText == title }
            ?? titleLabels.first { $0 !== current }!
        if label.attributedText != title {
            label.attributedText = title
        }
        label.isHidden = false
        current.isHidden = true
    }

    /// Raises a number pad digit's title and puts its letters under it, on keys tall enough for
    /// both; shorter keys, such as in landscape on iPhone, show the digit alone. Under Display Zoom a
    /// key is judged by the size it shows at, as the zoom enlarges it.
    private func layoutSubtitle() {
        let showsSubtitle = model.subtitle != nil
            && bounds.height >= KeyboardStyle.numberPadSubtitleMinimumKeyHeight
                * displayZoomScale
        titleCenterOffset = showsSubtitle ? -bounds.height * KeyboardStyle.numberPadTitleRaise : 0
        subtitleLabel.isHidden = showsSubtitle == false || model.subtitle?.isEmpty != false
        guard subtitleLabel.isHidden == false else { return }
        subtitleLabel.sizeToFit()
        // The kerning follows the last letter too, so the letters sit that much left of center.
        subtitleLabel.center = CGPoint(
            x: bounds.midX + KeyboardStyle.numberPadSubtitleKerning / 2,
            y: bounds.midY + bounds.height * KeyboardStyle.numberPadSubtitleDrop
        )
    }

    private func observeBorderAppearanceChanges() {
        registerForTraitChanges([UITraitUserInterfaceStyle.self, KeyboardThemeTrait.self]) { (self: Self, _: UITraitCollection) in
            // A theme change leaves `Appearance` as it was, so the key is applied afresh.
            self.appliedAppearance = nil
            self.apply(
                model: self.model,
                state: self.visualState,
                isTrackpadModeActive: self.isTrackpadModeActive,
                animated: false
            )
        }
    }

    private func updateBorderPath() {
        borderRenderer.updatePath(
            cornerRadius: KeyboardStyle.keyCornerRadius,
            borderWidth: KeyboardStyle.keyBorderWidth
        )
    }

    /// Gives the shadow the key's rounded shape, so it is not worked out from the key's
    /// contents each frame.
    private func updateShadowPath() {
        backgroundView.layer.shadowPath = UIBezierPath(
            roundedRect: backgroundView.bounds,
            cornerRadius: KeyboardStyle.keyCornerRadius
        ).cgPath
    }

    private func colorsForCurrentState(
        model: KeyboardKeyModel,
        state: VisualState
    ) -> (fill: UIColor, border: UIColor, foreground: UIColor) {
        // An action key is solid blue, and pressed it looks like a letter key, as the system
        // keyboard's does.
        if model.isActionKey, state == .normal || state == .trackpadActive {
            return (
                fill: KeyboardStyle.actionKeyFillColor,
                border: .clear,
                foreground: KeyboardStyle.actionKeyLabelColor
            )
        }
        if model.isActionKey, state == .pressed {
            return (
                fill: Tints.keyFillColor,
                border: KeyboardStyle.keyBorderColor,
                foreground: KeyboardStyle.keyLabelColor
            )
        }
        switch state {
        case .disabled:
            return (
                fill: model.isSpecialKey ? Tints.specialKeyDisabledFillColor : Tints.keyDisabledFillColor,
                border: KeyboardStyle.keyDisabledBorderColor,
                foreground: KeyboardStyle.keyDisabledLabelColor
            )
        case .normal:
            return (
                fill: model.usesSpecialKeyFill ? Tints.specialKeyFillColor : Tints.keyFillColor,
                border: KeyboardStyle.keyBorderColor,
                foreground: KeyboardStyle.keyLabelColor
            )
        case .pressed:
            return (
                fill: model.isSpecialKey ? Tints.specialKeyPressedFillColor : Tints.keyPressedFillColor,
                border: KeyboardStyle.keyPressedBorderColor,
                foreground: KeyboardStyle.keyLabelColor
            )
        case .trackpadActive:
            return (
                fill: model.isSpecialKey ? Tints.specialKeyFillColor : Tints.keyFillColor,
                border: .clear,
                foreground: KeyboardStyle.keyLabelColor
            )
        }
    }
}

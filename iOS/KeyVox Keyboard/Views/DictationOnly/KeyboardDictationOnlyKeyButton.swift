import UIKit

/// A key in the dictation-only keyboard's row, drawn like the keyboard's own keys in the theme's
/// colors: the globe, space, delete, and return.
final class KeyboardDictationOnlyKeyButton: UIControl {
    enum Look: Equatable {
        /// Drawn like the letter keys, as the space bar is.
        case character
        /// Drawn like shift, delete, and the other special keys.
        case special
        /// The solid blue return key of a field that names its action.
        case action
    }

    var look = Look.special {
        didSet {
            guard look != oldValue else { return }
            applyAppearance()
        }
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            applyAppearance()
        }
    }

    override var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            applyAppearance()
        }
    }

    private let fillView = UIView()
    private let imageView = UIImageView()
    private let titleLabel = UILabel()

    init(look: Look) {
        self.look = look
        super.init(frame: .zero)
        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey

        fillView.isUserInteractionEnabled = false
        fillView.layer.cornerRadius = KeyboardStyle.keyCornerRadius
        fillView.layer.cornerCurve = .continuous
        fillView.layer.borderWidth = KeyboardStyle.keyBorderWidth
        imageView.isUserInteractionEnabled = false
        imageView.contentMode = .center
        titleLabel.isUserInteractionEnabled = false
        titleLabel.font = KeyboardStyle.specialKeyFont
        titleLabel.textAlignment = .center
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.7

        for view in [fillView, imageView, titleLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            fillView.leadingAnchor.constraint(equalTo: leadingAnchor),
            fillView.trailingAnchor.constraint(equalTo: trailingAnchor),
            fillView.topAnchor.constraint(equalTo: topAnchor),
            fillView.bottomAnchor.constraint(equalTo: bottomAnchor),
            imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 6),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -6),
        ])
        applyAppearance()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, KeyboardThemeTrait.self]) { (self: Self, _: UITraitCollection) in
            self.applyAppearance()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setSymbol(_ systemName: String?) {
        imageView.image = systemName.flatMap {
            UIImage(systemName: $0, withConfiguration: KeyboardStyle.keySymbolConfiguration)
        }
        imageView.isHidden = imageView.image == nil
    }

    func setTitle(_ title: String?) {
        titleLabel.text = title
        titleLabel.isHidden = title == nil
    }

    private func applyAppearance() {
        let fill: UIColor
        let foreground: UIColor
        var border = KeyboardStyle.keyBorderColor
        switch (look, isEnabled, isHighlighted) {
        case (_, false, _):
            fill = KeyboardStyle.keyTintColor(
                look == .character ? KeyboardStyle.keyDisabledFillColor : KeyboardStyle.specialKeyDisabledFillColor
            )
            foreground = KeyboardStyle.keyDisabledLabelColor
            border = KeyboardStyle.keyDisabledBorderColor
        case (.action, true, false):
            fill = KeyboardStyle.actionKeyFillColor
            foreground = KeyboardStyle.actionKeyLabelColor
            border = .clear
        case (.action, true, true), (.character, true, true):
            fill = KeyboardStyle.keyTintColor(KeyboardStyle.keyPressedFillColor)
            foreground = KeyboardStyle.keyLabelColor
            border = KeyboardStyle.keyPressedBorderColor
        case (.character, true, false):
            fill = KeyboardStyle.keyTintColor(KeyboardStyle.keyFillColor)
            foreground = KeyboardStyle.keyLabelColor
        case (.special, true, false):
            fill = KeyboardStyle.keyTintColor(KeyboardStyle.specialKeyFillColor)
            foreground = KeyboardStyle.keyLabelColor
        case (.special, true, true):
            fill = KeyboardStyle.keyTintColor(KeyboardStyle.specialKeyPressedFillColor)
            foreground = KeyboardStyle.keyLabelColor
            border = KeyboardStyle.keyPressedBorderColor
        }
        fillView.backgroundColor = fill
        fillView.layer.borderColor = border.resolvedColor(with: traitCollection).cgColor
        imageView.tintColor = foreground
        titleLabel.textColor = foreground
    }
}

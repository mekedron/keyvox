import UIKit

/// The waves of the microphone's hands-free panel and toolbar strip: a few sine waves across the
/// view, tapering to nothing at both ends, that rise with the voice while listening, ripple
/// gently while transcribing, and lie almost flat otherwise. They take the color of the theme's
/// microphone.
final class KeyboardDictationWaveformView: UIView {
    enum Mode: Equatable {
        case resting
        case listening
        case transcribing
    }

    /// Each wave's share of the full height, how many crests it shows across, how fast it moves,
    /// and how strongly it is drawn.
    private struct Wave {
        let amplitudeScale: CGFloat
        let frequency: CGFloat
        let speed: CGFloat
        let alpha: CGFloat
        let lineWidth: CGFloat
    }

    private static let waves: [Wave] = [
        Wave(amplitudeScale: 1, frequency: 1.6, speed: 5.2, alpha: 0.95, lineWidth: 2.5),
        Wave(amplitudeScale: 0.7, frequency: 2.3, speed: -3.8, alpha: 0.5, lineWidth: 1.8),
        Wave(amplitudeScale: 0.45, frequency: 3.1, speed: 6.6, alpha: 0.3, lineWidth: 1.4),
    ]
    private static let pointCount = 64
    /// The height a wave keeps with no voice, as a share of the view's half height.
    private static let restingAmplitude: CGFloat = 0.05
    private static let listeningFloorAmplitude: CGFloat = 0.1
    private static let transcribingAmplitude: CGFloat = 0.22

    private var waveLayers: [CAShapeLayer] = []
    private var mode = Mode.resting
    private var level: CGFloat = 0
    private var startTime = CACurrentMediaTime()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        for wave in Self.waves {
            let layer = CAShapeLayer()
            layer.fillColor = UIColor.clear.cgColor
            layer.lineWidth = wave.lineWidth
            layer.lineCap = .round
            layer.lineJoin = .round
            self.layer.addSublayer(layer)
            waveLayers.append(layer)
        }
        applyColors()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, KeyboardThemeTrait.self]) { (self: Self, _: UITraitCollection) in
            self.applyColors()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for layer in waveLayers {
            layer.frame = bounds
        }
        redraw()
    }

    /// Draws the waves for `mode` at the voice's `level`, from 0 to 1, as of now.
    func apply(mode: Mode, level: CGFloat) {
        self.mode = mode
        self.level = min(max(level, 0), 1)
        redraw()
    }

    private func applyColors() {
        let color = KeyboardStyle.microphoneForegroundColor.resolvedColor(with: traitCollection)
        for (layer, wave) in zip(waveLayers, Self.waves) {
            layer.strokeColor = color.withAlphaComponent(wave.alpha).cgColor
        }
    }

    private func redraw() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let time = CGFloat(CACurrentMediaTime() - startTime)
        let amplitude = currentAmplitude(time: time)
        // Without the voice moving them the waves stay still, so nothing redraws while resting.
        let movingTime = mode == .resting ? 0 : time
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (layer, wave) in zip(waveLayers, Self.waves) {
            layer.path = path(for: wave, amplitude: amplitude * wave.amplitudeScale, time: movingTime)
        }
        CATransaction.commit()
    }

    private func currentAmplitude(time: CGFloat) -> CGFloat {
        switch mode {
        case .resting:
            return Self.restingAmplitude
        case .listening:
            return Self.listeningFloorAmplitude + (1 - Self.listeningFloorAmplitude) * sqrt(level)
        case .transcribing:
            return Self.transcribingAmplitude * (0.75 + 0.25 * sin(time * 3))
        }
    }

    private func path(for wave: Wave, amplitude: CGFloat, time: CGFloat) -> CGPath {
        let path = UIBezierPath()
        let width = bounds.width
        let midY = bounds.midY
        let maximumHeight = bounds.height / 2 - wave.lineWidth
        for index in 0...Self.pointCount {
            let progress = CGFloat(index) / CGFloat(Self.pointCount)
            // Tapers to nothing at both ends, fullest in the middle.
            let envelope = pow(sin(progress * .pi), 2)
            let angle = progress * wave.frequency * 2 * .pi + time * wave.speed
            let point = CGPoint(
                x: progress * width,
                y: midY + sin(angle) * amplitude * envelope * maximumHeight
            )
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        return path.cgPath
    }
}

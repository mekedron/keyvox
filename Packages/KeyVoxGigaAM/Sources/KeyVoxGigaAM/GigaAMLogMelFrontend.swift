import Accelerate
import Foundation

/// GigaAM-v4's log-mel front end, matching `gigaam.preprocess.FeatureExtractor` at the `rnnt`
/// revision: 16 kHz mono, a 320-point periodic Hann window, hop 160, `center=False` (no padding,
/// so `(samples - 320) / 160 + 1` frames), the power spectrum's 161 bins, 64 HTK mel filters over
/// 0–8000 Hz without normalization, then `log(clamp(x, 1e-9, 1e9))`.
///
/// Features are laid out mel-bin major, `[melBin * frameStride + frame]`, the encoder's
/// `[1, 64, frames]` input order.
public struct GigaAMLogMelFrontend: Sendable {
    public static let sampleRate = 16_000
    public static let fftLength = 320
    public static let hopLength = 160
    public static let melBinCount = 64
    static let frequencyBinCount = fftLength / 2 + 1
    static let clampFloor: Float = 1e-9
    static let clampCeiling: Float = 1e9

    /// The value a frame of digital silence gets, `log(1e-9)`.
    public static let silenceLogMel: Float = logf(clampFloor)

    private let window: [Float]
    /// Real and imaginary DFT bases, `fftLength x frequencyBinCount`, row-major.
    private let cosineBasis: [Float]
    private let sineBasis: [Float]
    /// `frequencyBinCount x melBinCount`, row-major, as torchaudio's `melscale_fbanks`.
    let melFilterbank: [Float]

    public init() {
        let n = Self.fftLength
        let bins = Self.frequencyBinCount
        window = (0..<n).map { index in
            Float(0.5 - 0.5 * cos(2.0 * Double.pi * Double(index) / Double(n)))
        }

        var cosine = [Float](repeating: 0, count: n * bins)
        var sine = [Float](repeating: 0, count: n * bins)
        for sample in 0..<n {
            for bin in 0..<bins {
                // Reduce the phase index first so large products keep full precision.
                let phase = 2.0 * Double.pi * Double((sample * bin) % n) / Double(n)
                cosine[sample * bins + bin] = Float(cos(phase))
                sine[sample * bins + bin] = Float(-sin(phase))
            }
        }
        cosineBasis = cosine
        sineBasis = sine
        melFilterbank = Self.makeHTKMelFilterbank()
    }

    public static func frameCount(forSampleCount sampleCount: Int) -> Int {
        guard sampleCount >= fftLength else { return 0 }
        return (sampleCount - fftLength) / hopLength + 1
    }

    /// Log-mel features for `samples`, `[melBin * frameCount + frame]`.
    public func features(for samples: [Float]) -> (values: [Float], frameCount: Int) {
        let frameCount = Self.frameCount(forSampleCount: samples.count)
        var values = [Float](repeating: Self.silenceLogMel, count: Self.melBinCount * frameCount)
        guard frameCount > 0 else { return (values, 0) }
        values.withUnsafeMutableBufferPointer { destination in
            samples.withUnsafeBufferPointer { source in
                writeFeatures(
                    for: source,
                    frameCount: frameCount,
                    into: destination.baseAddress!,
                    frameStride: frameCount
                )
            }
        }
        return (values, frameCount)
    }

    /// Writes the features of `samples` into `destination`, whose rows are `frameStride` frames
    /// apart, and fills frames past the audio with `silenceLogMel` up to `frameStride`.
    /// Returns the number of frames computed from the audio, at most `frameStride`.
    @discardableResult
    func writePaddedFeatures(
        for samples: UnsafeBufferPointer<Float>,
        into destination: UnsafeMutablePointer<Float>,
        frameStride: Int
    ) -> Int {
        let frameCount = min(Self.frameCount(forSampleCount: samples.count), frameStride)
        for melBin in 0..<Self.melBinCount {
            let row = destination + melBin * frameStride
            var fill = Self.silenceLogMel
            vDSP_vfill(&fill, row, 1, vDSP_Length(frameStride))
        }
        if frameCount > 0 {
            writeFeatures(for: samples, frameCount: frameCount, into: destination, frameStride: frameStride)
        }
        return frameCount
    }

    private func writeFeatures(
        for samples: UnsafeBufferPointer<Float>,
        frameCount: Int,
        into destination: UnsafeMutablePointer<Float>,
        frameStride: Int
    ) {
        let n = Self.fftLength
        let bins = Self.frequencyBinCount
        let mels = Self.melBinCount
        let source = samples.baseAddress!

        // Windowed frames, frameCount x n.
        var frames = [Float](repeating: 0, count: frameCount * n)
        frames.withUnsafeMutableBufferPointer { framesBuffer in
            window.withUnsafeBufferPointer { windowBuffer in
                for frame in 0..<frameCount {
                    vDSP_vmul(
                        source + frame * Self.hopLength, 1,
                        windowBuffer.baseAddress!, 1,
                        framesBuffer.baseAddress! + frame * n, 1,
                        vDSP_Length(n)
                    )
                }
            }
        }

        // Power spectrum, frameCount x bins.
        var real = [Float](repeating: 0, count: frameCount * bins)
        var imaginary = [Float](repeating: 0, count: frameCount * bins)
        vDSP_mmul(frames, 1, cosineBasis, 1, &real, 1, vDSP_Length(frameCount), vDSP_Length(bins), vDSP_Length(n))
        vDSP_mmul(frames, 1, sineBasis, 1, &imaginary, 1, vDSP_Length(frameCount), vDSP_Length(bins), vDSP_Length(n))
        var power = [Float](repeating: 0, count: frameCount * bins)
        vDSP_vmma(real, 1, real, 1, imaginary, 1, imaginary, 1, &power, 1, vDSP_Length(frameCount * bins))

        // Mel energies, frameCount x mels.
        var mel = [Float](repeating: 0, count: frameCount * mels)
        vDSP_mmul(power, 1, melFilterbank, 1, &mel, 1, vDSP_Length(frameCount), vDSP_Length(mels), vDSP_Length(bins))

        var low = Self.clampFloor
        var high = Self.clampCeiling
        vDSP_vclip(mel, 1, &low, &high, &mel, 1, vDSP_Length(mel.count))
        var count = Int32(mel.count)
        vvlogf(&mel, mel, &count)

        // Transpose into mel-major rows of the destination.
        mel.withUnsafeBufferPointer { melBuffer in
            for melBin in 0..<mels {
                copyStrided(
                    count: frameCount,
                    source: melBuffer.baseAddress! + melBin,
                    sourceStride: mels,
                    destination: destination + melBin * frameStride
                )
            }
        }
    }

    /// torchaudio's `melscale_fbanks(161, 0, 8000, 64, 16000, norm=None, mel_scale="htk")`.
    static func makeHTKMelFilterbank() -> [Float] {
        let bins = frequencyBinCount
        let mels = melBinCount
        let nyquist = Double(sampleRate) / 2
        func hzToMel(_ hz: Double) -> Double { 2595.0 * log10(1.0 + hz / 700.0) }
        func melToHz(_ mel: Double) -> Double { 700.0 * (pow(10.0, mel / 2595.0) - 1.0) }

        let allFrequencies = (0..<bins).map { nyquist * Double($0) / Double(bins - 1) }
        let melMax = hzToMel(nyquist)
        let points = (0..<(mels + 2)).map { melToHz(melMax * Double($0) / Double(mels + 1)) }

        var filterbank = [Float](repeating: 0, count: bins * mels)
        for bin in 0..<bins {
            for melBin in 0..<mels {
                let lower = points[melBin]
                let center = points[melBin + 1]
                let upper = points[melBin + 2]
                let down = (allFrequencies[bin] - lower) / (center - lower)
                let up = (upper - allFrequencies[bin]) / (upper - center)
                filterbank[bin * mels + melBin] = Float(max(0, min(down, up)))
            }
        }
        return filterbank
    }
}

/// Copies `count` floats `sourceStride` apart into consecutive floats.
@inline(__always)
private func copyStrided(
    count: Int,
    source: UnsafePointer<Float>,
    sourceStride: Int,
    destination: UnsafeMutablePointer<Float>
) {
    vDSP_mmov(source, destination, 1, vDSP_Length(count), vDSP_Length(sourceStride), 1)
}

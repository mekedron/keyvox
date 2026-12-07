import Foundation
import XCTest
@testable import KeyVoxGigaAM

/// Checks the Swift front end against GigaAM's own preprocessor. The fixture comes from
/// `Scripts/make_log_mel_reference.py`, which runs the `ai-sage/GigaAM-v4` `rnnt` checkpoint's
/// `FeatureExtractor` on 0.4 s of Russian speech followed by digital silence.
final class GigaAMLogMelFrontendTests: XCTestCase {
    private struct Reference: Decodable {
        let int16Samples: [Int16]
        let frameCount: Int
        let melBins: Int
        let logMel: [[Float]]
    }

    private func loadReference() throws -> Reference {
        let url = try XCTUnwrap(
            Bundle.module.url(
                forResource: "gigaam_v4_log_mel_reference",
                withExtension: "json",
                subdirectory: "Fixtures"
            )
        )
        return try JSONDecoder().decode(Reference.self, from: Data(contentsOf: url))
    }

    func testFeaturesMatchGigaAMPreprocessor() throws {
        let reference = try loadReference()
        let samples = reference.int16Samples.map { Float($0) / 32_768 }
        let frontend = GigaAMLogMelFrontend()

        let (values, frameCount) = frontend.features(for: samples)

        XCTAssertEqual(frameCount, reference.frameCount)
        XCTAssertEqual(reference.melBins, GigaAMLogMelFrontend.melBinCount)
        XCTAssertEqual(reference.logMel.count, GigaAMLogMelFrontend.melBinCount)

        var maximumDifference: Float = 0
        var maximumSpeechDifference: Float = 0
        for melBin in 0..<GigaAMLogMelFrontend.melBinCount {
            XCTAssertEqual(reference.logMel[melBin].count, frameCount)
            for frame in 0..<frameCount {
                let expected = reference.logMel[melBin][frame]
                let actual = values[melBin * frameCount + frame]
                let difference = abs(actual - expected)
                maximumDifference = max(maximumDifference, difference)
                // Bins with real energy carry the speech; near the 1e-9 floor, float rounding in
                // the DFT moves the log more.
                if expected > -10 {
                    maximumSpeechDifference = max(maximumSpeechDifference, difference)
                }
            }
        }

        print("[GigaAMLogMel] max abs diff: \(maximumDifference) overall, \(maximumSpeechDifference) above -10")
        XCTAssertLessThan(maximumSpeechDifference, 5e-4, "max diff on bins above -10: \(maximumSpeechDifference)")
        XCTAssertLessThan(maximumDifference, 1e-2, "max diff overall: \(maximumDifference)")
    }

    func testDigitalSilenceHitsTheClampFloor() throws {
        let frontend = GigaAMLogMelFrontend()
        let (values, frameCount) = frontend.features(for: [Float](repeating: 0, count: 1_600))
        XCTAssertEqual(frameCount, 9)
        for value in values {
            XCTAssertEqual(value, logf(1e-9), accuracy: 1e-5)
        }
    }

    func testFrameCountIsNotCentered() {
        XCTAssertEqual(GigaAMLogMelFrontend.frameCount(forSampleCount: 0), 0)
        XCTAssertEqual(GigaAMLogMelFrontend.frameCount(forSampleCount: 319), 0)
        XCTAssertEqual(GigaAMLogMelFrontend.frameCount(forSampleCount: 320), 1)
        XCTAssertEqual(GigaAMLogMelFrontend.frameCount(forSampleCount: 479), 1)
        XCTAssertEqual(GigaAMLogMelFrontend.frameCount(forSampleCount: 480), 2)
        XCTAssertEqual(GigaAMLogMelFrontend.frameCount(forSampleCount: 480_000), 2_999)
    }

    func testPaddedFeaturesKeepAudioFramesAndFillTheRestWithSilence() throws {
        let reference = try loadReference()
        let samples = reference.int16Samples.map { Float($0) / 32_768 }
        let frontend = GigaAMLogMelFrontend()
        let (unpadded, frameCount) = frontend.features(for: samples)

        let stride = 100
        var padded = [Float](repeating: .nan, count: GigaAMLogMelFrontend.melBinCount * stride)
        let written = samples.withUnsafeBufferPointer { source in
            padded.withUnsafeMutableBufferPointer { destination in
                frontend.writePaddedFeatures(for: source, into: destination.baseAddress!, frameStride: stride)
            }
        }

        XCTAssertEqual(written, frameCount)
        for melBin in 0..<GigaAMLogMelFrontend.melBinCount {
            for frame in 0..<stride {
                let value = padded[melBin * stride + frame]
                if frame < frameCount {
                    XCTAssertEqual(value, unpadded[melBin * frameCount + frame])
                } else {
                    XCTAssertEqual(value, GigaAMLogMelFrontend.silenceLogMel)
                }
            }
        }
    }

    func testFilterbankMatchesTorchaudioShape() {
        let filterbank = GigaAMLogMelFrontend.makeHTKMelFilterbank()
        XCTAssertEqual(filterbank.count, 161 * 64)
        // The DC bin and the Nyquist bin sit on the outer edges of the first and last filters.
        for melBin in 0..<64 {
            XCTAssertEqual(filterbank[melBin], 0)
            XCTAssertEqual(filterbank[160 * 64 + melBin], 0, accuracy: 1e-6)
        }
        // Every filter has a positive peak.
        for melBin in 0..<64 {
            let column = (0..<161).map { filterbank[$0 * 64 + melBin] }
            XCTAssertGreaterThan(column.max() ?? 0, 0)
            XCTAssertLessThanOrEqual(column.max() ?? 0, 1)
        }
    }
}

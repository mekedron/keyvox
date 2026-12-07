import Foundation
import XCTest
@testable import KeyVoxGigaAM

final class GigaAMDecodingTests: XCTestCase {
    /// Replays scripted joint outputs: for each (frame, emitted-so-far) it returns the next token.
    private struct ScriptedSteps: GigaAMTransducerSteps {
        typealias Prediction = Int

        let vocabularySize: Int
        /// Tokens to emit per frame, in order; anything past the list is blank.
        let script: [Int: [Int]]
        let recorder: Recorder

        final class Recorder {
            var predictions: [Int] = []
        }

        var blank: Int { vocabularySize }

        func initialPrediction() throws -> Int {
            recorder.predictions.append(blank)
            return 0
        }

        func prediction(after tokenID: Int, from prediction: Int) throws -> Int {
            recorder.predictions.append(tokenID)
            return prediction + 1
        }

        func logits(encoderFrame: Int, prediction: Int) throws -> [Float] {
            let emittedBefore = script.filter { $0.key < encoderFrame }.values.reduce(0) { $0 + $1.count }
            let onFrame = prediction - emittedBefore
            let tokens = script[encoderFrame] ?? []
            let winner = onFrame < tokens.count ? tokens[onFrame] : blank
            var logits = [Float](repeating: 0, count: vocabularySize + 1)
            logits[winner] = 5
            return logits
        }
    }

    func testGreedyDecodingEmitsPerFrameAndAdvancesOnBlank() throws {
        let recorder = ScriptedSteps.Recorder()
        let steps = ScriptedSteps(vocabularySize: 8, script: [0: [3], 2: [4, 5], 3: []], recorder: recorder)

        let emitted = try GigaAMGreedyDecoder.decode(encoderFrameCount: 4, blankTokenID: 8, steps: steps)

        XCTAssertEqual(emitted.map(\.tokenID), [3, 4, 5])
        XCTAssertEqual(emitted.map(\.encoderFrame), [0, 2, 2])
        // The prediction network starts from blank and advances only on emitted tokens.
        XCTAssertEqual(recorder.predictions, [8, 3, 4, 5])
        for token in emitted {
            // softmax of one logit of 5 against eight of 0.
            XCTAssertEqual(token.confidence, expf(5) / (expf(5) + 8), accuracy: 1e-5)
        }
    }

    func testGreedyDecodingCapsSymbolsPerFrame() throws {
        let recorder = ScriptedSteps.Recorder()
        let steps = ScriptedSteps(
            vocabularySize: 8,
            script: [0: Array(repeating: 2, count: 20)],
            recorder: recorder
        )

        let emitted = try GigaAMGreedyDecoder.decode(
            encoderFrameCount: 1,
            blankTokenID: 8,
            maxSymbolsPerFrame: 10,
            steps: steps
        )

        XCTAssertEqual(emitted.count, 10)
    }

    func testGreedyDecodingStopsWhenCancelled() {
        struct Cancelled: Error {}
        let steps = ScriptedSteps(vocabularySize: 8, script: [:], recorder: .init())
        XCTAssertThrowsError(
            try GigaAMGreedyDecoder.decode(
                encoderFrameCount: 100,
                blankTokenID: 8,
                steps: steps,
                checkCancellation: { throw Cancelled() }
            )
        )
    }

    func testVocabularyDecodesSentencePieceText() {
        let vocabulary = GigaAMVocabulary(pieces: ["<unk>", "▁При", "вет", ",", "▁мир", "!", "▁He", "llo", "▁2", "3", "°"])
        XCTAssertEqual(vocabulary.blankTokenID, 11)
        XCTAssertEqual(vocabulary.text(for: [1, 2, 3, 4, 5]), "Привет, мир!")
        XCTAssertEqual(vocabulary.text(for: [6, 7, 8, 9, 10]), "Hello 23°")
        XCTAssertEqual(vocabulary.text(for: [0, 6, 7, 11, 99]), "Hello")
        XCTAssertEqual(vocabulary.text(for: []), "")
    }

    func testVocabularyLoadsTokenList() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        try Data(#"["<unk>", "▁t", "▁п"]"#.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let vocabulary = try GigaAMVocabulary(contentsOf: url)
        XCTAssertEqual(vocabulary.pieces, ["<unk>", "▁t", "▁п"])
        XCTAssertEqual(vocabulary.blankTokenID, 3)
    }

    func testEncodedFrameCountFollowsTheSubsampling() {
        #if canImport(CoreML)
        XCTAssertEqual(GigaAMCoreMLBackend.encodedFrameCount(forMelFrameCount: 1), 1)
        XCTAssertEqual(GigaAMCoreMLBackend.encodedFrameCount(forMelFrameCount: 4), 1)
        XCTAssertEqual(GigaAMCoreMLBackend.encodedFrameCount(forMelFrameCount: 5), 2)
        XCTAssertEqual(GigaAMCoreMLBackend.encodedFrameCount(forMelFrameCount: 751), 188)
        XCTAssertEqual(GigaAMCoreMLBackend.encodedFrameCount(forMelFrameCount: 2_999), 750)
        XCTAssertEqual(GigaAMCoreMLBackend.maximumWindowSamples, 480_000)
        #endif
    }

    func testFloat16BitsConversion() {
        #if canImport(CoreML)
        XCTAssertEqual(Float(float16Bits: 0x0000), 0)
        XCTAssertEqual(Float(float16Bits: 0x3C00), 1)
        XCTAssertEqual(Float(float16Bits: 0xC000), -2)
        XCTAssertEqual(Float(float16Bits: 0x3555), 0.333251953125)
        XCTAssertEqual(Float(float16Bits: 0x0001), 5.9604645e-08)
        XCTAssertEqual(Float(float16Bits: 0x7BFF), 65_504)
        XCTAssertEqual(Float(float16Bits: 0x7C00), .infinity)
        #endif
    }
}

final class GigaAMAudioWindowPlannerTests: XCTestCase {
    func testShortAudioIsOneWindow() {
        let samples = [Float](repeating: 0.1, count: 1_000)
        XCTAssertEqual(
            GigaAMAudioWindowPlanner.windows(sampleCount: samples.count, maximumWindowSamples: 480_000, samples: samples),
            [.init(startSample: 0, endSample: 1_000)]
        )
        XCTAssertEqual(GigaAMAudioWindowPlanner.windows(sampleCount: 0, maximumWindowSamples: 480_000, samples: []), [])
    }

    func testLongAudioCutsAtTheQuietestStretchAndCoversEverything() {
        // 70 s of loud noise with a 0.3 s pause at 26 s and another at 51 s.
        var generator = SystemRandomNumberGenerator()
        var samples = (0..<(70 * 16_000)).map { _ in Float.random(in: -0.5...0.5, using: &generator) }
        for pauseStart in [26 * 16_000, 51 * 16_000] {
            for index in pauseStart..<(pauseStart + 4_800) {
                samples[index] = 0
            }
        }

        let windows = GigaAMAudioWindowPlanner.windows(
            sampleCount: samples.count,
            maximumWindowSamples: 480_000,
            samples: samples
        )

        XCTAssertEqual(windows.count, 3)
        XCTAssertEqual(windows.first?.startSample, 0)
        XCTAssertEqual(windows.last?.endSample, samples.count)
        for (previous, next) in zip(windows, windows.dropFirst()) {
            XCTAssertEqual(previous.endSample, next.startSample)
        }
        for window in windows {
            XCTAssertLessThanOrEqual(window.endSample - window.startSample, 480_000)
        }
        // Each cut lands inside a pause.
        XCTAssertTrue((26 * 16_000)...(26 * 16_000 + 4_800) ~= windows[0].endSample, "\(windows)")
        XCTAssertTrue((51 * 16_000)...(51 * 16_000 + 4_800) ~= windows[1].endSample, "\(windows)")
    }

    func testAudioWithoutPausesStillSplitsWithinTheLimit() {
        let samples = [Float](repeating: 0.25, count: 65 * 16_000)
        let windows = GigaAMAudioWindowPlanner.windows(
            sampleCount: samples.count,
            maximumWindowSamples: 480_000,
            samples: samples
        )
        XCTAssertGreaterThanOrEqual(windows.count, 3)
        XCTAssertEqual(windows.last?.endSample, samples.count)
        for window in windows {
            XCTAssertLessThanOrEqual(window.endSample - window.startSample, 480_000)
            XCTAssertGreaterThan(window.endSample, window.startSample)
        }
    }
}

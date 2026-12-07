#if os(macOS) && canImport(CoreML)
import AVFoundation
import CoreML
import CryptoKit
import Foundation
import KeyVoxParakeet
import XCTest
@testable import KeyVoxGigaAM

/// End-to-end transcription with the real model. Opt in with `KEYVOX_RUN_GIGAAM_LIVE_TESTS=1`.
///
/// The model comes from `KEYVOX_GIGAAM_MODEL_DIR` when set; otherwise the pinned Hugging Face
/// revision is downloaded once into `~/Library/Caches/KeyVoxGigaAMTests`. Speech is made with
/// `say` (Milena for Russian, Samantha for English) and converted to 16 kHz mono with
/// `afconvert`. `KEYVOX_GIGAAM_COMPUTE_UNITS` picks the encoder's compute units: `cpu`
/// (default), `gpu`, `ane`, or `all`.
final class GigaAMLiveModelTests: XCTestCase {
    static let repository = "smkrv/gigaam-v4-e2e-rnnt-coreml"
    static let revision = "4501b92b55f6a6d22adc2bbd3f58491b999e0d32"
    static let files: [(path: String, sha256: String)] = [
        ("tokens.json", "378b4f20614bff4a70560d1b2b434a78a4d2e38dca24b4a80d8765149acf061d"),
        ("GigaAMv4Encoder.mlpackage/Manifest.json", "0630272118ee26be7fcdc12f25ee31ad03b9ed736fccef2ace635fb176894a00"),
        ("GigaAMv4Encoder.mlpackage/Data/com.apple.CoreML/model.mlmodel", "8a7ccad1d408d7bd0abf1cb33ea4230cb42e5907792f63e1a82f87f5f2dcc695"),
        ("GigaAMv4Encoder.mlpackage/Data/com.apple.CoreML/weights/weight.bin", "4b603bf7fd65eb51f271b4104afcf6345ec6f3c46fc559cb4551a9cd4e9fd6f8"),
        ("GigaAMv4DecoderStep.mlpackage/Manifest.json", "17318ef018cd07c2f0e3846df372cb71ffb26428e3900a011372ab292b843395"),
        ("GigaAMv4DecoderStep.mlpackage/Data/com.apple.CoreML/model.mlmodel", "6c38066ce00c07e8f7b09204b62dfd0a7a377d59d1c98b8a8bba3791951c9e4b"),
        ("GigaAMv4DecoderStep.mlpackage/Data/com.apple.CoreML/weights/weight.bin", "b31da45fb56c79e1b9cb2d39ff63ef907e8eb8d554f21f5506e9bf8ed8f24b46"),
        ("GigaAMv4JointStep.mlpackage/Manifest.json", "1ae2246d802402d8edff4c3e9c0afe697f3b8e24c54d1c90287ecd7bd84c1cf0"),
        ("GigaAMv4JointStep.mlpackage/Data/com.apple.CoreML/model.mlmodel", "37ba1347756fa1c3f248b8eb8490ac05f7b07b1c3852aa4d5ba6d859867054a2"),
        ("GigaAMv4JointStep.mlpackage/Data/com.apple.CoreML/weights/weight.bin", "504e10d0822ad73a34702686a08dca7851a3cced785a986521377a12042846dd"),
    ]

    static let russianText = "Привет! Сегодня я проверяю распознавание русской речи на айфоне. Погода хорошая, температура двадцать три градуса."
    static let englishText = "Hello there. This is a quick test of English dictation on the iPhone. The meeting starts at three o'clock."

    private var modelDirectoryURL: URL!
    private var workDirectoryURL: URL!

    override func setUp() async throws {
        try await super.setUp()
        guard ProcessInfo.processInfo.environment["KEYVOX_RUN_GIGAAM_LIVE_TESTS"] == "1" else {
            throw XCTSkip("Set KEYVOX_RUN_GIGAAM_LIVE_TESTS=1 to run the GigaAM model tests.")
        }
        modelDirectoryURL = try await Self.modelDirectory()
        workDirectoryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("KeyVoxGigaAMLive-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDirectoryURL, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let workDirectoryURL {
            try? FileManager.default.removeItem(at: workDirectoryURL)
        }
        try await super.tearDown()
    }

    func testTranscribesRussianAndEnglishSpeech() async throws {
        let russian = try speech(Self.russianText, voice: "Milena", name: "ru")
        let english = try speech(Self.englishText, voice: "Samantha", name: "en")

        for (label, units) in computeUnitsUnderTest() {
            let loadStart = Date()
            let backend = try GigaAMCoreMLBackend(modelDirectoryURL: modelDirectoryURL, encoderComputeUnits: units)
            let loadSeconds = Date().timeIntervalSince(loadStart)
            print("[GigaAMLive] \(label) load \(String(format: "%.2f", loadSeconds))s footprint \(Self.footprintMegabytes()) MB")

            // The first run pays Core ML's specialization; time the second.
            _ = try await backend.transcribe(audioFrames: russian, params: .default)

            for (language, audio) in [("ru", russian), ("en", english)] {
                let start = Date()
                let result = try await backend.transcribe(audioFrames: audio, params: .default)
                let seconds = Date().timeIntervalSince(start)
                let text = result.segments.map(\.text).joined(separator: " ")
                print("[GigaAMLive] \(label) \(language) \(String(format: "%.2f", Double(audio.count) / 16_000))s audio in \(String(format: "%.3f", seconds))s, confidence \(result.segments.first?.confidence ?? 0): \(text)")
                print("[GigaAMLive] \(label) footprint after \(language): \(Self.footprintMegabytes()) MB")

                let words = Self.words(in: text)
                if language == "ru" {
                    for expected in ["привет", "сегодня", "проверяю", "распознавание", "русской", "речи", "погода", "хорошая", "температура"] {
                        XCTAssertTrue(words.contains(expected), "\(label): missing \(expected) in \(text)")
                    }
                } else {
                    for expected in ["hello", "quick", "test", "english", "dictation", "iphone", "meeting", "starts"] {
                        XCTAssertTrue(words.contains(expected), "\(label): missing \(expected) in \(text)")
                    }
                }
                XCTAssertEqual(result.segments.count, 1)
            }
        }
    }

    func testTranscribesAudioLongerThanTheEncoderWindow() async throws {
        let russian = try speech(Self.russianText, voice: "Milena", name: "ru")
        let pause = [Float](repeating: 0, count: 8_000)
        var long: [Float] = []
        while long.count < 40 * 16_000 {
            long += russian + pause
        }

        let backend = try GigaAMCoreMLBackend(modelDirectoryURL: modelDirectoryURL)
        let start = Date()
        let result = try await backend.transcribe(audioFrames: long, params: .default)
        let text = result.segments.map(\.text).joined(separator: " ")
        print("[GigaAMLive] long \(String(format: "%.1f", Double(long.count) / 16_000))s in \(String(format: "%.2f", Date().timeIntervalSince(start)))s: \(text)")

        let repetitions = long.count / (russian.count + pause.count)
        let occurrences = Self.words(in: text).filter { $0 == "распознавание" }.count
        XCTAssertGreaterThanOrEqual(occurrences, repetitions - 1, text)
    }

    /// The app's install: compile the downloaded packages, delete them, and load the compiled models.
    func testInstallCompilesPackagesAndKeepsOnlyCompiledModels() async throws {
        let fileManager = FileManager.default
        let installURL = workDirectoryURL.appendingPathComponent("gigaam", isDirectory: true)
        try fileManager.createDirectory(at: installURL, withIntermediateDirectories: true)
        for item in [GigaAMModelFiles.vocabularyFilename] + GigaAMModelFiles.modelNames.map({ "\($0).mlpackage" }) {
            try fileManager.copyItem(
                at: modelDirectoryURL.appendingPathComponent(item),
                to: installURL.appendingPathComponent(item)
            )
        }

        XCTAssertFalse(GigaAMModelFiles.hasCompiledModels(in: installURL))
        try GigaAMModelFiles.compileModelPackages(in: installURL, removingPackages: true)

        XCTAssertTrue(GigaAMModelFiles.hasCompiledModels(in: installURL))
        for name in GigaAMModelFiles.modelNames {
            XCTAssertFalse(fileManager.fileExists(atPath: GigaAMModelFiles.modelPackageURL(named: name, in: installURL).path))
        }
        let leftovers = try fileManager.contentsOfDirectory(atPath: installURL.path).filter { $0.hasPrefix(".") }
        XCTAssertEqual(leftovers, [])

        let backend = try GigaAMCoreMLBackend(modelDirectoryURL: installURL)
        let russian = try speech(Self.russianText, voice: "Milena", name: "ru")
        let result = try await backend.transcribe(audioFrames: russian, params: .default)
        XCTAssertTrue(Self.words(in: result.segments.map(\.text).joined()).contains("распознавание"))
    }

    func testCancellationStopsTranscription() async throws {
        let russian = try speech(Self.russianText, voice: "Milena", name: "ru")
        let backend = try GigaAMCoreMLBackend(modelDirectoryURL: modelDirectoryURL)
        let task = Task { try await backend.transcribe(audioFrames: russian + russian + russian + russian + russian, params: .default) }
        backend.cancelCurrentTranscription()
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("expected cancellation")
        } catch {
            XCTAssertEqual(error as? ParakeetError, .cancelled)
        }
    }

    // MARK: - Support

    private func computeUnitsUnderTest() -> [(String, MLComputeUnits)] {
        switch ProcessInfo.processInfo.environment["KEYVOX_GIGAAM_COMPUTE_UNITS"] ?? "cpu" {
        case "gpu": return [("cpuAndGPU", .cpuAndGPU)]
        case "ane": return [("cpuAndNeuralEngine", .cpuAndNeuralEngine)]
        case "all": return [("cpuOnly", .cpuOnly), ("cpuAndGPU", .cpuAndGPU), ("cpuAndNeuralEngine", .cpuAndNeuralEngine)]
        default: return [("cpuOnly", .cpuOnly)]
        }
    }

    private func speech(_ text: String, voice: String, name: String) throws -> [Float] {
        let aiffURL = workDirectoryURL.appendingPathComponent("\(name).aiff")
        let wavURL = workDirectoryURL.appendingPathComponent("\(name).wav")
        try Self.run("/usr/bin/say", ["-v", voice, "-o", aiffURL.path, text])
        try Self.run("/usr/bin/afconvert", ["-f", "WAVE", "-d", "LEI16@16000", "-c", "1", aiffURL.path, wavURL.path])

        let file = try AVAudioFile(forReading: wavURL, commonFormat: .pcmFormatFloat32, interleaved: false)
        XCTAssertEqual(file.processingFormat.sampleRate, 16_000)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let channel = try XCTUnwrap(buffer.floatChannelData?[0])
        return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    }

    private static func words(in text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.letters.inverted)
            .filter { !$0.isEmpty }
    }

    private static func run(_ executable: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw NSError(domain: "GigaAMLiveModelTests", code: Int(process.terminationStatus), userInfo: [
                NSLocalizedDescriptionKey: "\(executable) \(arguments.joined(separator: " ")) failed",
            ])
        }
    }

    private static func footprintMegabytes() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return -1 }
        return Int(info.phys_footprint / 1_048_576)
    }

    private static func modelDirectory() async throws -> URL {
        let fileManager = FileManager.default
        if let path = ProcessInfo.processInfo.environment["KEYVOX_GIGAAM_MODEL_DIR"] {
            return URL(fileURLWithPath: path, isDirectory: true)
        }

        let directory = fileManager.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("KeyVoxGigaAMTests/\(revision)", isDirectory: true)
        for file in files {
            let destination = directory.appendingPathComponent(file.path)
            if fileManager.fileExists(atPath: destination.path) {
                continue
            }
            var url = URL(string: "https://huggingface.co/\(repository)/resolve/\(revision)")!
            for component in file.path.split(separator: "/") {
                url.appendPathComponent(String(component))
            }
            print("[GigaAMLive] downloading \(file.path)")
            let (temporaryURL, response) = try await URLSession.shared.download(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw NSError(domain: "GigaAMLiveModelTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "download failed: \(url)"])
            }
            let digest = try sha256(of: temporaryURL)
            guard digest == file.sha256 else {
                throw NSError(domain: "GigaAMLiveModelTests", code: 2, userInfo: [NSLocalizedDescriptionKey: "SHA-256 mismatch for \(file.path)"])
            }
            try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fileManager.moveItem(at: temporaryURL, to: destination)
        }
        return directory
    }

    private static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 8 * 1_048_576), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
#endif

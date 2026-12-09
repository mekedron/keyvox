import Foundation
import QuartzCore
import Testing
@testable import KeyVox_iOS

/// The keyboard's timings: each kind keeps its newest samples and a count, summarized by its 50th and
/// 95th percentiles and maximum; a moment marked on the main thread ends with the run loop's turn; and
/// the file written carries on from the one an earlier process wrote, holding durations and counts
/// only.
@MainActor
struct KeyboardPerformanceLogTests {
    @Test func aSummaryGivesThePercentilesAndTheMaximum() {
        let summary = KeyboardPerformanceLog.summary(of: (1...100).map(Float.init), count: 100)
        #expect(summary.count == 100)
        #expect(summary.sampleCount == 100)
        #expect(summary.p50 == 51)
        #expect(summary.p95 == 95)
        #expect(summary.max == 100)
    }

    @Test func eachKindKeepsItsNewestSamplesAndCountsThemAll() {
        let log = KeyboardPerformanceLog(fileURL: { nil })
        let total = KeyboardPerformanceLog.recentSampleLimit + 88
        for value in 0..<total {
            log.record(.predictionCompute, Double(value))
        }
        log.record(.keyDown, 3)

        let summaries = log.summaries()
        let compute = summaries[.predictionCompute]
        #expect(compute?.count == total)
        #expect(compute?.sampleCount == KeyboardPerformanceLog.recentSampleLimit)
        #expect(compute?.max == Double(total - 1))
        #expect(summaries[.keyDown]?.p50 == 3)
        #expect(summaries[.spaceKeyUp] == nil)
    }

    @Test func aMomentMarkedOnTheMainThreadEndsWithItsTurn() async throws {
        let log = KeyboardPerformanceLog(fileURL: { nil })
        log.markUntilIdle(.letterKeyUp, since: CACurrentMediaTime() - 0.005)
        #expect(log.summaries()[.letterKeyUp] == nil)

        try await Task.sleep(for: .milliseconds(50))

        let summary = try #require(log.summaries()[.letterKeyUp])
        #expect(summary.count == 1)
        #expect(summary.max >= 5)
    }

    @Test func aMemoryEventRecordsTheFootprintAfterItAndItsGrowth() async throws {
        let log = KeyboardPerformanceLog(fileURL: { nil })
        log.noteMemory(.emojiPage)
        log.noteMemory(.memoryWarning)
        #expect(log.summaries()[.memoryAfterEmojiPage] == nil)

        try await Task.sleep(for: .seconds(KeyboardPerformanceLog.memorySettleDelay + 0.5))

        let summaries = log.summaries()
        let after = try #require(summaries[.memoryAfterEmojiPage])
        #expect(after.count == 1)
        #expect(after.max > 1)
        #expect(summaries[.memoryGrowthEmojiPage]?.count == 1)
        #expect(summaries[.memoryAfterMemoryWarning]?.count == 1)
        #expect(summaries[.memoryFreedByWarning]?.count == 1)
        #expect(KeyboardPerformanceLog.Kind.memoryGrowthEmojiPage.isMemory)
        #expect(KeyboardPerformanceLog.Kind.launchToFirstLayout.isMemory == false)
    }

    @Test func eachLaunchStepIsRecordedOnceBeforeTheFirstFrame() {
        let log = KeyboardPerformanceLog(fileURL: { nil })
        log.noteLaunchStep(.launchToControllerInit)
        log.noteLaunchStep(.launchToControllerInit)
        log.noteLaunchStep(.launchToViewWillAppear)
        log.keyboardShowedFirstFrame()
        log.noteLaunchStep(.launchToFirstLayout)

        let summaries = log.summaries()
        #expect(summaries[.launchToControllerInit]?.count == 1)
        #expect(summaries[.launchToViewWillAppear]?.count == 1)
        #expect(summaries[.launchToFirstLayout] == nil)
    }

    @Test func theFileCarriesOnFromTheLastProcessAndHoldsOnlyTimings() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("keyboard-timings.json")

        let earlier = KeyboardPerformanceLog(fileURL: { url })
        earlier.record(.spaceKeyUp, 2)
        earlier.record(.spaceKeyUp, 4)
        earlier.flush()
        earlier.waitForWrites()

        let later = KeyboardPerformanceLog(fileURL: { url })
        later.record(.spaceKeyUp, 6)
        later.flush()
        later.waitForWrites()

        let document = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let kinds = try #require(document["kinds"] as? [String: [String: Any]])
        let space = try #require(kinds["spaceKeyUp"])
        #expect(space["count"] as? Int == 3)
        #expect(space["recent"] as? [Double] == [2, 4, 6])
        #expect(space["p50"] as? Double == 4)
        #expect(space["max"] as? Double == 6)
        #expect(space["unit"] as? String == "ms")
        #expect(Set(kinds.keys).isSubset(of: Set(KeyboardPerformanceLog.Kind.allCases.map(\.rawValue))))
        #expect(Set(document.keys).isSubset(of: ["version", "updated", "kinds", "build", "appVersion", "device", "system", "footprintMB", "peakFootprintMB"]))
    }

    @Test func aNewBuildStartsTheSamplesOver() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("keyboard-timings.json")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let olderBuild: [String: Any] = [
            "version": 1,
            "build": "older-build",
            "kinds": ["spaceKeyUp": ["count": 2, "recent": [20.0, 40.0]]],
        ]
        try JSONSerialization.data(withJSONObject: olderBuild).write(to: url)
        #expect(KeyboardPerformanceLog.read(url, build: "older-build")?[.spaceKeyUp]?.count == 2)
        #expect(KeyboardPerformanceLog.read(url, build: "newer-build") == nil)

        let log = KeyboardPerformanceLog(fileURL: { url })
        log.record(.spaceKeyUp, 6)
        log.flush()
        log.waitForWrites()

        let document = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let kinds = try #require(document["kinds"] as? [String: [String: Any]])
        let space = try #require(kinds["spaceKeyUp"])
        #expect(space["count"] as? Int == 1)
        #expect(space["recent"] as? [Double] == [6])
    }
}

import Foundation
import Testing
@testable import KeyVox_iOS

@MainActor
struct LiveDictationPreviewTranscriberTests {
    /// A transcriber driven by hand: the test sets the audio and the time, calls `check()`, and
    /// finishes each pass itself.
    @MainActor
    private final class Harness {
        var now: TimeInterval = 100
        var duration: TimeInterval = 0
        var isRecording = true
        var passes: [(frames: [Float], completion: @MainActor (String?) -> Void)] = []
        var cancelCount = 0
        var published: [String] = []
        var transcriber: LiveDictationPreviewTranscriber!

        init() {
            transcriber = LiveDictationPreviewTranscriber(
                audioDuration: { [unowned self] in self.duration },
                audioFrames: { [unowned self] in Array(repeating: 0.1, count: Int(self.duration * 16_000)) },
                transcribe: { [unowned self] frames, completion in
                    self.passes.append((frames, completion))
                },
                cancelPass: { [unowned self] in self.cancelCount += 1 },
                onText: { [unowned self] text in self.published.append(text) },
                isRecording: { [unowned self] in self.isRecording },
                clock: { [unowned self] in self.now }
            )
        }
    }

    @Test func scheduleWaitsForEnoughAudioTimeAndNoRunningPass() {
        let schedule = LiveDictationPreviewTranscriber.Schedule.standard

        #expect(schedule.startsPass(now: 0, audioDuration: 0.5, lastPassStartedAt: nil, lastPassAudioDuration: 0, isPassRunning: false) == false)
        #expect(schedule.startsPass(now: 0, audioDuration: 1, lastPassStartedAt: nil, lastPassAudioDuration: 0, isPassRunning: false))
        #expect(schedule.startsPass(now: 0, audioDuration: 1, lastPassStartedAt: nil, lastPassAudioDuration: 0, isPassRunning: true) == false)
        // Too soon after the last pass.
        #expect(schedule.startsPass(now: 1, audioDuration: 3, lastPassStartedAt: 0, lastPassAudioDuration: 1, isPassRunning: false) == false)
        // Late enough, but too little new audio.
        #expect(schedule.startsPass(now: 2, audioDuration: 1.1, lastPassStartedAt: 0, lastPassAudioDuration: 1, isPassRunning: false) == false)
        #expect(schedule.startsPass(now: 2, audioDuration: 2, lastPassStartedAt: 0, lastPassAudioDuration: 1, isPassRunning: false))
        // A recording too long to preview.
        #expect(schedule.startsPass(now: 0, audioDuration: schedule.maximumAudioDuration + 1, lastPassStartedAt: nil, lastPassAudioDuration: 0, isPassRunning: false) == false)
    }

    @Test func passTranscribesTheWholeRecordingAndPublishesItsWords() {
        let harness = Harness()
        harness.transcriber.start()
        harness.duration = 1
        harness.transcriber.check()

        #expect(harness.passes.count == 1)
        #expect(harness.passes.first?.frames.count == 16_000)

        harness.passes[0].completion("  hello there ")
        #expect(harness.transcriber.text == "hello there")
        #expect(harness.published == ["hello there"])

        harness.now += 2
        harness.duration = 2.5
        harness.transcriber.check()
        #expect(harness.passes.count == 2)
        #expect(harness.passes.last?.frames.count == 40_000)
        harness.transcriber.stop()
    }

    @Test func onePassAtATime() {
        let harness = Harness()
        harness.transcriber.start()
        harness.duration = 1
        harness.transcriber.check()
        harness.now += 5
        harness.duration = 6
        harness.transcriber.check()

        #expect(harness.passes.count == 1)
        harness.transcriber.stop()
    }

    @Test func emptyOrFailedPassKeepsTheEarlierWords() {
        let harness = Harness()
        harness.transcriber.start()
        harness.duration = 1
        harness.transcriber.check()
        harness.passes[0].completion("hello")
        harness.now += 2
        harness.duration = 3
        harness.transcriber.check()
        harness.passes[1].completion(nil)

        #expect(harness.transcriber.text == "hello")
        #expect(harness.published == ["hello"])
        harness.transcriber.stop()
    }

    @Test func passFinishingAfterStopIsIgnored() {
        let harness = Harness()
        harness.transcriber.start()
        harness.duration = 1
        harness.transcriber.check()
        harness.transcriber.stop()
        harness.passes[0].completion("late words")

        #expect(harness.transcriber.text.isEmpty)
        #expect(harness.published.isEmpty)
        #expect(harness.cancelCount == 0)
    }

    @Test func stoppingBeforeTheFinalTranscriptionCancelsOnlyARunningPass() {
        let harness = Harness()
        harness.transcriber.start()
        harness.transcriber.stopAndCancelPass()
        #expect(harness.cancelCount == 0)

        harness.transcriber.start()
        harness.duration = 1
        harness.transcriber.check()
        harness.transcriber.stopAndCancelPass()

        #expect(harness.cancelCount == 1)
        #expect(harness.transcriber.isRunning == false)
        harness.passes[0].completion("late words")
        #expect(harness.published.isEmpty)
    }

    @Test func recordingEndedElsewhereStopsWithoutCancelling() {
        let harness = Harness()
        harness.transcriber.start()
        harness.duration = 1
        harness.transcriber.check()
        harness.isRecording = false
        harness.transcriber.check()

        #expect(harness.transcriber.isRunning == false)
        #expect(harness.cancelCount == 0)
        harness.passes[0].completion("late words")
        #expect(harness.published.isEmpty)
    }

    @Test func lostPassStopsBlockingNewPasses() {
        let harness = Harness()
        harness.transcriber.start()
        harness.duration = 1
        harness.transcriber.check()
        harness.now += LiveDictationPreviewTranscriber.Schedule.standard.lostPassTimeout
        harness.duration = 10
        harness.transcriber.check()

        #expect(harness.passes.count == 2)
        harness.passes[0].completion("lost")
        #expect(harness.published.isEmpty)
        harness.passes[1].completion("found")
        #expect(harness.published == ["found"])
        harness.transcriber.stop()
    }

    @Test func previewRunsWithFullScreenDictationOrTypeWhileSpeakingOn() {
        let suiteName = "LiveDictationPreviewTranscriberTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        // Full-Screen Dictation is on by default and always shows the words.
        #expect(AppSettingsStore.resolvedProducesLiveDictationPreview(from: defaults))
        defaults.set(false, forKey: UserDefaultsKeys.fullScreenDictationEnabled)
        #expect(AppSettingsStore.resolvedProducesLiveDictationPreview(from: defaults) == false)
        // Type While Speaking types them without it.
        defaults.set(true, forKey: UserDefaultsKeys.dictationTypeWhileSpeakingEnabled)
        #expect(AppSettingsStore.resolvedProducesLiveDictationPreview(from: defaults))
        // The retired Show Words While Speaking changes nothing.
        defaults.set(true, forKey: UserDefaultsKeys.fullScreenDictationEnabled)
        defaults.set(false, forKey: UserDefaultsKeys.dictationTypeWhileSpeakingEnabled)
        defaults.set(false, forKey: UserDefaultsKeys.retiredDictationLivePreviewEnabled)
        #expect(AppSettingsStore.resolvedProducesLiveDictationPreview(from: defaults))
    }
}

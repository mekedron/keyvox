import Foundation
import KeyVoxCore

/// Transcribes a recording again and again while it records, so the dictation-only keyboard can
/// show the words as they are spoken.
///
/// The dictation models only transcribe a whole recording, so each pass transcribes everything
/// recorded so far with the same provider the final transcription uses, without the dictionary
/// prompt, post-processing, or Vibes. A pass starts only when none is running, at most once per
/// `Schedule.interval`, and only once enough new audio came in, so a slow model previews less often
/// rather than falling behind. The final transcription never comes from a preview: the caller
/// stops the preview first (`stopAndCancelPass()`), which cancels a pass still running,
/// and then runs the dictation pipeline on the whole recording as it always does. A provider's
/// newer request replaces an older one, so a pass that is still running when the final
/// transcription starts never reports.
@MainActor
final class LiveDictationPreviewTranscriber {
    /// When passes run.
    nonisolated struct Schedule: Equatable, Sendable {
        /// The least time from the start of one pass to the start of the next.
        var interval: TimeInterval = 1.5
        /// The least audio a first pass transcribes.
        var minimumAudioDuration: TimeInterval = 0.8
        /// The least audio recorded since the last pass started before another one starts.
        var minimumNewAudioDuration: TimeInterval = 0.4
        /// Recordings longer than this stop being previewed, bounding the cost of each pass.
        var maximumAudioDuration: TimeInterval = 180
        /// How often the transcriber checks whether a pass is due.
        var checkInterval: TimeInterval = 0.25
        /// How long a pass may run before it is taken as lost, such as one another request
        /// replaced, so passes start again.
        var lostPassTimeout: TimeInterval = 30

        static let standard = Schedule()

        /// Whether a pass is due now, `audioDuration` seconds into the recording.
        func startsPass(
            now: TimeInterval,
            audioDuration: TimeInterval,
            lastPassStartedAt: TimeInterval?,
            lastPassAudioDuration: TimeInterval,
            isPassRunning: Bool
        ) -> Bool {
            guard !isPassRunning,
                  audioDuration >= minimumAudioDuration,
                  audioDuration <= maximumAudioDuration else {
                return false
            }
            guard let lastPassStartedAt else { return true }
            return now - lastPassStartedAt >= interval
                && audioDuration - lastPassAudioDuration >= minimumNewAudioDuration
        }
    }

    typealias Transcribe = @MainActor (_ audioFrames: [Float], _ completion: @escaping @MainActor (String?) -> Void) -> Void

    /// The words of the latest pass, empty until one has words.
    private(set) var text = ""
    private(set) var isRunning = false

    private let schedule: Schedule
    private let audioDuration: @MainActor () -> TimeInterval
    private let audioFrames: @MainActor () -> [Float]
    private let transcribe: Transcribe
    private let cancelPass: @MainActor () -> Void
    private let onText: @MainActor (String) -> Void
    private let isRecording: @MainActor () -> Bool
    private let clock: () -> TimeInterval

    private var isPassRunning = false
    /// Changes whenever the transcriber starts or stops, so a pass from before is ignored.
    private var generation = 0
    private var lastPassStartedAt: TimeInterval?
    private var lastPassAudioDuration: TimeInterval = 0
    private var checkTask: Task<Void, Never>?

    init(
        schedule: Schedule = .standard,
        audioDuration: @escaping @MainActor () -> TimeInterval,
        audioFrames: @escaping @MainActor () -> [Float],
        transcribe: @escaping Transcribe,
        cancelPass: @escaping @MainActor () -> Void,
        onText: @escaping @MainActor (String) -> Void = { _ in },
        isRecording: @escaping @MainActor () -> Bool = { true },
        clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.schedule = schedule
        self.audioDuration = audioDuration
        self.audioFrames = audioFrames
        self.transcribe = transcribe
        self.cancelPass = cancelPass
        self.onText = onText
        self.isRecording = isRecording
        self.clock = clock
    }

    /// Previews with `provider`, the provider the final transcription uses.
    convenience init(
        provider: any DictationProvider,
        schedule: Schedule = .standard,
        audioDuration: @escaping @MainActor () -> TimeInterval,
        audioFrames: @escaping @MainActor () -> [Float],
        onText: @escaping @MainActor (String) -> Void = { _ in },
        isRecording: @escaping @MainActor () -> Bool = { true }
    ) {
        self.init(
            schedule: schedule,
            audioDuration: audioDuration,
            audioFrames: audioFrames,
            transcribe: { [weak provider] frames, completion in
                guard let provider else {
                    completion(nil)
                    return
                }
                provider.transcribe(
                    audioFrames: frames,
                    useDictionaryHintPrompt: false,
                    enableAutoParagraphs: false
                ) { result in
                    let text = result?.text
                    Task { @MainActor in
                        completion(text)
                    }
                }
            },
            cancelPass: { [weak provider] in
                provider?.cancelTranscription()
            },
            onText: onText,
            isRecording: isRecording
        )
    }

    /// Starts previewing a new recording, forgetting any earlier one's words.
    func start() {
        stop()
        isRunning = true
        checkTask = Task { @MainActor [weak self, schedule] in
            while !Task.isCancelled {
                guard let self else { return }
                self.check()
                try? await Task.sleep(for: .seconds(schedule.checkInterval))
            }
        }
    }

    /// Stops previewing and forgets the words. A pass still running is left to the provider, so
    /// nothing else it is transcribing is cancelled; it no longer reports.
    func stop() {
        checkTask?.cancel()
        checkTask = nil
        isRunning = false
        isPassRunning = false
        generation += 1
        lastPassStartedAt = nil
        lastPassAudioDuration = 0
        text = ""
    }

    /// Stops previewing and cancels a pass still running: right before the caller transcribes the
    /// whole recording with the same provider, so the final transcription need not wait for the
    /// pass, or when the recording is abandoned. Only call it while nothing but the preview can be
    /// transcribing with the provider.
    func stopAndCancelPass() {
        let cancelsPass = isPassRunning
        stop()
        if cancelsPass {
            cancelPass()
        }
    }

    /// Starts a pass when one is due; the transcriber calls it on its own while it runs. Once the
    /// recording has ended some other way, such as an interruption, it stops without cancelling
    /// anything, since the recording may be being transcribed.
    func check() {
        guard isRunning else { return }
        guard isRecording() else {
            stop()
            return
        }
        let now = clock()
        if isPassRunning, let lastPassStartedAt, now - lastPassStartedAt >= schedule.lostPassTimeout {
            isPassRunning = false
            generation += 1
        }
        let duration = audioDuration()
        guard schedule.startsPass(
            now: now,
            audioDuration: duration,
            lastPassStartedAt: lastPassStartedAt,
            lastPassAudioDuration: lastPassAudioDuration,
            isPassRunning: isPassRunning
        ) else {
            return
        }

        let frames = audioFrames()
        guard !frames.isEmpty else { return }
        isPassRunning = true
        lastPassStartedAt = now
        lastPassAudioDuration = duration
        let passGeneration = generation
        transcribe(frames) { [weak self] text in
            guard let self, self.generation == passGeneration else { return }
            self.isPassRunning = false
            let words = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !words.isEmpty, words != self.text else { return }
            self.text = words
            self.onText(words)
        }
    }
}

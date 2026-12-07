import AVFoundation
import Combine
import Foundation
import KeyVoxCore

protocol AudioRecording: AnyObject {
    var isRecording: Bool { get }
    var isMonitoring: Bool { get }
    var currentCaptureDeviceName: String { get }
    var currentCaptureDuration: TimeInterval { get }
    var currentCaptureSamples: [Float] { get }
    var hasMeaningfulSpeechInCurrentCapture: Bool { get }
    var timeSinceLastMeaningfulSpeech: TimeInterval? { get }
    var lastCaptureWasAbsoluteSilence: Bool { get }
    var lastCaptureHadActiveSignal: Bool { get }
    var lastCaptureWasLikelySilence: Bool { get }
    var lastCaptureWasLongTrueSilence: Bool { get }
    var lastCaptureDuration: TimeInterval { get }
    var maxActiveSignalRunDuration: TimeInterval { get }

    func enableMonitoring() async throws
    func repairMonitoringAfterPlayback() async throws
    func startRecording() async throws
    func stopRecording() async -> StoppedCapture
    func ensureEngineRunning() async throws
    func stopMonitoring(keepAudioSessionActive: Bool) async throws
    func cancelCurrentUtterance()
}

extension AudioRecording {
    /// The audio recorded so far in the current capture, in the capture output format; recorders
    /// that cannot share it have none, which leaves the live dictation preview off.
    var currentCaptureSamples: [Float] {
        []
    }

    /// Whether the current capture leaves the microphone's audio out for now.
    var isCapturePaused: Bool {
        false
    }

    /// Leaves the microphone's audio out of the current capture, or takes it again; recorders
    /// that cannot pause keep recording.
    func setCapturePaused(_ isPaused: Bool) {}
}

@MainActor
final class AudioRecorder: ObservableObject, AudioRecording {
    let outputFormat = AudioCaptureTuning.outputFormat
    let normalizationTargetPeak = AudioCaptureTuning.normalizationTargetPeak
    let normalizationMaxGain = AudioCaptureTuning.normalizationMaxGain
    let deadSignalPeakThreshold = AudioCaptureTuning.deadSignalPeakThreshold
    let baseActiveSignalRMSThreshold = AudioCaptureTuning.activeSignalRMSThreshold
    let baseGapRemovalRMSThreshold = AudioCaptureTuning.gapRemovalRMSThreshold
    let deadStateHoldDuration = AudioCaptureTuning.deadStateHoldDuration
    let visualActiveStateHoldDuration = AudioCaptureTuning.visualActiveStateHoldDuration
    let visualActiveSignalThresholdMultiplier = AudioCaptureTuning.visualActiveSignalThresholdMultiplier

    @Published var isRecording = false
    @Published var isMonitoring = false
    @Published var audioLevel: Float = 0
    @Published var liveInputSignalState: LiveInputSignalState = .dead
    @Published var currentCaptureDeviceName: String = "iPhone Microphone"

    var lastCaptureWasAbsoluteSilence = false
    var lastCaptureHadActiveSignal = false
    var lastCaptureWasLikelySilence = false
    var lastCaptureWasLongTrueSilence = false
    var lastCaptureDuration: TimeInterval = 0
    var lastCaptureHadNonDeadSignal = false
    var maxActiveSignalRunDuration: TimeInterval = 0

    var sessionActiveSignalRMSThreshold = AudioCaptureTuning.activeSignalRMSThreshold
    var sessionGapRemovalRMSThreshold = AudioCaptureTuning.gapRemovalRMSThreshold
    var sessionLikelySilenceRMSCutoff: Float = AudioSilenceGatePolicy.lowConfidenceRMSCutoff
    var sessionTrueSilenceWindowRMSThreshold: Float = AudioSilenceGatePolicy.trueSilenceWindowRMSThreshold
    var captureStartedAt = Date.distantPast

    let audioSession: AVAudioSession
    let preferBuiltInMicrophoneProvider: () -> Bool
    var audioEngine: AVAudioEngine?
    let streamingState = AudioCaptureAccumulator()
    var heartbeatCallback: (() -> Void)?
    var liveMeterUpdateHandler: ((Float, LiveInputSignalState) -> Void)?
    var audioInterruptedCaptureHandler: ((StoppedCapture) -> Void)?
    var audioSessionInterruptedHandler: (() -> Void)?
    var engineConfigurationObserver: NSObjectProtocol?
    var audioSessionInterruptionObserver: NSObjectProtocol?
    var routeRecoveryAudioSessionDeactivationTask: Task<Void, Never>?

    init(
        audioSession: AVAudioSession = .sharedInstance(),
        preferBuiltInMicrophoneProvider: @escaping () -> Bool = { true }
    ) {
        self.audioSession = audioSession
        self.preferBuiltInMicrophoneProvider = preferBuiltInMicrophoneProvider
        self.sessionActiveSignalRMSThreshold = baseActiveSignalRMSThreshold
        self.sessionGapRemovalRMSThreshold = baseGapRemovalRMSThreshold
        refreshCurrentCaptureDeviceName()
        configureEngineConfigurationObserver()
        configureAudioSessionInterruptionObserver()
    }

    deinit {
        MainActor.assumeIsolated {
            removeEngineConfigurationObserver()
            removeAudioSessionInterruptionObserver()
        }
    }

    /// The audio recorded so far in the current capture, for the live dictation preview.
    var currentCaptureSamples: [Float] {
        streamingState.snapshot().samples
    }

    var isCapturePaused: Bool {
        streamingState.isPaused
    }

    /// While paused the engine keeps running, so resuming is instant, but its audio is dropped.
    func setCapturePaused(_ isPaused: Bool) {
        streamingState.isPaused = isPaused
    }

    var currentCaptureDuration: TimeInterval {
        streamingState.liveMetrics(sampleRate: outputFormat.sampleRate).duration
    }

    var hasMeaningfulSpeechInCurrentCapture: Bool {
        streamingState.liveMetrics(sampleRate: outputFormat.sampleRate).hadMeaningfulSpeech
    }

    var timeSinceLastMeaningfulSpeech: TimeInterval? {
        streamingState.liveMetrics(sampleRate: outputFormat.sampleRate).timeSinceLastMeaningfulSpeech
    }
}

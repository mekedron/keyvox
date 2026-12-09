import Darwin
import Foundation
import os
import QuartzCore

/// How long the moments that make the keyboard feel instant take, measured all the time on the
/// user's own device: a finger landing to its key showing pressed with its bubble, a key lifting to
/// its text typed, a key to the suggestion bar showing its suggestions, the suggestions' work off
/// the main thread, the main thread waiting on it, main-thread turns long enough to drop a frame,
/// the process starting to the first frame with keys and to the suggestions' engine being ready,
/// and the process's memory footprint.
///
/// A moment that ends on screen is measured from the touch's own timestamp, so the time the main
/// thread took to get to the touch counts, to the end of the main thread's turn that handled it,
/// after Core Animation committed what it changed (`markUntilIdle`). Each kind keeps its newest
/// samples (`recentSampleLimit`) and a count, and the summary of every kind, its 50th and 95th
/// percentiles and its maximum over those samples, is written now and then to
/// `Library/KeyVoxPerformance/keyboard-timings.json` in the App Group container, where it can be
/// copied off a device, carrying on from what the last process of the same build wrote; a new build
/// starts the samples over. Only durations, counts, and
/// the kind of each moment are kept: never any text, key, or suggestion.
///
/// Every moment is also an interval in the `KeyboardTyping` category of the
/// `com.mekedron.keyvox.keyboard` subsystem, for Instruments' os_signpost track. Recording costs a
/// lock and a few stores; the file is written off the main thread at most every
/// `writeInterval`, and as the keyboard goes away.
final class KeyboardPerformanceLog: @unchecked Sendable {
    /// A moment the log times. The raw values name them in the file.
    enum Kind: String, CaseIterable, Sendable {
        /// A finger lands on a key, until the key shows pressed with its bubble.
        case keyDown
        /// A letter or other character key lifts, until its character is typed.
        case letterKeyUp
        case spaceKeyUp
        case deleteKeyUp
        case shiftKeyUp
        /// 123, ABC, or the alternate symbols key lifts, until the page shows.
        case pageKeyUp
        /// Return, the emoji key, the language key, or another key lifts, until it has acted.
        case otherKeyUp
        /// A held delete key deletes again, until the deletion shows.
        case deleteRepeat
        /// A finger moving the cursor on the space bar moves, until the cursor has moved.
        case trackpadMove
        /// A swiping finger lifts, until its word is typed.
        case swipeWord
        /// The emoji key lifts, until the emoji page shows.
        case emojiPanel
        /// A key changes the text, until the suggestion bar shows the suggestions for it.
        case suggestionBar
        /// Working out one set of suggestions, off the main thread.
        case predictionCompute
        /// Working out the letter keys' targets, off the main thread.
        case keyTargetsCompute
        /// Decoding a swipe's word, off the main thread.
        case swipeDecode
        /// The main thread waiting for the suggestions' engines.
        case predictionWait
        /// A main-thread turn long enough to drop a frame while the keyboard shows.
        case mainThreadStall
        /// The process starting, until its first keyboard's first frame with keys.
        case launchToFirstFrame
        /// The keyboard starting to appear, until its first frame with keys, at every appearance.
        case appearToFirstFrame
        /// The process starting, until the suggestions' engine is ready.
        case launchToEngineReady
        /// Loading one typing language's engine, off the main thread.
        case engineLoad
        /// The process's physical footprint, the figure iOS limits the keyboard by, in megabytes.
        case memoryFootprint

        /// Whether the kind's samples are megabytes rather than milliseconds.
        var isMemory: Bool { self == .memoryFootprint }

        fileprivate var signpostName: StaticString {
            switch self {
            case .keyDown: "KeyDown"
            case .letterKeyUp: "LetterKeyUp"
            case .spaceKeyUp: "SpaceKeyUp"
            case .deleteKeyUp: "DeleteKeyUp"
            case .shiftKeyUp: "ShiftKeyUp"
            case .pageKeyUp: "PageKeyUp"
            case .otherKeyUp: "OtherKeyUp"
            case .deleteRepeat: "DeleteRepeat"
            case .trackpadMove: "TrackpadMove"
            case .swipeWord: "SwipeWord"
            case .emojiPanel: "EmojiPanel"
            case .suggestionBar: "SuggestionBar"
            case .predictionCompute: "PredictionCompute"
            case .keyTargetsCompute: "KeyTargetsCompute"
            case .swipeDecode: "SwipeDecode"
            case .predictionWait: "PredictionWait"
            case .mainThreadStall: "MainThreadStall"
            case .launchToFirstFrame: "LaunchToFirstFrame"
            case .appearToFirstFrame: "AppearToFirstFrame"
            case .launchToEngineReady: "LaunchToEngineReady"
            case .engineLoad: "EngineLoad"
            case .memoryFootprint: "MemoryFootprint"
            }
        }
    }

    /// A kind's samples summarized.
    struct Summary: Equatable, Sendable {
        /// Every sample recorded, in this process and the earlier ones the file carries on from.
        let count: Int
        let p50: Double
        let p95: Double
        let max: Double
        /// How many samples the percentiles and maximum are over: the newest ones.
        let sampleCount: Int
    }

    static let shared = KeyboardPerformanceLog()

    /// How many of each kind's newest samples are kept, in memory and in the file.
    static let recentSampleLimit = 512
    /// A main-thread turn at least this long, in seconds, drops a frame at 60 frames a second.
    static let stallThreshold: CFTimeInterval = 1.0 / 60
    /// The longest a suggestion bar waits after the key that changed the text to count as that
    /// key's, in seconds; a bar shown later changed for something else.
    static let suggestionBarWindow: CFTimeInterval = 2
    /// How long after a sample the file is written, at most, in seconds.
    static let writeInterval: TimeInterval = 10

    static let signposter = OSSignposter(subsystem: "com.mekedron.keyvox.keyboard", category: "KeyboardTyping")

    private struct KindSamples {
        var recent: [Float] = []
        /// Where the next sample goes once `recent` is full.
        var next = 0
        var count = 0

        mutating func append(_ value: Float) {
            count += 1
            if recent.count < KeyboardPerformanceLog.recentSampleLimit {
                recent.append(value)
            } else {
                recent[next] = value
                next = (next + 1) % KeyboardPerformanceLog.recentSampleLimit
            }
        }

        /// The samples, oldest first.
        var ordered: [Float] {
            recent.count < KeyboardPerformanceLog.recentSampleLimit
                ? recent
                : Array(recent[next...] + recent[..<next])
        }
    }

    private struct State {
        var kinds: [Kind: KindSamples] = [:]
        var isWriteScheduled = false
        var hasChangesToWrite = false
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let writeQueue = DispatchQueue(label: "org.keyvox.keyboard.performance-log", qos: .utility)
    /// Where the file goes, looked up the first time it is written, on `writeQueue`, since the
    /// lookup asks the system; nil writes nothing, as in tests.
    private let fileURLProvider: () -> URL?
    // Owned by `writeQueue`.
    private var resolvedFileURL: URL??
    /// What the file held when this process first wrote, carried on from; read once, on
    /// `writeQueue`.
    private var earlierFile: [Kind: (count: Int, recent: [Float])]?

    // Main thread only.
    private struct Mark {
        let kind: Kind
        let since: CFTimeInterval
        let signpost: OSSignpostIntervalState?
    }

    private var marks: [Mark] = []
    private var pendingKeystroke: CFTimeInterval?
    private var turnStart: CFTimeInterval?
    private var turnObservers: [CFRunLoopObserver] = []
    /// Whether the keyboard shows, after its first frame, when long turns count as stalls.
    private var watchesStalls = false
    private var appearanceStart: CFTimeInterval?
    private var hasShownFirstFrame = false
    private let hasReadyEngine = OSAllocatedUnfairLock(initialState: false)

    init(fileURL: @escaping () -> URL? = { KeyboardPerformanceLog.defaultFileURL() }) {
        fileURLProvider = fileURL
    }

    /// `Library/KeyVoxPerformance/keyboard-timings.json` in the App Group container, the part of it
    /// a Mac can copy off the device.
    static func defaultFileURL(fileManager: FileManager = .default) -> URL? {
        fileManager.containerURL(forSecurityApplicationGroupIdentifier: KeyVoxIPCBridge.appGroupID)?
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("KeyVoxPerformance", isDirectory: true)
            .appendingPathComponent("keyboard-timings.json")
    }

    // MARK: - Recording

    /// Records one sample of `kind`: milliseconds, or megabytes for memory. Call from any thread.
    func record(_ kind: Kind, _ value: Double) {
        guard value.isFinite, value >= 0 else { return }
        let needsWrite = state.withLock { state -> Bool in
            state.kinds[kind, default: KindSamples()].append(Float(value))
            state.hasChangesToWrite = true
            guard state.isWriteScheduled == false else { return false }
            state.isWriteScheduled = true
            return true
        }
        if needsWrite {
            writeQueue.asyncAfter(deadline: .now() + Self.writeInterval) { [weak self] in
                self?.write()
            }
        }
    }

    /// Records how long `kind` took from `start`, a time on `CACurrentMediaTime`'s clock, until now.
    func record(_ kind: Kind, since start: CFTimeInterval) {
        record(kind, (CACurrentMediaTime() - start) * 1000)
    }

    /// Times `work` as `kind`, in an interval of its own. Call from any thread.
    func measure<T>(_ kind: Kind, _ work: () throws -> T) rethrows -> T {
        let start = CACurrentMediaTime()
        let signpost = Self.signposter.isEnabled ? Self.signposter.beginInterval(kind.signpostName) : nil
        defer {
            if let signpost { Self.signposter.endInterval(kind.signpostName, signpost) }
            record(kind, since: start)
        }
        return try work()
    }

    /// Times `kind` from `since`, a touch's timestamp or another time on `CACurrentMediaTime`'s
    /// clock, until the main thread's current turn ends, after what it changed is committed to the
    /// screen. Call on the main thread.
    func markUntilIdle(_ kind: Kind, since: CFTimeInterval) {
        installTurnObserversIfNeeded()
        let signpost = Self.signposter.isEnabled ? Self.signposter.beginInterval(kind.signpostName) : nil
        marks.append(Mark(kind: kind, since: since, signpost: signpost))
    }

    /// A key changed the text at `timestamp`; the next suggestion bar shown is timed from it. Call on
    /// the main thread.
    func noteKeystroke(at timestamp: CFTimeInterval) {
        pendingKeystroke = timestamp
    }

    /// The suggestion bar changed; times it from the key that changed the text, when one did lately.
    /// Call on the main thread.
    func suggestionBarDidChange() {
        guard let keystroke = pendingKeystroke else { return }
        pendingKeystroke = nil
        guard CACurrentMediaTime() - keystroke <= Self.suggestionBarWindow else { return }
        markUntilIdle(.suggestionBar, since: keystroke)
    }

    // MARK: - Appearance and launch

    /// The keyboard starts to appear. Call on the main thread.
    func keyboardWillAppear() {
        installTurnObserversIfNeeded()
        appearanceStart = CACurrentMediaTime()
        watchesStalls = false
    }

    /// The keyboard's first frame since it started to appear is on screen. Call on the main thread.
    func keyboardShowedFirstFrame() {
        if let appearanceStart {
            record(.appearToFirstFrame, since: appearanceStart)
            self.appearanceStart = nil
        }
        if hasShownFirstFrame == false {
            hasShownFirstFrame = true
            if let launch = Self.processLaunchAge() {
                record(.launchToFirstFrame, launch * 1000)
            }
        }
        watchesStalls = true
        // The turn that drew the first frame was the appearance, not a stall.
        turnStart = nil
    }

    /// The keyboard went away: stalls stop counting and what was recorded is written now. Call on
    /// the main thread.
    func keyboardDidDisappear() {
        watchesStalls = false
        appearanceStart = nil
        pendingKeystroke = nil
        flush()
    }

    /// A typing language's engine loaded in `milliseconds`; the first engine of the process also
    /// marks how long after the process started it was ready. Call from any thread.
    func engineDidLoad(milliseconds: Double) {
        record(.engineLoad, milliseconds)
        let isFirst = hasReadyEngine.withLock { isReady -> Bool in
            defer { isReady = true }
            return isReady == false
        }
        if isFirst, let launch = Self.processLaunchAge() {
            record(.launchToEngineReady, launch * 1000)
        }
        recordMemoryFootprint()
    }

    /// Records the process's physical footprint now. Call from any thread.
    func recordMemoryFootprint() {
        if let footprint = Self.physicalFootprint() {
            record(.memoryFootprint, Double(footprint.current) / 1_048_576)
        }
    }

    // MARK: - Reading

    /// The summary of every kind with samples in this process.
    func summaries() -> [Kind: Summary] {
        state.withLock { state in
            state.kinds.mapValues { Self.summary(of: $0.ordered, count: $0.count) }
        }
    }

    /// Forgets every sample of this process, as between measurements in tests.
    func reset() {
        state.withLock { state in
            state.kinds.removeAll()
            state.hasChangesToWrite = false
        }
    }

    static func summary(of samples: [Float], count: Int) -> Summary {
        let sorted = samples.sorted()
        guard sorted.isEmpty == false else {
            return Summary(count: count, p50: 0, p95: 0, max: 0, sampleCount: 0)
        }
        func percentile(_ fraction: Double) -> Double {
            Double(sorted[min(sorted.count - 1, Int((Double(sorted.count - 1) * fraction).rounded()))])
        }
        return Summary(
            count: count,
            p50: percentile(0.5),
            p95: percentile(0.95),
            max: Double(sorted[sorted.count - 1]),
            sampleCount: sorted.count
        )
    }

    // MARK: - Main-thread turns

    /// Watches the main run loop's turns: each turn's end closes the moments marked during it, and a
    /// turn long enough to drop a frame while the keyboard shows counts as a stall.
    private func installTurnObserversIfNeeded() {
        guard turnObservers.isEmpty else { return }
        let start = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault,
            CFRunLoopActivity.afterWaiting.rawValue,
            true,
            CFIndex.min
        ) { [weak self] _, _ in
            self?.turnStart = CACurrentMediaTime()
        }
        // After Core Animation's commit, which runs before the run loop waits.
        let end = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault,
            CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue,
            true,
            CFIndex.max
        ) { [weak self] _, _ in
            self?.turnDidEnd()
        }
        for observer in [start, end].compactMap({ $0 }) {
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
            turnObservers.append(observer)
        }
    }

    private func turnDidEnd() {
        let now = CACurrentMediaTime()
        if marks.isEmpty == false {
            let ended = marks
            marks.removeAll(keepingCapacity: true)
            for mark in ended {
                if let signpost = mark.signpost {
                    Self.signposter.endInterval(mark.kind.signpostName, signpost)
                }
                record(mark.kind, (now - mark.since) * 1000)
            }
        }
        if watchesStalls, let turnStart, now - turnStart >= Self.stallThreshold {
            Self.signposter.emitEvent("MainThreadStall")
            record(.mainThreadStall, (now - turnStart) * 1000)
        }
        turnStart = nil
    }

    // MARK: - File

    /// Writes what was recorded now, off the main thread.
    func flush() {
        writeQueue.async { [weak self] in
            self?.write()
        }
    }

    /// Waits until every write asked for so far is done, as tests do before reading the file.
    func waitForWrites() {
        writeQueue.sync {}
    }

    /// Writes the summaries and newest samples of every kind, carrying on from the file the last
    /// process wrote. Runs on `writeQueue`.
    private func write() {
        let footprint = Self.physicalFootprint()
        let current = state.withLock { state -> [Kind: (count: Int, recent: [Float])]? in
            state.isWriteScheduled = false
            guard state.hasChangesToWrite else { return nil }
            state.hasChangesToWrite = false
            // The footprint as it is written, without scheduling another write for it.
            if let footprint {
                state.kinds[.memoryFootprint, default: KindSamples()].append(Float(Double(footprint.current) / 1_048_576))
            }
            return state.kinds.mapValues { ($0.count, $0.ordered) }
        }
        if resolvedFileURL == nil {
            resolvedFileURL = .some(fileURLProvider())
        }
        guard let current, let fileURL = resolvedFileURL ?? nil else { return }
        if earlierFile == nil {
            earlierFile = Self.read(fileURL, build: Self.build) ?? [:]
        }
        var kinds: [String: Any] = [:]
        for kind in Kind.allCases {
            let earlier = earlierFile?[kind]
            let now = current[kind]
            guard earlier != nil || now != nil else { continue }
            let recent = Array(((earlier?.recent ?? []) + (now?.recent ?? [])).suffix(Self.recentSampleLimit))
            let count = (earlier?.count ?? 0) + (now?.count ?? 0)
            let summary = Self.summary(of: recent, count: count)
            kinds[kind.rawValue] = [
                "unit": kind.isMemory ? "MB" : "ms",
                "count": count,
                "p50": Self.rounded(summary.p50),
                "p95": Self.rounded(summary.p95),
                "max": Self.rounded(summary.max),
                "samples": summary.sampleCount,
                "recent": recent.map { Self.rounded(Double($0)) },
            ]
        }
        var document: [String: Any] = [
            "version": 1,
            "updated": ISO8601DateFormatter().string(from: Date()),
            "kinds": kinds,
        ]
        document["build"] = Self.build
        document["appVersion"] = Bundle.main.infoDictionary?["CFBundleShortVersionString"]
        document["device"] = Self.deviceModel()
        document["system"] = ProcessInfo.processInfo.operatingSystemVersionString
        if let footprint {
            document["footprintMB"] = Self.rounded(Double(footprint.current) / 1_048_576)
            document["peakFootprintMB"] = Self.rounded(Double(footprint.peak) / 1_048_576)
        }
        guard let data = try? JSONSerialization.data(withJSONObject: document, options: [.prettyPrinted, .sortedKeys]) else {
            return
        }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(to: fileURL, options: .atomic)
    }

    /// The build the samples are from, `CFBundleVersion`.
    private static let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String

    /// The kinds the file at `url` holds, or nil when there is none or it is from another build than
    /// `build`: a new build starts its samples over, so its timings are never mixed with an older
    /// build's.
    static func read(_ url: URL, build: String?) -> [Kind: (count: Int, recent: [Float])]? {
        guard let data = try? Data(contentsOf: url),
              let document = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              document["version"] as? Int == 1,
              document["build"] as? String == build,
              let kinds = document["kinds"] as? [String: [String: Any]] else {
            return nil
        }
        var result: [Kind: (count: Int, recent: [Float])] = [:]
        for (name, entry) in kinds {
            guard let kind = Kind(rawValue: name) else { continue }
            let recent = (entry["recent"] as? [Double] ?? []).map(Float.init)
            result[kind] = (entry["count"] as? Int ?? recent.count, recent)
        }
        return result
    }

    private static func rounded(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }

    // MARK: - Process

    /// How long ago, in seconds, the process started, from the kernel's record of it.
    static func processLaunchAge() -> Double? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&name, u_int(name.count), &info, &size, nil, 0) == 0 else { return nil }
        let start = info.kp_proc.p_un.__p_starttime
        let started = Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000
        let age = Date().timeIntervalSince1970 - started
        return age >= 0 ? age : nil
    }

    /// The process's physical footprint and its peak, in bytes.
    static func physicalFootprint() -> (current: UInt64, peak: UInt64)? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return (info.phys_footprint, info.ledger_phys_footprint_peak > 0 ? UInt64(info.ledger_phys_footprint_peak) : info.phys_footprint)
    }

    private static func deviceModel() -> String {
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}

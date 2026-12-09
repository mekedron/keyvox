import Foundation
import os
import QuartzCore

/// Reads the settings the keyboard reads on every key press, keeping each value read for a moment.
/// Each read of the App Group's defaults asks the preferences system, which can mean a message to
/// its daemon, and a key press asked about a dozen times. A value is read again `lifetime` after
/// the first read, so a change the KeyVox app makes still shows within a moment, and at once after
/// any change made in this process, which `UserDefaults` announces. Safe from any thread.
final class KeyboardHotDefaults: @unchecked Sendable {
    /// How long a value read is kept, in seconds.
    static let lifetime: CFTimeInterval = 1

    private let defaults: UserDefaults?
    private let state = OSAllocatedUnfairLock(initialState: State())
    private var changeObserver: NSObjectProtocol?

    private struct State {
        var values: [String: Any?] = [:]
        var readAt: CFTimeInterval = -.infinity
    }

    init(_ defaults: UserDefaults?) {
        self.defaults = defaults
        changeObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: nil
        ) { [state] _ in
            state.withLock { $0.values.removeAll() }
        }
    }

    deinit {
        if let changeObserver {
            NotificationCenter.default.removeObserver(changeObserver)
        }
    }

    /// Reads every value afresh from now on.
    func reload() {
        state.withLock { $0.values.removeAll() }
    }

    /// The value of `key`, as `UserDefaults.object(forKey:)` reads it.
    func object(forKey key: String) -> Any? {
        let now = CACurrentMediaTime()
        if let kept = state.withLock({ state -> Any?? in
            if now - state.readAt >= Self.lifetime {
                state.values.removeAll()
                state.readAt = now
            }
            return state.values[key]
        }) {
            return kept
        }
        let value = defaults?.object(forKey: key)
        state.withLock { $0.values[key] = .some(value) }
        return value
    }

    /// The value of `key`, as `UserDefaults.bool(forKey:)` reads it.
    func bool(forKey key: String) -> Bool {
        switch object(forKey: key) {
        case let value as NSNumber: value.boolValue
        case let value as String: ["yes", "true"].contains(value.lowercased()) || (Int(value) ?? 0) != 0
        default: false
        }
    }
}

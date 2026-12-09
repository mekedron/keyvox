import CoreGraphics
import Foundation

enum KeyboardSpaceTrackpadEvent {
    case began
    case moved(CGPoint, timestamp: TimeInterval)
    case ended
    case cancelled
}

/// How the space bar becomes a trackpad and moves the cursor. A finger on it moves the cursor a
/// character for each `horizontalStepDistance` it goes at an unhurried pace, and up to
/// `maximumCursorVelocityMultiplier` times as far for each as it speeds up, so a quick slide still
/// crosses a long line while a slow one steps where it points.
nonisolated struct KeyboardSpaceTrackpadConfiguration {
    var activationHoldDuration: TimeInterval
    var horizontalStepDistance: CGFloat
    var activationMovementTolerance: CGFloat
    var minimumCursorVelocityMultiplier: CGFloat
    var maximumCursorVelocityMultiplier: CGFloat
    var minimumCursorAccelerationVelocity: CGFloat
    var maximumCursorAccelerationVelocity: CGFloat
    var cursorVelocitySamplingFloor: TimeInterval
    /// How far sideways a finger must slide along the space bar, more sideways than up or down, to
    /// start the trackpad at once where a slide moves the cursor (`KeyboardSpaceBarSlide`): past
    /// the drift of a tap or a small roll, which still types a space.
    var cursorSlideDistance: CGFloat

    init(
        activationHoldDuration: TimeInterval = 0.35,
        horizontalStepDistance: CGFloat = CGFloat(KeyboardSpaceCursorDistances.standard.character),
        activationMovementTolerance: CGFloat = 8,
        minimumCursorVelocityMultiplier: CGFloat = 1,
        maximumCursorVelocityMultiplier: CGFloat = 2.5,
        minimumCursorAccelerationVelocity: CGFloat = 150,
        maximumCursorAccelerationVelocity: CGFloat = 700,
        cursorVelocitySamplingFloor: TimeInterval = 1.0 / 240.0,
        cursorSlideDistance: CGFloat = CGFloat(KeyboardSpaceCursorDistances.standard.start)
    ) {
        self.activationHoldDuration = activationHoldDuration
        self.horizontalStepDistance = horizontalStepDistance
        self.activationMovementTolerance = activationMovementTolerance
        self.minimumCursorVelocityMultiplier = minimumCursorVelocityMultiplier
        self.maximumCursorVelocityMultiplier = maximumCursorVelocityMultiplier
        self.minimumCursorAccelerationVelocity = minimumCursorAccelerationVelocity
        self.maximumCursorAccelerationVelocity = maximumCursorAccelerationVelocity
        self.cursorVelocitySamplingFloor = cursorVelocitySamplingFloor
        self.cursorSlideDistance = cursorSlideDistance
    }

    /// The trackpad with the distances the user set: a slide of `start` along the space bar starts
    /// it, and the cursor moves a character for each `character` the finger goes at an unhurried
    /// pace.
    init(cursorDistances: KeyboardSpaceCursorDistances) {
        self.init(
            horizontalStepDistance: CGFloat(cursorDistances.character),
            cursorSlideDistance: CGFloat(cursorDistances.start)
        )
    }

    /// Whether a finger `delta` away from where it landed on the space bar has slid along it far
    /// enough to start the trackpad: `cursorSlideDistance` sideways, and more sideways than up or
    /// down.
    func isCursorSlide(_ delta: CGPoint) -> Bool {
        abs(delta.x) >= cursorSlideDistance && abs(delta.x) > abs(delta.y)
    }

    func cursorVelocityMultiplier(forHorizontalVelocity horizontalVelocity: CGFloat) -> CGFloat {
        let velocityRange = maximumCursorAccelerationVelocity - minimumCursorAccelerationVelocity
        guard velocityRange > 0 else {
            return maximumCursorVelocityMultiplier
        }

        let normalizedVelocity = min(
            max(
                (horizontalVelocity - minimumCursorAccelerationVelocity) / velocityRange,
                0
            ),
            1
        )
        let multiplierRange = maximumCursorVelocityMultiplier - minimumCursorVelocityMultiplier
        return minimumCursorVelocityMultiplier + (multiplierRange * normalizedVelocity)
    }
}

nonisolated enum KeyboardSpaceTrackpadPhase: Equatable {
    case inactive
    case armed
    case active
}

nonisolated struct KeyboardSpaceTrackpadUpdate {
    let activated: Bool
    let movementDelta: CGPoint?
}

/// One finger on the space bar and the cursor trackpad it may start: held still for
/// `activationHoldDuration`, or, where a slide moves the cursor, slid sideways along the bar for
/// `cursorSlideDistance`, when the cursor follows it from where it landed. Any other move past
/// `activationMovementTolerance` before then keeps the trackpad from starting, so the finger types a
/// space, or a swipe across the bar switches the language.
nonisolated struct KeyboardSpaceTrackpadSession {
    private(set) var phase: KeyboardSpaceTrackpadPhase = .inactive

    private let configuration: KeyboardSpaceTrackpadConfiguration
    private var startedOnSpace = false
    /// Whether a slide along the space bar starts the trackpad, as well as a hold.
    private var startsOnSlide = false
    private var startLocation: CGPoint = .zero
    private var lastTrackedLocation: CGPoint = .zero

    init(configuration: KeyboardSpaceTrackpadConfiguration = KeyboardSpaceTrackpadConfiguration()) {
        self.configuration = configuration
    }

    var isActive: Bool {
        phase == .active
    }

    /// Arms the trackpad for a finger that landed at `location`, on the space bar or not; with
    /// `startsOnSlide`, a slide along the bar starts it too.
    mutating func begin(onSpaceKey: Bool, location: CGPoint, startsOnSlide: Bool = false) {
        startedOnSpace = onSpaceKey
        self.startsOnSlide = onSpaceKey && startsOnSlide
        startLocation = location
        lastTrackedLocation = location
        phase = onSpaceKey ? .armed : .inactive
    }

    /// Follows the finger to `location`. A slide that starts the trackpad reports it activated,
    /// with the whole way the finger went since it landed as the first movement, so the cursor
    /// moves at once.
    mutating func update(location: CGPoint, isStillOnSpaceKey: Bool) -> KeyboardSpaceTrackpadUpdate {
        switch phase {
        case .inactive:
            return KeyboardSpaceTrackpadUpdate(activated: false, movementDelta: nil)
        case .armed:
            let preActivationDelta = CGPoint(
                x: location.x - startLocation.x,
                y: location.y - startLocation.y
            )
            if startsOnSlide, abs(preActivationDelta.x) > abs(preActivationDelta.y) {
                guard configuration.isCursorSlide(preActivationDelta) else {
                    // Sliding sideways, short of the slide's distance yet, even past the space bar's
                    // end, as near its ends a slide soon crosses onto the next key.
                    lastTrackedLocation = location
                    return KeyboardSpaceTrackpadUpdate(activated: false, movementDelta: nil)
                }
                phase = .active
                lastTrackedLocation = location
                return KeyboardSpaceTrackpadUpdate(activated: true, movementDelta: preActivationDelta)
            }
            guard startedOnSpace, isStillOnSpaceKey else {
                reset()
                return KeyboardSpaceTrackpadUpdate(activated: false, movementDelta: nil)
            }

            let preActivationDistance = hypot(preActivationDelta.x, preActivationDelta.y)
            guard preActivationDistance <= configuration.activationMovementTolerance else {
                reset()
                return KeyboardSpaceTrackpadUpdate(activated: false, movementDelta: nil)
            }
            lastTrackedLocation = location
            return KeyboardSpaceTrackpadUpdate(activated: false, movementDelta: nil)
        case .active:
            let delta = CGPoint(x: location.x - lastTrackedLocation.x, y: location.y - lastTrackedLocation.y)
            lastTrackedLocation = location
            return KeyboardSpaceTrackpadUpdate(activated: false, movementDelta: delta)
        }
    }

    mutating func activate(location: CGPoint) -> Bool {
        guard phase == .armed, startedOnSpace else { return false }
        phase = .active
        lastTrackedLocation = location
        return true
    }

    mutating func end() -> Bool {
        let wasActive = isActive
        reset()
        return wasActive
    }

    mutating func cancel() {
        reset()
    }

    private mutating func reset() {
        phase = .inactive
        startedOnSpace = false
        startsOnSlide = false
        startLocation = .zero
        lastTrackedLocation = .zero
    }
}

final class KeyboardSpaceTrackpadController {
    /// How the next finger that lands on the space bar starts the trackpad; a change applies from
    /// the next `begin`, never to a finger already down.
    var configuration: KeyboardSpaceTrackpadConfiguration
    private var session: KeyboardSpaceTrackpadSession
    private var activationTimer: Timer?
    private var currentLocation: CGPoint = .zero
    private var activationHandler: (() -> Void)?

    init(configuration: KeyboardSpaceTrackpadConfiguration = KeyboardSpaceTrackpadConfiguration()) {
        self.configuration = configuration
        session = KeyboardSpaceTrackpadSession(configuration: configuration)
    }

    var isActive: Bool {
        session.isActive
    }

    /// Arms the trackpad for a finger that landed at `location`; `onActivate` runs when the finger
    /// has been held still long enough or, with `startsOnSlide`, has slid along the space bar.
    func begin(
        onSpaceKey: Bool,
        location: CGPoint,
        startsOnSlide: Bool = false,
        onActivate: @escaping () -> Void
    ) {
        cancelTimer()
        currentLocation = location
        activationHandler = onSpaceKey ? onActivate : nil
        session = KeyboardSpaceTrackpadSession(configuration: configuration)
        session.begin(onSpaceKey: onSpaceKey, location: location, startsOnSlide: startsOnSlide)

        guard onSpaceKey else { return }
        let timer = Timer(timeInterval: configuration.activationHoldDuration, repeats: false) { [weak self] _ in
            self?.activateIfNeeded()
        }
        activationTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func update(location: CGPoint, isStillOnSpaceKey: Bool) -> KeyboardSpaceTrackpadUpdate {
        currentLocation = location
        let update = session.update(location: location, isStillOnSpaceKey: isStillOnSpaceKey)
        if update.activated {
            // A slide started the trackpad before the hold could.
            cancelTimer()
            activationHandler?()
        }
        return update
    }

    func end() -> Bool {
        cancelTimer()
        activationHandler = nil
        return session.end()
    }

    func cancel() -> Bool {
        cancelTimer()
        activationHandler = nil
        let wasActive = session.isActive
        session.cancel()
        return wasActive
    }

    private func activateIfNeeded() {
        guard session.activate(location: currentLocation) else { return }
        activationHandler?()
    }

    private func cancelTimer() {
        activationTimer?.invalidate()
        activationTimer = nil
    }
}

/// Repeats a held delete key on `KeyboardDeleteRepeatSchedule` until it is released or
/// there is nothing left to delete. Each repeat is due a set time after the one before it was
/// due, so the time each deletion takes never slows the pace.
final class KeyboardDeleteRepeatController {
    private var action: ((KeyboardDeleteGranularity) -> Bool)?
    private var repeatCount = 0
    private var nextRepeatDate = Date()
    private var timer: Timer?

    /// Deletes a character now, then repeats on the schedule while `action` keeps deleting.
    func begin(action: @escaping (KeyboardDeleteGranularity) -> Bool) {
        cancel()
        self.action = action
        nextRepeatDate = Date()
        guard action(.character) else {
            cancel()
            return
        }
        scheduleNextRepeat()
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
        action = nil
        repeatCount = 0
    }

    private func scheduleNextRepeat() {
        nextRepeatDate += KeyboardDeleteRepeatSchedule.delay(beforeRepeat: repeatCount)
        let timer = Timer(fire: nextRepeatDate, interval: 0, repeats: false) { [weak self] _ in
            self?.performRepeat()
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func performRepeat() {
        let granularity = KeyboardDeleteRepeatSchedule.granularity(ofRepeat: repeatCount)
        guard action?(granularity) == true else {
            cancel()
            return
        }
        repeatCount += 1
        scheduleNextRepeat()
    }
}

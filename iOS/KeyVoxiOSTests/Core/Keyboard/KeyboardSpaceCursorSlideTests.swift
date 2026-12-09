import CoreGraphics
import Foundation
import Testing
@testable import KeyVox_iOS

/// Where a slide along the space bar moves the cursor, a finger that slides sideways past
/// `cursorSlideDistance` turns the space bar into the trackpad at once, the cursor moving from the
/// first step and no space typed; a tap or a small roll still types a space, a mostly vertical move
/// starts nothing, and a finger held still goes into the trackpad as before. Where the slide
/// switches languages instead, a slide never starts the trackpad.
struct KeyboardSpaceCursorSlideTests {
    private let start = CGPoint(x: 200, y: 20)
    private let configuration = KeyboardSpaceTrackpadConfiguration()
    private var distance: CGFloat { configuration.cursorSlideDistance }

    private func session(startsOnSlide: Bool) -> KeyboardSpaceTrackpadSession {
        var session = KeyboardSpaceTrackpadSession(configuration: configuration)
        session.begin(onSpaceKey: true, location: start, startsOnSlide: startsOnSlide)
        return session
    }

    private func moved(_ dx: CGFloat, _ dy: CGFloat = 0) -> CGPoint {
        CGPoint(x: start.x + dx, y: start.y + dy)
    }

    @Test func theSlideDistanceIsPastATapsDriftAndShort() {
        // Past the hold's own tolerance, so a tap that drifts types a space, and well short of the
        // swipe across the bar that switches languages.
        #expect(distance >= configuration.activationMovementTolerance)
        #expect(distance >= 12 && distance <= 20)
        #expect(configuration.isCursorSlide(CGPoint(x: distance, y: 0)))
        #expect(configuration.isCursorSlide(CGPoint(x: -distance, y: distance - 1)))
        #expect(configuration.isCursorSlide(CGPoint(x: distance - 0.5, y: 0)) == false)
        #expect(configuration.isCursorSlide(CGPoint(x: distance, y: distance)) == false)
        #expect(configuration.isCursorSlide(CGPoint(x: 2, y: distance * 3)) == false)
    }

    @Test func aSlidePastTheDistanceStartsTheTrackpadAtOnce() {
        var trackpad = session(startsOnSlide: true)

        let short = trackpad.update(location: moved(distance - 1), isStillOnSpaceKey: true)
        #expect(short.activated == false)
        #expect(trackpad.phase == .armed)

        let slid = trackpad.update(location: moved(distance + 2, 3), isStillOnSpaceKey: true)
        #expect(slid.activated)
        #expect(trackpad.phase == .active)
        // The cursor follows the whole way from where the finger landed.
        #expect(slid.movementDelta == CGPoint(x: distance + 2, y: 3))

        let next = trackpad.update(location: moved(distance + 20, 3), isStillOnSpaceKey: true)
        #expect(next.activated == false)
        #expect(next.movementDelta == CGPoint(x: 18, y: 0))
        // Lifting after the slide types no space.
        let trackpadWasActive = trackpad.end()
        #expect(trackpadWasActive)
    }

    @Test func aSlideToTheLeftStartsTheTrackpadToo() {
        var trackpad = session(startsOnSlide: true)
        let slid = trackpad.update(location: moved(-distance), isStillOnSpaceKey: true)
        #expect(slid.activated)
        #expect(slid.movementDelta == CGPoint(x: -distance, y: 0))
    }

    @Test func theSlideMovesTheCursorAStepAtOnce() {
        var trackpad = session(startsOnSlide: true)
        let slid = trackpad.update(location: moved(distance), isStillOnSpaceKey: true)
        var offsets: [Int] = []
        var interactor = KeyboardCursorTrackpadInteractor(configuration: configuration)
        interactor.begin()
        interactor.handleMovement(delta: slid.movementDelta ?? .zero, timestamp: 0) { offsets.append($0) }

        #expect(offsets == [1])
    }

    @Test func theStandardSlideMovesTheCursorAsItStarts() {
        // The slide that starts the trackpad has gone a character's distance already, so the cursor
        // answers it at once.
        #expect(KeyboardSpaceCursorDistances.standard.start >= KeyboardSpaceCursorDistances.standard.character)
    }

    @Test func theUsersDistancesSetWhereTheSlideStartsAndEachCharacter() {
        let distances = KeyboardSpaceCursorDistances(start: 30, character: 20)
        let configuration = KeyboardSpaceTrackpadConfiguration(cursorDistances: distances)
        #expect(configuration.cursorSlideDistance == 30)
        #expect(configuration.horizontalStepDistance == 20)

        var trackpad = KeyboardSpaceTrackpadSession(configuration: configuration)
        trackpad.begin(onSpaceKey: true, location: start, startsOnSlide: true)
        #expect(trackpad.update(location: moved(25), isStillOnSpaceKey: true).activated == false)
        let slid = trackpad.update(location: moved(30), isStillOnSpaceKey: true)
        #expect(slid.activated)

        // Slid slowly, the cursor moves a character for each 20 points from where the finger landed.
        var offsets: [Int] = []
        var interactor = KeyboardCursorTrackpadInteractor(configuration: configuration)
        interactor.begin()
        interactor.handleMovement(delta: slid.movementDelta ?? .zero, timestamp: 0) { offsets.append($0) }
        interactor.handleMovement(delta: CGPoint(x: 10, y: 0), timestamp: 0.2) { offsets.append($0) }
        interactor.handleMovement(delta: CGPoint(x: 20, y: 0), timestamp: 0.4) { offsets.append($0) }
        #expect(offsets == [1, 1, 1])
    }

    @Test func theDistancesStayWithinWhatTheSettingsOffer() {
        let tooShort = KeyboardSpaceCursorDistances(start: 1, character: 1)
        #expect(tooShort.start == KeyboardSpaceCursorDistances.startRange.lowerBound)
        #expect(tooShort.character == KeyboardSpaceCursorDistances.characterRange.lowerBound)

        let tooLong = KeyboardSpaceCursorDistances(start: 500, character: 500)
        #expect(tooLong.start == KeyboardSpaceCursorDistances.startRange.upperBound)
        #expect(tooLong.character == KeyboardSpaceCursorDistances.characterRange.upperBound)

        let notANumber = KeyboardSpaceCursorDistances(start: .nan, character: .nan)
        #expect(notANumber.start == KeyboardSpaceCursorDistances.startRange.lowerBound)
        #expect(notANumber.character == KeyboardSpaceCursorDistances.characterRange.lowerBound)

        #expect(KeyboardSpaceCursorDistances.startRange.contains(KeyboardSpaceCursorDistances.standard.start))
        #expect(KeyboardSpaceCursorDistances.characterRange.contains(KeyboardSpaceCursorDistances.standard.character))
        #expect(KeyboardSpaceCursorDistances(defaults: nil) == .standard)
    }

    @Test func aQuickSlideMovesTheCursorFartherButNotWildly() {
        var offsets: [Int] = []
        var interactor = KeyboardCursorTrackpadInteractor(configuration: configuration)
        interactor.begin()
        interactor.handleMovement(delta: .zero, timestamp: 0) { offsets.append($0) }
        // A flick across the keyboard: 350 points in a third of a second, in steps a frame apart.
        var timestamp: TimeInterval = 0
        for _ in 0..<20 {
            timestamp += 1.0 / 60.0
            interactor.handleMovement(delta: CGPoint(x: 17.5, y: 0), timestamp: timestamp) { offsets.append($0) }
        }
        let characters = offsets.reduce(0, +)
        let atAnUnhurriedPace = Int(350 / configuration.horizontalStepDistance)
        #expect(characters > atAnUnhurriedPace)
        #expect(CGFloat(characters) <= 350 / configuration.horizontalStepDistance * configuration.maximumCursorVelocityMultiplier)
        #expect(configuration.maximumCursorVelocityMultiplier <= 3)
    }

    @MainActor
    @Test func theControllerTakesNewDistancesForTheNextFinger() {
        let controller = KeyboardSpaceTrackpadController(configuration: configuration)
        controller.configuration = KeyboardSpaceTrackpadConfiguration(
            cursorDistances: KeyboardSpaceCursorDistances(start: 30, character: 20)
        )
        controller.begin(onSpaceKey: true, location: start, startsOnSlide: true) {}
        #expect(controller.update(location: moved(distance + 5), isStillOnSpaceKey: true).activated == false)
        #expect(controller.update(location: moved(30), isStillOnSpaceKey: true).activated)
        #expect(controller.end())
    }

    @Test func aTapOrSmallRollTypesASpace() {
        for drift in [CGPoint(x: 0, y: 0), CGPoint(x: 3, y: 1), CGPoint(x: -6, y: 2), CGPoint(x: distance - 1, y: 0)] {
            var trackpad = session(startsOnSlide: true)
            let update = trackpad.update(location: moved(drift.x, drift.y), isStillOnSpaceKey: true)
            #expect(update.activated == false, "\(drift)")
            #expect(trackpad.end() == false, "\(drift)")
        }
    }

    @Test func aMostlyVerticalMoveStartsNothing() {
        var trackpad = session(startsOnSlide: true)
        let update = trackpad.update(location: moved(distance, distance + 4), isStillOnSpaceKey: true)
        #expect(update.activated == false)
        #expect(trackpad.phase == .inactive)
        // Nor does it start once it turns sideways.
        let later = trackpad.update(location: moved(distance * 4, distance + 4), isStillOnSpaceKey: true)
        #expect(later.activated == false)
        #expect(trackpad.end() == false)
    }

    @Test func aSlideStartsTheTrackpadEvenOnceItCrossesOntoTheNextKey() {
        var trackpad = session(startsOnSlide: true)
        // Landed near the bar's end, the finger is over the language key before the slide's distance.
        _ = trackpad.update(location: moved(-(distance - 2)), isStillOnSpaceKey: false)
        #expect(trackpad.phase == .armed)
        let slid = trackpad.update(location: moved(-distance), isStillOnSpaceKey: false)
        #expect(slid.activated)
    }

    @Test func aFingerHeldStillStillGoesIntoTheTrackpadInEitherMode() {
        for startsOnSlide in [false, true] {
            var trackpad = session(startsOnSlide: startsOnSlide)
            let held = moved(2, 1)
            _ = trackpad.update(location: held, isStillOnSpaceKey: true)
            let startedTrackpad = trackpad.activate(location: held)
            #expect(startedTrackpad, "\(startsOnSlide)")
            let next = trackpad.update(location: moved(20, 1), isStillOnSpaceKey: true)
            #expect(next.movementDelta == CGPoint(x: 18, y: 0), "\(startsOnSlide)")
            let trackpadWasActive = trackpad.end()
            #expect(trackpadWasActive, "\(startsOnSlide)")
        }
    }

    @Test func whereTheSlideSwitchesLanguagesItNeverStartsTheTrackpad() {
        var trackpad = session(startsOnSlide: false)
        let spaceBarWidth: CGFloat = 160
        let swiped = moved(KeyboardSpaceLanguageSlide.minimumTravel(spaceBarWidth: spaceBarWidth))

        _ = trackpad.update(location: moved(distance + 1), isStillOnSpaceKey: true)
        let update = trackpad.update(location: swiped, isStillOnSpaceKey: true)
        #expect(update.activated == false)
        #expect(trackpad.activate(location: swiped) == false)
        let trackpadWasActive = trackpad.end()
        #expect(trackpadWasActive == false)
        #expect(KeyboardSpaceLanguageSlide.offset(
            from: start,
            to: swiped,
            spaceBarWidth: spaceBarWidth,
            trackpadWasActive: trackpadWasActive
        ) == 1)
    }

    @Test func aFingerOffTheSpaceBarNeverSlidesTheCursor() {
        var trackpad = KeyboardSpaceTrackpadSession(configuration: configuration)
        trackpad.begin(onSpaceKey: false, location: start, startsOnSlide: true)
        let update = trackpad.update(location: moved(distance * 3), isStillOnSpaceKey: false)
        #expect(update.activated == false)
        #expect(trackpad.end() == false)
    }

    @MainActor
    @Test func theControllerStartsTheTrackpadOnceWhenTheSlideDoes() {
        let controller = KeyboardSpaceTrackpadController(configuration: configuration)
        var activations = 0
        controller.begin(onSpaceKey: true, location: start, startsOnSlide: true) {
            activations += 1
        }
        _ = controller.update(location: moved(distance / 2), isStillOnSpaceKey: true)
        #expect(activations == 0)
        let slid = controller.update(location: moved(distance), isStillOnSpaceKey: true)
        #expect(slid.activated)
        #expect(controller.isActive)
        _ = controller.update(location: moved(distance * 3), isStillOnSpaceKey: true)
        #expect(activations == 1)
        #expect(controller.end())
    }
}

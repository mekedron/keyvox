import CoreGraphics
import KeyVoxTypingSimulation
import XCTest
@testable import KeyVoxPredictiveKeyboard

/// Letter keys whose touch targets follow what the typing likely wants next: a likely letter's key
/// takes touches near its edge from an unlikely neighbor, within its reach, while a touch well
/// inside a key, or among keys equally likely, types the key it lands on.
final class AdaptiveKeyTargetsTests: XCTestCase {
    private let layout = KeyboardLayoutModel(language: .english)
    private var keys: [AdaptiveKeyTargets.Key] {
        layout.keyFrames.sorted { $0.key < $1.key }.map { AdaptiveKeyTargets.Key(letter: $0.key, frame: $0.value) }
    }

    func testKeysOfEquallyLikelyLettersTypeTheKeyUnderTheTouch() throws {
        let targets = try targets(["e": 1, "r": 1, "w": 1, "d": 1, "s": 1, "f": 1, "t": 1])
        for letter in "erwdsft" {
            let frame = try XCTUnwrap(layout.keyFrames[letter])
            for point in Self.points(across: frame, reaching: 0.4 * layout.keyPitch.width) {
                guard let landed = layout.key(at: point), case let .letter(landedLetter) = landed.key,
                      "erwdsft".contains(landedLetter) else { continue }
                XCTAssertEqual(type(at: point, landedOn: landedLetter, targets: targets), landedLetter, "\(point)")
            }
        }
    }

    func testALikelyLettersKeyTakesATouchNearItsEdgeFromAnUnlikelyNeighbor() throws {
        let targets = try targets(["e": 1])
        let e = try XCTUnwrap(layout.keyFrames["e"])
        let r = try XCTUnwrap(layout.keyFrames["r"])
        // On "r", a key gap and a sliver past the edge it shares with "e".
        let nearEdge = CGPoint(x: r.minX + 2, y: r.midY)
        XCTAssertEqual(type(at: nearEdge, landedOn: "r", targets: targets), "e")
        // Its unlikely neighbor gives up nothing the other way: a touch on "e" near "r" stays "e".
        XCTAssertEqual(type(at: CGPoint(x: e.maxX - 2, y: e.midY), landedOn: "e", targets: targets), "e")
    }

    func testATouchWellInsideAKeyAlwaysTypesItsLetter() throws {
        let targets = try targets(["e": 1, "t": 1, "d": 1, "f": 1])
        let r = try XCTUnwrap(layout.keyFrames["r"])
        XCTAssertEqual(type(at: CGPoint(x: r.midX, y: r.midY), landedOn: "r", targets: targets), "r")
        // Every point of "r" farther than the reach from each neighbor stays "r".
        let reach = AdaptiveKeyTargets.standardParameters.maximumReach
        for point in Self.points(across: r, reaching: 0) {
            let isWithinReach = keys.contains { key in
                key.letter != "r" && AdaptiveKeyTargets.distance(from: point, outside: key.frame, pitch: layout.keyPitch) <= reach
            }
            if isWithinReach == false {
                XCTAssertEqual(type(at: point, landedOn: "r", targets: targets), "r", "\(point)")
            }
        }
    }

    func testOnlyANeighborWithinReachCompetes() throws {
        // "t" is the next key but one from "w": however likely, it never reaches a touch on "w".
        let targets = try targets(["t": 1])
        let w = try XCTUnwrap(layout.keyFrames["w"])
        for point in Self.points(across: w, reaching: 0) {
            XCTAssertNotEqual(type(at: point, landedOn: "w", targets: targets), "t", "\(point)")
        }
    }

    func testTheReachBoundsHowFarAKeyGrowsIntoItsNeighbor() throws {
        let reach = 0.25
        var parameters = AdaptiveKeyTargets.standardParameters
        parameters.maximumReach = reach
        parameters.languageWeight = 100
        let targets = try XCTUnwrap(AdaptiveKeyTargets(parameters: parameters, nextLetterWeights: ["e": 1], letters: layout.keyFrames.keys))
        let r = try XCTUnwrap(layout.keyFrames["r"])
        let e = try XCTUnwrap(layout.keyFrames["e"])
        let farthest = stride(from: r.minX, through: r.maxX, by: 0.5)
            .filter { type(at: CGPoint(x: $0, y: r.midY), landedOn: "r", targets: targets) == "e" }
            .max()
        let reached = try XCTUnwrap(farthest) - e.maxX
        XCTAssertLessThanOrEqual(reached, reach * layout.keyPitch.width + 0.001)
        XCTAssertLessThan(reached - (r.minX - e.maxX), r.width / 2, "well under half the neighbor's width")
    }

    func testTargetsFromWeightsKeepAFloorForEveryLetter() throws {
        let letters = Array(layout.keyFrames.keys)
        let floor = AdaptiveKeyTargets.standardParameters.letterFloor
        let targets = try XCTUnwrap(AdaptiveKeyTargets(
            parameters: AdaptiveKeyTargets.standardParameters,
            nextLetterWeights: ["e": 3, "a": 1],
            letters: letters
        ))
        let probabilities = targets.letterLogProbabilities.mapValues(exp)
        XCTAssertEqual(probabilities.values.reduce(0, +), 1, accuracy: 1e-9)
        XCTAssertEqual(probabilities["z"] ?? 0, floor / Double(letters.count), accuracy: 1e-12)
        XCTAssertGreaterThan(probabilities["e"] ?? 0, probabilities["a"] ?? 0)
        XCTAssertNil(AdaptiveKeyTargets(parameters: AdaptiveKeyTargets.standardParameters, nextLetterWeights: [:], letters: letters))
    }

    private func targets(_ weights: [Character: Double]) throws -> AdaptiveKeyTargets {
        try XCTUnwrap(AdaptiveKeyTargets(parameters: AdaptiveKeyTargets.standardParameters, nextLetterWeights: weights, letters: layout.keyFrames.keys))
    }

    private func type(at point: CGPoint, landedOn letter: Character, targets: AdaptiveKeyTargets) -> Character {
        let keys = keys
        let landed = keys.firstIndex { $0.letter == letter }!
        return keys[targets.targetIndex(forTouchAt: point, landedOn: landed, keys: keys, pitch: layout.keyPitch)].letter
    }

    /// Points on a grid over `frame` grown by `margin` on every side.
    private static func points(across frame: CGRect, reaching margin: CGFloat) -> [CGPoint] {
        let area = frame.insetBy(dx: -margin, dy: -margin)
        return stride(from: area.minX, through: area.maxX, by: 2).flatMap { x in
            stride(from: area.minY, through: area.maxY, by: 4).map { CGPoint(x: x, y: $0) }
        }
    }
}

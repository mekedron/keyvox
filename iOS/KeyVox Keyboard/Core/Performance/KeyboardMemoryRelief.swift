import Darwin
import Foundation
import UIKit

/// Keeps the keyboard well under the memory limit iOS kills it at, about 77 MB on an iPhone 12 Pro:
/// as the keyboard goes away, and whenever iOS says memory is short, it lets go of what it can load
/// again when it is next needed, and hands the memory the allocator holds free back to the system.
///
/// iOS tells the keyboard memory is short in two ways, both watched: the memory pressure source,
/// which says so as the pressure rises, and the memory warning UIKit posts and hands the keyboard's
/// controller. Either lets go of the emoji drawings, the emoji page's emoji and catalog, the emoji
/// searches, and the typing memories read ahead for other languages, and asks every keyboard
/// controller alive to let go of its own (`onRelief`). Going away lets go of the emoji page's emoji
/// and searches only, which a new appearance reads again off the main thread if they are needed.
/// What was freed is recorded with the footprint after it (`KeyboardPerformanceLog`). Use from the
/// main thread.
@MainActor
enum KeyboardMemoryRelief {
    /// What each controller lets go of of its own when memory is short, by controller.
    private static var handlers: [(owner: () -> AnyObject?, relieve: () -> Void)] = []
    private static var pressureSource: DispatchSourceMemoryPressure?
    private static var warningObserver: NSObjectProtocol?
    /// When memory was last relieved, so the warnings iOS sends together relieve it once.
    private static var lastRelief: CFTimeInterval = -.infinity
    private static let reliefInterval: CFTimeInterval = 1
    private static let compactionQueue = DispatchQueue(label: "org.keyvox.keyboard.memory-relief", qos: .utility)

    /// Starts watching for memory pressure, once per process, and has `owner` let go of what
    /// `relieve` frees while it is alive.
    static func register(_ owner: AnyObject, relieve: @escaping () -> Void) {
        installIfNeeded()
        handlers.removeAll { $0.owner() == nil }
        handlers.append(({ [weak owner] in owner }, relieve))
    }

    private static func installIfNeeded() {
        guard pressureSource == nil else { return }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler {
            MainActor.assumeIsolated { relieveMemory() }
        }
        source.activate()
        pressureSource = source
        warningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated { relieveMemory() }
        }
    }

    /// Memory is short: lets go of everything that can be loaded again.
    static func relieveMemory() {
        let now = CACurrentMediaTime()
        guard now - lastRelief >= reliefInterval else { return }
        lastRelief = now
        KeyboardPerformanceLog.shared.noteMemory(.memoryWarning)
        KeyboardEmojiGlyphRenderer.shared.purge()
        KeyboardEmojiSearchIndex.shared.releaseSearches()
        KeyboardTypingMemory.releasePrefetches()
        handlers.removeAll { $0.owner() == nil }
        for handler in handlers {
            handler.relieve()
        }
        KeyboardEmojiSections.shared.release()
        compactHeap()
    }

    /// The footprint, in bytes, above which the keyboard lets go of what it can as it appears or
    /// goes away, without waiting for iOS to warn it: well under the limit, so a long session that
    /// gathered caches never types near it.
    static let largeFootprint: UInt64 = 50 << 20

    /// The keyboard went away: lets go of the emoji searches and the emoji drawings, and hands back
    /// the memory freed since, so the keyboard waits for its next appearance as small as it can;
    /// lets go of everything that can be loaded again when the footprint is large.
    static func keyboardDidDisappear() {
        if relieveMemoryIfLarge() { return }
        KeyboardEmojiGlyphRenderer.shared.purge()
        KeyboardEmojiSearchIndex.shared.releaseSearches()
        compactHeap()
    }

    /// Lets go of everything that can be loaded again when the footprint is above
    /// `largeFootprint`, as the keyboard appears or goes away. Returns whether it did.
    @discardableResult
    static func relieveMemoryIfLarge() -> Bool {
        guard let footprint = KeyboardPerformanceLog.physicalFootprint()?.current,
              footprint > largeFootprint else { return false }
        relieveMemory()
        return true
    }

    /// Hands the pages the allocator holds free back to the system, off the main thread; memory
    /// freed stays counted until then.
    static func compactHeap() {
        compactionQueue.async {
            malloc_zone_pressure_relief(nil, 0)
        }
    }
}

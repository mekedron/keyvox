import UIKit

/// The kind of device KeyVox runs on, for the layout and copy that differ on iPad.
enum AppDevice {
    static var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    /// The hardware model, such as `iPhone13,3`. On the Simulator, the simulated device's model.
    static let modelIdentifier: String = {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulated
        }
        var systemInfo = utsname()
        uname(&systemInfo)
        return withUnsafeBytes(of: &systemInfo.machine) { buffer in
            String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
        }
    }()

    /// Whether this iPhone model has an Action Button.
    static var modelHasActionButton: Bool {
        AppActionButtonPresence.modelHasActionButton(modelIdentifier)
    }
}

import Foundation
import Minimuxer

/// Reads the device's Find My (FMIP / Activation Lock) state from lockdown.
///
/// Used to block apply/reset before a restore is attempted: a device with Find
/// My enabled will refuse the restore, so we surface it as a clear error
/// instead of a failed run.
enum FindMyStatus {
    /// Returns `true` when Find My is enabled on the connected device.
    ///
    /// Reads the `com.apple.fmip` lockdown domain. Returns `false` when the
    /// value cannot be read (no gateway / key missing) so we never block a run
    /// on an inconclusive read; the restore itself still reports the real error.
    static func isEnabled() async -> Bool {
        guard let gateway = Minimuxer.shared().simpleIDeviceGateway else { return false }
        // Primary signal: Activation Lock / Find My iPhone enabled flag.
        if let enabled = try? await gateway.getLockdownBool(
            key: "IsActivationLockEnabled", domain: "com.apple.fmip"
        ) {
            return enabled
        }
        // Fallback seen on some iOS versions/configurations.
        if let associated = try? await gateway.getLockdownBool(
            key: "IsAssociated", domain: "com.apple.fmip"
        ) {
            return associated
        }
        return false
    }
}

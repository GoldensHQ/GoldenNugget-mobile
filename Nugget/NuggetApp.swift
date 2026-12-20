import SwiftUI
import Minimuxer

@main
struct GoldenNuggetApp: App {
    init() {
        // First: a crash reporter installed after other launch work would miss
        // exactly the crashes that happen during it. It only writes a report;
        // the home page reads it back on the next launch.
        CrashReporter.install()

        // Development mode's logging switch, applied at launch rather than when the
        // settings page is opened: it governs the protocol half of every run, and a
        // stored preference that only took effect once the user visited a page would
        // mean a session's minimuxer.log was recorded under the wrong setting.
        DevSettings.applyLoggingPreference()

        // Sideloaders that re-sign with a certificate whose application ID does
        // not match our bundle ID break UIKit's document picker. Install the
        // fix before any view can present one; it is a no-op for correctly
        // signed installs.
        FilePickerSigningFix.install()

        // blobswap is the sandbox-escape backend behind the Hotd0g API. Its
        // carrier bookmark is the one input it cannot derive itself, so it is
        // handed over before any view can start a grant.
        BlobswapCarrier.load()

        // Desktop 9.7.10 marks the settings file with the build that last wrote
        // it. Mobile has many feature-local UserDefaults writers rather than one
        // Settings wrapper, so the observer is installed here: reads never
        // create a stamp, and every real preference write refreshes it.
        SettingsVersionStamp.install()

        // Install the native Photos backend at launch. Backups can start from
        // the setup guide before any media page or apply has been seen, and a
        // missing service would otherwise turn the first one into a log line.
        PhotoMediaBackup.ensureService()

        // LocalDevVPN compatibility: only start our own WireGuard server
        // (em_proxy at 127.0.0.1:51820) when no LocalDevVPN-style tunnel
        // (NEPacketTunnelProvider with iface 10.7.1.1) is already up.
        let tunnelUp = Tunnel.isInterfaceUp()
        // Goes through the app log rather than print(): on device the console is
        // not reachable, and the tunnel verdict is the first thing a failed run
        // needs to show in goldennugget.log.
        AppLog.write("Tunnel status: \(Tunnel.describe()) — em_proxy \(tunnelUp ? "skipped (LocalDevVPN active)" : "starting")")
        if !tunnelUp {
            let emproxy = Minimuxer.shared().emproxy
            emproxy.setHandshakeClient(host: "127.0.0.1", port: 51820, enabled: false)
            Task {
                do {
                    try await emproxy.start(host: "127.0.0.1", port: 51820)
                } catch {
                    AppLog.write("em_proxy failed to start: \(error)")
                }
            }
        }
    }
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}
import Foundation

/// A complete Clash/Mihomo profile that carries the loopback `tun` block the
/// app needs, written to the app's Documents directory so it shows up in the
/// Files app (`UIFileSharingEnabled`) and can be imported into Clash Mi as a
/// whole profile instead of pasting a snippet into Core Settings → Override.
enum ClashMiProfile {
    static let fileName = "GoldenNugget-Loopback.yaml"

    /// Public raw link to the profile stored in this repository. The setup
    /// guide copies it so the user can add it in Clash Mi as a remote profile.
    static let rawURL = URL(string: "https://raw.githubusercontent.com/GoldensHQ/GoldenNugget-mobile/refs/heads/main/GoldenNugget-Loopback.yaml")!

    static func fileURL() -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(fileName)
    }

    /// A minimal but complete Clash/Mihomo profile. `peerIP` is the loopback
    /// address the tunnel serves on (defaults to `Tunnel.peerIP`).
    static func content(peerIP: String = Tunnel.peerIP) -> String {
        """
        mixed-port: 7890
        mode: rule
        log-level: info
        allow-lan: true
        tun:
          enable: true
          stack: gvisor
          loopback-address:
            - \(peerIP)
        proxies: []
        proxy-groups:
          - name: PROXY
            type: select
            proxies: [DIRECT]
        rules:
          - MATCH,PROXY
        """
    }

    /// Write the profile to Documents and return its URL. Overwrites any
    /// previous copy so the file always matches the current tunnel settings.
    @discardableResult
    static func save(peerIP: String = Tunnel.peerIP) throws -> URL {
        let url = fileURL()
        try content(peerIP: peerIP).write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

import Foundation

/// How a run reaches the device.
///
/// This is the master switch for the whole apply pipeline, not only for
/// PosterBoard: it decides whether the app needs a tunnel and a pairing
/// record at all.
enum ApplyMethod: String, CaseIterable, Identifiable, Hashable {
    case backup
    case airlift
    case hotd0g

    var id: String { rawValue }

    var title: String {
        switch self {
        case .backup: return String(localized: "Protective backup")
        case .airlift: return String(localized: "AirLift (AirTraffic)")
        case .hotd0g: return String(localized: "Hotd0g (sandbox escape)")
        }
    }

    var summary: String {
        switch self {
        case .backup:
            return "Uses a protective backup and a restore. Needs the LocalDevVPN tunnel and a pairing record."
        case .airlift:
            return "Writes into app containers over AirTraffic. Needs iOS 26.2+, LocalDevVPN and a pairing record."
        case .hotd0g:
            return "Uses the Hotd0g sandbox escape. No tunnel and no pairing record are needed. "
                + "It can only write mobile-owned files under "
                + "\(Hotd0g.reachableRootDescription); Managed Preferences, /var/db and "
                + "system group containers are out of reach."
        }
    }

    /// Whether this method needs the LocalDevVPN tunnel.
    var needsTunnel: Bool {
        self != .hotd0g
    }

    /// Whether this method needs a pairing record on disk.
    var needsPairing: Bool {
        self != .hotd0g
    }
}

enum ApplyMethodSettings {
    static let key = "ApplyMethod"

    static var current: ApplyMethod {
        get {
            guard let raw = UserDefaults.standard.string(forKey: key) else { return .backup }
            return ApplyMethod(rawValue: raw) ?? .backup
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }
}

import Foundation

/// How a PosterBoard selection reaches the device.
///
/// There are two, and they are not two implementations of one thing — they are two
/// different mechanisms that happen to install the same wallpapers, so the choice
/// belongs to the user and the UI has to say what it costs.
///
///  - `.backup` is this port's original path: fetch the store's database, compile
///    the packs into payloads, and ride them through a protective backup and a
///    restore. It is the *reference's* mechanism, it works on every device the
///    rest of the app works on, and it ends in a reboot.
///  - `.hotd0g` is the direct-write path: Hotd0g writes descriptors straight into
///    PosterBoard's data container. No backup, no tunnel or pairing record, and
///    no reboot — a respring is enough — but it cannot do a store reset, and the
///    video and container-template stages are rejected for it. It remains
///    functional but is **deprecated** for PosterBoard: the page labels it, new
///    installs start on `.backup`, and the run log warns when it is used.
///
/// Protective backup is now the default. It costs a full backup and a reboot, but
/// it is the supported path: it works on every device the rest of the app works
/// on and is the only one that can do a store reset. A stored legacy `"airlift"`
/// choice is read back as `.hotd0g` so an existing setting keeps working, but
/// nothing new defaults to it.
enum PosterBoardApplyMode: String, CaseIterable, Identifiable, Hashable {
    case backup
    case hotd0g

    var id: String { rawValue }

    var title: String {
        switch self {
        case .backup: return String(localized: "Protective backup")
        case .hotd0g: return String(localized: "Hotd0g (direct write)")
        }
    }

    var symbol: String {
        switch self {
        case .backup: return "externaldrive.fill"
        case .hotd0g: return "bolt.horizontal.circle.fill"
        }
    }

    /// Whether the mode is still offered but no longer recommended.
    ///
    /// This is a product-level deprecation, not a compiler one: `.hotd0g` stays
    /// available and is still called by both entry points, but the picker labels
    /// it and the page explains why `.backup` is the default.
    var isDeprecated: Bool { self == .hotd0g }

    /// What the apply will and will not do, in the user's terms.
    var summary: String {
        switch self {
        case .backup:
            return "Fetches the store database, then carries the wallpapers through a "
                + "protective backup. Works on every supported device, ends in a reboot."
        case .hotd0g:
            return "Writes descriptors straight into PosterBoard's container through Hotd0g — "
                + "no backup, and a respring instead of a reboot. Needs no tunnel or pairing "
                + "record, but cannot reset the store or deliver video/container-template stages."
        }
    }

    /// Whether a reset can be honoured in this mode.
    ///
    /// A reset is a store operation: it clears what PosterBoard has indexed. The
    /// Hotd0g path only ever adds a descriptor directory, so a reset selected
    /// there is not silently dropped — the apply says it cannot and stops before
    /// touching the device.
    var supportsReset: Bool {
        self == .backup
    }
}

/// The selected mode, persisted the same way `autoRefresh` is.
enum PosterBoardApplyModeSettings {
    static let key = "PosterBoardApplyMode"

    /// Protective backup unless the user chose the deprecated Hotd0g path.
    ///
    /// A device that has never touched the picker has nothing stored, so the
    /// default is what such a device gets: `.backup`, the supported path. A
    /// stored `.hotd0g` choice is still read back, and a legacy `"airlift"` value
    /// saved by an older build maps to `.hotd0g`, so deprecation does not quietly
    /// change an apply a user has already set up.
    static var current: PosterBoardApplyMode {
        get {
            guard let raw = UserDefaults.standard.string(forKey: key) else { return .backup }
            if raw == "airlift" { return .hotd0g }
            return PosterBoardApplyMode(rawValue: raw) ?? .backup
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }

    /// The saved choice, as the UI should present it. Kept as a function the page
    /// can call when it re-reads the setting; no device gate hides a mode now.
    static func resolved() -> PosterBoardApplyMode { current }
}

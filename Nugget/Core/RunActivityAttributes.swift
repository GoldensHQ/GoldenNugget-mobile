import ActivityKit
import Foundation

/// The Live Activity that follows a device-writing run (Apply or Reset) into
/// the Dynamic Island and onto the Lock Screen.
///
/// One declaration, two binaries: the app compiles this file to request,
/// update and end the activity, and the widget extension
/// (`WidgetExtension/RunActivityWidget.swift`) compiles it to draw one.  The
/// two sides have to agree on the type, so it exists in exactly one file and
/// both targets include it (see the `WidgetExtension` entries in `xbuild.yml`
/// and `project.yml`).
///
/// The attributes are the run's fixed identity; `ContentState` is what the app
/// pushes while it runs.  Everything the island shows is either here or in the
/// content state, because the widget extension carries no strings catalog of
/// its own: user-facing text is localized by the app and delivered in the
/// attributes/state.
struct RunActivityAttributes: ActivityAttributes {
    /// Which device-writing run this activity belongs to.
    enum Kind: String, Codable, Hashable, Sendable {
        case apply
        case reset

        /// The SF Symbol the compact and minimal presentations show.
        var symbol: String {
            switch self {
            case .apply: return "wand.and.stars"
            case .reset: return "arrow.counterclockwise"
            }
        }
    }

    /// Which run it is, for the symbol and the widget's own styling.
    let kind: Kind
    /// The run's title, already localized by the app ("Applying…").
    let title: String
    /// When the run started.  Fixed for the activity's life, and what the
    /// island's live timer counts from.
    let startedAt: Date

    /// The changing half, pushed on every milestone.
    struct ContentState: Codable, Hashable {
        /// Where the run is in its life; the island styles itself by this.
        var phase: Phase
        /// Backup progress, 0...100.  Nil until the engine reports one, which
        /// is not the same as zero: the island shows an indeterminate face
        /// rather than an empty bar claiming no work was done.
        var progress: Double?
        /// The remaining-time estimate ("m:ss"), empty until a stable rate is
        /// known.
        var eta: String
        /// The last line the run produced: the success sentence or the
        /// failure reason, shown while the activity winds down.
        var message: String

        enum Phase: String, Codable, Hashable {
            case running
            case succeeded
            case failed
            case stopped
        }
    }
}

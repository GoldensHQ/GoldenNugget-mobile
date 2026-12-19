import ActivityKit
import Foundation

/// Owns the one Live Activity a device-writing run shows in the Dynamic
/// Island and on the Lock Screen.
///
/// Apply and Reset never overlap (`InFlightCall`), so a single static slot is
/// enough: `begin` requests the activity, the progress handlers feed it, and
/// `finish` ends it.  Every call is a no-op when Live Activities are
/// unavailable or switched off in Settings, so a run never depends on the
/// island being there.
///
/// Main-actor bound because ActivityKit's update/end calls are async and the
/// coalescing below is state, not a lock: the callers that matter (the view's
/// run tasks and their progress handlers) already hop to the main actor.
@MainActor
enum RunLiveActivity {
    /// The activity of the run in flight, nil when none is showing.
    private static var activity: Activity<RunActivityAttributes>?
    /// The state last handed to `push`, kept so partial updates (progress,
    /// then eta) can be merged into one full `ContentState`.
    private static var state: RunActivityAttributes.ContentState?
    /// The newest state not yet delivered to ActivityKit.
    private static var pending: RunActivityAttributes.ContentState?
    /// Whether a delivery loop is already draining `pending`.  Progress
    /// callbacks can arrive per file; without this every callback would start
    /// its own update task and the island would replay stale percentages out
    /// of order.
    private static var pushing = false

    /// Request the activity for a run that is starting.
    ///
    /// Called at the top of the apply/reset run, the same moment the run's
    /// on-screen progress block appears.  A run that ends in an error still
    /// calls `finish`; only a killed app leaves the activity behind, which
    /// `endOrphans` cleans up on the next launch.
    static func begin(kind: RunActivityAttributes.Kind, title: String) {
        guard activity == nil else { return }
        // Anything listed here now is from a previous session: this run owns
        // no activity yet, and a killed app cannot have ended its own.
        endOrphans()
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            AppLog.write("live activity: disabled in Settings, the run stays in-app only")
            return
        }
        let attributes = RunActivityAttributes(kind: kind, title: title, startedAt: Date())
        let initial = RunActivityAttributes.ContentState(phase: .running,
                                                         progress: nil,
                                                         eta: "",
                                                         message: "")
        do {
            activity = try Activity.request(attributes: attributes,
                                            content: ActivityContent(state: initial, staleDate: nil))
            state = initial
            AppLog.write("live activity: started for \(kind.rawValue)")
        } catch {
            // Devices can refuse activities (disabled in Settings, too many
            // already showing); the run itself must not notice.
            AppLog.write("live activity: request failed: \(error.localizedDescription)")
        }
    }

    /// Feed the backup percentage.  Throttled to tenths of a percent: the
    /// engine's callback fires per file, and the island cannot show more.
    static func updateProgress(_ value: Double?) {
        guard var state else { return }
        let rounded = value.map { ($0 * 10).rounded() / 10 }
        guard rounded != state.progress else { return }
        state.progress = rounded
        self.state = state
        push(state)
    }

    /// Feed the remaining-time estimate.  Compared as text, so an estimator
    /// that keeps returning the same "m:ss" costs no update.
    static func updateEta(_ value: String) {
        guard var state, state.eta != value else { return }
        state.eta = value
        self.state = state
        push(state)
    }

    /// End the activity with the run's outcome.
    ///
    /// The final state is kept on screen for a few seconds (the island can
    /// show the checkmark or the failure line) and then dismissed; the app's
    /// own status line already carries the same sentence.
    static func finish(phase: RunActivityAttributes.ContentState.Phase, message: String) {
        guard let activity, var state else { return }
        state.phase = phase
        state.message = message
        state.eta = ""
        self.activity = nil
        self.state = nil
        self.pending = nil
        Task {
            await activity.end(ActivityContent(state: state,
                                               staleDate: Date().addingTimeInterval(60)),
                               dismissalPolicy: .after(Date().addingTimeInterval(8)))
        }
    }

    /// End activities a previous session left behind.
    ///
    /// A force-quit or a crash cannot run `finish`, and the island would keep
    /// the last percentage up to the system's eight-hour limit.  Ending them
    /// at launch (and before a new run) is the only way back.
    static func endOrphans() {
        // The activity this session owns is not an orphan: the home page's
        // `.task` re-fires whenever the page reappears, and that must not end
        // a run that is still going.
        let orphans = Activity<RunActivityAttributes>.activities.filter { $0.id != activity?.id }
        guard !orphans.isEmpty else { return }
        AppLog.write("live activity: ending \(orphans.count) left over from a previous session")
        for orphan in orphans {
            Task { await orphan.end(nil, dismissalPolicy: .immediate) }
        }
    }

    /// Coalescing delivery: keep only the newest state and hand it to
    /// ActivityKit from one sequential loop, so updates cannot overtake each
    /// other.
    private static func push(_ next: RunActivityAttributes.ContentState) {
        pending = next
        guard !pushing else { return }
        pushing = true
        Task {
            while let next = pending, let activity {
                pending = nil
                await activity.update(ActivityContent(state: next,
                                                      staleDate: Date().addingTimeInterval(20 * 60)))
            }
            pushing = false
        }
    }
}

import ActivityKit
import SwiftUI
import WidgetKit

/// The Dynamic Island and Lock Screen face of a running Apply or Reset.
///
/// This is the other half of `Nugget/Core/RunActivityAttributes.swift`: the app
/// requests and feeds the activity, WidgetKit draws it here.  Only the
/// attributes file is shared; everything in this file is extension-only, and
/// the extension carries no strings catalog of its own -- every word shown
/// arrives already localized from the app.
@main
struct GoldenNuggetWidgets: WidgetBundle {
    var body: some Widget {
        RunLiveActivityWidget()
    }
}

struct RunLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RunActivityAttributes.self) { context in
            RunLockScreenCard(context: context)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    RunGlyph(kind: context.attributes.kind, state: context.state)
                        .font(.title2)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    RunPercent(state: context.state)
                        .font(.title2.monospacedDigit().weight(.semibold))
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    RunExpandedDetail(context: context)
                }
            } compactLeading: {
                RunGlyph(kind: context.attributes.kind, state: context.state)
            } compactTrailing: {
                RunPercent(state: context.state)
                    .monospacedDigit()
            } minimal: {
                RunGlyph(kind: context.attributes.kind, state: context.state)
            }
            .keylineTint(RunStyle.tint(context.state.phase))
        }
    }
}

// MARK: - Lock Screen

/// The Lock Screen presentation: the same three things the in-app progress
/// block shows -- title, elapsed time, bar with the percentage, ETA -- laid
/// out as one card.
private struct RunLockScreenCard: View {
    let context: ActivityViewContext<RunActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                RunGlyph(kind: context.attributes.kind, state: context.state)
                Text(verbatim: context.attributes.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 8)
                RunClock(context: context)
            }
            RunBar(state: context.state)
            HStack(spacing: 8) {
                RunMessage(state: context.state)
                Spacer(minLength: 8)
                if !context.state.eta.isEmpty, context.state.phase == .running {
                    // "≈ m:ss" and nothing else: the extension cannot localize
                    // the word "remaining", and a number with a tilde needs no
                    // language.
                    Text(verbatim: "≈ \(context.state.eta)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding()
    }
}

// MARK: - Dynamic Island pieces

/// The expanded bottom: title, live timer, bar and ETA in one block.
private struct RunExpandedDetail: View {
    let context: ActivityViewContext<RunActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(verbatim: context.attributes.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 8)
                RunClock(context: context)
            }
            RunBar(state: context.state)
            if !context.state.eta.isEmpty, context.state.phase == .running {
                Text(verbatim: "≈ \(context.state.eta)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// The run's symbol: the kind's own while running, the outcome once it ends.
private struct RunGlyph: View {
    let kind: RunActivityAttributes.Kind
    let state: RunActivityAttributes.ContentState

    var body: some View {
        Image(systemName: symbol)
            .foregroundStyle(RunStyle.tint(state.phase))
    }

    private var symbol: String {
        switch state.phase {
        case .running: return kind.symbol
        case .succeeded: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        case .stopped: return "stop.circle.fill"
        }
    }
}

/// The percentage, or an ellipsis before the engine reports the first one.
private struct RunPercent: View {
    let state: RunActivityAttributes.ContentState

    var body: some View {
        if let progress = state.progress {
            Text(verbatim: "\(Int(progress.rounded()))%")
                .contentTransition(.numericText())
        } else {
            Text(verbatim: "…")
        }
    }
}

/// The run's bar: a linear progress once a percentage exists, a hairline
/// placeholder before that (an empty bar at 0 would claim no work was done).
private struct RunBar: View {
    let state: RunActivityAttributes.ContentState

    var body: some View {
        if let progress = state.progress {
            ProgressView(value: progress, total: 100)
                .progressViewStyle(.linear)
                .tint(RunStyle.tint(state.phase))
        } else {
            Capsule()
                .fill(.secondary.opacity(0.3))
                .frame(height: 4)
        }
    }
}

/// Elapsed time while running (the system counts it, no updates from the app),
/// the outcome sentence once it ended.
private struct RunClock: View {
    let context: ActivityViewContext<RunActivityAttributes>

    var body: some View {
        if context.state.phase == .running {
            Text(context.attributes.startedAt, style: .timer)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        } else {
            RunMessage(state: context.state)
        }
    }
}

/// The last line the run produced, hidden until there is one.
private struct RunMessage: View {
    let state: RunActivityAttributes.ContentState

    var body: some View {
        if !state.message.isEmpty {
            Text(verbatim: state.message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

// MARK: - Style

/// One place for the phase colours and the kind symbols, shared by every
/// presentation above.
private enum RunStyle {
    static func tint(_ phase: RunActivityAttributes.ContentState.Phase) -> Color {
        switch phase {
        case .running: return .orange
        case .succeeded: return .green
        case .failed: return .red
        case .stopped: return .yellow
        }
    }
}

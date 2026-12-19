import SwiftUI

/// The one-shot card the home page shows when the previous launch crashed.
///
/// The crash itself happened in a dying process with no UI (`CrashReporter`),
/// so this is the other half: the reason is read from the report file at the
/// next launch, shown once, and forgotten when the user dismisses it. The card
/// is deliberately small -- the cause line, when it happened, and two actions
/// -- because the full report is one tap away in the same sheet a failed run
/// uses (`RunCrashReportSheet`), where it can be copied or turned into an
/// issue.
struct CrashReportCard: View {
    let crash: CrashReporter.LastCrash
    let onDismiss: () -> Void

    /// The details sheet is the card's own: it shows nothing the card does not
    /// already carry, and keeping it here means the home page needs no second
    /// sheet for it.
    @State private var showDetails = false

    var body: some View {
        Section {
            Label("The app crashed last time", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.red)
            // The cause is diagnostics, and diagnostics stay English (the
            // report is what a bug report shows), so verbatim rather than a
            // localized key.
            Text(verbatim: crash.cause)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            if let date = crash.date {
                Text(date, format: .dateTime.year().month().day().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("Details") { showDetails = true }
                Spacer()
                Button("Dismiss", role: .destructive) { onDismiss() }
            }
            .buttonStyle(.borderless)
        }
        .sheet(isPresented: $showDetails) {
            RunCrashReportSheet(report: crash.report,
                                onDismiss: { showDetails = false })
        }
    }
}

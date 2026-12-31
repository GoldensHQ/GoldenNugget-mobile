import SwiftUI
import Minimuxer
import Foundation
import UIKit
import UserNotifications

/// Which device-writing run a shared piece of UI is reporting.
///
/// Apply and Reset are two buttons over the same engine plumbing, the same
/// keepalive and the same kind of backup/restore chain. The kind is the only
/// thing that has to differ between their progress block, success alert and
/// crash report, so those take it as a parameter instead of being duplicated
/// per button.
private enum RunKind {
    case apply
    case reset
}

/// The home page, laid out the way the reference's iOS home page lays it out
/// (`src/gui/ios/home.py`): logo header carrying the device line and a refresh
/// button → the connection status line → Apply Tweaks → the danger action → the
/// centred process-status line.  What this app needs on top of that (the pairing
/// record, the tunnel, the media store, the log) sits below, folded into as few
/// rows as it can be: this is the page with the one button a run needs, and a
/// second page's worth of controls under it is a second page.  Diagnostics and
/// the log files live in Settings, where the evidence is collected anyway.
///
/// There is no feature-card grid here.  The reference's home page opens its
/// sections from cards, but this app's two shells already list the same five
/// destinations — the sidebar on a tablet, the tab bar and its More list on a
/// phone — so cards would be a second copy of a list the user is already
/// looking at, and the copy that goes stale is the one on the page they are
/// reading.
struct GoldenNuggetView: View {
    @ObservedObject private var hotload = HotLoadService.shared
    @ObservedObject private var updates = AppUpdateService.shared
    @State private var showUpdateCard = false
    @ObservedObject private var community = CommunityTemplateStore.shared
    /// The Icon Themes page's selection. Owned by the store rather than this
    /// page's state: it is edited on its own page, persists across launches,
    /// and the Apply here is the one that delivers it.
    @ObservedObject private var iconThemes = IconThemesStore.shared
    @AppStorage(PairingRecord.Key.stored) var pairingFileRaw: String?
    // The tunnel addressing, persisted under the same keys `Tunnel` reads (see
    // `Tunnel.Key`), so the fields below and every probe are looking at one set
    // of values.  `@AppStorage` rather than `@State` because the tunnel is
    // probed from background queues and from `NuggetApp.init` — a value that
    // only lived in the view would not be there when it is read.
    @AppStorage(Tunnel.Key.ifaceIP) var tunnelIfaceIP = Tunnel.defaultIfaceIP
    @AppStorage(Tunnel.Key.peerIP) var tunnelPeerIP = Tunnel.defaultPeerIP
    @AppStorage(Tunnel.Key.port) var tunnelPort = String(Tunnel.defaultServicePort)
    @AppStorage(Tunnel.Key.prefixLength) var tunnelPrefixLength = String(Tunnel.defaultPrefixLength)
    @State private var pairingFileURL: String?
    /// Set when a pairing record was found but refused because it is a classic
    /// lockdown record. `paired` stays false (nothing was handed to minimuxer),
    /// and the Connection section shows this in place of silently pretending no
    /// file exists.
    @State private var pairingRepairReason: String?
    /// Whether the sidebar is a column of its own or a stack behind the detail —
    /// see `navBarVisibility`.
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// Page-switching action from the shell. Used by the Media card: the Media
    /// page is a tab of its own, so pushing it into this page's stack would show
    /// a second copy while the tab bar still pointed at Home.
    @Environment(\.openDestination) private var openDestination
    @Environment(\.openURL) private var openURL
    /// Launch auto-start bookkeeping for `reimportPairingFile()`, **owned by
    /// `RootView`**: `startMinimuxer`'s lock only rejects *concurrent* attempts,
    /// so these have to outlive the view that reads them even though what they
    /// guard is process-wide.  `didAutoStart` keeps a second `.task` pass from
    /// starting the core twice.
    ///
    /// `autoImportDisabled` is the user's "Reset pairing file" saying no — and
    /// unlike `didAutoStart` it is **persisted** (`@AppStorage` in `RootView`),
    /// because an in-memory reset was undone by the very next launch.  Cleared
    /// again by a successful import; see `loadPairingFile`.
    @Binding var didAutoStart: Bool
    @Binding var autoImportDisabled: Bool
    @State private var running = false
    @State private var showPairingImporter = false
    /// The on-device wireless-pairing service.  Shared because the advertisement
    /// outlives this page (a `NavigationSplitView` replaces the detail on every
    /// selection), and the page is only its UI.
    @ObservedObject private var wirelessPair = WirelessPairing.shared
    /// The run the shared success alert and crash report belong to.
    ///
    /// Apply and Reset report through one alert and one crash-report sheet;
    /// this is what keeps their titles and messages honest while the
    /// mechanics stay in one place.
    @State private var lastRunKind: RunKind = .apply
    /// Find My blocked a restore: show a popup and let the user confirm they
    /// turned it off, then retry the same run.
    @State private var showFindMyRetryAlert = false
    @State private var findMyRetryMessage: String = ""
    @State private var findMyRetryResetPages: Set<ResetPage> = []
    @State private var showSuccessAlert = false
    @State private var runCrashReport: String?
    /// The report the previous launch's crash left behind, read once on
    /// appear. Nil after the user dismisses it (or when there was no crash).
    @State private var lastCrash: CrashReporter.LastCrash?

    private var alertTitle: String {
        if errorText != nil { return "Error" }
        if showSuccessAlert {
            return lastRunKind == .apply ? "Apply succeeded" : "Reset succeeded"
        }
        return ""
    }

    /// The success alert's body. The same shape for both runs; only the noun
    /// and what the reboot is for change.
    private var successAlertMessage: String {
        let respringing = ApplyMethodSettings.current == .hotd0g
        switch (lastRunKind, respringing) {
        case (.apply, true):
            return "Apply finished successfully. The device is respringing. Join the project Discord for support and updates."
        case (.apply, false):
            return "Apply finished successfully. Reboot the target device so the injected preferences take effect. Join the project Discord for support and updates."
        case (.reset, true):
            return "Reset finished successfully. The device is respringing. Join the project Discord for support and updates."
        case (.reset, false):
            return "Reset finished successfully. Reboot the target device so the restored files take effect. Join the project Discord for support and updates."
        }
    }

    private var showAlertBinding: Binding<Bool> {
        Binding(get: { errorText != nil || showSuccessAlert },
                set: { if !$0 { errorText = nil; showSuccessAlert = false } })
    }
    // The run log is not page state any more: `RunLog` owns it and `RunLogCard`
    // is the only observer, so a logged line no longer re-evaluates this
    // page's `body` (see `RunLog`'s note — that is where the per-line disk
    // read came from).

    @State private var errorText: String?
    @State private var runStarted: Date?
    /// The tweak selection, owned by `RootView` because a `NavigationSplitView`
    /// replaces its detail view on every sidebar selection: as page state it
    /// would have been discarded the moment another destination was picked.
    @Binding var tweakSelection: TweakSelection
    /// What the PosterBoard page has assembled, hoisted for the same reason and read
    /// here because **this is the one Apply**: the wallpapers ride the same pass as the
    /// tweaks, exactly as the reference's single `_apply_tweak_pass` carries them.
    @Binding var posterBoardSelection: PosterBoardSelection
    /// The status-bar page's selection, hoisted for the same reason: it is edited
    /// on its own page and delivered by the Apply here.
    @Binding var statusBarSelection: StatusBarSelection
    /// The templates page's selection, hoisted for the same reason and read here
    /// for the same one: a `.batter` template's option values are edited on their
    /// own page and delivered by the Apply here.
    @Binding var templateSelection: TemplateSelection
    /// The pending debounced autosave, cancelled and replaced on every change.
    @State private var autosaveTask: Task<Void, Never>?
    /// The device line's data, from the shared monitor rather than as page state.
    ///
    /// It was `@State` filled once by `readDevice()`, which made it a snapshot with
    /// a short life: the header said "unknown device" until the bounded wait in
    /// `readDevice` succeeded, and nothing after that ever asked again.  Naming the
    /// observed object something other than `device` because `scheduleAutosave()`
    /// and `applyTweaks()` both take a local snapshot called `device`.
    @ObservedObject private var deviceMonitor = DeviceIdentityMonitor.shared
    /// Every use below reads this, so the page has no identity of its own to keep in
    /// step with the monitor — one source of truth, four pages, one poll.
    private var identity: DeviceIdentity { deviceMonitor.current }
    @State private var readingDevice = false
    /// `home.py: process_status_lbl` — the coloured line under the buttons, which
    /// the reference hides again six seconds after it was set.
    @State private var status = ""
    @State private var statusTone: GoldenTone = .primary
    /// Bumped by every status write so a hide scheduled for an older message
    /// cannot wipe the one that replaced it.
    @State private var statusToken = 0
    @State private var progress: Double?
    /// The engine's remaining-time estimate (`""` until a rate is known), fed by
    /// `onEta` alongside progress.
    @State private var eta = ""
    /// The plan the confirmation sheet is showing, and whether it is up.
    ///
    /// The apply used to run straight off the button; the reference routes it
    /// through a summary the user confirms, and only then opens the device.
    @State private var applyPreview: ApplyPreview?
    @State private var showApplyConfirm = false
    /// The pages the reset sheet has open, and whether a reset is in flight.
    ///
    /// Separate from `running`, which is the *apply* run: the two never overlap
    /// (a reset and an apply both write preferences), and a single flag would
    /// have the Apply button report a reset's progress as its own.
    @State private var showResetSheet = false
    @State private var resetting = false
    /// What the container's media store holds, for the Media card. Read off the
    /// main actor (`refreshMediaTotals`) rather than computed in `body`: a cold
    /// store costs a `stat`, but the first read of a full manifest is a JSON
    /// decode, and a decode in a body pass is the same mistake `RunLog`'s note
    /// describes.
    @State private var mediaTotals: MediaTotals?
    /// The restore run's own flag, apart from `running`/`resetting` for the same
    /// reason those two are apart: all three write to the device and none may
    /// report another's progress as its own.
    @State private var restoringMedia = false
    /// Whether the home page's one folded row — pairing and the tunnel — is open.
    ///
    /// It also drives the tunnel probe: the status line under the fields is the
    /// only thing here that costs a network wait, so closed means no two-second
    /// `poll()` every five seconds for a page nobody has opened.
    @State private var connectionExpanded = false
    /// The tunnel status line's two halves, **cached** rather than computed in
    /// the body.
    ///
    /// `Tunnel.describe()` and — much worse — `Tunnel.probePeer()` used to be
    /// interpolated straight into the disclosure's `Text`.  `probePeer` is a
    /// non-blocking connect followed by a `poll()` that waits **up to two
    /// seconds** (`timeout: 2.0`) for the peer's lockdown port, and it ran on the
    /// main thread on **every** body pass: scrolling the page, any state change,
    /// or tapping a `NavigationLink` (the page re-renders while the destination is
    /// pushed).  A two-second stall inside body evaluation is the reported freeze.
    ///
    /// `refreshTunnelStatus()` fills both, off the main actor, and only while the
    /// disclosure is open.
    @State private var tunnelSummary = "not probed"
    @State private var peerReachable: Bool?
    /// The Apply/Reset gate: the minimuxer core answers that it is ready.
    ///
    /// Readiness is the one verdict that already folds in the tunnel and the
    /// pairing file — the core only starts after `Tunnel.waitForTunnel` passed,
    /// and it needs a pairing record to start at all.  Probing either of them
    /// again here only produced a second opinion that could disagree with the
    /// connection the engine actually uses.
    @State private var minimuxerReady = false

    /// Explicit, so `AppShell.swift` gets a signature it can depend on.
    ///
    /// The synthesized memberwise initializer covers these four (they are the
    /// only stored properties without a default), but its parameters come out in
    /// **declaration order** — `didAutoStart:autoImportDisabled:tweakSelection:`
    /// — so the call site would silently depend on where each one happens to sit
    /// among a dozen other properties, and moving one breaks a different file.
    /// Everything else keeps its default.
    ///
    /// Note this initializer is also why one was needed at all: a custom `init()`
    /// suppresses the memberwise one, and the only `init()` this struct used to
    /// have (a dead `UIDocumentPickerViewController` swizzle) could not initialize
    /// these — which surfaced as "return from initializer without initializing
    /// all stored properties". The working sideloaded-picker fix now lives in
    /// `FilePickerSigningFix` and is installed from `GoldenNuggetApp`, so this
    /// view needs no custom initializer for it.
    init(tweakSelection: Binding<TweakSelection>,
         posterBoardSelection: Binding<PosterBoardSelection>,
         statusBarSelection: Binding<StatusBarSelection>,
         templateSelection: Binding<TemplateSelection>,
         didAutoStart: Binding<Bool>,
         autoImportDisabled: Binding<Bool>) {
        _tweakSelection = tweakSelection
        _posterBoardSelection = posterBoardSelection
        _statusBarSelection = statusBarSelection
        _templateSelection = templateSelection
        _didAutoStart = didAutoStart
        _autoImportDisabled = autoImportDisabled
    }

    var body: some View {
        List {
            header
            connectionLine
            // Above the update card: a crash is about the launch that just
            // ended, and it is the one message here the user cannot get anywhere
            // else after the fact.
            if let crash = lastCrash {
                CrashReportCard(crash: crash) {
                    CrashReporter.dismiss(crash)
                    lastCrash = nil
                }
            }
            if showUpdateCard, let release = updates.available {
                updateCard(release)
            }
            applyCard
            clearCard
            mediaCard
            if !status.isEmpty { processStatus }
            connectionSection
            RunLogCard()
        }
        .listStyle(.insetGrouped)
        .navigationTitle("GoldenNugget")
        .navigationBarTitleDisplayMode(.inline)
        // The home page carries its own logo header, so the platform bar would be
        // a second, empty one.  Hiding it *here* — not on the pushed page — keeps
        // the Tweaks page's bar, and with it the interactive swipe-back gesture,
        // exactly as the reference's `IOSNavBar` has them.
        //
        // Except when the split view is collapsed (`.compact`: Slide Over, a
        // third of the screen): there the same bar is the **only** way back to
        // the sidebar, and hiding it would strand the user on this page.
        .toolbar(navBarVisibility, for: .navigationBar)
        // Owned here, next to the selection itself, rather than inside one of the
        // pages that can change it. It was on TweaksView, which made persistence
        // depend on navigation: a daemon switched on the Daemons page changed the
        // selection while the only observer sat in a view that was not in the
        // hierarchy, so nothing was written. It looked intermittent, because
        // touching any tweak afterwards swept the daemon along with it.
        .onChange(of: tweakSelection) { _, _ in scheduleAutosave() }
        // The Apply/Reset gate reads minimuxer readiness, so this poll runs for
        // the page's whole life: 5 s while it is not ready (the connection is
        // still coming up), 30 s once it is (a drop is still noticed, at a
        // price a working connection does not pay every 5 s).
        .task {
            while !Task.isCancelled {
                await refreshMinimuxerReady()
                try? await Task.sleep(for: .seconds(minimuxerReady ? 30 : 5))
            }
        }
        // Probe the tunnel's status line only while the connection details are
        // open, and never in a body: the probe can wait for the peer, and that
        // wait on the main thread is a frozen scroll.
        .task(id: connectionExpanded) {
            guard connectionExpanded else { return }
            while !Task.isCancelled {
                await refreshTunnelStatus()
                try? await Task.sleep(for: .seconds(5))
            }
        }
        .task {
            spawnLogPrinter()
            // The previous launch may have died before it could show anything;
            // its one report waits on disk until there is a page to show it in.
            lastCrash = CrashReporter.lastCrash()
            Task {
                await AppUpdateService.shared.refresh()
                if updates.available != nil { showUpdateCard = true }
            }
            // The Rust progress callbacks fire on their own queues; the handler
            // hops to the main actor itself.  `NaN` is the "run finished, drop
            // the percentage" signal — see `GoldenNuggetEngine.clearProgress`.
            GoldenNuggetEngine.shared.onProgress = { value in
                Task { @MainActor in
                    progress = value.isNaN ? nil : value
                    // The same number feeds the Live Activity, so the island
                    // and the in-app bar cannot disagree.
                    RunLiveActivity.updateProgress(value.isNaN ? nil : value)
                }
            }
            // The reference's status line carries the backup's remaining-time
            // estimate next to the percentage (`eta.py` feeds it); the same story
            // as `onProgress` — the callback is off-main, the handler hops.
            GoldenNuggetEngine.shared.onEta = { value in
                Task { @MainActor in
                    eta = value
                    RunLiveActivity.updateEta(value)
                }
            }
            // A killed app cannot end its own Live Activity, so one from a
            // previous session may still sit in the island at a stale
            // percentage.  End it as soon as the home page is up.
            RunLiveActivity.endOrphans()
            // Claim the process-wide Rust logger before anything can call
            // setLogging()/start(): the Rust side latches the first
            // idevice_init_logger call and would otherwise keep file logging off.
            GoldenNuggetEngine.shared.enableRustFileLogging()
            // The first term is the *persisted* "the user said no to this
            // record" flag, so a reset survives the relaunch that used to undo
            // it; a successful import clears it again.
            if ApplyMethodSettings.current != .hotd0g,
               !autoImportDisabled, reimportPairingFile(), !didAutoStart {
                didAutoStart = true
                startMinimuxer()
            }
            await readDevice()
            // The media store's totals, whether or not a top-up runs: the card is
            // on the page from the first frame, and a session that never gets a
            // gateway still shows what the container already holds.
            refreshMediaTotals()
            // Top up the container's photo/video copy. Photos needs no tunnel or
            // gateway, so this can start as soon as setup is done. It is
            // rate-limited to one an hour and skips assets already stored
            // unchanged, so a launch costs a library walk, not a second copy.
            //
            // `isComplete` is the setup guide's gate: a copy that starts while the
            // user is still on the guide is the one case where the stored files
            // precede the explanation of what they are for.
            if FirstRunSettings.shared.isComplete,
               ApplyMethodSettings.current != .hotd0g,
               paired,
               !identity.version.isEmpty {
                GoldenNuggetEngine.shared.startAutomaticMediaBackup(reason: "app launch")
            }
        }
        .onOpenURL { url in
            guard PairingRecord.hasKnownExtension(url.pathExtension) else { return }
            importPairingFile(from: url)
        }
        // A wireless pairing that succeeded has already written the record to
        // `AppPaths.pairingFile`; adopt it through the one contract every other
        // record enters by, then drop the terminal state so the button is live.
        .onChange(of: wirelessPair.generatedRecordPath) { _, path in
            adoptGeneratedPairingFile(at: path)
        }
        .alert(alertTitle, isPresented: showAlertBinding) {
            if errorText != nil {
                Button("OK") { errorText = nil }
            } else if showSuccessAlert {
                Button("Join Discord") {
                    if let url = URL(string: "https://discord.gg/Rm6r4zeE3y") { openURL(url) }
                    if ApplyMethodSettings.current == .hotd0g { _ = NeoSpring.trigger() }
                }
                Button("Later", role: .cancel) {
                    showSuccessAlert = false
                    if ApplyMethodSettings.current == .hotd0g { _ = NeoSpring.trigger() }
                }
            }
        } message: {
            if let errorText {
                Text(errorText)
            } else if showSuccessAlert {
                Text(successAlertMessage)
            } else {
                Text("")
            }
        }
        .alert("Find My is enabled", isPresented: $showFindMyRetryAlert) {
            Button("I turned off Find My, Retry") {
                let pages = findMyRetryResetPages
                let kind = lastRunKind
                showFindMyRetryAlert = false
                if kind == .reset {
                    performReset(pages: pages)
                } else {
                    runApply()
                }
            }
            Button("Cancel", role: .cancel) {
                showFindMyRetryAlert = false
            }
        } message: {
            Text(findMyRetryMessage)
        }
        .sheet(isPresented: Binding(get: { runCrashReport != nil }, set: { if !$0 { runCrashReport = nil } })) {
            if let report = runCrashReport {
                RunCrashReportSheet(report: report,
                                    onDismiss: { runCrashReport = nil })
            }
        }
        .sheet(isPresented: $showResetSheet) {
            ResetPagesSheet(deviceVersion: identity.version,
                            isRunning: resetting,
                            onReset: performReset(pages:))
        }
        // The pre-apply summary the reference shows before touching the device.
        // Applying from here is the only path to `runApply()`.
        .sheet(isPresented: $showApplyConfirm) {
            if let applyPreview {
                ApplyConfirmSheet(preview: applyPreview,
                                  onApply: {
                                      showApplyConfirm = false
                                      runApply()
                                  },
                                  onCancel: { showApplyConfirm = false })
            }
        }
    }

    // MARK: - Sections

    /// `.hidden` in a regular width, where the sidebar is already on screen;
    /// `.automatic` in a compact one, where the bar carries the control that
    /// reveals it.
    private var navBarVisibility: Visibility {
        horizontalSizeClass == .compact ? .automatic : .hidden
    }


    /// `home.py`'s header row: logo, title, and the device line under it.
    ///
    /// The reference puts a device picker next to the title and a refresh button
    /// after it.  There is no picker to put here — this app drives exactly one
    /// device — so the refresh button is the whole control, and it is worth
    /// having: the device line is read from lockdown, and a page that was opened
    /// before the tunnel was up kept saying "unknown device" until it was left
    /// and re-entered.
    private var header: some View {
        Section {
            HStack(spacing: 16) {
                NativeLogo(size: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text("GoldenNugget")
                        .font(.title2.bold())
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(identity.describe)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                Button {
                    Task {
                        await readDevice()
                        await refreshTunnelStatus()
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 18, weight: .medium))
                }
                .buttonStyle(.borderless)
                .disabled(!(paired && !readingDevice))
            }
            .padding(.vertical, 4)
        }
    }

    /// `home.py: update_status` — the same three states in the same colours:
    /// green "Supported!", amber "Partially Supported" when a pairing file is
    /// loaded but lockdown has not said what the device is, plain
    /// "Not connected" otherwise.
    private var connectionLine: some View {
        Section {
            Text(connectionState.text)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(connectionState.tone.nativeColor)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private var connectionState: (text: String, tone: GoldenTone) {
        guard paired else { return ("Not connected", .secondary) }
        guard !identity.version.isEmpty else { return ("Partially Supported", .warning) }
        return ("Supported!", .success)
    }

    /// A one-shot card shown at launch when a newer mobile release exists.
    private func updateCard(_ release: AppRelease) -> some View {
        Section("Update") {
            Label("GoldenNugget Mobile \(release.tag_name) is available", systemImage: "arrow.down.circle")
            if let notes = release.body, !notes.isEmpty {
                Text(notes).font(.footnote).textSelection(.enabled)
            }
            if let download = release.downloadURL {
                Link("Download IPA", destination: download)
                NativeNote("Install the downloaded IPA with your sideloading tool.")
            }
            Link("View release", destination: release.pageURL ?? AppRelease.latestURL)
            Button("Dismiss") { showUpdateCard = false }
        }
    }

    /// The reference's apply card (`IOSApplyPage`: a description, the button, and
    /// a progress line) in the place its home page puts the button — directly
    /// under the status line, which is where the cards used to sit.
    private var applyCard: some View {
        Section {
            NativeNote(applyNote)
            NativePrimaryButton(title: running ? String(localized: "Applying…") : applyTitle,
                                running: running,
                                disabled: !canApply) {
                applyTweaks()
            }
            if running {
                runProgress
            }
        }
    }

    /// The in-flight block shared by Apply and Reset: elapsed time, the
    /// percentage with its ETA, and the stop button.
    ///
    /// Elapsed time, not just a spinner: this run has stages that legitimately
    /// take minutes, and a spinner alone cannot tell "working" from "hung".
    /// The engine has reported whole-percent progress all along, so leaving it
    /// unseen left a multi-minute injection looking exactly like a hung one.
    @ViewBuilder
    private var runProgress: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let secs = Int(ctx.date.timeIntervalSince(runStarted ?? ctx.date))
            Text(elapsedText(secs))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        progressView
        // A stall guard that waits minutes for a device that may be wedged is
        // only safe if it can be stopped by hand. A blocked Rust read cannot be
        // interrupted, so this abandons the call and unwinds: the guard notices
        // the flag at its next poll.
        NativeDangerButton(title: "Stop run") {
            GoldenNuggetEngine.shared.requestCancel()
        }
    }

    /// The run's percentage, as a bar and a number.
    ///
    /// `progress` is nil until the engine reports one, which is not the same as
    /// zero — an unknown start is shown as an indeterminate bar rather than an
    /// empty one claiming no work has been done.
    private var progressView: some View {
        VStack(alignment: .leading, spacing: 6) {
            ProgressView(value: progress ?? 0, total: 100)
                .progressViewStyle(.linear)
                .opacity(progress == nil ? 0.35 : 1)
            HStack {
                if let progress {
                    Text(verbatim: String(format: "%.0f%%", progress))
                } else {
                    Text("working…")
                }
                if !eta.isEmpty {
                    Spacer()
                    // `eta.py`'s "m:ss" remaining — empty until a stable rate is
                    // known, so this line simply does not appear early on.
                    Text("≈ \(eta) remaining")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    /// The reference's home-page `reset_btn` (`home.py:178`): the same
    /// "Reset Tweaks" label, opening the same page picker
    /// (`home.reset_tweaks` → `ResetDialog`).
    ///
    /// It used to be a *local* clear — `tweakSelection.removeAll()` — and that
    /// was the wrong half of the pair. The reference splits the two: this button
    /// resets the **device**, and the Tweaks page's "Clear all tweaks" is the one
    /// that discards the app's own selection. Keeping a local clear under a
    /// device-reset name meant the one destructive button on the page did
    /// nothing to the device while reading as though it had.
    private var clearCard: some View {
        Section {
            NativeDangerButton(title: "Reset Tweaks",
                               running: resetting,
                               disabled: running || resetting || !connectionReady) {
                // The same preflight the Apply button runs before its
                // confirmation: the reset claims the same keepalive, so a run
                // that could not be kept alive is refused while the button is
                // still in view, not after the picker.
                Task { @MainActor in
                    if await FindMyStatus.isEnabled() {
                        errorText = "Find My is enabled on this device. Disable Find My in Settings, then try again."
                        return
                    }
                    do {
                        try ApplyKeepAlive.shared.requireAlwaysLocationForApply()
                        showResetSheet = true
                    } catch {
                        errorText = error.localizedDescription
                    }
                }
            }
            NativeNote("Puts whole pages back to stock on the device. The next screen picks which ones and names the files it writes.")
            if resetting {
                runProgress
            }
        }
    }

    /// The container's media totals. A struct rather than a tuple so SwiftUI can
    /// tell one reading from the next without comparing a stored tuple.
    private struct MediaTotals: Equatable {
        var files: Int
        var bytes: Int64
    }

    /// The photos and videos kept in the container, and the one button that puts
    /// them back.
    ///
    /// The **copy** is automatic — finishing the setup guide starts it and each
    /// launch afterwards tops it up — so this card's own action is the restore.
    /// It sits on the home page because that page is where a user lands after the
    /// reset that makes a restore necessary; the Media page keeps the manual
    /// survey / pull / empty tools for the same store.
    ///
    /// "Restore media" is deliberately a button of its own rather than a renamed
    /// "push back" on the Media page: the two read the same store, but this one
    /// is the follow-up to a device reset and has to be reachable without knowing
    /// that a Media page exists.
    private var mediaCard: some View {
        Section("Media") {
            if let totals = mediaTotals, totals.files > 0 {
                Text("\(totals.files) photo(s) and video(s) — \(ByteCountFormatter.string(fromByteCount: totals.bytes, countStyle: .file)) kept in the app")
                    .font(.subheadline)
            } else {
                Text("No photos or videos copied yet")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            NativePrimaryButton(title: restoringMedia ? "Restoring…" : "Restore media",
                                systemImage: "arrow.uturn.backward.circle",
                                running: restoringMedia,
                                disabled: !canRestoreMedia) {
                restoreMedia()
            }
            NativeNote("Every apply backs up new and changed media with your photo-library permission; this writes the kept copies back into the photo library.")
            Button {
                // Asks the shell: a tab on a phone, a push on a tablet.
                openDestination(.media)
            } label: {
                Label("Media page", systemImage: "photo.on.rectangle")
            }
        }
    }

    /// A restore needs a device to write to, a store with something in it, and no
    /// other run writing to the same device.
    private var canRestoreMedia: Bool {
        paired && !running && !resetting && !restoringMedia && (mediaTotals?.files ?? 0) > 0
    }

    /// Re-read both stores' totals off the main actor.
    private func refreshMediaTotals() {
        Task {
            // `storeTotals()` stats each manifest and decodes it only when its
            // store changed, but a first read of a large library is still a
            // decode — never on the page's thread.
            let totals = await Task.detached { () -> (files: Int, bytes: Int64)? in
                let afc = AfcMediaBackup.storeTotals()
                let photos = PhotoMediaBackup.storeTotals()
                let files = (afc?.files ?? 0) + (photos?.files ?? 0)
                guard files > 0 else { return nil }
                return (files, (afc?.bytes ?? 0) + (photos?.bytes ?? 0))
            }.value
            await MainActor.run {
                mediaTotals = totals.map { MediaTotals(files: $0.files, bytes: $0.bytes) }
            }
        }
    }

    /// The card's action: put the container's copy back on the device.
    ///
    /// Runs through the engine as a run, so it cannot overlap an apply or a
    /// reset, and its status line follows the same six-second pattern the other
    /// two use.
    private func restoreMedia() {
        restoringMedia = true
        RunLog.shared.clear()
        showStatus("Restoring media…", .accent, autoHide: false)
        Task {
            var text = ""
            var tone: GoldenTone = .primary
            do {
                try await GoldenNuggetEngine.shared.restoreMedia()
                text = "Media restored to the photo library."
                tone = .success
            } catch let failure as TransportFailure where failure.isCancellation {
                text = "⏹ stopped by the user (\(failure.label))"
                tone = .warning
            } catch {
                text = "❌ \(error.localizedDescription)"
                tone = .error
            }
            await MainActor.run {
                restoringMedia = false
                showStatus(text, tone)
                refreshMediaTotals()
            }
        }
    }

    /// The sheet's confirm. `pages` is empty when nothing was ticked, which the
    /// sheet's own disabled button makes unreachable — the guard is here so a
    /// future caller cannot start a run that writes nothing.
    ///
    /// The apply's twin (`runApply`) and this used to part ways after the
    /// engine call returned: this one showed only a status line, never the
    /// progress, never a stop button, and reported a failure as one line with
    /// no crash report. Both now go through the same run UI and the same
    /// completion handling; only the engine call and the history mode differ.
    private func performReset(pages: Set<ResetPage>) {
        guard !pages.isEmpty else { return }
        resetting = true
        runStarted = Date()
        RunLog.shared.clear()
        showStatus("Resetting \(pages.count) page(s)…", .accent, autoHide: false)
        // The reset's own island face; the apply's begin/finish pair is the
        // same shape, with the engine call and history mode being the only
        // differences.
        RunLiveActivity.begin(kind: .reset, title: String(localized: "Resetting…"))
        let device = identity
        Task {
            var text = ""
            var tone: GoldenTone = .primary
            var succeeded = false
            var recordedError = ""
            var crashReport: String?
            var activityPhase: RunActivityAttributes.ContentState.Phase = .failed
            do {
                try await GoldenNuggetEngine.shared.resetPages(pages: pages)
                let hotd0g = ApplyMethodSettings.current == .hotd0g
                text = hotd0g ? "Reset done. Respringing…" : "Reset done. Reboot the device."
                tone = .success
                succeeded = true
                activityPhase = .succeeded
                if hotd0g {
                    // The same dance the apply does: give the success alert
                    // time to appear before the black respring screen covers
                    // the app. The engine only logs the outcome now, so this
                    // is the one place the respring is triggered.
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(2))
                        _ = NeoSpring.trigger()
                    }
                }
            } catch let failure as TransportFailure where failure.isCancellation {
                text = "⏹ stopped by the user (\(failure.label))"
                tone = .warning
                recordedError = "stopped by the user (\(failure.label))"
                activityPhase = .stopped
            } catch {
                let msg = (error as? GoldenNuggetError)?.message ?? error.localizedDescription
                text = "❌ \(msg)"
                tone = .error
                recordedError = msg
                if !isDeviceRefusal(msg) {
                    crashReport = makeRunCrashReport(error: msg, device: device, operation: "Reset")
                }
            }
            let findMyBlocked = !succeeded && isFindMyRefusal(recordedError)
            // The reset half of the operation history (`apply_history.py`).
            ApplyHistory.record(mode: "reset",
                                success: succeeded,
                                error: recordedError,
                                device: device.describe,
                                model: device.productType,
                                ios: device.version)
            RunLiveActivity.finish(phase: activityPhase, message: text)
            await MainActor.run {
                resetting = false
                runStarted = nil
                lastRunKind = .reset
                showStatus(text, tone)
                showSuccessAlert = succeeded
                runCrashReport = crashReport
                if findMyBlocked {
                    findMyRetryMessage = "Find My is enabled on the device. Turn off Find My in Settings, then confirm to retry the restore."
                    findMyRetryResetPages = pages
                    showFindMyRetryAlert = true
                    sendFindMyNotification()
                }
            }
        }
    }

    /// `home.py: process_status_lbl` — centred, coloured by outcome.
    @ViewBuilder
    private var processStatus: some View {
        Section {
            Text(status)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(statusTone.nativeColor)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    /// Pairing and the tunnel, folded into one row.
    ///
    /// The connection's *state* is already on the page twice — the header's
    /// device line and `connectionLine`.  What is left here is the other half:
    /// the things that fix a connection that is not there.  A session that works
    /// never opens this, and as a section it was seven rows and two paragraphs
    /// on the page whose job is one button.
    private var connectionSection: some View {
        Section {
            DisclosureGroup(isExpanded: $connectionExpanded) {
                VStack(alignment: .leading, spacing: 14) {
                    // `borderless` is what keeps the two acquire buttons apart:
                    // the disclosure's content is a *single* `List` row, and the
                    // default button style gives that row one tap target, so a tap
                    // on "Select Pairing File" also ran `Pair Wirelessly` (and the
                    // other way round) — the picker opened while the pairing
                    // service started behind it. Borderless gives every button its
                    // own bounds, the same way a row of buttons in a toolbar
                    // behaves.
                    pairingRows
                        .buttonStyle(.borderless)
                    Divider()
                    tunnelEditor
                }
                .padding(.vertical, 6)
            } label: {
                // The row says what it can do, not what it is called: on a
                // device with no record the action *is* the row, and a user
                // reading "Connection" has no reason to guess that.
                Label(paired ? "Pairing & tunnel" : "Pair the device",
                      systemImage: paired ? "checkmark.seal" : "doc.badge.plus")
            }
        }
        .fileImporter(isPresented: $showPairingImporter,
                      allowedContentTypes: PairingRecord.types) { result in
            switch result {
            case .success(let url):
                importPairingFile(from: url)
            case .failure(let error):
                errorText = error.localizedDescription
            }
        }
    }

    /// The pairing rows, in the order the states occur.
    @ViewBuilder
    private var pairingRows: some View {
        if paired {
            Button {
                resetPairing()
            } label: {
                Label("Reset pairing file", systemImage: "arrow.counterclockwise")
            }
        } else if wirelessPair.isRunning {
            wirelessPairProgress
        } else {
            if let pairingRepairReason {
                NativeNote(pairingRepairReason)
            }
            Button {
                showPairingImporter.toggle()
            } label: {
                Label("Select Pairing File", systemImage: "doc.badge.plus")
            }
            // iOS 27 lets the device pair with itself: the service below is
            // discovered by this same phone's RemotePairing daemon, so no
            // computer is needed to produce a record.
            Button {
                wirelessPair.start()
            } label: {
                Label("Pair Wirelessly", systemImage: "wifi")
            }
            if case .failed(let message) = wirelessPair.phase {
                NativeSafetyNote(message)
            }
        }
    }

    /// The in-flight wireless pairing, drawn in place of the two acquire buttons.
    ///
    /// The advertisement blocks on the library side until the device connects, so
    /// this row's only jobs are to say the host is up, show the PIN if the device
    /// asks for one, and offer a way out — a pairing that never connects would
    /// otherwise leave the Connection section looking frozen.
    @ViewBuilder
    private var wirelessPairProgress: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ProgressView()
                if let serviceName = wirelessPair.serviceName {
                    Text("Advertising “\(serviceName)” — waiting for this iPhone to connect…")
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Starting the pairing service…")
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let pin = wirelessPair.pin {
                Text("PIN: \(pin)")
                    .font(.title3.monospaced().weight(.semibold))
                    .textSelection(.enabled)
                NativeNote(String(localized: "Confirm this PIN in Settings → Privacy & Security → Developer Mode → “Pair with \(WirelessPairing.displayName)” to finish pairing."))
            } else {
                NativeNote(String(localized: "Leave this screen open, then open Settings → Privacy & Security → Developer Mode on this iPhone and tap “Pair with \(WirelessPairing.displayName)”. iOS 27 connects the phone to the advertised service itself — no computer is involved."))
            }
            Button(role: .destructive) {
                wirelessPair.cancel()
            } label: {
                Label("Cancel pairing", systemImage: "xmark.circle")
            }
        }
    }

    /// The tunnel addressing, inside the connection row rather than in a
    /// disclosure of its own.
    ///
    /// Four fields and two paragraphs of explanation, and the reference's home
    /// page carries nothing of the kind — this app's stand-in for the device
    /// picker is the pairing record above it.  A disclosure inside a disclosure
    /// is two taps to reach the second field, so it is a heading and a divider
    /// here; the outer row already folded it away.
    private var tunnelEditor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Tunnel addresses")
                .font(.headline)
            NativeNote(String(localized: "How this app finds the LocalDevVPN tunnel: it waits for the tunnel IP on an interface, then probes the peer's lockdown port. \(Tunnel.isCustomised ? String(localized: "Custom values in use.") : String(localized: "Defaults in use.")) These steer this app only — the vendored library finds the peer from the route table and always dials 62078."))
            VStack(alignment: .leading, spacing: 6) {
                Text("Tunnel IP (this device)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Tunnel IP (this device)", text: $tunnelIfaceIP)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .keyboardType(.numbersAndPunctuation)
                if !tunnelIfaceIPOK {
                    NativeSafetyNote(String(localized: "Not an IPv4 address — \(Tunnel.defaultIfaceIP) is being probed instead."))
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Peer IP (the VPN server)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Peer IP (the VPN server)", text: $tunnelPeerIP)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .keyboardType(.numbersAndPunctuation)
                if !tunnelPeerIPOK {
                    NativeSafetyNote(String(localized: "Not an IPv4 address — \(Tunnel.defaultPeerIP) is being probed instead."))
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Lockdown port")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField(String(Tunnel.defaultServicePort), text: $tunnelPort)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    // `.numberPad` has no Return key, so on a phone this
                    // keyboard could not be dismissed at all.
                    .keyboardType(.numberPad)
                    .nativeKeyboardDone()
                if !tunnelPortOK {
                    NativeSafetyNote(String(localized: "Not a port in 1…65535 — \(Tunnel.defaultServicePort) is being probed instead."))
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Tunnel IP prefix length")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField(String(Tunnel.defaultPrefixLength), text: $tunnelPrefixLength)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    // `.numberPad` has no Return key, so on a phone this
                    // keyboard could not be dismissed at all.
                    .keyboardType(.numberPad)
                    .nativeKeyboardDone()
                if !tunnelPrefixOK {
                    NativeSafetyNote(String(localized: "Not 0…32 — LocalDevVPN's tunnel-IP field takes a CIDR, and this is the part after the slash."))
                }
            }
            NativeNote(String(localized: "Copy into LocalDevVPN: tunnel IP \(Tunnel.ifaceIP)/\(Tunnel.ifacePrefixLength), peer \(Tunnel.peerIP), port \(Tunnel.servicePort)."))
            // Both values come from state — see `tunnelSummary`.  The probe
            // is a 2 s `poll()` and must never run in a body.
            Text("tunnel: \(tunnelSummary) · peer \(Tunnel.peerIP):\(Tunnel.servicePort) reachable: \(peerReachable.map(String.init) ?? "…")")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                Tunnel.resetToDefaults()
                tunnelIfaceIP = Tunnel.defaultIfaceIP
                tunnelPeerIP = Tunnel.defaultPeerIP
                tunnelPort = String(Tunnel.defaultServicePort)
                tunnelPrefixLength = String(Tunnel.defaultPrefixLength)
                GoldenNuggetEngine.shared.log("tunnel addresses reset to defaults: \(Tunnel.requirements)")
                Task { await refreshTunnelStatus() }
            } label: {
                Label("Reset tunnel addresses", systemImage: "arrow.counterclockwise")
            }
        }
    }

    // A value is only "in use" when it survives the same validator `Tunnel`
    // applies before probing, so the field cannot claim to be set to something
    // the app is silently ignoring.
    private var tunnelIfaceIPOK: Bool { Tunnel.isValidIPv4(tunnelIfaceIP) != nil }
    private var tunnelPeerIPOK: Bool { Tunnel.isValidIPv4(tunnelPeerIP) != nil }
    private var tunnelPortOK: Bool { Tunnel.validPort(tunnelPort) != nil }
    private var tunnelPrefixOK: Bool { Tunnel.validPrefixLength(tunnelPrefixLength) != nil }

    private var paired: Bool { pairingFileURL != nil }

    /// Whether a run can reach the device at all: the minimuxer core says it
    /// is ready.  Apply and Reset are both gated on this, so neither can start
    /// against a connection that is not there.
    private var connectionReady: Bool { minimuxerReady }

    /// Either source of work is enough: a run is worth starting when there are tweaks,
    /// when there are wallpapers, when there are templates, or any combination.
    private var canApply: Bool {
        connectionReady && !running && !resetting && (!hotload.currentPolicy.forcedDaemonKeys.isEmpty || tweakSelection.hasPendingWrites || tweakSelection.daemonModificationsEnabled || posterBoardSelection.isActive
                               || statusBarSelection.isActive || templateSelection.usesDomains || iconThemes.isActive || !community.templates.isEmpty)
    }

    /// The button is named for what it will actually carry.  "Apply Tweaks" was the
    /// whole truth while the tweaks were the only thing an apply had; the PosterBoard
    /// selection now rides the same pass, and a button that under-reports its own
    /// payload is how a user ends up surprised by a wallpaper they forgot they picked.
    ///
    /// Templates are counted the same way, and with the same caveat made explicit:
    /// `usesDomains`, not `isActive`, because a template that asks for sparserestore
    /// has nothing this app can deliver — a run started for it alone would take a
    /// full backup and change nothing.
    private var applyTitle: String {
        let names = [
            tweakSelection.hasPendingWrites || tweakSelection.daemonModificationsEnabled || !hotload.currentPolicy.forcedDaemonKeys.isEmpty ? String(localized: "Tweaks") : nil,
            posterBoardSelection.isActive ? String(localized: "Wallpapers") : nil,
            statusBarSelection.isActive ? String(localized: "Status Bar") : nil,
            templateSelection.usesDomains ? String(localized: "Templates") : nil,
            iconThemes.isActive ? String(localized: "Icon Themes") : nil,
        ].compactMap { $0 }
        if names.isEmpty { return String(localized: "Apply") }
        return String(localized: "Apply \(names.joined(separator: " & "))")
    }

    /// What the button will carry, in one line — and then only the branches that
    /// change the decision.
    ///
    /// The paragraph-per-feature that used to live here described every selection
    /// state whether or not it was selected ("nothing is on the PosterBoard
    /// page, so no wallpapers ride along"), which is three lines of a page whose
    /// content is one button.  The warnings stayed: a run that will refuse, or
    /// that will drop part of the selection, is something to read *before* the
    /// tap, not in the failure afterwards.
    private var applyNote: String {
        var lines = [String(localized: "One pass: every enabled tweak, plus the wallpapers, templates and icon themes picked on their own pages. Reboot the device afterwards — the injected preferences are read at boot.")]
        if posterBoardSelection.fullReset || !posterBoardSelection.resetModes.isEmpty {
            lines.append(String(localized: "⚠️ A PosterBoard reset is armed (\(posterBoardSelection.describe)). A reset run clears the store and installs no wallpapers, so with wallpapers selected as well Apply refuses until one of the two is turned off."))
        }
        if templateSelection.isActive {
            if !templateSelection.usesDomains {
                lines.append(String(localized: "The only template selected asks for sparserestore, which this app does not implement, so nothing is delivered from the Templates page and this run is not started for it."))
            }
            let blocked = templateSelection.undeliverable
            if !blocked.isEmpty {
                let list = blocked.map { "\($0.template.title) — \($0.reason)" }.joined(separator: "; ")
                lines.append(String(localized: "Left out of this run: \(list)."))
            }
        }
        return lines.joined(separator: "\n\n")
    }

    // MARK: - Behaviour

    /// Forget the pairing record — in memory, and from `UserDefaults`.
    ///
    /// **The file in Documents is deliberately left alone.**  The restore path
    /// reads it first, so a reset that only cleared the two in-memory values was
    /// undone by the next launch; the persisted `autoImportDisabled` flag is
    /// what makes it stick instead of deleting the file.  That is the right
    /// trade for a button that just says "reset": the pairing file may be the
    /// user's only copy, and re-obtaining one costs a re-pair.
    ///
    /// A later import clears the flag again, so this is "stop using it", not
    /// "never use it".
    func resetPairing() {
        pairingFileRaw = nil
        pairingFileURL = nil
        pairingRepairReason = nil
        autoImportDisabled = true
        didAutoStart = false
        RunLog.shared.clear()
        // Logged *after* the clear, or this would be the line the clear removes.
        // The reset used to leave no trace anywhere, which is why "the record
        // came back after a restart" was invisible in the one place it could
        // have been seen.
        GoldenNuggetEngine.shared.log("pairing reset: record cleared from memory and UserDefaults; "
            + "\(AppPaths.pairingFile.lastPathComponent) kept on disk, automatic import "
            + "disabled until the next import")
    }

    /// The pairing record's format facts — the accepted extensions, the shape
    /// rules, and the import contract — live in `PairingRecord`.
    ///
    /// They were this page's statics, which meant the setup guide had to either
    /// reach into `GoldenNuggetView` for them or copy them. Both are worse than
    /// one home for the format: a copy is a second rule set that can disagree with
    /// the restore path, and reaching into a page's statics is a dependency from
    /// a view to another view that has nothing to do with it.

    /// Make sure a usable pairing record exists on disk, and report whether one
    /// does.  Run on every launch, before `startMinimuxer()`.
    ///
    /// This used to be an `ALTPairingFile` lookup that only fired on a *first*
    /// launch, which broke the app in three ways at once:
    ///
    ///   * `@AppStorage("PairingFile")` is set by that first launch, so on the
    ///     second and every later launch the `pairingFileRaw == nil` guard
    ///     skipped the whole branch — `pairingFileURL` was set, so the UI said
    ///     "connected" while nothing had started the core.  The app looked fine
    ///     and did nothing until the user re-imported by hand.
    ///   * The embedded record was only assigned to a variable, never written to
    ///     `Documents/pairingfile.mobiledevicepairing`, so the file the rest of
    ///     the app (and `AppPaths`) treats as canonical did not exist.
    ///   * `alt.count > 5000` was the only test applied to it.  A real pairing
    ///     record is a few KB, so the threshold silently rejected a perfectly
    ///     good one and accepted a truncated multi-KB blob.  It is replaced by
    ///     `usablePairingRecord`, which checks the shape instead of the size.
    ///
    /// And the validator it uses is **not** a format rule: see
    /// `usablePairingRecord`.  A `UDID`-must-be-present test lived here and
    /// rejected every `.rppairing` record, i.e. every pairing file an iOS 17+
    /// device can use — which is the whole of "the pairing file disappears
    /// after a restart", because the import had accepted it minutes earlier.
    ///
    /// Precedence is deliberate: a pairing file the user imported wins over the
    /// one the installer embedded, because re-pairs are per-device and an
    /// embedded record is a build-time artefact.  Each candidate is validated
    /// before use, so a corrupt file on disk falls through to the next one
    /// instead of blocking the launch.
    @discardableResult
    func reimportPairingFile() -> Bool {
        let dest = AppPaths.pairingFile
        let embedded = Bundle.main.object(forInfoDictionaryKey: "ALTPairingFile") as? String
        // On disk first, then the persisted copy, then the installer's record.
        let candidates: [(source: String, raw: String?)] = [
            ("Documents/pairingfile.mobiledevicepairing", try? String(contentsOf: dest, encoding: .utf8)),
            ("stored PairingFile", pairingFileRaw),
            ("Info.plist ALTPairingFile", embedded),
        ]

        pairingRepairReason = nil
        for (source, rawOpt) in candidates {
            guard let raw = rawOpt?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { continue }
            // A lockdown record is a valid plist, so `usable` would accept it.
            // It is refused by mode instead: on iOS 17+ the connection has to be
            // Remote Pairing, and using a lockdown record only moves the failure
            // into the backup engine's notification_proxy start.
            if let repair = PairingRecord.repairReason(raw) {
                pairingRepairReason = repair
                GoldenNuggetEngine.shared.log("pairing record rejected (\(source)): re-pair required "
                    + "— lockdown record (\(PairingRecord.sourceLabel(raw)))")
                continue
            }
            guard PairingRecord.usable(raw) else {
                GoldenNuggetEngine.shared.log("pairing record rejected (\(source)): \(PairingRecord.sourceLabel(raw))")
                continue
            }
            let onDisk = (try? String(contentsOf: dest, encoding: .utf8))?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if onDisk == raw {
                GoldenNuggetEngine.shared.log("pairing record: \(source) (\(PairingRecord.sourceLabel(raw)))")
            } else {
                do {
                    try raw.write(to: dest, atomically: true, encoding: .utf8)
                    GoldenNuggetEngine.shared.log("pairing record re-imported from \(source) into \(dest.lastPathComponent) (\(PairingRecord.sourceLabel(raw)))")
                } catch {
                    GoldenNuggetEngine.shared.log("pairing record found (\(source)) but could not be written to Documents: \(error.localizedDescription)")
                }
            }
            pairingRepairReason = nil
            pairingFileRaw = raw
            pairingFileURL = dest.path
            return true
        }

        // Nothing usable anywhere.  Do not leave a stale path behind: it would
        // make `paired` true and the UI promise a connection that cannot exist.
        pairingFileURL = nil
        if pairingFileRaw != nil {
            pairingFileRaw = nil
            GoldenNuggetEngine.shared.log(pairingRepairReason == nil
                ? "stored pairing record was unusable — cleared, import a pairing file to connect"
                : "stored pairing record was a lockdown record — cleared, re-pair the device to connect")
        } else if embedded == nil {
            GoldenNuggetEngine.shared.log("no pairing record: none on disk, none stored, and the installer embedded no ALTPairingFile")
        }
        return false
    }

    /// Import a pairing record the user picked, and claim it for this page.
    ///
    /// The contract — validate → write → read back — is `PairingRecord`'s, not
    /// this page's, and it moved out for a reason beyond tidiness: the setup guide
    /// is a second way in, and a second copy of the acceptance rules is a second
    /// chance to accept a file the restore path will later refuse. See
    /// `PairingRecord.accept(contentsOf:)` for what each step defends against.
    ///
    /// What stays here is the half that is genuinely the page's: its own state,
    /// the log line, and starting the core.
    func loadPairingFile(from url: URL) throws {
        let record = try PairingRecord.accept(contentsOf: url)

        // A successful import is the user's answer to an earlier reset, so the
        // persisted flag goes back down.  Leaving it up would import the record
        // and work *now*, then have every later launch skip the automatic load
        // and come up "unpaired" — the failure the reset fix was about, pointing
        // the other way.
        autoImportDisabled = false
        pairingRepairReason = nil
        pairingFileRaw = record
        pairingFileURL = AppPaths.pairingFile.path
        GoldenNuggetEngine.shared.log("pairing file imported: \(PairingRecord.sourceLabel(record)) "
            + "→ \(AppPaths.pairingFile.lastPathComponent), \(record.count) bytes, read back OK")
        startMinimuxer()
    }

    /// Run an import from one of the two entry points, reporting a failure the
    /// same way from both.
    ///
    /// The two call sites had their own `do`/`catch` and differed in nothing but
    /// the file name in the alert.  The reason is **also** logged: on a phone
    /// the alert is the only surface a rejected record ever reaches, and it is
    /// gone as soon as it is dismissed.
    func importPairingFile(from url: URL) {
        do {
            try loadPairingFile(from: url)
        } catch {
            errorText = error.localizedDescription
            GoldenNuggetEngine.shared.log("pairing file import failed (\(url.lastPathComponent)): "
                + "\(error.localizedDescription)")
        }
    }

    /// Adopt the record a completed wireless pairing wrote.
    ///
    /// The library writes the paired `.mobiledevicepairing` straight to
    /// `AppPaths.pairingFile`, which is the canonical location the rest of the
    /// app already reads — so this is a hand-off, not a second import path.
    /// Routing it through `loadPairingFile` keeps the validate → write →
    /// read-back → claim contract in one place: a record the library produced but
    /// this app cannot parse is rejected with the same wording a picked file
    /// would get, instead of being trusted because it came from inside the app.
    ///
    /// The pair state is reset afterwards either way, so a failed adoption does
    /// not leave the Connection section stuck on "paired".
    private func adoptGeneratedPairingFile(at path: String?) {
        guard let path else { return }
        defer { wirelessPair.reset() }
        do {
            try loadPairingFile(from: URL(fileURLWithPath: path))
            GoldenNuggetEngine.shared.log("wireless pair: generated record adopted")
        } catch {
            errorText = error.localizedDescription
            GoldenNuggetEngine.shared.log("wireless pair: generated record rejected — "
                + "\(error.localizedDescription)")
        }
    }

    /// Re-read the device line.  Called on entry and by the header's refresh
    /// button, so a page that was opened before the tunnel came up does not sit
    /// on "unknown device" until it is navigated away from.
    /// Write the selection 500 ms after the last change -- the reference's
    /// `_on_tweak_changed` debounce (`QTimer.singleShot(500, ...)`).
    ///
    /// A pending save is replaced, not queued, so dragging a number field writes
    /// once at the end rather than once per keystroke. The document is 130+ specs
    /// of JSON written into Documents, so it goes off the main actor; the snapshot
    /// and the identity are value types, and only the resulting flag comes back.
    private func scheduleAutosave() {
        autosaveTask?.cancel()
        let snapshot = tweakSelection
        let device = identity
        autosaveTask = Task {
            try? await Task.sleep(for: GoldenNuggetAutosave.debounce)
            guard !Task.isCancelled else { return }
            _ = await Task.detached(priority: .utility) {
                GoldenNuggetAutosave.save(snapshot, identity: device)
            }.value
        }
    }

    /// Fill the tunnel status line, off the main actor.
    ///
    /// `Task.detached` on purpose: `probePeer` waits up to two seconds for the
    /// peer's lockdown port, and both halves read process-wide state (`Tunnel`'s
    /// addresses come from `@AppStorage`), so nothing here needs the main actor
    /// until the two assignments.
    private func refreshTunnelStatus() async {
        let (summary, reachable) = await Task.detached(priority: .utility) {
            (Tunnel.describe(), Tunnel.probePeer())
        }.value
        tunnelSummary = summary
        peerReachable = reachable
    }

    /// Refresh the Apply/Reset gate from the minimuxer core itself.
    ///
    /// The same call the engine's pre-run readiness check makes, so the button
    /// and the run agree about whether the device can be reached.  A failure
    /// (or a false) closes the gate: running without a live core only ends in
    /// the engine's own "minimuxer is not ready" error.
    private func refreshMinimuxerReady() async {
        let ready: Bool
        if case .success(true) = await Minimuxer.shared().core.isReady() {
            ready = true
        } else {
            ready = false
        }
        if ready != minimuxerReady {
            GoldenNuggetEngine.shared.log("apply gate: minimuxer \(ready ? "ready" : "not ready")")
        }
        minimuxerReady = ready
    }

    private func readDevice() async {
        guard paired else { return }
        readingDevice = true
        // Wait for the device before reading it.  `.task` starts minimuxer and
        // calls this immediately after, so the first read races the gateway
        // coming up and comes back `.unknown` — which used to be logged as "the
        // device has not answered lockdown yet" and then kept for the rest of
        // the session.  An empty identity is not harmless here: it *disables*
        // the registry's version bounds (`TweakSpec.isCompatible` skips them on
        // an empty version, as the reference does) and it parses to major 0,
        // which is how a 27.0 device ended up on the engine's iOS 26 branch and
        // died with `205 — No keybag in manifest` (2026-09-26).  Same bounded
        // poll the rest of the app waits with: fast at first, then backing off.
        var read = await DeviceIdentity.read()
        if read == .unknown {
            let deadline = Date().addingTimeInterval(15)
            var attempt = 0
            var delay: UInt64 = 300_000_000              // 0.3 s -> doubles -> 2 s cap
            while read == .unknown, Date() < deadline {
                attempt += 1
                try? await Task.sleep(nanoseconds: delay)
                delay = min(delay * 2, 2_000_000_000)
                read = await DeviceIdentity.read()
            }
            if read != .unknown {
                GoldenNuggetEngine.shared.log("device identity: lockdownd answered on attempt "
                    + "\(attempt + 1), after the first read raced minimuxer's start")
            }
        }
        readingDevice = false
        // Published, not assigned: the monitor is what the other three pages read,
        // and it is also what logs the change.  Handing it a value we already have
        // avoids the second handshake a `refresh()` here would cost.
        await deviceMonitor.publish(read)
        // Load the selection here rather than when the Tweaks page is built, so
        // this page's own counts see the restored selection instead of zero.
        if let report = AutoSaveBootstrap.apply(into: &tweakSelection, identity: read) {
            for line in report.logLines { GoldenNuggetEngine.shared.log(line) }
        }
    }

    private func applyTweaks() {
        // The reference confirms before it restores: build the plan the engine
        // would run (the same compile, so it cannot drift), then show the
        // summary.  A status-bar payload that cannot be built fails here, before
        // a confirmation the apply would then refuse.
        Task { @MainActor in
            if await FindMyStatus.isEnabled() {
                errorText = "Find My is enabled on this device. Disable Find My in Settings, then try again."
                return
            }
            do {
                // The Always-location requirement is checked before the summary so
                // a refused apply never shows a confirmation the run cannot honour.
                // This is the same rule `start()` enforces; here it also asks for
                // the permission while the Apply button is still in view.
                try ApplyKeepAlive.shared.requireAlwaysLocationForApply()
                let safety = HotLoadService.shared.currentPolicy
                var features: Set<String> = []
                if posterBoardSelection.isActive { features.insert("PosterBoard") }
                if statusBarSelection.isActive { features.insert("Status Bar") }
                if templateSelection.isActive { features.insert("Templates") }
                if iconThemes.isActive { features.insert("Icon Themes") }
                try safety.requireAllowed(features: features)
                let community = try CommunityTemplateStore.shared.compile(version: identity.version)
                if !community.isEmpty { try safety.requireAllowed(features: ["Templates"]) }
                try safety.validateCommunity(community)
                applyPreview = try ApplyPreview.build(
                    selection: tweakSelection,
                    statusBar: statusBarSelection,
                    skipSetupEnabled: SkipSetupSettings.shared.skipSetupEnabled,
                    deviceVersion: identity.version,
                    isIPhone: identity.isIPhone, deviceModel: identity.productType,
                    communityPayloads: community,
                    iconThemes: iconThemes.selection,
                    hiddenTweakIDs: safety.hiddenTweakIDs,
                    forcedDaemonKeys: safety.forcedDaemonKeys,
                    safetyWarnings: safety.warnings(for: tweakSelection) + safety.warnings(forFeatures: features))
                showApplyConfirm = true
            } catch {
                errorText = error.localizedDescription
            }
        }
    }

    /// The confirmed half of `applyTweaks` — everything the button used to do
    /// directly, now behind the summary sheet.
    private func runApply() {
        running = true
        runStarted = Date()
        RunLog.shared.clear()
        showStatus("Applying…", .accent, autoHide: false)
        // The Dynamic Island face of this run; `finish` below ends it with the
        // same outcome the status line gets.
        RunLiveActivity.begin(kind: .apply, title: String(localized: "Applying…"))
        let snapshot = tweakSelection
        let wallpapers = posterBoardSelection
        let statusBar = statusBarSelection
        let templates = templateSelection
        let icons = iconThemes.selection
        let device = identity
        Task {
            var text = ""
            var tone: GoldenTone = .primary
            var succeeded = false
            var recordedError = ""
            var crashReport: String?
            // The island's outcome, tracked beside the status line's tone
            // rather than derived from it: a warning tone and a cancelled run
            // are the same thing today, and a stringly match would break the
            // day one of them changes.
            var activityPhase: RunActivityAttributes.ContentState.Phase = .failed
            do {
                try await GoldenNuggetEngine.shared.applyTweaks(selection: snapshot,
                                                                posterBoard: wallpapers,
                                                                statusBar: statusBar,
                                                                templates: templates,
                                                                iconThemes: icons,
                                                                deviceVersion: device.version,
                                                                isIPhone: device.isIPhone, deviceModel: device.productType,
                                                                communityPayloads: try CommunityTemplateStore.shared.compile(version: device.version),
                                                                communityPresetEntry: CommunityTemplateStore.shared.presetEntry)
                let hotd0g = ApplyMethodSettings.current == .hotd0g
                text = hotd0g ? "Applied. Respringing…" : "Applied. Reboot the device."
                tone = .success
                succeeded = true
                activityPhase = .succeeded
                if hotd0g {
                    // Give the completion alert time to appear before the black
                    // respring screen covers the app.
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(2))
                        _ = NeoSpring.trigger()
                    }
                }
            } catch let failure as TransportFailure where failure.isCancellation {
                // Stopping on purpose is not a failure — say so, and do not let it
                // read like the device did something wrong. The engine has already
                // written both of these into the log file.
                text = "⏹ stopped by the user (\(failure.label))"
                tone = .warning
                recordedError = "stopped by the user (\(failure.label))"
                activityPhase = .stopped
            } catch {
                let msg = (error as? GoldenNuggetError)?.message ?? error.localizedDescription
                text = "❌ \(msg)"
                tone = .error
                recordedError = msg
                if !isDeviceRefusal(msg) {
                    crashReport = makeRunCrashReport(error: msg, device: device, operation: "Apply")
                }
            }
            let findMyBlocked = !succeeded && isFindMyRefusal(recordedError)
            // The apply/reset history the reference keeps in
            // `AppDataLocation/GoldenNugget/History/operations.json`
            // (`apply_history.record_operation`).  Best-effort and off the main
            // actor: recording never changes the operation's own result.
            ApplyHistory.record(mode: "apply",
                                success: succeeded,
                                error: recordedError,
                                device: device.describe,
                                model: device.productType,
                                ios: device.version)
            RunLiveActivity.finish(phase: activityPhase, message: text)
            await MainActor.run {
                running = false
                runStarted = nil
                lastRunKind = .apply
                showStatus(text, tone)
                showSuccessAlert = succeeded
                runCrashReport = crashReport
                if findMyBlocked {
                    findMyRetryMessage = "Find My is enabled on the device. Turn off Find My in Settings, then confirm to retry the restore."
                    findMyRetryResetPages = []
                    showFindMyRetryAlert = true
                    // Local notification so the user sees it even if they switched away.
                    sendFindMyNotification()
                }
                // The reset is spent. It is deliberately not persisted, and it must not
                // survive its own delivery either — the next run would clear the store
                // again. (The page that used to apply it did this; the Apply lives here
                // now, so the clearing does too.)
                if succeeded {
                    posterBoardSelection.resetModes = []
                    posterBoardSelection.fullReset = false
                    // The Icon Themes reset is the other one-shot: it stays
                    // queued (and persisted) until a run succeeds, then the
                    // WebClips it named are gone and it must not run again.
                    iconThemes.clearPendingReset()
                }
            }
        }
    }

    /// Device-domain refusals are expected device responses, not app crashes:
    /// the message is shown and logged, but no crash-report sheet is opened.
    /// Codes 105, 205 and 211 surface as their actionable messages, so those
    /// are matched too. Shared by both runs so a reset failure is classified
    /// exactly like the apply failure it is.
    private func isDeviceRefusal(_ msg: String) -> Bool {
        msg.localizedCaseInsensitiveContains("MBErrorDomain")
            || msg.localizedCaseInsensitiveContains("Not enough space")
            || msg.localizedCaseInsensitiveContains("Not enough free disk space")
            || msg.localizedCaseInsensitiveContains("Disable Find My and try again")
            || msg.localizedCaseInsensitiveContains("This iOS build no longer lets Hotd0g")
    }

    /// Find My / FMIP refusal detected from the restore error.
    private func isFindMyRefusal(_ msg: String) -> Bool {
        let lower = msg.lowercased()
        return lower.contains("find my") || lower.contains("fmip")
    }

    /// Local notification so the user sees the Find My prompt even if they
    /// switched away while the restore was running.
    private func sendFindMyNotification() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "GoldenNugget"
            content.body = "Find My is enabled. Turn off Find My, then return to the app and confirm to retry."
            content.sound = .default
            let req = UNNotificationRequest(identifier: "findmy-blocked-\(UUID().uuidString)", content: content, trigger: nil)
            center.add(req)
        }
    }

    /// Build a plain-text crash report for a failed run, so the user can copy
    /// it or paste it into a Discord message or a GitHub issue.
    private func makeRunCrashReport(error: String, device: DeviceIdentity, operation: String) -> String {
        let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "10.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "15"
        let timestamp = ISO8601DateFormatter().string(from: Date())
        return """
        GoldenNugget Mobile Crash Report
        Time: \(timestamp)
        App: \(appVersion) (\(build))
        Operation: \(operation)
        Device: \(device.describe)
        Model: \(device.productType)
        iOS: \(device.version)

        Error:
        \(error)

        Please share this report on Discord or create a GitHub issue.
        """
    }

    /// `styles.py: process_status_*` fades the status line out again
    /// (`home.py`: a 6 s single-shot timer).  The token is what keeps an older
    /// message's timer from clearing a newer one.
    private func showStatus(_ text: String, _ tone: GoldenTone, autoHide: Bool = true) {
        status = text
        statusTone = tone
        statusToken &+= 1
        let token = statusToken
        guard autoHide else { return }
        Task {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            await MainActor.run { if statusToken == token { status = "" } }
        }
    }

    /// Elapsed time, not just a spinner: this run has stages that legitimately
    /// take minutes, and a spinner alone cannot tell "working" from "hung".
    /// The percentage is the backup stage's own, which is the only stage that
    /// reports one.
    private func elapsedText(_ seconds: Int) -> String {
        let clock = "Elapsed \(seconds / 60)m \(seconds % 60)s"
        guard let progress, !progress.isNaN else { return clock }
        return "\(clock) · backup \(Int(progress))%"
    }

    // MARK: - Connection

    /// Set while a `startMinimuxer()` is running, cleared when it finishes.
    ///
    /// `startMinimuxer` is reachable from `.onAppear`, from every pairing-file
    /// load and from a pairing reset, and each call used to dispatch its own
    /// 60 s tunnel wait onto the global queue.  Four pairing loads in one session
    /// meant four parallel probes writing "waiting for iface…" into the same log
    /// and four `tunnel probe: 60.4s — FAILED` lines — and each of them had to be
    /// picked apart by hand to see there was only ever one tunnel failure.
    private static let startLock = NSLock()
    private static var startInFlight = false

    func startMinimuxer() {
        guard let pairingFileRaw else { return }
        // Last gate before the core sees the record. Every import path already
        // refuses a lockdown record, but this is the one call that actually
        // starts the device connection, so it does not rely on its callers.
        if let repair = PairingRecord.repairReason(pairingFileRaw) {
            pairingRepairReason = repair
            errorText = repair
            GoldenNuggetEngine.shared.log("minimuxer start refused: re-pair required "
                + "— lockdown pairing record")
            return
        }
        Self.startLock.lock()
        if Self.startInFlight {
            Self.startLock.unlock()
            GoldenNuggetEngine.shared.log("minimuxer start already in progress — ignoring this request")
            return
        }
        Self.startInFlight = true
        Self.startLock.unlock()

        let docs = URL.documents.path(percentEncoded: false)
        DispatchQueue.global(qos: .userInitiated).async { [pairingFileRaw] in
            defer {
                Self.startLock.lock()
                Self.startInFlight = false
                Self.startLock.unlock()
            }
            // SideStore-style pre-start guard: the LocalDevVPN tunnel routes to
            // the emulated peer (10.7.0.1:62078). Probe the tunnel first so the
            // RSD adapter/handshake can reach the device before we start.
            let tunnelStage = StageTimer("tunnel probe")
            guard Tunnel.waitForTunnel(log: { line in GoldenNuggetEngine.shared.log(line) }) else {
                tunnelStage.done("FAILED")
                DispatchQueue.main.async {
                    errorText = "Tunnel not ready: \(Tunnel.peerIP):\(Tunnel.servicePort) unreachable.\n\n\(Tunnel.requirements)"
                }
                return
            }
            tunnelStage.done("reachable")
            Task {
                do {
                    // FIRST, before setLogging()/start(): the Rust logger latches
                    // on the first idevice_init_logger call in the process, and
                    // setLogging(true) below installs console=Error/file=OFF.
                    GoldenNuggetEngine.shared.enableRustFileLogging()
                    let minimuxer = Minimuxer.shared()
                    minimuxer.core.setLogging(true)
                    minimuxer.core.setDeviceProbeTimeout(3000)
                    // Bind the localVPN connection mode.
                    //
                    // The setters used to be `{ _ in }`: the connection manager
                    // auto-discovers the utun peer from the route table, so
                    // whatever it resolved was dropped on the floor.  They are
                    // recorded now (see `Tunnel.reported`) — the diagnostics block
                    // prints them next to the app's own probe, which is the only
                    // way to tell "the VPN is on another subnet" from "the library
                    // looked at a different address than the app did".
                    Tunnel.resetReported()
                    await minimuxer.core.bindConnectionConfig(ConnectionConfigBinding(
                        setTunnelIfaceIp: { value in Tunnel.noteReported { $0.ifaceIP = value } },
                        setTunnelPeerIp: { value in Tunnel.noteReported { $0.peerIP = value } },
                        setTunnelPeerSubnetMask: { value in Tunnel.noteReported { $0.peerSubnetMask = value } },
                        setTunnelPeerReachable: { value in Tunnel.noteReported { $0.peerReachable = value } },
                        setTunnelIfaceSubnetMask: { value in Tunnel.noteReported { $0.ifaceSubnetMask = value } },
                        getRemoteServerIp: { "" },
                        setRemoteReachable: { _ in },
                        // Use the same peer as the pre-start probe, even when
                        // LocalDevVPN's routes cannot be auto-discovered.
                        getOverrideTunnelPeerIp: { Tunnel.peerIP },
                        setOverrideTunnelPeerReachable: { value in Tunnel.noteReported { $0.overridePeerReachable = value } },
                        getConnectionMode: { .localVPN }
                    ))
                    // Diagnostic: show the record's real keys, so a wrong or
                    // unrecognised pairing file is obvious instead of a bare
                    // error.  **No verdict is attached.**  This used to print
                    // "[UDID OK]" / "[NO UDID — start() will fail]", which is a
                    // lockdown-only rule and reads as a failure for the
                    // perfectly valid `.rppairing` record an iOS 17+ device
                    // uses.  The authoritative verdict comes from `start()` on
                    // the next line, which names whatever keys are missing.
                    if let keys = PairingRecord.topLevelKeys(pairingFileRaw) {
                        GoldenNuggetEngine.shared.log("pairing file top-level keys: \(keys.isEmpty ? "(empty)" : keys.sorted().joined(separator: ", "))")
                    } else {
                        GoldenNuggetEngine.shared.log("pairing file: NOT a parseable plist")
                    }
                    try await minimuxer.core.start(pairingFile: pairingFileRaw, mountPath: docs)
                    // Readiness wait, deadline-bounded.  This used to be
                    // 20 × 1 s of flat sleeps, so every pairing-file load (and
                    // every app launch with ALTPairingFile) paid up to 20 s
                    // before anything else could happen.  Poll fast at first,
                    // then back off, and stop at a hard deadline.
                    let readyStage = StageTimer("minimuxer readiness")
                    var isReady = false
                    var readinessFailure = "Readiness check returned false"
                    let deadline = Date().addingTimeInterval(20)
                    var poll = 0
                    var delay: UInt64 = 200_000_000   // 0.2 s -> doubles -> 2 s cap
                    while Date() < deadline {
                        poll += 1
                        let readiness = await minimuxer.core.isReady()
                        if case .success(true) = readiness {
                            isReady = true
                            break
                        }
                        if case .failure(let error) = readiness {
                            readinessFailure = minimuxer.core.describeError(error)
                        }
                        try await Task.sleep(nanoseconds: delay)
                        delay = min(delay * 2, 2_000_000_000)
                    }
                    readyStage.done("ready=\(isReady) after \(poll) poll(s)")
                    GoldenNuggetEngine.shared.log("minimuxer started. ready=\(isReady)")
                    if !isReady {
                        let reason = readinessFailure
                        let tail = RustLog.tail()
                        GoldenNuggetEngine.shared.log("minimuxer readiness failed: \(reason)")
                        GoldenNuggetEngine.shared.log("minimuxer.log tail:\n\(tail)")
                        DispatchQueue.main.async {
                            errorText = "minimuxer started but never became ready.\n\n\(reason)\n\nLast minimuxer.log lines:\n\(tail)"
                        }
                    }
                } catch {
                    let tail = RustLog.tail()
                    GoldenNuggetEngine.shared.log("minimuxer.log tail:\n\(tail)")
                    DispatchQueue.main.async {
                        errorText = "\(error.localizedDescription)\n\nLast minimuxer.log lines:\n\(tail)"
                    }
                }
            }
        }
    }

    /// Route engine log lines into `RunLog`.
    ///
    /// This used to append to `@State logs` on this view, one full-page
    /// invalidation per line; the store coalesces a burst into one main-thread
    /// flush and only `RunLogCard` observes it.
    func spawnLogPrinter() {
        GoldenNuggetEngine.shared.onLog = { line in
            RunLog.shared.append(line)
        }
    }
}

/// A small sheet that shows a failed run's crash report and offers to copy it or
/// open the project's Discord / issue tracker.
struct RunCrashReportSheet: View {
    let report: String
    let onDismiss: () -> Void

    @Environment(\.openURL) private var openURL

    private let discordURL = URL(string: "https://discord.gg/Rm6r4zeE3y")!
    private let issuesURL = URL(string: "https://github.com/GoldensHQ/GoldenNugget-mobile/issues/new")!

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(report)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("Crash Report")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { onDismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Copy") {
                        UIPasteboard.general.string = report
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 12) {
                    Button("Join Discord") { openURL(discordURL) }
                        .buttonStyle(.bordered)
                    Button("Create Issue") { openURL(issuesURL) }
                        .buttonStyle(.borderedProminent)
                }
                .padding()
            }
        }
    }
}

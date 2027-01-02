import Foundation
import Minimuxer

/// Stage 1: pull a real mobilebackup2 backup that deliberately excludes
/// photos, videos and app containers.
///
/// Two jobs, and only the first one is about data:
///   1. `FactoryInfo {Applications: {}}` + the mid-stream filter keep the pull
///      small — this is a *protective* backup, not a backup of value.
///   2. It is what triggers the device's Trust / backup-password dialog and
///      establishes an authorized mobilebackup2 session.  Without it iOS 27
///      refuses the later restore from an un-authorized session and just closes
///      the channel (BrokenPipe, no popup).
enum ProtectiveBackup {
    /// Run one protective backup into `<backupRoot>/<udid>/`.
    static func run(
        backupRoot: URL,
        udid: String,
        includePosterBoard: Bool = false,
        onProgress: ((Double) -> Void)? = nil
    ) async throws {
        try requireFreeSpace(at: backupRoot)
        let minimuxer = Minimuxer.shared()
        AppLog.write("Creating protective backup (no photos/video) at \(backupRoot.path)…")

        // The Rust delegate callbacks are the ONLY host-side window into the
        // mobilebackup2 conversation.  Counting what the device streamed and how
        // far progress got separates "died before the first file" (request /
        // version-exchange / authorization phase) from "died mid-stream"
        // (transfer phase) — two completely different root causes that look
        // identical in the thrown error string.
        let trace = BackupTrace()
        let beat = Heartbeat()
        let stage = StageTimer("protective backup")
        // Prove the transfer is alive: the counters only move when the device
        // actually streams a file, so a heartbeat whose detail stops changing =
        // stalled.  The DL-message count is the second half of that: it moves
        // even in phases where the device uploads nothing but is clearly working.
        beat.start("protective backup") {
            trace.livenessLine() + ", " + WireCensus.healthLine()
        }

        do {
            // The device drops the mobilebackup2 channel as soon as the Trust /
            // backup-password dialog is answered ("Backup failed, error:
            // (Socket(... BrokenPipe, channel closed))").  Retry with escalating
            // recovery instead of aborting.
            try await ChannelRecovery.retry(
                label: "protective backup",
                attempts: 18,
                delaySeconds: 3,
                maxDelaySeconds: 3,
                diagnostics: { await Diagnostics.report() },
                // Wipe ONLY on the first attempt.  The device decides what to
                // upload, so wiping the manifest baseline makes every retry a
                // FULL re-upload of the whole protective set — the single most
                // expensive thing this app does.  A retry on top of the partial
                // baseline is incremental instead.
                // Full backup + a real Manifest.db, on every attempt including
                // the first. Both are what makes the device upload anything at
                // all here: sparse would ask it to send only what a manifest
                // lists, and a manifest it cannot read aborts the transfer
                // before the first payload.
                beforeAttempt: { attempt in
                    if attempt == 1 {
                        try HostManifests.reset(backupRoot: backupRoot, udid: udid)
                    } else {
                        AppLog.write("keeping the partial baseline from attempt \(attempt - 1) "
                            + "(wiping it would force a full re-upload)")
                    }
                    let dir = AppPaths.deviceDir(backupRoot: backupRoot, udid: udid)
                    var manifestApps: [String: [String: Any]]? = nil
                    if includePosterBoard {
                        // Best effort: registration makes AppDomain-com.apple.PosterBoard
                        // resolvable if the device references it during backup/restore.
                        if let entry = try? await Minimuxer.shared().appFactoryEntry(bundleId: PosterBoard.bundleID) {
                            manifestApps = [PosterBoard.bundleID: entry]
                        }
                    }
                    try HostManifests.ensure(deviceDir: dir, udid: udid, isFullBackup: true, applications: manifestApps)
                    try HostManifests.writeSQLiteManifest(deviceDir: dir, ios27: true)
                    AppLog.write("host manifests ready: full backup, Manifest.db written "
                        + "(\((dir.appendingPathComponent("Manifest.db")).path))")
                }
            ) {
                // 120 s of *nothing* — no host callback AND no DeviceLink message
                // — is a wedged stream, not a slow one.  The idle clock is fed by
                // the Rust delegate callbacks (actual file traffic) plus the wire
                // markers in the Rust log, so a device that is merely busy
                // enumerating the host tree never trips it; if it does go quiet,
                // the out-of-band lockdown probe decides whether to keep waiting
                // (device alive, slow phase) or give up at once (device gone).
                // The ceiling is deliberately modest: a device-side phase that is
                // slow-but-alive resumes within minutes, and past that a fresh
                // attempt on the baseline already on disk beats more waiting — and
                // the run can be stopped by hand at any point anyway.
                try await StallGuard.run(
                    label: "protective backup",
                    idleSeconds: 120,
                    idle: { trace.lastActivityAt },
                    wire: { WireCensus.totals() },
                    probe: { await Diagnostics.deviceLivenessProbe() },
                    handshakeSilent: { RustLog.deviceSilentAtHandshake() }
                ) {
                    var applications: [String: [String: Any]]? = nil
                    if includePosterBoard {
                        do {
                            let entry = try await minimuxer.appFactoryEntry(bundleId: PosterBoard.bundleID)
                            applications = [PosterBoard.bundleID: entry]
                            AppLog.write("protective backup: including PosterBoard container in factory info")
                        } catch {
                            AppLog.write("protective backup: PosterBoard factory entry unavailable (\(error.localizedDescription)); continuing without container")
                        }
                    }

                    try await minimuxer.backupBackup(
                        backupRoot: backupRoot.path(percentEncoded: false),
                        sourceIdentifier: udid,
                        skipAppContainers: applications == nil,
                        applications: applications,
                        factoryInfo: try await minimuxer.backupFactoryInfo(
                            sourceIdentifier: udid,
                            applications: applications),
                        shouldPreserve: { deviceName, file in
                            let keep = isMetadataFile(file)
                                || isProtectiveFile(deviceName, includePosterBoard: includePosterBoard)
                            trace.note(file: file, domain: deviceName, keep: keep)
                            return keep
                        },
                        onProgress: { overall in
                            // Forward on 5 % steps only.  The callback fires per
                            // file, and the callers used to log every single one:
                            // thousands of lines, and the one that mattered
                            // ("progress: 2 %") scrolled away before the failure.
                            if let step = trace.noteProgress(overall) {
                                AppLog.write("backup stream: \(step)% — \(trace.summary())")
                                onProgress?(overall)
                            }
                        },
                        // Host-side delegate decisions (which staged files we
                        // actually committed vs. deliberately never wrote) exist
                        // only inside the callbacks — pull them into the app log
                        // so a commit shortfall is never silent.
                        delegateLog: { line in AppLog.write(line) }
                    )
                }
                // The device commits a backup by moving every staged file out of
                // `<udid>/Snapshot/`. A non-empty staging tree afterwards means
                // the commit shortfalled — worth knowing before the restore
                // stage runs on top of it.
                // Marker, not decoration.  On 2026-09-19 a run reached 100 %,
                // the delegate logged `filtered payloads: 28490 … removed`, and
                // then goldennugget.log simply stopped — no `protective backup finished`,
                // no stage timer, no crash line.  That left the widest window in
                // this file unexplained: the crash was somewhere between the
                // Rust call's own teardown, the staging walk below, and the log
                // line after it.  This line splits that window in half, so the
                // next failure points at one side of it.
                AppLog.write("backup call returned — device commit done, checking the staging tree…")
                reportStagingLeftovers(backupRoot: backupRoot, udid: udid)
            }
            // A backup that kept nothing is not a successful backup. The pull
            // completes, the manifest is written, and the run then prunes an
            // empty set and restores nothing -- which looks identical to "the
            // backup did not happen" and says nothing about why. On iOS 27 this
            // is the failure mode when `shouldPreserve` no longer matches the
            // domain names the device reports, so the sample lines go out with
            // the error: they are the only record of what the device called the
            // domains that got dropped.
            guard trace.kept > 0 else {
                // Two failures look identical from the outside and need opposite
                // fixes, so they are named separately rather than guessed at:
                //
                //   total == 0  the host delegate never fired at all. The device
                //                streamed nothing we were asked to judge, so the
                //                filter is not what is wrong -- the transfer shape
                //                on iOS 27 is.
                //   total  > 0  the filter rejected every name the device used.
                //                The sample lines below are then the only record
                //                of what the device actually called its domains.
                let cause = trace.total == 0
                    ? "the host keep-filter callback was never called, so the device streamed "
                        + "nothing to judge — the filter is not the problem. The device ended "
                        + "the session before naming a payload; host free space on the backup "
                        + "volume: \(Self.freeSpaceDescription()) (a selective run reports that "
                        + "volume's *capacity* to the device, so free space is not what refuses "
                        + "it — an MBErrorDomain/105 would have been raised above with the "
                        + "device's own text)."
                    : "the keep-filter rejected all \(trace.total) name(s) the device used"
                AppLog.write("protective backup kept 0 of \(trace.total) file(s) — \(cause)")
                AppLog.write("domains: \(trace.domainSummary())")
                for line in trace.sampleLines() { AppLog.write(line) }
                if trace.total == 0 {
                    AppLog.write("Rust log tail, to see what the device did stream:")
                    AppLog.write(RustLog.excerpt())
                }
                beat.stop()
                stage.done("FAILED — kept 0 files")
                throw GoldenNuggetError("Protective backup kept no files: \(cause). "
                    + "Domains: \(trace.domainSummary())")
            }
            AppLog.write("protective backup finished — \(trace.summary())")
            beat.stop()
            stage.done(trace.summary())
        } catch {
            beat.stop()
            stage.done("FAILED — \(trace.summary())")
            AppLog.write("protective backup FAILED — \(trace.summary())")
            for line in trace.sampleLines() { AppLog.write(line) }
            // The Rust side is the only place that knows WHY the flow died, and
            // every candidate has its own literal: RST (device reset), "timed
            // out after N retransmissions" (our writes unACKed -> dead path),
            // FIN (silent), or a delegate failure ("Failed to send file").
            AppLog.write(RustLog.excerpt())
            // `Socket(... BrokenPipe, "channel closed")` is jktcp's generic
            // report for "that TCP flow is gone" — the userspace stack drops its
            // per-port sender when the connection is torn down, so a DEVICE-SIDE
            // close and a local pump failure look identical here.  It therefore
            // cannot be read as "the device refused us".
            AppLog.write("note: \"channel closed\" is jktcp's generic flow-closed report — it does not "
                + "distinguish a device-side teardown from a local stack failure. See minimuxer.log "
                + "(Rust, DEBUG) for the real step.")
            throw error
        }
    }

    /// Free space on the volume the backup root lives on, as one printable line.
    ///
    /// `restore/protective.py`'s `check_disk_space_for_backup`: only the small
    /// static floor is enforced before a device backup — demanding the device's
    /// whole used capacity reflected nothing (the protective backup is
    /// selective and photos ride AFC), so real exhaustion stays covered by the
    /// write path: a selective run tells the device the volume's *capacity*
    /// rather than its free bytes (`mb2_get_free_disk_space`), and an ENOSPC
    /// during the stream comes back as a `write_chunk`/`close_file` delegate
    /// error carrying the errno, not as a silently truncated payload. The floor
    /// exists because a full disk mid-backup corrupts the snapshot *and* the
    /// apply flow with it; failing before anything is written is the cheap
    /// outcome.
    static func requireFreeSpace(at root: URL) throws {
        // `attributesOfFileSystem(forPath:)` needs a path that exists, and the
        // roots handed here do not yet: the fetch and the pull both call this
        // preflight *before* creating their directory — the first-ever run
        // failed right here with Cocoa 260, "The file "PosterBoardFetch"
        // couldn't be opened because there is no such file". Every path under
        // Documents answers for the same volume, so walk up to the nearest
        // existing ancestor and ask that one; the failure message keeps
        // naming `root`, the place the backup is actually written.
        var probe = root
        while !FileManager.default.fileExists(atPath: probe.path) {
            guard probe.path != "/" else {
                throw GoldenNuggetError("No existing directory on the way to "
                    + root.path + " to measure free space against.")
            }
            probe = probe.deletingLastPathComponent()
        }
        let attributes = try FileManager.default.attributesOfFileSystem(forPath: probe.path)
        let free = attributes[.systemFreeSize] as? Int ?? 0
        // `MIN_FREE_DISK_GB = 5.0` (`protective.py:120`).
        let minimumFree = 5 * 1024 * 1024 * 1024
        guard free >= minimumFree else {
            let formatter = ByteCountFormatter()
            formatter.countStyle = .file
            throw GoldenNuggetError("Not enough free disk space: "
                + formatter.string(fromByteCount: Int64(free))
                + " available, at least 5 GB is required for the backup (it is "
                + "written to \(root.path)). Free up space and try again.", reportable: false)
        }
    }

    /// Free space on the volume the backup root lives on, as one printable line.
    ///
    /// A selective run answers the device's free-space check with this volume's
    /// *capacity*, not these bytes (`mb2_get_free_disk_space`) — but the number
    /// still belongs in the zero-offer messages as the room the run really had.
    /// `ApplyPreview.freeBytes` is the apply preview's reading of the same
    /// volume, so the two can never disagree.
    static func freeSpaceDescription() -> String {
        guard let bytes = ApplyPreview.freeBytes else { return "unreadable" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    /// Count what is left in the device's staging tree after the commit step.
    ///
    /// The device ends a backup with a `DLMessageMoveItems` batch that renames
    /// every file it staged under `<udid>/Snapshot/...` into its final shard
    /// path.  Files rejected by the mid-stream filter are deliberately never
    /// written, so the host skips their move (see `mb2_rename`); their rows are
    /// dropped by the prune because the payload is absent.  Anything else still
    /// sitting there is a genuine shortfall, and the restore that follows would be
    /// built on a partial backup — so report the size of the leftovers.
    private static func reportStagingLeftovers(backupRoot: URL, udid: String) {
        let snapshot = AppPaths.deviceDir(backupRoot: backupRoot, udid: udid)
            .appendingPathComponent("Snapshot")
        let fm = FileManager.default
        guard fm.fileExists(atPath: snapshot.path) else {
            AppLog.write("staging: no Snapshot/ tree was left behind — the device drained it")
            return
        }
        var files = 0
        var dirs = 0
        if let walker = fm.enumerator(atPath: snapshot.path) {
            for case let item as String in walker {
                var isDir: ObjCBool = false
                let full = snapshot.appendingPathComponent(item).path
                guard fm.fileExists(atPath: full, isDirectory: &isDir) else { continue }
                if isDir.boolValue { dirs += 1 } else { files += 1 }
            }
        }
        if files == 0 {
            AppLog.write("staging: Snapshot/ still exists but holds no files (\(dirs) empty dirs) — "
                + "every staged payload landed")
        } else {
            AppLog.write("staging: ⚠️ \(files) file(s) left under Snapshot/ (\(dirs) dirs) — staged but "
                + "never committed. Filtered payloads are expected here; if the prune does not "
                + "account for them the restore will fail.")
        }
    }
}

// MARK: - The protective keep-set (mirrors GoldenNugget's filter)

extension ProtectiveBackup {
    private static let posterBoardDomain = "AppDomain-com.apple.PosterBoard"
    private static let posterBoardDatabaseName = "PBFPosterExtensionDataStoreSQLiteDatabase.sqlite3"

    /// Domains whose rows are kept whole in the protective manifest.
    ///
    /// Media domains are intentionally absent: Mobile owns photo/video backup via
    /// `PHPhotoLibrary` (`PhotoMediaBackup`), so protective mobilebackup2 must not
    /// upload or retain CameraRoll/MediaDomain payloads.
    private static let protectiveDomains: Set<String> = [
        "MessagesDomain",
        "AddressBookDomain",
        "KeyboardDomain",
    ]

    /// HomeDomain prefixes holding Apple ID account data and user settings.
    private static let appleIDPrefixes = [
        "Library/Accounts",               // Accounts3.sqlite
        "Library/ConfigurationProfiles",  // configuration profiles
        "Library/Preferences",            // user settings (dark mode, wallpaper, …)
    ]
    /// SpringBoard's home-screen layout and icon state.
    private static let springBoardPrefixes = ["Library/SpringBoard"]
    /// Watch pairing state.
    private static let watchStatePrefixes = [
        "Library/DeviceRegistry",
        "Library/DeviceRegistry.state",
    ]
    /// Keyboard state.
    private static let keyboardPrefixes = ["Library/Keyboard"]
    /// Control Center module layout — not covered by the prefix above.
    private static let controlCenterPrefixes = ["Library/ControlCenter"]
    /// The Shortcuts app's own store.
    private static let shortcutsPrefixes = ["Library/Shortcuts"]
    /// Safari "Add to Home Screen" web clips, and the PWA data that rides along.
    private static let webClipsPrefixes = ["Library/WebClips"]
    private static let webAppPrefixes = ["Library/WebApp"]
    private static let webkitWebsiteDataPrefixes = ["Library/WebKit/WebsiteData"]
    /// The contacts database.
    private static let addressBookPrefixes = ["Library/AddressBook"]
    /// Per-app authorization and notification state (TCC + notification settings).
    private static let permissionStatePrefixes = [
        "Library/TCC",
        "Library/UserNotifications",
        "Library/BulletinBoard",
    ]

    /// Inside the protective HomeDomain scope but written by the tweak pass
    /// itself — restoring the stale copy would undo the applied tweak.
    private static let skipPathPrefixes = [
        "Library/SpringBoard/statusBarOverrides",          // iOS ≤26 classic struct
        "Library/SpringBoard/StatusBarOverrides.archive",  // iOS 27+ NSKeyedArchiver record
    ]

    /// Files iOS manages internally and rejects when a sparse backup carries
    /// them with the wrong metadata.
    private static let skipFiles: Set<String> = [
        "keychain-backup.plist",     // iOS validates the protection class, rejects flags=4
        ".GlobalPreferences.plist",
    ]

    private static let preferenceParents: [String: Set<String>] = [
        "HomeDomain": ["", "Library", "Library/Preferences"],
        "ManagedPreferencesDomain": ["", "mobile", "root"],
        "SystemPreferencesDomain": ["", "FeatureFlags"],
        "DatabaseDomain": ["", "com.apple.xpc.launchd"],
    ]

    /// Whole-domain matches for the upload keep-set. Kept as one static list
    /// instead of an array literal inside the per-file predicate.
    private static let fullDomains = [
        "SystemPreferencesDomain", "MessagesDomain", "AddressBookDomain", "KeyboardDomain",
    ]

    /// Home/raw-tree prefixes. Precomputed once: the filter runs for every file
    /// the device offers (tens of thousands per backup), and building this list
    /// at each call was pure allocation churn.
    private static let allHomePrefixes: [String] = appleIDPrefixes
        + springBoardPrefixes
        + watchStatePrefixes
        + keyboardPrefixes
        + controlCenterPrefixes
        + shortcutsPrefixes
        + webClipsPrefixes
        + webAppPrefixes
        + webkitWebsiteDataPrefixes
        + addressBookPrefixes
        + permissionStatePrefixes

    private static let homePrefixesWithoutPermissionState: [String] = appleIDPrefixes
        + springBoardPrefixes
        + watchStatePrefixes
        + keyboardPrefixes
        + controlCenterPrefixes
        + shortcutsPrefixes
        + webClipsPrefixes
        + webAppPrefixes
        + webkitWebsiteDataPrefixes
        + addressBookPrefixes

    /// Returns true if a device-side backup upload name belongs to the protective
    /// keep-set. Photos/videos are excluded from protective mobilebackup2 because
    /// `PhotoMediaBackup` owns them through `PHPhotoLibrary`.
    static func isProtectiveFile(_ deviceName: String,
                                 includePhotos: Bool = false,
                                 includePosterBoard: Bool = false,
                                 includeKeychain: Bool = false,
                                 includePermissionState: Bool = true) -> Bool {
        let name = normDeviceName(deviceName)
        if isMetadataFile(name) { return true }

        if isPreferenceUpload(name) { return true }

        for domain in fullDomains {
            if domainMatch(name, domain) { return true }
        }
        if treeMatch(name, "preferences") { return true }
        if treeMatch(name, "Library/Messages", "Library/SMS", "Library/MessagesMetaData") { return true }

        if includeKeychain && (domainMatch(name, "KeychainDomain") || treeMatch(name, "Keychains")) {
            return true
        }

        let homePrefixes = includePermissionState ? allHomePrefixes : homePrefixesWithoutPermissionState
        for prefix in homePrefixes where pathMatch(name, prefix) { return true }

        if includePhotos {
            if domainMatch(name, "CameraRollDomain") || domainMatch(name, "MediaDomain") { return true }
            if treeMatch(name, "Media") { return true }
        }

        if includePosterBoard && posterBoardUploadMatch(name) { return true }
        return false
    }

    /// Backup metadata files always preserved regardless of the keep-set.
    static func isMetadataFile(_ name: String) -> Bool {
        let base = name.split(separator: "/").last ?? Substring(name)
        switch base {
        case "Info.plist", "Manifest.plist", "Manifest.db",
             "Manifest.db-shm", "Manifest.db-wal", "Status.plist":
            return true
        default:
            return false
        }
    }

    private static func normDeviceName(_ deviceName: String) -> String {
        var name = deviceName
        if name.contains("\\") {
            name = name.replacingOccurrences(of: "\\", with: "/")
        }
        if name.hasPrefix("/") {
            var start = name.startIndex
            while start < name.endIndex, name[start] == "/" { start = name.index(after: start) }
            name = String(name[start...])
        }
        return name
    }

    private static func domainMatch(_ name: String, _ domain: String) -> Bool {
        name == domain || name.hasPrefix("\(domain)/")
    }

    private static func treeMatch(_ name: String, _ trees: String...) -> Bool {
        let stripped = stripIOS27Root(name)
        for tree in trees {
            if stripped == tree || stripped.hasPrefix("\(tree)/") { return true }
        }
        return false
    }

    private static func pathMatch(_ name: String, _ path: String) -> Bool {
        if name == path || name.hasPrefix("\(path)/") { return true }
        if name == "HomeDomain/\(path)" || name.hasPrefix("HomeDomain/\(path)/") { return true }
        return treeMatch(name, path)
    }

    /// Strip iOS 27's `b/<n>/` or `.b/<n>/` root so the same keep-set rules apply
    /// to the raw tree layout.
    private static func stripIOS27Root(_ name: String) -> String {
        let n = name
        for prefix in ["b", ".b"] {
            if n.hasPrefix("\(prefix)/") {
                let rest = String(n.dropFirst(prefix.count + 1))
                if let slash = rest.firstIndex(of: "/") {
                    let seg = rest[rest.startIndex..<slash]
                    if Int(seg) != nil {
                        return String(rest[rest.index(after: slash)...])
                    }
                }
            }
        }
        return n
    }

    private static func isPreferenceFile(domain: String, relativePath: String) -> Bool {
        let path: Substring = relativePath.hasPrefix("/")
            ? relativePath.dropFirst() : relativePath[...]
        if domain == "HomeDomain" {
            return path.hasPrefix("Library/Preferences/") && path.hasSuffix(".plist")
        }
        if domain == "ManagedPreferencesDomain" {
            return path.hasSuffix(".plist")
        }
        if domain == "SystemPreferencesDomain" {
            return path == "FeatureFlags/Global.plist"
        }
        if domain == "DatabaseDomain" {
            return path == "com.apple.xpc.launchd/disabled.plist"
        }
        return false
    }

    private static func isPreferenceParent(domain: String, relativePath: String) -> Bool {
        preferenceParents[domain]?.contains(relativePath) ?? false
    }

    private static let preferenceUploadDomains = [
        "HomeDomain", "ManagedPreferencesDomain", "SystemPreferencesDomain", "DatabaseDomain",
    ]

    private static let preferenceUploadTrees: [(String, String, String)] = [
        ("Library/Preferences/", "HomeDomain", "Library/Preferences/"),
        ("Managed Preferences/", "ManagedPreferencesDomain", ""),
        ("preferences/", "SystemPreferencesDomain", ""),
        ("db/", "DatabaseDomain", ""),
    ]

    private static func isPreferenceUpload(_ deviceName: String) -> Bool {
        let tree = stripIOS27Root(deviceName)
        for domain in preferenceUploadDomains {
            let prefix = domain + "/"
            if tree.hasPrefix(prefix) {
                return isPreferenceFile(domain: domain, relativePath: String(tree.dropFirst(prefix.count)))
            }
        }
        for (prefix, domain, relativePrefix) in preferenceUploadTrees where tree.hasPrefix(prefix) {
            return isPreferenceFile(domain: domain, relativePath: relativePrefix + String(tree.dropFirst(prefix.count)))
        }
        return false
    }

    private static func posterBoardUploadMatch(_ deviceName: String) -> Bool {
        let name = normDeviceName(deviceName)
        if domainMatch(name, posterBoardDomain) { return true }
        let stripped = stripIOS27Root(name)
        return stripped.contains(posterBoardDomain + "/") || stripped.contains(posterBoardDatabaseName)
    }
}

// MARK: - The protective keep-set in MANIFEST coordinates

extension ProtectiveBackup {
    /// Manifest-row predicate. Media domains are excluded by default because
    /// `PHPhotoLibrary` owns Mobile media backup/restore.
    static func isProtectiveEntry(domain: String,
                                  relativePath: String,
                                  includePhotos: Bool = false,
                                  includeKeychain: Bool = false,
                                  includePermissionState: Bool = true) -> Bool {
        let filename = relativePath.split(separator: "/").last ?? Substring(relativePath)
        if skipFiles.contains(where: { $0 == filename })
            && !(includeKeychain && filename == "keychain-backup.plist") {
            return false
        }
        if isPreferenceFile(domain: domain, relativePath: relativePath) { return true }
        if domain == "KeyboardDomain" { return true }

        if domain == "HomeDomain" {
            for prefix in skipPathPrefixes where startsWith(relativePath, prefix) { return false }
            for prefix in appleIDPrefixes where startsWith(relativePath, prefix) { return true }
            for prefix in springBoardPrefixes where startsWith(relativePath, prefix) { return true }
            for root in watchStatePrefixes where relativePath == root || relativePath.hasPrefix(root + "/") { return true }
            for root in keyboardPrefixes where relativePath == root || relativePath.hasPrefix(root + "/") { return true }
            for prefix in controlCenterPrefixes where startsWith(relativePath, prefix) { return true }
            for prefix in shortcutsPrefixes where startsWith(relativePath, prefix) { return true }
            for prefix in webClipsPrefixes where startsWith(relativePath, prefix) { return true }
            for prefix in webAppPrefixes where startsWith(relativePath, prefix) { return true }
            for prefix in webkitWebsiteDataPrefixes where startsWith(relativePath, prefix) { return true }
            for prefix in addressBookPrefixes where startsWith(relativePath, prefix) { return true }
            if includePermissionState {
                for prefix in permissionStatePrefixes where startsWith(relativePath, prefix) { return true }
            }
            return false
        }

        if includePhotos && (domain == "CameraRollDomain" || domain == "MediaDomain") { return true }
        if includeKeychain && domain == "KeychainDomain" { return true }
        return protectiveDomains.contains(domain)
    }

    /// `_keep_protective_entry` — the row-level wrap.
    static func keepsRow(domain: String,
                         relativePath: String,
                         includePhotos: Bool = false,
                         includeKeychain: Bool = false,
                         includePermissionState: Bool = true) -> Bool {
        if isPreferenceParent(domain: domain, relativePath: relativePath) { return true }
        if !domain.isEmpty, !relativePath.isEmpty,
           isProtectiveEntry(domain: domain, relativePath: relativePath,
                              includePhotos: includePhotos, includeKeychain: includeKeychain,
                              includePermissionState: includePermissionState)
            || domain == "SystemPreferencesDomain" {
            return true
        }
        if relativePath.isEmpty,
           domain == "SystemPreferencesDomain" || domain == "MessagesDomain" || domain == "KeyboardDomain" {
            return true
        }
        if includeKeychain, relativePath.isEmpty, domain == "KeychainDomain" { return true }
        return false
    }

    static var keepSetHash: String {
        var parts: [String] = protectiveDomains.sorted().map { "domain:\($0)" }
        let groups: [(String, [String])] = [
            ("appleID", appleIDPrefixes),
            ("springBoard", springBoardPrefixes),
            ("watchState", watchStatePrefixes),
            ("keyboard", keyboardPrefixes),
            ("controlCenter", controlCenterPrefixes),
            ("shortcuts", shortcutsPrefixes),
            ("webClips", webClipsPrefixes),
            ("webApp", webAppPrefixes),
            ("webkitWebsiteData", webkitWebsiteDataPrefixes),
            ("addressBook", addressBookPrefixes),
            ("permissionState", permissionStatePrefixes),
        ]
        for (label, group) in groups { parts.append(contentsOf: group.map { "\(label):\($0)" }) }
        parts.append(contentsOf: skipPathPrefixes.map { "skip:\($0)" })
        parts.append(contentsOf: skipFiles.sorted().map { "skipFile:\($0)" })
        parts.append("root:SystemPreferencesDomain")
        parts.append("root:MessagesDomain")
        parts.append("root:KeyboardDomain")
        parts.append("prefs:HomeDomain.Library/Preferences/*.plist")
        parts.append("prefs:ManagedPreferencesDomain.*.plist")
        parts.append("prefs:SystemPreferencesDomain.FeatureFlags/Global.plist")
        parts.append("prefs:DatabaseDomain.com.apple.xpc.launchd/disabled.plist")
        return ManifestStore.sha1Hex(parts.joined(separator: "\n"))
    }

    private static func startsWith(_ path: String, _ prefix: String) -> Bool {
        path.hasPrefix(prefix)
    }
}

import Foundation
import Darwin

// Extern declarations for the vendored Objective-C shim (Hotd0gShim.m).
// These are reached through @_silgen_name, so the shim's declarations carry
// NS_RETURNS_RETAINED to match Swift's +1 ownership expectation.
@_silgen_name("hd_set_logger")
func hd_set_logger(_ log: @convention(block) (NSString?) -> Void)

@_silgen_name("hd_connect")
func hd_connect() -> NSDictionary?

@_silgen_name("hd_grant")
func hd_grant(_ path: NSString) -> NSDictionary?

@_silgen_name("hd_grant_path")
func hd_grant_path(_ path: NSString) -> NSDictionary?

@_silgen_name("hd_status")
func hd_status(_ path: NSString) -> NSDictionary?

@_silgen_name("hd_list")
func hd_list(_ path: NSString) -> NSDictionary?

@_silgen_name("hd_read")
func hd_read(_ path: NSString, _ offset: UInt64, _ maxBytes: UInt64) -> NSDictionary?

@_silgen_name("hd_identity")
func hd_identity() -> NSDictionary?

@_silgen_name("hd_fid_grant")
func hd_fid_grant(_ path: NSString) -> NSDictionary?

@_silgen_name("hd_photos_grant")
func hd_photos_grant(_ path: NSString) -> NSDictionary?

@_silgen_name("hd_read_file")
func hd_read_file(_ path: NSString) -> NSDictionary?

@_silgen_name("hd_write_file")
func hd_write_file(_ path: NSString, _ data: NSData) -> NSDictionary?

@_silgen_name("hd_file_flags")
func hd_file_flags(_ path: NSString) -> NSDictionary?

@_silgen_name("hd_set_file_locked")
func hd_set_file_locked(_ path: NSString, _ locked: Bool) -> NSDictionary?

@_silgen_name("hd_signing_info")
func hd_signing_info() -> NSDictionary?

@_silgen_name("hd_consume_token")
func hd_consume_token(_ token: NSString) -> Int64

@_silgen_name("hd_issue_token")
func hd_issue_token(_ path: NSString) -> NSString?

// blobswap carrier (a bookmark of a folder picked from On My iPhone). nil clears it.
@_silgen_name("hd_set_carrier")
func hd_set_carrier(_ bookmark: NSData?)

/// Hotd0g — the sandbox-escape API the app calls.
///
/// The escape behind it is blobswap (`Nugget/Core/Blobswap`) whenever a carrier
/// folder has been configured, with lostfnm/hotd0g's own carrier as the
/// fallback. The connection, grant, and in-place write primitives started from
/// Facet's tested Hotd0g layer: a live connection is reused until
/// interrupted/invalidated, Library paths use LocalStorage `fid=<inode>` (with
/// a Library-root fallback), Media/Containers use Photos traversal, and writes
/// are in-place syscalls rather than Foundation's atomic temp-file + rename.
enum Hotd0g {
    // MARK: - Dictionary helpers

    private static func dict(_ value: Any?) -> [String: Any] {
        if let d = value as? [String: Any] { return d }
        if let d = value as? NSDictionary {
            var out: [String: Any] = [:]
            for (key, item) in d {
                if let key = key as? String { out[key] = item }
            }
            return out
        }
        return [:]
    }

    private static func errnoDescription(_ code: Int32) -> String {
        "\(String(cString: strerror(code))) (errno \(code))"
    }

    private static func check(_ result: [String: Any], action: String = "") throws {
        if result["ok"] as? Bool == true { return }
        let stage = result["stage"] as? String ?? "?"
        let detail = (result["detail"] as? String)
            ?? (result["error"] as? String)
            ?? "unknown error"
        var suffix = ""
        if let code = result["errnoValue"] as? NSNumber {
            suffix = " (errno \(code.int32Value))"
        }
        let prefix = action.isEmpty ? "Hotd0g" : "Hotd0g \(action)"
        let lower = (stage + " " + detail).lowercased()

        if stage == "connect" || stage == "interrupted" || stage == "timeout"
            || lower.contains("interrupted") || lower.contains("invalidated")
            || lower.contains("4097") || lower.contains("could not create") {
            if bundleMismatch()
                || lower.contains("interrupted") || lower.contains("invalidated")
                || lower.contains("4097") || lower.contains("could not create") {
                throw GoldenNuggetError(
                    "Signing / Bundle ID mismatch: the system helper rejected the Hotd0g "
                    + "XPC connection. Set the app's Bundle ID to match your certificate's "
                    + "App ID when signing, or install via SideStore / AltStore / LiveContainer "
                    + "/ a wildcard certificate.")
            }
            throw GoldenNuggetError("\(prefix) could not reach the helper service: \(detail)")
        }
        if ["open", "read", "write", "lstat", "chflags"].contains(stage) {
            throw GoldenNuggetError("\(prefix) failed (\(stage)): \(detail)\(suffix)")
        }
        throw GoldenNuggetError("\(prefix) could not obtain access (\(stage)): \(detail)\(suffix)")
    }

    // MARK: - Legacy raw shim access (diagnostics / compatibility)

    static func setLogger(_ handler: @escaping (String) -> Void) {
        hd_set_logger { line in
            handler(line as String? ?? "")
        }
    }

    static func connect() -> Bool {
        if isUnsandboxed { return true }
        return dict(hd_connect())["ok"] as? Bool == true
    }

    static func grant(path: String) -> NSDictionary? {
        hd_grant_path(canonicalPath(path) as NSString)
    }

    static func status(path: String) -> [AnyHashable: Any] {
        hd_status(canonicalPath(path) as NSString) as? [AnyHashable: Any] ?? [:]
    }

    static func list(path: String) -> [AnyHashable: Any] {
        hd_list(canonicalPath(path) as NSString) as? [AnyHashable: Any] ?? [:]
    }

    static func read(path: String, offset: UInt64 = 0,
                     maxBytes: UInt64 = 1 << 20) -> [AnyHashable: Any] {
        hd_read(canonicalPath(path) as NSString, offset, maxBytes) as? [AnyHashable: Any] ?? [:]
    }

    static func identity() -> [AnyHashable: Any] {
        hd_identity() as? [AnyHashable: Any] ?? [:]
    }

    static func fidGrant(path: String) -> [AnyHashable: Any] {
        hd_fid_grant(canonicalPath(path) as NSString) as? [AnyHashable: Any] ?? [:]
    }

    static func photosGrant(path: String) -> [AnyHashable: Any] {
        hd_photos_grant(canonicalPath(path) as NSString) as? [AnyHashable: Any] ?? [:]
    }

    // MARK: - Reachability

    /// Roots Hotd0g can read and write, per upstream's README: anything
    /// mobile-owned below these (Keychain, TCC and live Health excluded).
    private static let reachableRoots = [
        "/private/var/mobile/Library",
        "/private/var/mobile/Media",
        "/private/var/mobile/Containers",
    ]

    /// Human-readable reach, for concise errors and UI notes.
    static let reachableRootDescription =
        "/var/mobile/Library, /var/mobile/Media and /var/mobile/Containers"

    /// Normalize the `/var` vs `/private/var` spellings used across the backup
    /// domains so membership checks and grant targets agree.
    static func canonicalPath(_ path: String) -> String {
        var standardized = URL(fileURLWithPath: path).standardizedFileURL.path
        if standardized == "/var" {
            standardized = "/private/var"
        } else if standardized.hasPrefix("/var/") {
            standardized = "/private" + standardized
        }
        while standardized.count > 1 && standardized.hasSuffix("/") {
            standardized.removeLast()
        }
        return standardized
    }

    /// Whether `path` is under one of the three mobile roots Hotd0g reaches.
    static func isReachable(path: String) -> Bool {
        let canonical = canonicalPath(path)
        return reachableRoots.contains { canonical == $0 || canonical.hasPrefix($0 + "/") }
    }

    /// Group label for a path Hotd0g cannot reach, used to keep error output
    /// short instead of printing one line per file.
    static func unreachableArea(path: String) -> String {
        let canonical = canonicalPath(path)
        let areas: [(prefix: String, label: String)] = [
            ("/private/var/Managed Preferences", "Managed Preferences"),
            ("/private/var/db", "/var/db"),
            ("/private/var/preferences", "/var/preferences"),
            ("/private/var/containers", "/var/containers system groups"),
            ("/private/var/root", "/var/root"),
            ("/private/var/MobileDevice", "/var/MobileDevice"),
        ]
        for area in areas where canonical == area.prefix
            || canonical.hasPrefix(area.prefix + "/") {
            return area.label
        }
        return "outside Hotd0g's mobile roots"
    }

    /// Count unreachable paths by area, e.g. "Managed Preferences: 12, /var/db: 1".
    static func unreachableSummary(_ paths: [String]) -> String {
        var counts: [String: Int] = [:]
        for path in paths where !isReachable(path: path) {
            counts[unreachableArea(path: path), default: 0] += 1
        }
        let unreachable = counts.keys.sorted()
            .map { "\($0): \(counts[$0] ?? 0)" }
        return unreachable.joined(separator: ", ")
    }

    /// Whether Hotd0g cannot deliver the file at `path`, so the user must use
    /// the full protective backup instead.
    ///
    /// Managed Preferences are rewritten into their HomeDomain mirror by the
    /// compiler on iOS 27; when that mirror is one of the preference files the
    /// provider refuses, the tweak is still unavailable to Hotd0g.
    static func requiresFullBackup(path: String, deviceVersion: String) -> Bool {
        let canonical = canonicalPath(path)
        if isReachable(path: canonical) {
            return refusedHomeDomainFiles.contains(canonical)
        }
        if canonical.hasPrefix("/private/var/Managed Preferences/"),
           (TweakVersion.compare(deviceVersion, "27") ?? -1) >= 0 {
            let varPath = String(canonical.dropFirst("/private".count))
            if let mirror = TweakDomainMap.managedPreferenceMirror(varPath) {
                let mirrorCanonical = canonicalPath("/var/mobile/" + mirror)
                return refusedHomeDomainFiles.contains(mirrorCanonical)
            }
        }
        return true
    }

    /// Whether a tweak's compiled output needs a full protective backup under
    /// Hotd0g. Specs with no file location (research-only rows) write nothing.
    static func requiresFullBackup(for spec: TweakSpec, deviceVersion: String) -> Bool {
        let path = spec.location.rawValue
        guard !path.isEmpty else { return false }
        return requiresFullBackup(path: path, deviceVersion: deviceVersion)
    }

    /// Drop a ManagedPreferencesDomain payload when the same run also carries
    /// its HomeDomain mirror. Hotd0g writes the mirror and cannot reach the
    /// managed file, so counting the raw copy as skipped would turn a complete
    /// apply into a false partial-failure warning.
    static func payloadsForWrite(_ payloads: [TweakPayload]) -> [TweakPayload] {
        let keys = Set(payloads.map { "\($0.domain)|\($0.relativePath)" })
        return payloads.filter { payload in
            guard payload.domain == "ManagedPreferencesDomain" else { return true }
            guard let mirror = TweakDomainMap.managedPreferenceMirror(
                "/var/Managed Preferences/" + payload.relativePath) else { return true }
            return !keys.contains("HomeDomain|\(mirror)")
        }
    }

    /// Preferences files in HomeDomain that the provider refuses even by inode.
    /// LocalStorage `fid(file)` returns NSPOSIXErrorDomain 1 for these on iOS
    /// 27.3, and `fid(parent)` is refused for `/var/mobile/Library/Preferences`
    /// as well. Keeping the list explicit lets the UI warn before a run instead
    /// of silently dropping the tweak during apply.
    private static let refusedHomeDomainFiles: Set<String> = [
        "/private/var/mobile/Library/Preferences/com.apple.springboard.plist",
        "/private/var/mobile/Library/Preferences/com.apple.UIKit.plist",
        "/private/var/mobile/Library/Preferences/com.apple.Accessibility.plist",
    ]

    // MARK: - Connection / grants

    /// True when the binary carries the TrollStore no-sandbox entitlement, so
    /// every system path is reachable with a plain syscall and hotd0g's XPC
    /// grant dance is unnecessary. Probed once against a directory no sandboxed
    /// app can open and no hotd0g token ever covers, so token order can't fool it.
    static let isUnsandboxed: Bool = {
        let fd = open("/private/var/mobile", O_RDONLY | O_DIRECTORY)
        if fd >= 0 { close(fd); return true }
        return false
    }()

    /// Grant access to `path` and everything beneath it. The shim routes Library
    /// through LocalStorage `fid=` and Media/Containers through Photos traversal.
    static func grant(_ path: String) throws {
        if isUnsandboxed { return }
        let canonical = canonicalPath(path)
        guard !canonical.isEmpty else {
            throw GoldenNuggetError("Hotd0g cannot grant an empty path.")
        }
        try check(dict(hd_grant_path(canonical as NSString)),
                  action: "could not grant access to \(canonical)")
    }

    // MARK: - File I/O

    private static func readDirect(_ path: String) throws -> Data? {
        let fd = open(path, O_RDONLY)
        if fd < 0 {
            if errno == ENOENT { return nil }
            throw GoldenNuggetError("Hotd0g could not open \(path): \(errnoDescription(errno))")
        }
        defer { close(fd) }
        var out = Data()
        var buffer = [UInt8](repeating: 0, count: 16384)
        while true {
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count > 0 {
                out.append(contentsOf: buffer[0..<count])
            } else if count == 0 {
                break
            } else {
                throw GoldenNuggetError("Hotd0g could not read \(path): \(errnoDescription(errno))")
            }
        }
        return out
    }

    /// Reads a whole file, or nil when it does not exist.
    static func readOptional(_ path: String) throws -> Data? {
        let canonical = canonicalPath(path)
        if isUnsandboxed { return try readDirect(canonical) }
        let result = dict(hd_read_file(canonical as NSString))
        if result["ok"] as? Bool == true { return result["data"] as? Data ?? Data() }
        if let code = result["errnoValue"] as? NSNumber, code.int32Value == ENOENT {
            return nil
        }
        try check(result, action: "could not read \(canonical)")
        return nil
    }

    private static func writeAll(_ fd: Int32, _ data: Data, path: String) throws {
        var failureCode: Int32 = 0
        data.withUnsafeBytes { raw in
            var remaining = raw.count
            var base = raw.baseAddress
            while remaining > 0 {
                let count = Darwin.write(fd, base, remaining)
                if count <= 0 {
                    failureCode = count < 0 ? errno : EIO
                    break
                }
                remaining -= count
                base = base?.advanced(by: count)
            }
        }
        if failureCode != 0 {
            throw GoldenNuggetError(
                "Hotd0g could not write \(path): \(errnoDescription(failureCode))")
        }
    }

    /// Writes in place. The file must already exist (open without O_CREAT).
    static func write(_ path: String, _ data: Data) throws {
        let canonical = canonicalPath(path)
        if isUnsandboxed {
            let fd = open(canonical, O_WRONLY | O_TRUNC)
            guard fd >= 0 else {
                throw GoldenNuggetError(
                    "Hotd0g could not open \(canonical): \(errnoDescription(errno))")
            }
            defer { close(fd) }
            try writeAll(fd, data, path: canonical)
            fsync(fd)
            return
        }
        try check(dict(hd_write_file(canonical as NSString, data as NSData)),
                  action: "could not write \(canonical)")
    }

    /// Writes, creating the file if needed: grant the parent directory, then
    /// open with O_CREAT. The consumed sandbox extension is process-wide, so the
    /// Darwin open here sees the same access the shim's own writes do.
    static func writeCreating(_ path: String, _ data: Data) throws {
        let canonical = canonicalPath(path)
        let dir = (canonical as NSString).deletingLastPathComponent
        try grant(dir)
        try openWriteCreate(canonical, data, regrantDir: dir)
    }

    private static func openWriteCreate(_ path: String, _ data: Data,
                                        regrantDir dir: String) throws {
        var fd = open(path, O_CREAT | O_WRONLY | O_TRUNC, 0o644)
        if fd < 0, errno == EACCES || errno == EPERM {
            try grant(dir)
            fd = open(path, O_CREAT | O_WRONLY | O_TRUNC, 0o644)
        }
        guard fd >= 0 else {
            throw GoldenNuggetError(
                "Hotd0g could not open \(path): \(errnoDescription(errno))")
        }
        defer { close(fd) }
        try writeAll(fd, data, path: path)
        fsync(fd)
    }

    /// Removes a file after granting its parent directory.
    static func remove(_ path: String) throws {
        let canonical = canonicalPath(path)
        let dir = (canonical as NSString).deletingLastPathComponent
        try? grant(dir)
        if unlink(canonical) != 0, errno != ENOENT {
            let firstError = errno
            try? grant(dir)
            if unlink(canonical) != 0, errno != ENOENT {
                throw GoldenNuggetError(
                    "Hotd0g could not remove \(canonical): "
                    + errnoDescription(firstError))
            }
        }
    }

    /// Grants access to the nearest existing ancestor and creates `path`
    /// (including intermediate directories).
    static func ensureDirectory(_ path: String) throws {
        let norm = canonicalPath(path)
        var probe = norm
        while probe.count > 1 {
            var st = stat()
            if stat(probe, &st) == 0 {
                try? grant(probe)
                break
            }
            let parent = (probe as NSString).deletingLastPathComponent
            if parent == probe { break }
            try? grant(parent)
            probe = parent
        }
        try? grant("/private/var/mobile/Library")

        let components = norm.split(separator: "/").map(String.init)
        var current = ""
        for component in components {
            current += "/" + component
            var st = stat()
            if stat(current, &st) == 0 { continue }
            if mkdir(current, 0o755) != 0 && errno != EEXIST {
                let parent = (current as NSString).deletingLastPathComponent
                try? grant(parent)
                if mkdir(current, 0o755) != 0 && errno != EEXIST {
                    throw GoldenNuggetError(
                        "Hotd0g could not create directory "
                        + "\((current as NSString).lastPathComponent): "
                        + errnoDescription(errno))
                }
            }
        }
    }

    static func fileExists(_ path: String) -> Bool {
        let norm = canonicalPath(path)
        let dir = (norm as NSString).deletingLastPathComponent
        try? grant(dir)
        var st = stat()
        if stat(norm, &st) == 0 { return true }
        try? grant("/private/var/mobile/Library")
        return stat(norm, &st) == 0
    }

    static func modificationDate(_ path: String) -> Date? {
        let norm = canonicalPath(path)
        let dir = (norm as NSString).deletingLastPathComponent
        try? grant(dir)
        var st = stat()
        if stat(norm, &st) != 0 {
            try? grant("/private/var/mobile/Library")
            guard stat(norm, &st) == 0 else { return nil }
        }
        let seconds = TimeInterval(st.st_mtimespec.tv_sec)
            + TimeInterval(st.st_mtimespec.tv_nsec) / 1_000_000_000
        return Date(timeIntervalSince1970: seconds)
    }

    static func listDirectory(_ path: String) -> [String] {
        let norm = canonicalPath(path)
        try? grant(norm)
        var dp = opendir(norm)
        if dp == nil {
            try? grant((norm as NSString).deletingLastPathComponent)
            try? grant("/private/var/mobile/Library")
            dp = opendir(norm)
        }
        guard let dirp = dp else { return [] }
        defer { closedir(dirp) }
        var out: [String] = []
        while let entry = readdir(dirp) {
            let name = withUnsafePointer(to: entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self,
                                     capacity: Int(entry.pointee.d_namlen) + 1) {
                    String(cString: $0)
                }
            }
            if name != "." && name != ".." {
                out.append(name)
            }
        }
        return out.sorted()
    }

    // MARK: - Immutable flag / diagnostics

    static func isLocked(_ path: String) -> Bool? {
        let result = dict(hd_file_flags(canonicalPath(path) as NSString))
        guard result["ok"] as? Bool == true else { return nil }
        return (result["locked"] as? NSNumber)?.boolValue
    }

    static func setLocked(_ path: String, _ locked: Bool) throws {
        let result = dict(hd_set_file_locked(canonicalPath(path) as NSString, locked))
        try check(result, action: "could not update the lock on \(canonicalPath(path))")
    }

    static func signingSummary() -> String {
        dict(hd_signing_info())["summary"] as? String ?? "unknown"
    }

    /// True when the signature's application-identifier belongs to another app.
    /// siriactionsd refuses such clients with 4097 on the first message, which
    /// looks like a permission bug but is really a signing-profile mismatch.
    static func bundleMismatch() -> Bool {
        (dict(hd_signing_info())["bundleMismatch"] as? NSNumber)?.boolValue ?? false
    }

    // MARK: - GoldenNugget async helpers

    /// List a device directory after granting it through Hotd0g.
    static func listDirectory(path: String) async throws -> [[String: Any]] {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[[String: Any]], Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                autoreleasepool {
                    let work: () throws -> [[String: Any]] = {
                        let canonical = canonicalPath(path)
                        guard isReachable(path: canonical) else {
                            throw GoldenNuggetError(
                                "Hotd0g cannot list \(canonical): it only reaches "
                                + reachableRootDescription + ".")
                        }
                        do {
                            try grant(canonical)
                        } catch {
                            throw GoldenNuggetError(
                                "Hotd0g could not grant \(canonical): \(error.localizedDescription)")
                        }
                        let raw = dict(hd_list(canonical as NSString))
                        guard (raw["ok"] as? Bool) ?? false else {
                            let errno = raw["errnoValue"] ?? "?"
                            throw GoldenNuggetError(
                                "Hotd0g could not list \(canonical) (errno \(errno)).")
                        }
                        let rawEntries = (raw["entries"] as? [Any]) ?? []
                        return rawEntries.map { stringKeyedDictionary($0) }
                    }
                    do {
                        cont.resume(returning: try work())
                    } catch {
                        cont.resume(throwing: error)
                    }
                }
            }
        }
    }

    /// Resolve an installed app's Data container by bundle identifier.
    ///
    /// Hotd0g has no installation_proxy lookup, so this grants the Application
    /// containers directory once and reads each child's container metadata
    /// plist (`MCMMetadataIdentifier`). The UUID changes on reinstall and OS
    /// updates, which is why callers cache this only opportunistically.
    static func appContainer(bundleID: String) async throws -> String {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                autoreleasepool {
                    let work: () throws -> String = {
                        let root = "/private/var/mobile/Containers/Data/Application"
                        do {
                            try grant(root)
                        } catch {
                            throw GoldenNuggetError(
                                "Hotd0g could not grant \(root): \(error.localizedDescription). "
                                + "This iOS build no longer lets Hotd0g reach other apps' containers; "
                                + "switch PosterBoard to \"Protective backup\" mode.", reportable: false)
                        }
                        let raw = dict(hd_list(root as NSString))
                        guard (raw["ok"] as? Bool) ?? false else {
                            let errno = raw["errnoValue"] ?? "?"
                            throw GoldenNuggetError(
                                "Hotd0g could not list application containers (errno \(errno)).", reportable: false)
                        }
                        let rawEntries = (raw["entries"] as? [Any]) ?? []
                        var containerPaths: [String] = []
                        for rawEntry in rawEntries {
                            let entry = stringKeyedDictionary(rawEntry)
                            guard let childPath = entry["path"] as? String,
                                  ((entry["isDir"] as? Bool) ?? false)
                                    || ((entry["linkIsDir"] as? Bool) ?? false)
                            else { continue }
                            containerPaths.append(childPath)
                        }

                        // First pass: the metadata plist. On iOS versions where the
                        // container manager still writes a readable plist this is
                        // instant and unambiguous. Grant each child container
                        // first — a grant on the Application root does not always
                        // extend to a descendant's own metadata file on 27.x.
                        for childPath in containerPaths {
                            try? grant(childPath)
                            let metadataPath = childPath
                                + "/.com.apple.mobile_container_manager.metadata.plist"
                            let read = dict(hd_read(metadataPath as NSString, 0, 1 << 20))
                            guard (read["ok"] as? Bool) ?? false,
                                  let data = read["data"] as? Data,
                                  let object = try? PropertyListSerialization.propertyList(
                                      from: data, options: [], format: nil),
                                  let plist = object as? [String: Any],
                                  (plist["MCMMetadataIdentifier"] as? String) == bundleID
                            else { continue }
                            return childPath
                        }

                        // Second pass: on iOS 27.2+ the metadata plist (and the
                        // containermanager xattr) can be unreadable even with a
                        // grant. PosterBoard's container is identifiable by its
                        // store directory, which is unique to it, so scan for
                        // that instead of trusting the plist.
                        if bundleID == "com.apple.PosterBoard" {
                            for childPath in containerPaths {
                                try? grant(childPath)
                                let marker = childPath
                                    + "/Library/Application Support/PRBPosterExtensionDataStore"
                                if fileExists(marker) {
                                    return childPath
                                }
                            }
                        }

                        throw GoldenNuggetError(
                            "Hotd0g could not find a data container for \(bundleID) under \(root) "
                            + "(scanned \(containerPaths.count) container(s)).")
                    }
                    do {
                        cont.resume(returning: try work())
                    } catch {
                        cont.resume(throwing: error)
                    }
                }
            }
        }
    }

    /// Convert an Objective-C-bridged dictionary to a String-keyed Swift one.
    private static func stringKeyedDictionary(_ value: Any?) -> [String: Any] {
        guard let dictionary = value as? [AnyHashable: Any] else { return [:] }
        var out: [String: Any] = [:]
        for (key, item) in dictionary {
            if let key = key as? String { out[key] = item }
        }
        return out
    }

    /// Write `data` to `path` through Hotd0g, creating missing parent
    /// directories and the file itself when needed.
    ///
    /// Runs the blocking shim on a GCD queue with an autorelease pool (not the
    /// Swift cooperative executor) to avoid autorelease/lifetime crashes.
    static func write(path: String, data: Data) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                autoreleasepool {
                    let work: () throws -> Void = {
                        let canonical = canonicalPath(path)
                        guard isReachable(path: canonical) else {
                            throw GoldenNuggetError(
                                "Hotd0g cannot write \(canonical): it only reaches "
                                + reachableRootDescription + ".")
                        }
                        let parent = (canonical as NSString).deletingLastPathComponent
                        do {
                            try writeCreating(canonical, data)
                        } catch {
                            // The target directory can be absent on a clean
                            // device (SpringBoard on first status-bar override,
                            // for example). Create it through the granted
                            // Library/ancestor token and retry once.
                            let lower = error.localizedDescription.lowercased()
                            if lower.contains("no such file") || lower.contains("errno 2") {
                                try ensureDirectory(parent)
                                try writeCreating(canonical, data)
                            } else {
                                throw error
                            }
                        }
                    }
                    do {
                        cont.resume(returning: try work())
                    } catch {
                        cont.resume(throwing: error)
                    }
                }
            }
        }
    }

    /// Create a device directory (and any missing ancestors) through Hotd0g.
    static func ensureDirectory(path: String) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                autoreleasepool {
                    do {
                        try ensureDirectory(canonicalPath(path))
                        cont.resume()
                    } catch {
                        cont.resume(throwing: error)
                    }
                }
            }
        }
    }

    /// Read a whole file through Hotd0g; nil when it does not exist.
    static func readData(path: String) async throws -> Data? {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data?, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                autoreleasepool {
                    do {
                        cont.resume(returning: try readOptional(canonicalPath(path)))
                    } catch {
                        cont.resume(throwing: error)
                    }
                }
            }
        }
    }

    /// Recursively write a local directory into `targetDirectory` using Hotd0g.
    ///
    /// One directory grant covers the whole tree: the extension is consumed on
    /// the target (or its nearest existing ancestor when the target does not
    /// exist yet), then every subdirectory is created and every file written in
    /// process. Set `createTarget` to false for cache locations that should only
    /// be updated when the device already has them.
    ///
    /// - Returns: the number of files written; 0 when `createTarget` is false
    ///   and the target directory does not exist.
    @discardableResult
    static func writeDirectory(sourceDirectory: String,
                               targetDirectory: String,
                               createTarget: Bool = true) async throws -> Int {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Int, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                autoreleasepool {
                    let work: () throws -> Int = {
                        let fm = FileManager.default
                        let sourceRoot = URL(fileURLWithPath: sourceDirectory).standardizedFileURL
                        let targetPath = canonicalPath(targetDirectory)
                        let targetURL = URL(fileURLWithPath: targetPath, isDirectory: true)
                        guard isReachable(path: targetPath) else {
                            throw GoldenNuggetError(
                                "Hotd0g cannot write \(targetPath): it only reaches "
                                + reachableRootDescription + ".")
                        }
                        guard fm.fileExists(atPath: sourceRoot.path) else {
                            throw GoldenNuggetError(
                                "Local directory \(sourceRoot.path) does not exist.")
                        }

                        var directories: [String] = []
                        var files: [(relative: String, url: URL)] = []
                        let keys: [URLResourceKey] = [
                            .isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey,
                        ]
                        guard let walker = fm.enumerator(at: sourceRoot,
                                                         includingPropertiesForKeys: keys,
                                                         options: []) else {
                            throw GoldenNuggetError("Could not read \(sourceRoot.path).")
                        }
                        while let url = walker.nextObject() as? URL {
                            let values = try? url.resourceValues(forKeys: Set(keys))
                            if values?.isSymbolicLink == true { continue }
                            let relative: String
                            if url.path.hasPrefix(sourceRoot.path + "/") {
                                relative = String(url.path.dropFirst(sourceRoot.path.count + 1))
                            } else {
                                relative = url.lastPathComponent
                            }
                            guard !relative.isEmpty else { continue }
                            if values?.isDirectory == true {
                                directories.append(relative)
                            } else if values?.isRegularFile == true {
                                files.append((relative, url))
                            }
                        }

                        if !createTarget && !fileExists(targetPath) { return 0 }
                        if createTarget {
                            try ensureDirectory(targetPath)
                        }
                        // Grant the target (or its ancestor when it was just
                        // created) so the directory token covers descendants.
                        do {
                            try grant(targetPath)
                        } catch {
                            throw GoldenNuggetError(
                                "Hotd0g could not grant \(targetPath): "
                                + error.localizedDescription)
                        }

                        var isDirectory: ObjCBool = false
                        let exists = fm.fileExists(atPath: targetPath, isDirectory: &isDirectory)
                        if exists && !isDirectory.boolValue {
                            throw GoldenNuggetError(
                                "Hotd0g target \(targetPath) exists and is not a directory.")
                        }
                        if !exists {
                            try fm.createDirectory(at: targetURL,
                                                   withIntermediateDirectories: true)
                        }

                        for relative in directories {
                            let destination = targetURL.appendingPathComponent(
                                relative, isDirectory: true)
                            if !fm.fileExists(atPath: destination.path) {
                                do {
                                    try fm.createDirectory(at: destination,
                                                           withIntermediateDirectories: true)
                                } catch {
                                    try? grant(destination.deletingLastPathComponent().path)
                                    try fm.createDirectory(at: destination,
                                                           withIntermediateDirectories: true)
                                }
                            }
                        }

                        var written = 0
                        for file in files {
                            let destination = targetURL.appendingPathComponent(file.relative)
                            let parent = destination.deletingLastPathComponent()
                            if !fm.fileExists(atPath: parent.path) {
                                try? fm.createDirectory(at: parent,
                                                        withIntermediateDirectories: true)
                            }
                            let data = try Data(contentsOf: file.url)
                            do {
                                // In-place write: O_CREAT/O_TRUNC under the
                                // granted directory extension, not Foundation's
                                // atomic temp-file + rename.
                                try data.write(to: destination, options: [])
                            } catch {
                                try? grant(parent.path)
                                try? fm.createDirectory(at: parent,
                                                        withIntermediateDirectories: true)
                                do {
                                    try data.write(to: destination, options: [])
                                } catch {
                                    throw GoldenNuggetError(
                                        "Hotd0g write failed for \(destination.path): "
                                        + error.localizedDescription)
                                }
                            }
                            written += 1
                        }
                        return written
                    }
                    do {
                        cont.resume(returning: try work())
                    } catch {
                        cont.resume(throwing: error)
                    }
                }
            }
        }
    }

    /// Respring the userspace through NeoSpring. No tunnel or pairing record is
    /// needed; the caller must be in the foreground with a window to attach to.
    static func respring() async throws {
        let attached = await MainActor.run { NeoSpring.trigger() }
        guard attached else {
            throw GoldenNuggetError("There is no window to respring from. Leave the app in the "
                + "foreground and run it again.")
        }
        try? await Task.sleep(for: .milliseconds(800))
    }
}

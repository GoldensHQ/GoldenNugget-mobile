import Foundation
import Combine

/// Home-screen icon theming through HomeDomain WebClips.
///
/// A port of desktop's `src/tweaks/icon_themes/` (`icon_theme.py`,
/// `icon_themes_tweak.py`) and the page that edits it
/// (`src/gui/ios/icon_themes.py`). The real app icons are never touched: for
/// every themed app a WebClip folder
/// `Library/WebClips/Cowabunga_<bundleID>,<displayName>.webclip` is written into
/// the protective backup, holding an `Info.plist` whose
/// `ApplicationBundleIdentifier` points at the real app bundle id (so tapping
/// the replaced icon launches the app directly, with no "open in Safari"
/// banner) and an `icon.png`. Because the folders are ordinary HomeDomain
/// file entries they ride the same restore path as every other tweak file.
///
/// The desktop keeps the themed list on the `IconThemesTweak` object and the
/// PNGs in a persistent `IconThemes` folder, because a preset may reference an
/// icon long after the picker that produced it is gone. This port keeps both in
/// `IconThemesStore`, which is the same split with the list made durable too:
/// the app can be relaunched between picking icons and pressing Apply.
struct IconTheme: Identifiable, Equatable {
    /// The REAL app bundle id (e.g. `com.instagram.instagram`); the WebClip's
    /// `ApplicationBundleIdentifier` points at it.
    let bundleID: String
    /// The label under the icon. Empty hides the label entirely, matching
    /// Cowabunga's `nameToDisplay: ""`.
    var displayName: String
    /// The PNG in the persistent store (never the original picker location).
    var iconPath: String

    var id: String { bundleID }

    init(bundleID: String, displayName: String = "", iconPath: String = "") {
        self.bundleID = bundleID
        self.displayName = displayName
        self.iconPath = iconPath
    }

    /// A preset/store entry. The keys are desktop's (`preset_manager.py`'s
    /// `_serialize_tweak` writes exactly `bundle_id`, `display_name`,
    /// `icon_path`), so one dictionary shape serves the local index, the
    /// preset document and the portable-preset asset resolver.
    init?(dictionary: [String: Any]) {
        guard let bundleID = dictionary["bundle_id"] as? String, !bundleID.isEmpty else { return nil }
        self.bundleID = bundleID
        self.displayName = dictionary["display_name"] as? String ?? ""
        self.iconPath = dictionary["icon_path"] as? String ?? ""
    }

    var dictionary: [String: Any] {
        ["bundle_id": bundleID, "display_name": displayName, "icon_path": iconPath]
    }

    /// `preference_validation.valid_bundle_identifier`: the desktop's pattern is
    /// `(?:[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+)?` and is applied with
    /// `re.fullmatch`, so an empty string is technically accepted there. The
    /// same quirk is kept here for imported data; the editor refuses empty
    /// input before it ever reaches this check.
    static func isValidBundleIdentifier(_ value: String) -> Bool {
        guard value.count <= 255 else { return false }
        if value.isEmpty { return true }
        return value.range(of: "^[A-Za-z0-9-]+(?:\\.[A-Za-z0-9-]+)+$",
                           options: .regularExpression) != nil
    }

    /// Commas break the WebClip folder name (it is one comma-separated string)
    /// and path separators would break the restore path.
    static func sanitizeDisplayName(_ name: String) -> String {
        String(name.map { ",/".contains($0) ? " " : $0 })
    }

    /// `Library/WebClips/Cowabunga_<bundleID>,<displayName>.webclip`, relative
    /// to the HomeDomain root.
    static func webClipFolder(bundleID: String, displayName: String) -> String {
        "Library/WebClips/Cowabunga_\(bundleID),\(sanitizeDisplayName(displayName)).webclip"
    }

    /// Whether a queued reset path is a WebClip inside the HomeDomain tree.
    ///
    /// The queue is persisted in Documents (and the Files app can edit it), so
    /// it is treated as untrusted input before it becomes a restore path: a
    /// `..` component or a path outside `Library/WebClips` must never reach the
    /// manifest.
    static func isSafeWebClipPath(_ path: String) -> Bool {
        path.hasPrefix("Library/WebClips/")
            && !path.split(separator: "/", omittingEmptySubsequences: false).contains("..")
    }

    /// Cowabunga's `makeInfoPlist`, key for key.
    static func webClipPlist(bundleID: String, displayName: String) -> Data? {
        let info: [String: Any] = [
            "ApplicationBundleIdentifier": bundleID,
            "ApplicationBundleVersion": 1,
            "ClassicMode": false,
            "ConfigurationIsManaged": false,
            "ContentMode": "UIWebClipContentModeRecommended",
            "FullScreen": true,
            "IconIsPrecomposed": false,
            "IconIsScreenShotBased": false,
            "IgnoreManifestScope": false,
            "IsAppClip": false,
            "Orientations": 0,
            "ScenelessBackgroundLaunch": false,
            "Title": displayName,
            "WebClipStatusBarStyle": "UIWebClipStatusBarStyleDefault",
            "RemovalDisallowed": false,
        ]
        return try? PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
    }
}

/// The files one icon-themes selection delivers, and what it could not.
struct IconThemesDelivery {
    var payloads: [TweakPayload] = []
    /// Bundle ids dropped because the id was invalid or the icon was gone.
    var skipped: [String] = []

    var isEmpty: Bool { payloads.isEmpty }
}

/// A value snapshot of what the Icon Themes page has assembled.
///
/// The engine takes this rather than the store itself so a run works on what
/// was on screen when Apply was pressed, the same way the tweak, status-bar and
/// template selections are snapshotted.
struct IconThemesSelection {
    var themes: [IconTheme] = []
    /// WebClip folders a Reset wants removed from the device. Persisted by the
    /// store until an apply succeeds, unlike desktop's in-memory list: a reset
    /// that a relaunch forgot would silently leave the themed icons installed.
    var resetFolders: [String] = []

    var isActive: Bool { !themes.isEmpty || !resetFolders.isEmpty }

    var describe: String {
        if !resetFolders.isEmpty { return "reset \(resetFolders.count) WebClip(s)" }
        return themes.isEmpty ? "nothing" : "\(themes.count) app(s)"
    }

    /// The reference's `IconThemesTweak.apply_tweak`
    /// (`icon_themes_tweak.py:246`), producing backup payloads instead of
    /// `FileToRestore`s.
    ///
    /// The reset branch returns before the themes are looked at, exactly like
    /// the reference: a pending reset is a one-way wipe of what was applied
    /// before. The note under `Library/WebClips` records the themed bundle ids
    /// so a later reset knows what was installed even after the local list is
    /// gone.
    ///
    /// One deliberate difference: the reference appends a theme's `Info.plist`
    /// before it discovers the icon is missing, which leaves a WebClip that
    /// cannot draw. This port looks for the icon first and skips the whole
    /// theme, so a half-written WebClip never reaches the device.
    func delivery() -> IconThemesDelivery {
        var out = IconThemesDelivery()
        let resetFolders = resetFolders.filter(IconTheme.isSafeWebClipPath)
        if !resetFolders.isEmpty {
            for folder in resetFolders {
                out.payloads.append(TweakPayload(domain: "HomeDomain",
                                                 relativePath: folder,
                                                 contents: Data()))
            }
            out.payloads.append(TweakPayload(domain: "HomeDomain",
                                             relativePath: "Library/WebClips/note",
                                             contents: Data()))
            return out
        }

        var themed: [String] = []
        for theme in themes {
            guard IconTheme.isValidBundleIdentifier(theme.bundleID) else {
                out.skipped.append(theme.bundleID)
                continue
            }
            guard let icon = try? Data(contentsOf: URL(fileURLWithPath: theme.iconPath)) else {
                out.skipped.append(theme.bundleID)
                continue
            }
            let displayName = IconTheme.sanitizeDisplayName(theme.displayName)
            guard let plist = IconTheme.webClipPlist(bundleID: theme.bundleID,
                                                    displayName: displayName) else {
                out.skipped.append(theme.bundleID)
                continue
            }
            let folder = IconTheme.webClipFolder(bundleID: theme.bundleID,
                                                 displayName: displayName)
            out.payloads.append(TweakPayload(domain: "HomeDomain",
                                             relativePath: "\(folder)/Info.plist",
                                             contents: plist))
            out.payloads.append(TweakPayload(domain: "HomeDomain",
                                             relativePath: "\(folder)/icon.png",
                                             contents: icon))
            themed.append(theme.bundleID)
        }
        if !themed.isEmpty {
            let note = themed.joined(separator: "\n") + "\n"
            out.payloads.append(TweakPayload(domain: "HomeDomain",
                                             relativePath: "Library/WebClips/note",
                                             contents: Data(note.utf8)))
        }
        return out
    }
}

/// One icon found in an icon pack.
struct IconPackEntry: Equatable {
    let bundleID: String
    let url: URL
}

/// What importing a pack did.
struct IconPackImport {
    let sourceName: String
    var added = 0
    var skipped: [String] = []
}

/// The Icon Themes selection and its persistent icon store.
///
/// The desktop splits this between the `IconThemesTweak` object (the ordered
/// theme list) and `persistent_themes_dir()` (the PNGs). Both live here because
/// this app has no in-memory tweak registry: the page, the preset importer and
/// the engine's compile each read the same store, and the list has to survive a
/// relaunch between picking icons and applying them.
///
/// The index is `Documents/IconThemes/themes.json`; the icons are siblings
/// named after the sanitized bundle id, exactly like the desktop store.
final class IconThemesStore: ObservableObject {
    static let shared = IconThemesStore()

    /// Insertion-ordered, keyed by bundle id: adding an existing app replaces
    /// its entry and moves it to the end, like the reference's `OrderedDict`.
    @Published private(set) var themes: [IconTheme] = []
    /// The WebClip folders a Reset has queued for the next apply.
    @Published private(set) var pendingResetFolders: [String] = []

    static var directory: URL { AppPaths.iconThemesDirectory }
    static var indexURL: URL { directory.appendingPathComponent("themes.json") }

    private init() {
        load()
    }

    var selection: IconThemesSelection {
        IconThemesSelection(themes: themes, resetFolders: pendingResetFolders)
    }

    var isActive: Bool { !themes.isEmpty || !pendingResetFolders.isEmpty }

    // MARK: - Persistence

    /// Read the index. Best-effort: a corrupt file is a first run, not a crash
    /// on launch, and the PNGs stay usable through a pack re-import.
    private func load() {
        guard let data = try? Data(contentsOf: Self.indexURL),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }
        themes = (root["themes"] as? [[String: Any]] ?? []).compactMap(IconTheme.init(dictionary:))
        pendingResetFolders = (root["reset_webclip_folders"] as? [String] ?? [])
            .filter(IconTheme.isSafeWebClipPath)
    }

    private func persist() {
        let root: [String: Any] = [
            "themes": themes.map(\.dictionary),
            "reset_webclip_folders": pendingResetFolders,
        ]
        do {
            try FileManager.default.createDirectory(at: Self.directory,
                                                    withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: root,
                                                  options: [.prettyPrinted, .sortedKeys])
            try data.write(to: Self.indexURL, options: .atomic)
        } catch {
            // The in-memory selection still applies this run; the file is what
            // the next launch reads, and the page's own log stays quiet about
            // it like the reference's best-effort store writes.
        }
    }

    // MARK: - Editing

    /// Copy a picked image into the store and theme `bundleID` with it.
    @discardableResult
    func add(bundleID: String, displayName: String, iconData: Data) throws -> IconTheme {
        let bundleID = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bundleID.isEmpty, IconTheme.isValidBundleIdentifier(bundleID) else {
            throw GoldenNuggetError("Enter a valid app bundle identifier, like com.apple.mobilesafari.")
        }
        guard !iconData.isEmpty else { throw GoldenNuggetError("The chosen icon file is empty.") }
        let path = try storeIcon(iconData, bundleID: bundleID)
        let theme = IconTheme(bundleID: bundleID,
                              displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines),
                              iconPath: path.path)
        add(theme)
        return theme
    }

    /// The reference's `store_icon`: write the PNG into the persistent folder
    /// and return its path. The file name is the sanitized bundle id, so a
    /// re-added app replaces its old icon rather than accumulating copies.
    @discardableResult
    func storeIcon(_ data: Data, bundleID: String) throws -> URL {
        try FileManager.default.createDirectory(at: Self.directory,
                                                withIntermediateDirectories: true)
        let safe = String(bundleID.map { $0.isLetter || $0.isNumber || "._-".contains($0) ? $0 : "_" })
        let destination = Self.directory.appendingPathComponent("\(safe).png")
        try data.write(to: destination, options: .atomic)
        return destination
    }

    /// `IconThemesTweak.add_theme`: replace by bundle id and re-append.
    func add(_ theme: IconTheme) {
        themes.removeAll { $0.bundleID == theme.bundleID }
        themes.append(theme)
        persist()
    }

    func updateDisplayName(_ name: String, for bundleID: String) {
        guard let index = themes.firstIndex(where: { $0.bundleID == bundleID }) else { return }
        themes[index].displayName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        persist()
    }

    func remove(bundleID: String) {
        themes.removeAll { $0.bundleID == bundleID }
        persist()
    }

    /// Queue every installed WebClip for removal, then empty the list.
    ///
    /// The folders are remembered across launches (see `pendingResetFolders`)
    /// and consumed by `clearPendingReset()` only after a successful apply.
    func resetAll() {
        for theme in themes where IconTheme.isValidBundleIdentifier(theme.bundleID) {
            let folder = IconTheme.webClipFolder(bundleID: theme.bundleID,
                                                 displayName: theme.displayName)
            if !pendingResetFolders.contains(folder) { pendingResetFolders.append(folder) }
        }
        themes.removeAll()
        persist()
    }

    /// The reset reached the device: forget it.
    func clearPendingReset() {
        guard !pendingResetFolders.isEmpty else { return }
        pendingResetFolders.removeAll()
        persist()
    }

    // MARK: - Presets

    /// Restore a preset's `IconThemes` entry (`themes` array).
    ///
    /// Mirrors `PresetManager._apply_icon_themes`: entries without a bundle id
    /// are dropped, a missing icon file fails the entry, and the resulting list
    /// replaces the current one. All icons are validated and copied before the
    /// list is assigned, so a bad entry cannot leave a half-imported selection
    /// (the desktop gets the same all-or-nothing behaviour from its preset
    /// transaction).
    @discardableResult
    func applyPreset(themes raw: [[String: Any]]) throws -> Int {
        var imported: [IconTheme] = []
        for entry in raw {
            guard let theme = IconTheme(dictionary: entry) else { continue }
            let source = URL(fileURLWithPath: theme.iconPath)
            guard !theme.iconPath.isEmpty,
                  FileManager.default.fileExists(atPath: source.path) else {
                throw GoldenNuggetError("Icon not found: \(theme.iconPath)")
            }
            let data = try Data(contentsOf: source)
            let stored = try storeIcon(data, bundleID: theme.bundleID)
            var copy = theme
            copy.iconPath = stored.path
            imported.append(copy)
        }
        themes = imported
        persist()
        return imported.count
    }

    // MARK: - Icon packs

    /// Import every icon in a folder or ZIP, the reference's
    /// `import_pack` / `import_pack_zip`.
    func importPack(from url: URL) throws -> IconPackImport {
        let name = url.lastPathComponent
        let folder: URL
        var temporary: URL?
        defer { if let temporary { try? FileManager.default.removeItem(at: temporary) } }

        let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
        if isDirectory {
            folder = url
        } else {
            let extract = FileManager.default.temporaryDirectory
                .appendingPathComponent("icontheme-pack-\(UUID().uuidString)", isDirectory: true)
            try LocalArchive.extractZip(archiveURL: url, to: extract,
                                        maxEntries: 20_000,
                                        maxUncompressedBytes: 512 * 1024 * 1024)
            temporary = extract
            folder = Self.resolveIconFolder(extractRoot: extract,
                                            themeName: url.deletingPathExtension().lastPathComponent)
        }

        var result = IconPackImport(sourceName: name)
        var imported = themes
        for entry in Self.scanIconPack(folder: folder) {
            do {
                let data = try Data(contentsOf: entry.url)
                let path = try storeIcon(data, bundleID: entry.bundleID)
                imported.removeAll { $0.bundleID == entry.bundleID }
                imported.append(IconTheme(bundleID: entry.bundleID, displayName: "",
                                          iconPath: path.path))
                result.added += 1
            } catch {
                result.skipped.append(entry.bundleID)
            }
        }
        if result.added > 0 {
            themes = imported
            persist()
        }
        return result
    }

    /// `IconThemesTweak.scan_icon_pack`: `<bundleID>.png` files, also inside
    /// `2x`/`3x` subfolders (the highest-DPI match wins), ignoring the
    /// `__MACOSX`/dotfile junk real `.theme` archives carry.
    static func scanIconPack(folder: URL) -> [IconPackEntry] {
        let extensions: Set<String> = ["png", "heic", "jpg", "jpeg", "webp"]
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: folder,
                                            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
                                            options: [.skipsHiddenFiles]) else { return [] }
        // bundle id -> (rank, relative-path length, relative path, URL): the
        // reference compares the first three and keeps the URL that won.
        var best: [String: (rank: Int, length: Int, path: String, url: URL)] = [:]
        let rootPath = folder.standardizedFileURL.path
        for case let item as URL in enumerator {
            let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
            if values?.isDirectory == true {
                let name = item.lastPathComponent
                if name.hasPrefix("_") || name == "__MACOSX" { enumerator.skipDescendants() }
                continue
            }
            guard values?.isRegularFile == true else { continue }
            let name = item.lastPathComponent
            guard !name.hasPrefix("."), !name.hasPrefix("._"),
                  extensions.contains(item.pathExtension.lowercased()) else { continue }
            let bundleID = stripIconSuffix(name)
            guard !bundleID.isEmpty else { continue }
            let path = item.standardizedFileURL.path
            let relative = path.hasPrefix(rootPath + "/") ? String(path.dropFirst(rootPath.count + 1)) : name
            let rank = (rank: dpiRank(relative), length: relative.count, path: relative)
            if let previous = best[bundleID],
               !(rank < (previous.rank, previous.length, previous.path)) { continue }
            best[bundleID] = (rank.rank, rank.length, rank.path, item)
        }
        return best.map { IconPackEntry(bundleID: $0.key, url: $0.value.url) }
            .sorted { $0.bundleID < $1.bundleID }
    }

    /// Cowabunga's `appIDFromIcon`: strip `-large`, `@2x`, `@3x`.
    static func stripIconSuffix(_ filename: String) -> String {
        let base = (filename as NSString).deletingPathExtension
        for suffix in ["-large", "@2x", "@3x"] where base.hasSuffix(suffix) {
            return String(base.dropLast(suffix.count))
        }
        return base
    }

    /// Prefer the most detailed icon a pack ships: a flat file beats an `@3x`
    /// subfolder, which beats `@2x`.
    static func dpiRank(_ relativePath: String) -> Int {
        let parts = relativePath.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count > 1 else { return 0 }
        let parent = parts[parts.count - 2].lowercased()
        if parent.contains("3x") { return 1 }
        if parent.contains("2x") { return 2 }
        return 3
    }

    /// `IconThemesTweak.resolve_icon_folder`: find the folder that actually
    /// holds the icons inside an extracted archive.
    ///
    /// The theme name comes from a remote catalog, so it is reduced to one
    /// path component before it is joined onto the extraction root.
    static func resolveIconFolder(extractRoot: URL, themeName: String? = nil) -> URL {
        if var name = themeName, !name.isEmpty,
           !name.contains("/"), !name.contains("\\"), name != ".", name != ".." {
            name = (name as NSString).lastPathComponent
            let named = extractRoot.appendingPathComponent(name, isDirectory: true)
            if (try? named.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                return named
            }
        }
        var best = extractRoot
        var bestCount = Int.max
        let fm = FileManager.default
        if let enumerator = fm.enumerator(at: extractRoot, includingPropertiesForKeys: [.isDirectoryKey],
                                         options: [.skipsHiddenFiles]) {
            for case let item as URL in enumerator {
                guard (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { continue }
                if item.lastPathComponent == "IconBundles" { return item }
                // Python's `len(files)` counts regular files directly in the
                // directory, so subdirectories must not be counted here.
                let contents = (try? fm.contentsOfDirectory(at: item,
                                                           includingPropertiesForKeys: [.isRegularFileKey])) ?? []
                let count = contents.filter {
                    (try? $0.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
                }.count
                if count > 0 && count < bestCount {
                    best = item
                    bestCount = count
                }
            }
        }
        return best
    }
}

import Foundation

/// One downloadable icon pack from the Cowabunga explore repository.
///
/// The port of desktop's `DownloadableTheme`
/// (`src/controllers/icon_themes_api.py`): the repo publishes
/// `icon-themes.json` at its HEAD, each entry pointing at a `.zip` of icons
/// named `<bundleID>[-large|@2x|@3x].png` plus a preview image.
struct DownloadableIconPack: Identifiable, Hashable, Sendable {
    let name: String
    let details: String
    /// The ZIP path, relative to the repository root.
    let url: String
    /// The preview image path, relative to the repository root.
    let preview: String
    let author: String
    let version: String

    /// The URL field is the catalog's own identity, like the wallpaper list's.
    var id: String { url.isEmpty ? name : url }

    var downloadURL: URL? {
        url.isEmpty ? nil : URL(string: IconPackCatalog.base + url)
    }

    var previewURL: URL? {
        preview.isEmpty ? nil : URL(string: IconPackCatalog.base + preview)
    }
}

/// The online icon-pack catalog: fetch, parse and download.
///
/// The reference splits this over `controllers/icon_themes_api.py` (URLs and
/// parsing) and the downloader dialog's `QNetworkAccessManager` calls. Here the
/// transfer is `URLSession`, so the API stays in one place and the sheet is only
/// the UI.
enum IconPackCatalog {
    /// The explore repo serves raw files per branch; `main` is always HEAD.
    static let base = "https://raw.githubusercontent.com/leminlimez/Cowabunga-explore-repo/main/"

    static let catalogURL = URL(string: base + "icon-themes.json")!

    /// A pack's ZIP is at most this large; the store's import preflight is the
    /// second cap on what it may expand to.
    static let maxDownloadBytes = 256 * 1024 * 1024

    /// `parse_catalog`: a JSON array of entries; anything without a name is
    /// dropped rather than failing the whole list.
    static func parse(_ data: Data) throws -> [DownloadableIconPack] {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw GoldenNuggetError("The icon pack catalog is not valid JSON: \(error.localizedDescription)")
        }
        guard let items = object as? [Any] else {
            throw GoldenNuggetError("The icon pack catalog is not a list.")
        }
        var packs: [DownloadableIconPack] = []
        for item in items {
            guard let entry = item as? [String: Any],
                  let name = entry["name"] as? String, !name.isEmpty else { continue }
            // Swift dictionaries have no insertion order, so the contact keys
            // are joined in a stable order (the reference joins its dict's
            // order; the byline is cosmetic either way).
            let contact = (entry["contact"] as? [String: Any]) ?? [:]
            let author = contact.keys.sorted()
                .map { key in text(contact[key]) }
                .filter { !$0.isEmpty }
                .joined(separator: ", ")
            packs.append(DownloadableIconPack(
                name: name,
                details: text(entry["description"]),
                url: text(entry["url"]),
                preview: text(entry["preview"]),
                author: author,
                version: text(entry["version"])))
        }
        return packs
    }

    /// The reference's `str(item.get(key, ""))`: strings stay as they are,
    /// numbers become their text, and null/missing becomes empty.
    private static func text(_ value: Any?) -> String {
        guard let value, !(value is NSNull) else { return "" }
        return value as? String ?? String(describing: value)
    }

    static func fetch() async throws -> [DownloadableIconPack] {
        var request = URLRequest(url: catalogURL)
        request.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw GoldenNuggetError("The icon pack catalog could not be loaded (HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)).")
        }
        return try parse(data)
    }

    /// Download one pack to `directory` and return the ZIP's local URL.
    static func download(_ pack: DownloadableIconPack, to directory: URL) async throws -> URL {
        guard let url = pack.downloadURL else {
            throw GoldenNuggetError("The catalog entry for \"\(pack.name)\" has no download URL.")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 120
        let (temporary, response) = try await URLSession.shared.download(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw GoldenNuggetError("Could not download \"\(pack.name)\" (HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)).")
        }
        let size = (try? temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size > 0, size <= maxDownloadBytes else {
            throw GoldenNuggetError("\"\(pack.name)\" is empty or larger than the import limit.")
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent("\(UUID().uuidString).zip")
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: temporary, to: destination)
        return destination
    }
}

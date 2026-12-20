import Foundation

/// The folder blobswap reuses as its carrier.
///
/// blobswap does not mint its own FileProvider bookmark: it takes one the user
/// picked in Files, rewrites its fpid record to point at the target and asks
/// VoiceShortcuts to resolve it. The bookmark bytes are the only thing the
/// backend needs, so they are stored in `UserDefaults` and handed to the shim
/// at launch; the folder's contents are never read.
enum BlobswapCarrier {
    /// Where the bookmark lives. A bookmark rather than a path: the folder can
    /// move, and a stored path would then silently select the wrong one.
    static let defaultsKey = "BlobswapCarrierBookmark"

    /// The stored bookmark, or nil when none was picked.
    static var bookmark: Data? {
        UserDefaults.standard.data(forKey: defaultsKey)
    }

    /// Display path for the stored bookmark, resolved without touching the
    /// resource. nil when nothing is stored or the bookmark no longer resolves.
    static var path: String? {
        guard let data = bookmark else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [],
                                relativeTo: nil, bookmarkDataIsStale: &stale),
              !stale
        else { return nil }
        return url.path
    }

    /// Whether a stored carrier can still be resolved, i.e. a Hotd0g apply may
    /// start. A stale bookmark is not configured: FileProvider cannot resolve it
    /// any more, so the user has to pick the folder again.
    static var isConfigured: Bool { path != nil }

    /// Hand the stored bookmark to the backend. Called once at launch, before
    /// any grant can run; a no-op when the user never picked a folder.
    ///
    /// A stale bookmark is skipped rather than handed over: FileProvider cannot
    /// resolve it any more, and the user has to pick the folder again.
    static func load() {
        guard let data = bookmark else { return }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [],
                                relativeTo: nil, bookmarkDataIsStale: &stale),
              !stale
        else { return }
        _ = url.startAccessingSecurityScopedResource()
        hd_set_carrier(data as NSData)
    }

    /// Keep a picked folder as the carrier.
    ///
    /// The picker hands back a security-scoped URL, so the bookmark has to be
    /// created while that access is held. Access is deliberately not released
    /// afterwards: blobswap resolves the target through the same process, and
    /// upstream keeps the scope alive for the lifetime of the app as well.
    static func set(url: URL) throws {
        guard url.startAccessingSecurityScopedResource() else {
            throw GoldenNuggetError(
                "The folder could not be opened: \(url.path). Pick it again from On My iPhone.")
        }
        let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil,
                                        relativeTo: nil)
        UserDefaults.standard.set(data, forKey: defaultsKey)
        hd_set_carrier(data as NSData)
    }

    /// Forget the carrier. Grants then fall back to hotd0g's own bookmark.
    static func clear() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
        hd_set_carrier(nil)
    }
}

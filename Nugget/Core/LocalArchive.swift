import Foundation
#if canImport(ZIPFoundation)
import ZIPFoundation
#endif

/// Local archive extraction used by features that write through Hotd0g rather
/// than an FFI extractor.
///
/// The device writes themselves are Hotd0g's job; unpacking a `.tendies` pack or
/// a `.passthm` theme happens entirely on this side first. ZIPFoundation is the
/// app's ZIP reader, matching `TemplateArchive`; the `#else` branch keeps host
/// harnesses without the package compilable rather than shelling out.
enum LocalArchive {
    /// Unpack every safe file and directory entry of a ZIP into `destination`.
    /// `__MACOSX` and `.DS_Store` entries are skipped, and symlinks/escaping
    /// paths are ignored.
    ///
    /// `maxEntries` / `maxUncompressedBytes` are an optional preflight for
    /// callers that unpack something they did not author (an icon pack from a
    /// catalog): the desktop runs the same check in
    /// `archive_safety.checked_members` before extracting a pack. The defaults
    /// keep the existing callers' behaviour unchanged.
    static func extractZip(archiveURL: URL, to destination: URL,
                           maxEntries: Int? = nil,
                           maxUncompressedBytes: UInt64? = nil) throws {
        #if canImport(ZIPFoundation)
        let archive: Archive
        do {
            archive = try Archive(url: archiveURL, accessMode: .read)
        } catch {
            throw GoldenNuggetError("Could not unpack \(archiveURL.lastPathComponent): "
                + error.localizedDescription)
        }
        var entryCount = 0
        var total: UInt64 = 0
        for entry in archive {
            entryCount += 1
            if let maxEntries, entryCount > maxEntries {
                throw GoldenNuggetError("The archive has too many entries to import safely.")
            }
            if let maxUncompressedBytes {
                total += UInt64(max(0, entry.uncompressedSize))
                if total > maxUncompressedBytes {
                    throw GoldenNuggetError("The archive expands beyond the import limit.")
                }
            }
        }
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let base = destination.standardizedFileURL
        for entry in archive {
            let path = entry.path
            if path.contains("__MACOSX") || path.hasSuffix(".DS_Store") { continue }
            guard entry.type != .symlink else { continue }
            guard let target = destinationURL(for: path, under: base) else { continue }
            if entry.type == .directory {
                try? fm.createDirectory(at: target, withIntermediateDirectories: true)
            } else {
                try? fm.createDirectory(at: target.deletingLastPathComponent(),
                                        withIntermediateDirectories: true)
                if fm.fileExists(atPath: target.path) { try? fm.removeItem(at: target) }
                _ = try archive.extract(entry, to: target)
            }
        }
        #else
        throw GoldenNuggetError("ZIP extraction is unavailable in this build.")
        #endif
    }

    /// Unpack a `.passthm` archive flat into `destination`, matching the old
    /// extractor's behaviour: only file entries, named by the entry's last path
    /// component, with directories ignored.
    static func extractPassthm(archiveURL: URL, to destination: URL) throws {
        #if canImport(ZIPFoundation)
        let archive: Archive
        do {
            archive = try Archive(url: archiveURL, accessMode: .read)
        } catch {
            throw GoldenNuggetError("Could not unpack \(archiveURL.lastPathComponent): "
                + error.localizedDescription)
        }
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        for entry in archive {
            guard entry.type != .directory, entry.type != .symlink else { continue }
            let name = (entry.path as NSString).lastPathComponent
            guard !name.isEmpty, name != ".", name != ".." else { continue }
            let target = destination.appendingPathComponent(name)
            if fm.fileExists(atPath: target.path) { try? fm.removeItem(at: target) }
            _ = try archive.extract(entry, to: target)
        }
        #else
        throw GoldenNuggetError("ZIP extraction is unavailable in this build.")
        #endif
    }

    #if canImport(ZIPFoundation)
    private static func destinationURL(for relative: String, under base: URL) -> URL? {
        let trimmed = relative.hasPrefix("/") ? String(relative.dropFirst()) : relative
        let parts = trimmed.split(separator: "/").filter { $0 != "." && !$0.isEmpty }
        guard !parts.isEmpty, !parts.contains("..") else { return nil }
        let target = base.appendingPathComponent(parts.joined(separator: "/"))
        let resolved = target.standardizedFileURL.path
        let root = base.standardizedFileURL.path
        guard resolved == root || resolved.hasPrefix(root + "/") else { return nil }
        return target
    }
    #endif
}

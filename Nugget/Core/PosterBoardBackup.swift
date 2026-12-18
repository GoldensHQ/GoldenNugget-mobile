import Foundation
import Minimuxer
import SQLite3

/// Extracts the device's PosterBoard database and container snapshot from a
/// protective mobilebackup2 backup.
///
/// This replaces the old targeted PosterBoard backup. The PosterBoard container
/// is included in the main protective backup (when requested) and then extracted
/// from its `Manifest.db` + payloads, mirroring Desktop's `extract_posterboard_db`.
enum PosterBoardBackup {
    struct Result {
        /// The consolidated database, cached under `Documents/PosterBoard/`.
        let database: URL
        /// The store directory version parsed out of the database's own path.
        let structureVersion: Int
        /// How it was found — a manifest row, or a scan of the shard tree.
        let locatedBy: String
        /// Existing container files carried forward by a Protective apply.
        let preservedPayloads: [TweakPayload]
        /// Native backup graph, including empty directories and original MBFile metadata.
        let snapshotDirectory: URL?
    }

    /// Where a fetched database is kept between runs.
    static func cachedDatabase(udid: String) -> URL {
        URL.documents.appendingPathComponent("PosterBoard/\(udid).sqlite3", conformingTo: .data)
    }

    /// Extract PosterBoard DB/WAL and native snapshot from an existing protective backup.
    static func extract(from backupRoot: URL,
                        udid: String,
                        preserveExisting: Bool = false,
                        log: @escaping @Sendable (String) -> Void) throws -> Result {
        let fm = FileManager.default
        let deviceDir = AppPaths.deviceDir(backupRoot: backupRoot, udid: udid)
        let store = ManifestStore(deviceDir: deviceDir)
        guard store.exists else {
            throw GoldenNuggetError("Protective backup has no Manifest.db at \(store.dbPath), so PosterBoard cannot be extracted.")
        }
        let offers = try posterBoardOffers(from: store)
        guard !offers.isEmpty else {
            throw GoldenNuggetError(
                "The protective backup did not carry any \(PosterBoard.domain) files. "
                + "The backup must include the PosterBoard container; ensure the protective backup ran with PosterBoard enabled.")
        }
        log("PosterBoard: found \(offers.count) container file(s) in the protective backup")

        let captured = try PosterBoardSnapshot.payloads(offers: offers, backupRoot: backupRoot, udid: udid)
        let databases = captured.filter { PosterBoardSnapshot.storeVersion(relativePath: $0.relativePath) != nil }
            .sorted { structureVersion(of: $0.relativePath) > structureVersion(of: $1.relativePath) }
        guard let main = databases.first, let mainSource = main.source else {
            throw GoldenNuggetError("The protective backup did not carry a database from the live PosterBoard container.")
        }
        let extracted = Extracted(main: mainSource,
            wal: captured.first { $0.relativePath == main.relativePath + "-wal" }?.source,
            locatedBy: "protective backup /" + main.relativePath,
            structureVersion: structureVersion(of: main.relativePath))
        let destination = cachedDatabase(udid: udid)
        try fm.createDirectory(at: destination.deletingLastPathComponent(),
                               withIntermediateDirectories: true)
        let consolidated = try consolidate(main: extracted.main,
                                           wal: extracted.wal,
                                           destination: destination,
                                           log: log)
        if let complaint = PosterBoardStore.diagnose(consolidated, strict: false) {
            log("PosterBoard: the extracted database was rejected — \(complaint). Tables: "
                + "\(PosterBoardStore.describeTables(consolidated)).")
            throw GoldenNuggetError("The PosterBoard database extracted from the protective backup did not "
                + "validate (\(complaint)). Take a fresh backup and try again.")
        }
        log("PosterBoard: database ready — \(extracted.locatedBy), structure version "
            + "\(extracted.structureVersion), "
            + ByteCountFormatter.string(fromByteCount: fileSize(consolidated), countStyle: .file))
        log("PosterBoard: the fetched store carries \(PosterBoardStore.summary(consolidated))")
        var snapshotDirectory: URL? = nil
        if preserveExisting {
            let records = try PosterBoardSnapshot.records(in: deviceDir)
            log("PosterBoard: snapshot carries "
                + "\(records.filter { $0.flags == 1 }.count) file record(s), "
                + "\(records.filter { $0.flags == 2 }.count) directory record(s), "
                + "\(records.filter { $0.flags == 4 }.count) symlink(s)")
            let baseline = destination.deletingLastPathComponent()
                .appendingPathComponent("Recovery/" + udid + "/Baseline", isDirectory: true)
            try PosterBoardSnapshot.retainBaseline(from: deviceDir, at: baseline)
            log("PosterBoard: original pre-apply recovery snapshot retained at " + baseline.path)

            // Separate snapshot dir so prune/merge on the restore backup cannot
            // destroy the source records (the restore backup may be the same root).
            let snap = backupRoot.appendingPathComponent("PosterBoardSnapshot-\(udid)", isDirectory: true)
            try? fm.removeItem(at: snap)
            try fm.createDirectory(at: snap, withIntermediateDirectories: true)
            var sdb: OpaquePointer?
            guard sqlite3_open(snap.appendingPathComponent("Manifest.db").path, &sdb) == SQLITE_OK, let sdb else {
                throw GoldenNuggetError("Could not create PosterBoard snapshot manifest.")
            }
            defer { sqlite3_close(sdb) }
            guard sqlite3_exec(sdb, "CREATE TABLE Files (fileID TEXT PRIMARY KEY, domain TEXT, relativePath TEXT, flags INTEGER, file BLOB)", nil, nil, nil) == SQLITE_OK else {
                throw GoldenNuggetError("Could not create PosterBoard snapshot manifest schema.")
            }
            _ = try PosterBoardSnapshot.merge(from: deviceDir, into: snap)
            snapshotDirectory = snap
        }
        return Result(database: consolidated,
                      structureVersion: extracted.structureVersion,
                      locatedBy: extracted.locatedBy,
                      preservedPayloads: preserveExisting ? captured : [],
                      snapshotDirectory: snapshotDirectory)
    }

    /// Collect PosterBoard container files from the protective backup manifest.
    private static func posterBoardOffers(from store: ManifestStore) throws -> [String: String] {
        var db: OpaquePointer?
        guard sqlite3_open(store.dbPath, &db) == SQLITE_OK, let db else {
            throw GoldenNuggetError("Could not open Manifest.db for PosterBoard extraction.")
        }
        defer { sqlite3_close(db) }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db,
            "SELECT fileID, relativePath, flags FROM Files WHERE domain = ? ORDER BY relativePath",
            -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw GoldenNuggetError("Manifest.db has no readable Files table for PosterBoard extraction "
                + "(tables present: \(store.tableNames.isEmpty ? "none" : store.tableNames.joined(separator: ", "))).")
        }
        defer { sqlite3_finalize(stmt) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(stmt, 1, PosterBoard.domain, -1, transient)
        var offers: [String: String] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let idText = sqlite3_column_text(stmt, 0),
                  let pathText = sqlite3_column_text(stmt, 1) else { continue }
            let flags = sqlite3_column_int(stmt, 2)
            guard flags == 1 else { continue } // only regular files have payloads
            let fileID = String(cString: idText)
            let rel = String(cString: pathText)
            guard PosterBoardSnapshot.relativePath(deviceName: PosterBoard.domain + "/" + rel, container: "") == rel else {
                continue
            }
            offers[rel] = fileID
        }
        return offers
    }

    // MARK: - Extraction

    private struct Extracted {
        let main: URL
        let wal: URL?
        let locatedBy: String
        let structureVersion: Int
    }

    static func structureVersion(of path: String) -> Int {
        let marker = "\(PosterBoard.storeDirectoryName)/"
        guard let range = path.range(of: marker) else {
            return PosterBoard.fallbackStructureVersion
        }
        let digits = path[range.upperBound...].prefix { $0.isNumber }
        return Int(digits) ?? PosterBoard.fallbackStructureVersion
    }

    // MARK: - Consolidation

    /// Produce a standalone SQLite snapshot. The snapshot is left in WAL journal
    /// mode (checkpointed/truncated) because PosterBoard opens read-only and
    /// requires WAL mode to avoid PFSQLiteErrorDomain Code=8.
    static func consolidate(main: URL,
                            wal: URL?,
                            destination: URL,
                            log: @escaping @Sendable (String) -> Void) throws -> URL {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("posterboard-\(UUID().uuidString)",
                                                                isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        let scratch = work.appendingPathComponent("source.sqlite3")
        let snapshot = work.appendingPathComponent("snapshot.sqlite3")
        try fm.copyItem(at: main, to: scratch)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: scratch.path)
        if let wal, fileSize(wal) > 0 {
            let scratchWAL = URL(fileURLWithPath: scratch.path + "-wal")
            try fm.copyItem(at: wal, to: scratchWAL)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: scratchWAL.path)
        }
        try fold(source: scratch, into: snapshot)
        if let complaint = PosterBoardStore.diagnose(snapshot, strict: false) {
            throw GoldenNuggetError("The downloaded PosterBoard store could not be prepared: "
                + complaint)
        }
        try fm.createDirectory(at: destination.deletingLastPathComponent(),
                               withIntermediateDirectories: true)
        for suffix in ["", "-wal", "-shm", "-journal"] {
            let old = URL(fileURLWithPath: destination.path + suffix)
            if fm.fileExists(atPath: old.path) { try fm.removeItem(at: old) }
        }
        try fm.moveItem(at: snapshot, to: destination)
        log("PosterBoard: prepared standalone store snapshot ("
            + "\(fileSize(destination)) bytes, journal_mode=WAL)")
        return destination
    }

    private static func fold(source sourcePath: URL, into destination: URL) throws {
        var sourceHandle: OpaquePointer?
        var mergedHandle: OpaquePointer?
        defer {
            sqlite3_close(sourceHandle)
            sqlite3_close(mergedHandle)
        }
        func failure(_ stage: String, _ db: OpaquePointer?) -> GoldenNuggetError {
            GoldenNuggetError("PosterBoard snapshot \(stage) failed: "
                + String(cString: sqlite3_errmsg(db))
                + " (SQLite \(sqlite3_extended_errcode(db))).")
        }
        guard sqlite3_open_v2(sourcePath.path, &sourceHandle, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK,
              let source = sourceHandle else {
            throw failure("opening downloaded store", sourceHandle)
        }
        guard sqlite3_open(destination.path, &mergedHandle) == SQLITE_OK,
              let merged = mergedHandle else {
            throw failure("creating snapshot", mergedHandle)
        }
        sqlite3_busy_timeout(source, 1000)
        sqlite3_busy_timeout(merged, 1000)
        guard let backup = sqlite3_backup_init(merged, "main", source, "main") else {
            throw failure("starting backup", merged)
        }
        let step = sqlite3_backup_step(backup, -1)
        let finish = sqlite3_backup_finish(backup)
        guard step == SQLITE_DONE, finish == SQLITE_OK else {
            throw failure("copying pages (step \(step), finish \(finish))", merged)
        }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(merged, "PRAGMA journal_mode=WAL", -1, &statement, nil) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW,
              let mode = sqlite3_column_text(statement, 0),
              String(cString: mode).lowercased() == "wal" else {
            throw failure("setting WAL journal mode", merged)
        }
        sqlite3_finalize(statement)
        statement = nil
        guard sqlite3_prepare_v2(merged, "PRAGMA wal_checkpoint(TRUNCATE)", -1, &statement, nil) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW,
              sqlite3_column_int(statement, 0) == 0 else {
            throw failure("checkpointing the snapshot", merged)
        }
    }

    private static func fileSize(_ url: URL) -> Int64 {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
    }
}

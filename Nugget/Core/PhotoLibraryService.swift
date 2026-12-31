import Foundation
import ImageIO
@preconcurrency import Photos
import UniformTypeIdentifiers

/// The device-side implementation of `PhotoMediaBackup.Service`.
///
/// All library access goes through the user-facing permission:
/// `PHPhotoLibrary.requestAuthorization(for: .readWrite)` before a backup and
/// `.addOnly` before a restore. Nothing here touches the device's AFC Media
/// tree, a pairing file or the tunnel. Assets are streamed to disk with
/// `PHAssetResourceManager`, so a large video never has to sit in one `Data`,
/// and restored by `PHAssetCreationRequest` so the library owns the result.
/// Assets whose bytes are still in iCloud are reported as
/// `PhotoMediaBackup.AssetRequiresNetwork`, which makes the backup skip them
/// instead of turning a media copy into a download.
///
/// `@preconcurrency` keeps Swift 5-mode builds quiet about Photos' completion
/// handlers while the code still marshals every continuation resume explicitly.
final class PhotoLibraryService: PhotoMediaBackup.Service, @unchecked Sendable {
    static let shared = PhotoLibraryService()
    private init() {}

    // MARK: - Permission

    func authorizeForBackup() async throws {
        try await authorize(.readWrite)
    }

    func authorizeForRestore() async throws {
        try await authorize(.addOnly)
    }

    private func authorize(_ level: PHAccessLevel) async throws {
        switch PHPhotoLibrary.authorizationStatus(for: level) {
        case .authorized, .limited:
            return
        case .notDetermined:
            let status = await PHPhotoLibrary.requestAuthorization(for: level)
            guard status == .authorized || status == .limited else {
                throw GoldenNuggetError("Photos: access was not granted. Turn it on in Settings › Privacy & Security › Photos, then try again.")
            }
        case .denied, .restricted:
            throw GoldenNuggetError("Photos: access is off. Turn it on in Settings › Privacy & Security › Photos, then try again.")
        @unknown default:
            throw GoldenNuggetError("Photos: this iOS version returned an unknown permission state.")
        }
    }

    // MARK: - Survey and export

    func assets() async throws -> [PhotoMediaBackup.Descriptor] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: #keyPath(PHAsset.creationDate), ascending: true)]
        let result = PHAsset.fetchAssets(with: options)
        var out: [PhotoMediaBackup.Descriptor] = []
        result.enumerateObjects { asset, _, _ in
            guard let resource = Self.primaryResource(for: asset) else { return }
            out.append(PhotoMediaBackup.Descriptor(
                identifier: asset.localIdentifier,
                filename: resource.originalFilename,
                created: asset.creationDate,
                modified: asset.modificationDate,
                isVideo: resource.type == .video))
        }
        return out
    }

    func write(_ asset: PhotoMediaBackup.Descriptor, to destination: URL) async throws -> Int64 {
        let matches = PHAsset.fetchAssets(withLocalIdentifiers: [asset.identifier], options: nil)
        guard let phAsset = matches.firstObject,
              let resource = Self.primaryResource(for: phAsset) else {
            throw GoldenNuggetError("Photos: \(asset.filename) is no longer in the library — skipped.")
        }
        let sink = try FileSink(url: destination)
        let options = PHAssetResourceRequestOptions()
        // A camera roll on a device with iCloud Photos can have assets that are
        // not local; a backup must not pull them back down over the network.
        options.isNetworkAccessAllowed = false

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHAssetResourceManager.default().requestData(
                for: resource, options: options,
                dataReceivedHandler: { chunk in sink.write(chunk) },
                completionHandler: { error in
                    if let error {
                        sink.closeQuietly()
                        if Self.isNetworkAccessRequired(error) {
                            continuation.resume(throwing: PhotoMediaBackup.AssetRequiresNetwork())
                        } else {
                            continuation.resume(throwing: error)
                        }
                    } else {
                        continuation.resume()
                    }
                })
        }
        return try sink.finish()
    }

    /// Photos reports code 3164 when the requested bytes are only in iCloud
    /// and the request did not allow network access. Other Photos errors still
    /// travel to the caller unchanged and fail the backup.
    private static func isNetworkAccessRequired(_ error: Error) -> Bool {
        let photosError = error as NSError
        return photosError.domain == PHPhotosErrorDomain
            && photosError.code == PHPhotosError.Code.networkAccessRequired.rawValue
    }

    private static func primaryResource(for asset: PHAsset) -> PHAssetResource? {
        let resources = PHAssetResource.assetResources(for: asset)
        // A Live Photo has a still image plus a paired movie; one copy per asset
        // is the backup's unit, so take the still and leave the pair alone.
        return resources.first { $0.type == .photo }
            ?? resources.first { $0.type == .video }
    }

    // MARK: - Delete

    /// Delete every asset in the library. The caller backs up and verifies the
    /// stored copies first; deleting needs read-write access, not add-only.
    func deleteAll() async throws -> Int {
        try await authorize(.readWrite)
        let assets = PHAsset.fetchAssets(with: nil)
        let count = assets.count
        guard count > 0 else { return 0 }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.deleteAssets(assets)
            }, completionHandler: { succeeded, error in
                if succeeded {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: error
                        ?? GoldenNuggetError("Photos: the library refused to delete the photos."))
                }
            })
        }
        return count
    }

    // MARK: - Restore

    /// Add the stored copies one by one, each in its own change block.
    ///
    /// All files in one transaction looked cheaper, but Photos rejects the
    /// whole batch when any single resource is invalid — which the AFC store's
    /// `DCIM` pull can contain (sidecars, unknown containers) — and reports only
    /// the generic `PHPhotosErrorDomain -1`. One transaction per file keeps one
    /// bad file from blocking every other photo, and this method says which
    /// file failed and why.
    ///
    /// The resource type and uniform type identifier come from the file's own
    /// bytes, not from the manifest's `isVideo` flag or the stored extension:
    /// a wrong kind or an extension that does not match the data is the other
    /// common cause of the same error. When the stored extension does not match
    /// the sniffed type, the file is copied to a short-lived copy with the right
    /// extension under `Documents` (Photos rejects import files from `tmp`).
    func restore(_ assets: [PhotoMediaBackup.RestoreAsset],
                 onProgress: @Sendable (String) -> Void) async throws {
        guard !assets.isEmpty else { return }
        var added = 0
        var skipped = 0
        var failures: [String] = []

        for item in assets {
            let prepared: PreparedAsset
            do {
                prepared = try Self.prepare(item)
            } catch {
                skipped += 1
                onProgress("Photos: skipped \(item.filename) — \(error.localizedDescription)")
                continue
            }
            defer {
                if let temporary = prepared.temporary {
                    try? FileManager.default.removeItem(at: temporary)
                }
            }
            do {
                try await Self.createAsset(prepared)
                added += 1
                onProgress("Photos: added \(item.filename)")
            } catch {
                let reason = Self.describe(error)
                failures.append("\(item.filename) (\(reason))")
                onProgress("Photos: \(item.filename) failed — \(reason)")
            }
        }

        if !failures.isEmpty {
            let shown = failures.prefix(3).joined(separator: "; ")
            let more = failures.count > 3 ? "; …" : ""
            throw GoldenNuggetError("Photos: added \(added) of \(assets.count) file(s); "
                + "\(failures.count) failed: \(shown)\(more). "
                + "The copies that succeeded are already in the photo library.")
        }
        if added == 0, skipped > 0 {
            throw GoldenNuggetError("Photos: the media store holds \(skipped) file(s) "
                + "that are not photos or videos — nothing was added to the library.")
        }
    }

    /// One stored file resolved to what Photos should create from it.
    private struct PreparedAsset {
        let url: URL
        let type: PHAssetResourceType
        let uniformTypeIdentifier: String
        /// A renamed copy to import instead of `url`, removed after the attempt.
        let temporary: URL?
    }

    private static func prepare(_ item: PhotoMediaBackup.RestoreAsset) throws -> PreparedAsset {
        let attributes = try? FileManager.default.attributesOfItem(atPath: item.url.path)
        guard attributes?[.type] as? FileAttributeType == .typeRegular,
              ((attributes?[.size] as? NSNumber)?.int64Value ?? 0) > 0 else {
            throw GoldenNuggetError("the stored file is missing or empty")
        }
        guard let classified = classify(item.url) else {
            throw GoldenNuggetError("not a photo or video format Photos accepts")
        }
        let currentExtension = item.url.pathExtension.lowercased()
        let knownExtensions = Set((classified.uti.tags[.filenameExtension] ?? [])
            .map { $0.lowercased() })
        if knownExtensions.contains(currentExtension) {
            return PreparedAsset(url: item.url, type: classified.type,
                                 uniformTypeIdentifier: classified.uti.identifier, temporary: nil)
        }
        // Photos decides the resource format from the extension and UTI; a
        // mismatched extension is rejected. Import a renamed copy instead of
        // touching the verified store file.
        guard let preferred = classified.uti.preferredFilenameExtension, !preferred.isEmpty else {
            throw GoldenNuggetError("no file extension for \(classified.uti.identifier)")
        }
        let directory = AppPaths.mediaStore.appendingPathComponent("RestoreTemp", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let temporary = directory.appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(preferred)
        try FileManager.default.copyItem(at: item.url, to: temporary)
        return PreparedAsset(url: temporary, type: classified.type,
                             uniformTypeIdentifier: classified.uti.identifier, temporary: temporary)
    }

    private static func createAsset(_ asset: PreparedAsset) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                // The store is the backup: Photos must copy from it, not
                // move the only verified file out from under the store.
                options.shouldMoveFile = false
                options.uniformTypeIdentifier = asset.uniformTypeIdentifier
                request.addResource(with: asset.type, fileURL: asset.url, options: options)
            }, completionHandler: { succeeded, error in
                if succeeded {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: error
                        ?? GoldenNuggetError("Photos: the library refused the restore."))
                }
            })
        }
    }

    /// What a stored file really is, from its bytes. `nil` means Photos is not
    /// expected to accept it (sidecars, unknown containers, text files).
    private static func classify(_ url: URL) -> (type: PHAssetResourceType, uti: UTType)? {
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           CGImageSourceGetCount(source) > 0,
           let typeRef = CGImageSourceGetType(source),
           let uti = UTType(typeRef as String),
           uti.conforms(to: .image) {
            return (.photo, uti)
        }
        let header = readHeader(url)
        let extension_ = url.pathExtension.lowercased()
        let extensionVideo = UTType(filenameExtension: extension_)
        if let extensionVideo, extensionVideo.conforms(to: .movie) {
            if header.map(isVideoHeader) ?? false {
                return (.video, extensionVideo)
            }
            // Unknown signature but a video extension: the old behaviour, now
            // isolated to one file so it cannot fail a whole batch.
            if header == nil { return (.video, extensionVideo) }
        }
        if let header, let brand = videoBrand(header) {
            switch brand {
            case "qt  ":
                return (.video, .quickTimeMovie)
            default:
                if brand.hasPrefix("3g") || brand.hasPrefix("3G") {
                    return (.video, UTType(filenameExtension: "3gp") ?? .mpeg4Movie)
                }
                return (.video, .mpeg4Movie)
            }
        }
        return nil
    }

    private static func readHeader(_ url: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        return try? handle.read(upToCount: 16)
    }

    /// The `major_brand` of an ISO base media (MOV/MP4/M4V/3GP) file, or nil.
    private static func videoBrand(_ header: Data) -> String? {
        guard header.count >= 12,
              let boxType = String(data: header[4..<8], encoding: .ascii),
              boxType == "ftyp",
              let brand = String(data: header[8..<12], encoding: .ascii)
        else { return nil }
        return brand
    }

    private static func isVideoHeader(_ header: Data) -> Bool {
        videoBrand(header) != nil
    }

    private static func describe(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == PHPhotosErrorDomain {
            return "PHPhotosErrorDomain \(ns.code)"
        }
        return "\(ns.domain) \(ns.code): \(ns.localizedDescription)"
    }

    /// The chunk callback can arrive on any Photos worker. One lock keeps the
    /// byte count and the first write error consistent with the completion.
    private final class FileSink: @unchecked Sendable {
        private let lock = NSLock()
        private let handle: FileHandle
        private var count: Int64 = 0
        private var failure: Error?

        init(url: URL) throws {
            self.handle = try FileHandle(forWritingTo: url)
        }

        func write(_ chunk: Data) {
            lock.lock()
            defer { lock.unlock() }
            guard failure == nil else { return }
            do {
                try handle.write(contentsOf: chunk)
                count += Int64(chunk.count)
            } catch {
                failure = error
            }
        }

        func finish() throws -> Int64 {
            lock.lock()
            defer { lock.unlock() }
            try? handle.synchronize()
            try? handle.close()
            if let failure { throw failure }
            return count
        }

        func closeQuietly() {
            lock.lock()
            defer { lock.unlock() }
            try? handle.close()
        }
    }
}

extension PhotoMediaBackup {
    /// Called at launch and before any media action, so the store logic never
    /// has to know which backend the build has linked.
    static func ensureService() {
        guard !hasService else { return }
        install(PhotoLibraryService.shared)
    }
}

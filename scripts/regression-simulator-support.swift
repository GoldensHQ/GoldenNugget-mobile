// Hardware doubles for the simulator regression app. The runner compiles the
// production Swift files unchanged except for imports of device-only modules.
// No pairing, sandbox escape, deletion or restore request reaches a real phone.
import Foundation
import UIKit
import UniformTypeIdentifiers

struct GoldenNuggetError: Error, LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum AppPaths {
    static var root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("RegressionData", isDirectory: true)
    static var mediaStore: URL { root.appendingPathComponent("Media", isDirectory: true) }
    static var pairingFile: URL { root.appendingPathComponent("pairingfile.mobiledevicepairing") }
    static var appLog: URL { root.appendingPathComponent("goldennugget.log") }
}

final class GoldenNuggetEngine {
    static let shared = GoldenNuggetEngine()
    func log(_ text: String) { AppLog.write(text) }
}

enum MinimuxerConstants {
    static let defaultHostModel = "Mac17,7"
    static let defaultAdDomain = "local."
    static let remotePairingPairableHostServiceType = "_remotepairing-pairable-host._tcp."
}

struct AfcFsEntry {
    var path: String
    var name: String
    var isDirectory: Bool
    var size: Int64
    var modified: Date? = nil
    var linkTarget: String? = nil
}

final class SimpleIDeviceGateway {
    var files: [String: Data] = [:]
    var failurePath: String?
    var afterStream: (() throws -> Void)?
    var removed: [String] = []
    var writes: [String] = []
    var largePath: String?
    var largeSize: Int64 = 0
    /// How many times a file body was actually streamed. The pull's skip is only
    /// real if a second pull leaves this unchanged.
    var streamCount = 0

    func afcEntryInfo(path: String) async throws -> AfcFsEntry {
        if path == "/DCIM" { return .init(path: path, name: "DCIM", isDirectory: true, size: 0) }
        if path == largePath { return .init(path: path, name: "video.mov", isDirectory: false, size: largeSize) }
        guard let data = files[path] else { throw GoldenNuggetError("Missing fake AFC file") }
        return .init(path: path, name: URL(fileURLWithPath: path).lastPathComponent,
                     isDirectory: false, size: Int64(data.count))
    }
    func afcList(path: String) async throws -> [AfcFsEntry] {
        var result: [AfcFsEntry] = []
        for path in files.keys.sorted() { result.append(try await afcEntryInfo(path: path)) }
        if let largePath { result.append(try await afcEntryInfo(path: largePath)) }
        return result
    }
    func afcStreamFile(path: String, chunkSize: Int, _ consume: (Data) throws -> Void) async throws -> Int64 {
        if path == failurePath { throw GoldenNuggetError("Injected AFC disconnect") }
        if path == largePath {
            streamCount += 1
            var remaining = largeSize
            while remaining > 0 {
                let count = Int(min(Int64(chunkSize), remaining))
                try consume(Data(count: count))
                remaining -= Int64(count)
            }
            return largeSize
        }
        streamCount += 1
        let data = files[path]!
        try consume(data)
        try afterStream?()
        return Int64(data.count)
    }
    func afcStreamWrite(path: String, chunkSize: Int, nextChunk: (Int) throws -> Data) async throws -> Int64 {
        writes.append(path)
        var data = Data()
        while true {
            let chunk = try nextChunk(chunkSize)
            if chunk.isEmpty { break }
            data += chunk
        }
        files[path] = data
        return Int64(data.count)
    }
    func afcDelete(path: String) async throws { removed.append(path); files.removeValue(forKey: path) }
    func afcMakeDirectory(path: String) async throws {}
    func afcWrite(path: String, data: Data) async throws { writes.append(path); files[path] = data }
}

struct PairedDeviceRecord {
    let name: String
    let model: String
    let pairingFilePath: String
    let hostAltIRK: Data?
}

final class WirelessPairGatewayDouble {
    func startWirelessPair(
        hostName: String,
        hostModel: String,
        outPath: String,
        hostAltIRK: Data?,
        onReady: @escaping @Sendable (String, UInt16, [String: String]) -> Void,
        onPin: @escaping @Sendable (String) -> Void
    ) async throws -> PairedDeviceRecord {
        throw GoldenNuggetError("No RemotePairing device in simulator tests")
    }
}

final class Minimuxer {
    static let instance = Minimuxer()
    static func shared() -> Minimuxer { instance }
    let gateway = WirelessPairGatewayDouble()
    var simpleIDeviceGateway: SimpleIDeviceGateway? = SimpleIDeviceGateway()
}

enum LocalArchive {
    static func extractPassthm(archiveURL: URL, to destination: URL) throws {
        throw GoldenNuggetError("No archive extraction in this hardware double")
    }
}

enum Hotd0g {
    static var attempts = 0
    static var successesAllowed = 0
    @discardableResult
    static func writeDirectory(sourceDirectory: String, targetDirectory: String,
                               createTarget: Bool = true) async throws -> Int {
        attempts += 1
        if attempts > successesAllowed { throw GoldenNuggetError("Injected Hotd0g write failure") }
        return 1
    }
}

/// Progress lines are produced on a Photos worker in the shipping build, so
/// the double hands them to a locked box rather than a captured local `var`.
final class LogLines: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String] = []

    func append(_ line: String) {
        lock.lock()
        values.append(line)
        lock.unlock()
    }

    var all: [String] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}

/// Hardware double for the Photos framework. It records exports and restores
/// instead of touching a real library, so the native backup/restore store logic
/// can be exercised on a simulator without a permission prompt.
final class FakePhotosService: PhotoMediaBackup.Service, @unchecked Sendable {
    struct Asset {
        var identifier: String
        var filename: String
        var created: Date?
        var modified: Date?
        var isVideo: Bool = false
        var data: Data
        /// Simulates an iCloud-only asset whose bytes are not on the device.
        var cloudOnly: Bool = false
    }

    var library: [Asset] = []
    var exportCounts: [String: Int] = [:]
    var restored: [String: Data] = [:]
    var deletedCount = 0
    var denied = false

    func authorizeForBackup() async throws {
        if denied { throw GoldenNuggetError("Photos: access is off") }
    }

    func authorizeForRestore() async throws {
        if denied { throw GoldenNuggetError("Photos: access is off") }
    }

    func assets() async throws -> [PhotoMediaBackup.Descriptor] {
        library.map {
            PhotoMediaBackup.Descriptor(identifier: $0.identifier, filename: $0.filename,
                                        created: $0.created, modified: $0.modified,
                                        isVideo: $0.isVideo)
        }
    }

    func write(_ asset: PhotoMediaBackup.Descriptor, to destination: URL) async throws -> Int64 {
        guard let match = library.first(where: { $0.identifier == asset.identifier }) else {
            throw GoldenNuggetError("Photos: asset not in library")
        }
        if match.cloudOnly { throw PhotoMediaBackup.AssetRequiresNetwork() }
        exportCounts[asset.identifier, default: 0] += 1
        try match.data.write(to: destination)
        return Int64(match.data.count)
    }

    func deleteAll() async throws -> Int {
        if denied { throw GoldenNuggetError("Photos: access is off") }
        let count = library.count
        library = []
        deletedCount += count
        return count
    }

    func restore(_ items: [PhotoMediaBackup.RestoreAsset],
                 onProgress: @Sendable (String) -> Void) async throws {
        for item in items {
            restored[item.filename] = try Data(contentsOf: item.url)
            onProgress("Photos: added \(item.filename)")
        }
    }
}

extension PhotoMediaBackup {
    static func ensureService() {
        guard !hasService else { return }
        install(FakePhotosService())
    }

    /// Install a fresh double for one scenario. Production builds get this
    /// method's counterpart from `PhotoLibraryService.swift` instead.
    static func installFake(_ service: FakePhotosService) { install(service) }
}

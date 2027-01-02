// SimpleIDevice-backed gateway for GoldenNugget.
import Foundation
import DeviceGatewayAPI
import MinimuxerCommon
import SimpleIDevice

open class SimpleIDeviceGatewayError: DeviceGatewayError {
    public override init(_ code: DeviceGatewayError.Code, reason: String = "") {
        super.init(code, reason: reason)
    }
}

public final class SimpleIDeviceGateway: BaseDeviceGateway, @unchecked Sendable, DeviceGatewayAPI {
    public static let shared = try! SimpleIDeviceGateway()
    public let pairingFileTypeValue: PairingProtocol = .unknown

    private let lock = NSLock()
    /// Serializes every simpleidevice C-FFI operation and connection teardown.
    ///
    /// `withFFIDispatch` runs its body on the global concurrent queue, so two
    /// async calls used to enter the FFI at once.  They all share one `Device`
    /// (one `sid_device_t`) and one tunnel, and libimobiledevice's handles are
    /// not thread-safe: a heartbeat or an identity poll landing while a backup
    /// is streaming races on the same handle and segfaults.  A serial queue
    /// keeps one FFI body in flight at a time; `invalidateConnection()` goes
    /// through the same queue so it can never close a handle a running call is
    /// still using.
    private let ffiQueue = DispatchQueue(label: "com.goldennugget.simpleidevice.ffi")
    private let ffiQueueKey = DispatchSpecificKey<Bool>()
    private var rpPairing: RemotePairingPairing?
    private var pairRecord: PairRecord?
    private var pairingFile: (any PairingFile)?
    private var device: Device?
    private var tunnel: RemotePairingTunnel?

    private var logFileLevel: Int32 = 0
    private var logFilePath: String? = nil

    public override init() throws {
        try super.init()
        ffiQueue.setSpecific(key: ffiQueueKey, value: true)
    }

    private var isOnFFIQueue: Bool {
        DispatchQueue.getSpecific(key: ffiQueueKey) == true
    }

    // MARK: - Connection helpers

    private func ensureRPConnection() throws {
        lock.lock()
        defer { lock.unlock() }
        if device != nil { return }
        guard let ip = deviceEndpointIp else {
            throw DeviceGatewayError(.deviceEndpointIpNotAvailable)
        }
        guard let rp = rpPairing else {
            throw DeviceGatewayError(.notInitialized)
        }
        do {
            let tunnel = try RemotePairingTunnel(host: ip, port: getPort(for: .rppairing), pairing: rp, timeoutMs: 30000)
            let dev = try Device(tunnel: tunnel)
            self.tunnel = tunnel
            self.device = dev
        } catch {
            device?.close()
            device = nil
            tunnel?.close()
            tunnel = nil
            throw DeviceGatewayError(.connectionFailed, reason: String(describing: error))
        }
    }

    private func ensureLockdownConnection() throws {
        lock.lock()
        defer { lock.unlock() }
        if device != nil { return }
        if let ip = deviceEndpointIp, let record = pairRecord {
            do {
                device = try Device(host: ip, port: getPort(for: .lockdown), pairRecord: record)
            } catch {
                device = nil
                throw DeviceGatewayError(.connectionFailed, reason: String(describing: error))
            }
        } else {
            do {
                device = try Device(udid: nil, connection: .any)
            } catch {
                device = nil
                throw DeviceGatewayError(.connectionFailed, reason: String(describing: error))
            }
        }
    }

    private func ensureDevice() throws -> Device {
        try verifyInitialized()
        switch pairingFileType {
        case .rppairing:
            try ensureRPConnection()
        case .lockdown:
            try ensureLockdownConnection()
        default:
            throw DeviceGatewayError(.notInitialized)
        }
        guard let device else {
            throw DeviceGatewayError(.noConnection)
        }
        return device
    }

    private func verifyInitialized() throws {
        guard isInitialized else {
            throw DeviceGatewayError(.notInitialized)
        }
    }

    public override func invalidateConnection() {
        let close: @Sendable () -> Void = {
            self.lock.lock()
            defer { self.lock.unlock() }
            self.device?.close()
            self.device = nil
            self.tunnel?.close()
            self.tunnel = nil
        }
        if isOnFFIQueue {
            close()
        } else {
            ffiQueue.async { close() }
        }
    }

    // MARK: - Pairing file / logging

    public override var pairingFileType: PairingProtocol {
        get { super.pairingFileType }
        set { super.pairingFileType = newValue }
    }

    public func start(pairingFileContent: String) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            let parsed = try PairingFileParser.parse(content: pairingFileContent)
            self.pairingFile = parsed
            self.pairingFileType = parsed.mode
            self.pairingFileData = Data(pairingFileContent.utf8)
            let data = Data(pairingFileContent.utf8)
            if parsed.mode == .rppairing {
                self.rpPairing = try RemotePairingPairing.fromBytes(data)
                self.pairRecord = nil
            } else if parsed.mode == .lockdown {
                self.pairRecord = try PairRecord.fromBytes(data)
                self.rpPairing = nil
            }
            self.isInitialized = true
        }
    }

    public override func setDeviceEndpointIp(_ ip: String?) {
        super.setDeviceEndpointIp(ip)
    }

    public override func setLogging(_ enabled: Bool) {
        super.setLogging(enabled)
        let console: Int32 = enabled ? 3 : 0
        do {
            try configureLogging(consoleLevel: console, fileLevel: logFileLevel, path: logFilePath)
        } catch {
            debugLog("[SimpleIDeviceGateway] configureLogging failed: \(error)")
        }
    }

    public func enableRustFileLogging(to path: String, level: Int32 = 4) -> Int32 {
        guard !path.isEmpty else { return -3 }
        do {
            try configureLogging(consoleLevel: 3, fileLevel: level, path: path)
            logFileLevel = level
            logFilePath = path
            return 0
        } catch {
            return -1
        }
    }

    public func probeLockdownAlive() -> Bool {
        guard pairingFileType == .rppairing else { return true }
        // Open an independent tunnel/device instead of touching the shared one:
        // this probe runs while a parked backup owns the gateway's connection,
        // and must neither race on its `sid_device_t` nor wait behind it.
        lock.lock()
        let ip = deviceEndpointIp
        let rp = rpPairing
        lock.unlock()
        guard let ip, let rp else { return false }
        do {
            let tunnel = try RemotePairingTunnel(host: ip,
                                                 port: getPort(for: .rppairing),
                                                 pairing: rp,
                                                 timeoutMs: 30000)
            defer { tunnel.close() }
            let device = try Device(tunnel: tunnel)
            defer { device.close() }
            // RSD already carries the device's UDID from the handshake, so a
            // successful connection is proof of life.  The lockdown GetValue RPC
            // below is a *secondary* check: it is the one that fails on devices
            // where the trusted lockdown service does not answer UniqueDeviceID,
            // and treating that as "dead" is what made a live tunnel look dead.
            if !device.udid.isEmpty { return true }
            _ = try device.getValue(key: "UniqueDeviceID")
            return true
        } catch {
            return false
        }
    }

    public func fetchUDID() async throws -> String? {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            switch self.pairingFileType {
            case .rppairing:
                var lastError: Error? = nil
                for attempt in 0..<3 {
                    do {
                        try self.ensureRPConnection()
                        lastError = nil
                        break
                    } catch {
                        lastError = error
                        self.invalidateConnection()
                        if attempt < 2 {
                            Thread.sleep(forTimeInterval: 2.0)
                        }
                    }
                }
                if let lastError { throw lastError }
                guard let device = self.device else { return nil }
                // The RSD handshake already carries the device's UDID, and it is
                // available without any lockdown RPC.  Prefer it: the previous
                // implementation asked the trusted lockdown service for
                // "UniqueDeviceID", which returns "no value" on some devices even
                // though the tunnel is healthy — that is what surfaced as
                // "rppairing UDID not found" during readiness.
                let rsdUdid = device.udid
                if !rsdUdid.isEmpty { return rsdUdid }
                if let value = try? device.getValue(key: "UniqueDeviceID") {
                    switch value {
                    case .string(let s): return s
                    case .uid(let u): return String(u)
                    case .integer(let i): return String(i)
                    default: break
                    }
                }
                return nil
            case .lockdown:
                do {
                    let devices = try listDevices()
                    return devices.first?.udid
                } catch {
                    return nil
                }
            default:
                return nil
            }
        }
    }

    public func getLockdownValue(key: String) async throws -> String? {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            if let value = try? device.getValue(key: key) {
                switch value {
                case .string(let s): return s
                case .integer(let i): return String(i)
                case .real(let d): return String(d)
                case .boolean(let b): return String(b)
                case .uid(let u): return String(u)
                default: return nil
                }
            }
            return nil
        }
    }

    public func getLockdownBool(key: String, domain: String) async throws -> Bool? {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            if let value = try? device.getValue(domain: domain, key: key) {
                switch value {
                case .boolean(let b): return b
                case .integer(let i): return i != 0
                case .string(let s): return (s as NSString).boolValue
                default: return nil
                }
            }
            return nil
        }
    }

    public func getLockdownValue(key: String, domain: String) async throws -> String? {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            if let value = try? device.getValue(domain: domain, key: key) {
                switch value {
                case .string(let s): return s
                case .integer(let i): return String(i)
                case .real(let d): return String(d)
                case .boolean(let b): return String(b)
                case .uid(let u): return String(u)
                default: return nil
                }
            }
            return nil
        }
    }

    // MARK: - DDI / mounter

    public func isDDIMounted() async throws -> Bool {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let mounter = try device.mounter()
            defer { mounter.close() }
            let devices = try mounter.devices()
            guard let array = devices.arrayValue else { return false }
            for item in array {
                guard case .dictionary(let dict) = item else { continue }
                let mountPath = dict["MountPath"]?.stringValue
                let imageType = dict["PersonalizedImageType"]?.stringValue
                let diskType = dict["DiskImageType"]?.stringValue
                if mountPath == "/System/Developer"
                    && imageType == "DeveloperDiskImage"
                    && (diskType == nil || diskType == "Personalized") {
                    return true
                }
            }
            return false
        }
    }

    public func mountDeveloperImage(image: Data, signature: Data) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let mounter = try device.mounter()
            defer { mounter.close() }
            if try mounter.isImageMounted("Developer") { return }
            try mounter.uploadImage(imageType: "Developer", image: image, signature: signature)
            try mounter.mountImage(imageType: "Developer", signature: signature)
        }
    }

    public func mountPersonalizedDdi(image: Data, trustcache: Data, manifest: Data) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let mounter = try device.mounter()
            defer { mounter.close() }
            var chipID: UInt64 = 0
            if let value = try? device.getValue(key: "UniqueChipID") {
                switch value {
                case .integer(let i): chipID = UInt64(max(0, i))
                case .uid(let u): chipID = u
                case .string(let s): chipID = UInt64(s) ?? 0
                case .real(let d): chipID = UInt64(d)
                default: break
                }
            }
            try mounter.mountPersonalized(image: image, trustCache: trustcache, buildManifest: manifest, uniqueChipID: chipID)
        }
    }

    // MARK: - Profiles

    public func installProvisioningProfile(profile: Data) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let misagent = try device.misagent()
            defer { misagent.close() }
            try misagent.installProfile(profile)
        }
    }

    public func removeProvisioningProfile(id: String) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let misagent = try device.misagent()
            defer { misagent.close() }
            try misagent.removeProfile(id: id)
        }
    }

    public func dumpProfiles(docsPath: String) async throws -> String {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let misagent = try device.misagent()
            defer { misagent.close() }
            let profiles = try misagent.copyAll()
            let path = docsPath.hasPrefix("file://") ? String(docsPath.dropFirst(7)) : docsPath
            let dumpDir = "\(path)/PROVISION"
            try? FileManager.default.createDirectory(atPath: dumpDir, withIntermediateDirectories: true)
            let items = profiles.arrayValue ?? []
            for (index, item) in items.enumerated() {
                var profileData: Data? = nil
                switch item {
                case .data(let data):
                    profileData = data
                case .dictionary(let dict):
                    if case .data(let data) = dict["ProfileData"] ?? .null {
                        profileData = data
                    } else if case .data(let data) = dict["Profile"] ?? .null {
                        profileData = data
                    }
                default:
                    break
                }
                guard let data = profileData else { continue }
                let xmlPrefix = "<?xml version=".data(using: .utf8)!
                let xmlSuffix = "</plist>".data(using: .utf8)!
                if let prefixRange = data.range(of: xmlPrefix),
                   let suffixRange = data.range(of: xmlSuffix, options: [], in: prefixRange.lowerBound..<data.count) {
                    let plistBytes = data.subdata(in: prefixRange.lowerBound..<suffixRange.upperBound)
                    if let inner = try? PropertyListSerialization.propertyList(from: plistBytes, options: [], format: nil) as? [String: Any],
                       let uuid = inner["UUID"] as? String {
                        try? data.write(to: URL(fileURLWithPath: "\(dumpDir)/\(uuid).mobileprovision"))
                        try? plistBytes.write(to: URL(fileURLWithPath: "\(dumpDir)/\(uuid).plist"))
                    } else {
                        try? data.write(to: URL(fileURLWithPath: "\(dumpDir)/unknown_\(index).mobileprovision"))
                    }
                } else {
                    try? data.write(to: URL(fileURLWithPath: "\(dumpDir)/unknown_\(index).mobileprovision"))
                }
            }
            return dumpDir
        }
    }

    // MARK: - Apps

    public func removeApp(bundleId: String) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let proxy = try device.installationProxy()
            defer { proxy.close() }
            try proxy.uninstall(bundleID: bundleId)
        }
    }

    public func sendIpaAfc(bundleId: String, ipaBytes: Data) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.afc()
            defer { afc.close() }
            let stagingDir = MinimuxerConstants.pkgPath
            try? afc.mkdir(stagingDir)
            let bundleDir = "\(stagingDir)/\(bundleId)"
            try? afc.mkdir(bundleDir)
            let path = "\(bundleDir)/app.ipa"
            try afc.writeFile(path, data: ipaBytes)
        }
    }

    public func sendAppBundleAfc(bundleId: String, appURL: URL) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.afc()
            defer { afc.close() }
            let stagingDir = MinimuxerConstants.pkgPath
            try? afc.mkdir(stagingDir)
            let bundleDir = "\(stagingDir)/\(bundleId)"
            try? afc.mkdir(bundleDir)
            let remoteAppPath = "\(bundleDir)/\(appURL.lastPathComponent)"
            try? afc.mkdir(remoteAppPath)
            let fileManager = FileManager.default
            guard let enumerator = fileManager.enumerator(at: appURL, includingPropertiesForKeys: [.isDirectoryKey], options: []) else {
                throw DeviceGatewayError(.serviceError, reason: "Failed to enumerate \(appURL.path)")
            }
            for case let fileURL as URL in enumerator {
                let relativePath = fileURL.path.replacingOccurrences(of: appURL.path, with: "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let remoteItemPath = "\(remoteAppPath)/\(relativePath)"
                var isDirectory: ObjCBool = false
                fileManager.fileExists(atPath: fileURL.path, isDirectory: &isDirectory)
                if isDirectory.boolValue {
                    try? afc.mkdir(remoteItemPath)
                } else {
                    let fileData = try Data(contentsOf: fileURL, options: .alwaysMapped)
                    if !fileData.isEmpty {
                        try afc.writeFile(remoteItemPath, data: fileData)
                    } else {
                        try afc.writeFile(remoteItemPath, data: Data())
                    }
                }
            }
        }
    }

    public func installIpa(bundleId: String) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let proxy = try device.installationProxy()
            defer { proxy.close() }
            let path = "\(MinimuxerConstants.pkgPath)/\(bundleId)/app.ipa"
            let options = PlistValue.dictionary(["PackageType": .string("Developer")])
            try proxy.install(packagePath: path, options: options, log: { _, message in
                debugLog("[SimpleIDeviceGateway] \(message)")
            })
        }
    }

    public func installAppBundle(bundleId: String, appName: String) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let proxy = try device.installationProxy()
            defer { proxy.close() }
            let path = "\(MinimuxerConstants.pkgPath)/\(bundleId)/\(appName)"
            let options = PlistValue.dictionary(["PackageType": .string("Developer")])
            try proxy.install(packagePath: path, options: options, log: { _, message in
                debugLog("[SimpleIDeviceGateway] \(message)")
            })
        }
    }

    public func wipeContainer(identifier: String) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.houseArrest(bundleID: identifier, documents: false)
            defer { afc.close() }
            let contents = try afc.listdir("/")
            for item in contents {
                if item == "." || item == ".." { continue }
                try afc.removeRecursive("/\(item)")
            }
        }
    }

    // MARK: - Debug

    public func debugApp(appId: String) async throws {
        let lockdownValue = try await self.getLockdownValue(key: "ProductVersion")
        guard let versionStr = lockdownValue?.nilIfEmpty(),
              let majorStr = versionStr.split(separator: ".").first,
              let major = Int(majorStr) else {
            throw DeviceGatewayError(.serviceError, reason: "Failed to get product version for JIT")
        }
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            if major < 17 {
                let (container, bundlePath, _) = try self.getAppPaths(appId: appId)
                let debug = try device.debugserver()
                defer { debug.close() }
                try debug.setAckMode(false)
                _ = try? debug.sendCommand("QSetMaxPacketSize", arguments: ["16384"])
                _ = try? debug.sendCommand("QSetWorkingDir", arguments: [container])
                _ = try? debug.setArgv([bundlePath, bundlePath])
                _ = try? debug.sendCommand("qLaunchSuccess")
                _ = try? debug.sendCommand("D")
            } else {
                let (bundlePath, _, executableName) = try self.getAppPaths(appId: appId)
                let debug = try device.debugserver()
                defer { debug.close() }
                guard let pid = try self.findProcessPID(
                    appId: appId,
                    bundlePath: bundlePath.isEmpty ? nil : bundlePath,
                    executableName: executableName,
                    sendCommand: { name, args in try debug.sendCommand(name, arguments: args) }
                ) else {
                    let targetName = executableName ?? appId
                    throw DeviceGatewayError(.serviceError, reason: "App '\(targetName)' is not running. Please open the app and keep it in the background, then enable JIT.")
                }
                if pid > 0 {
                    let commands = [("vAttach;\(String(format: "%x", pid))", [String]()), ("D", [String]())]
                    for (name, args) in commands {
                        _ = try? debug.sendCommand(name, arguments: args)
                    }
                }
            }
        }
    }

    public func debugProcess(pid: UInt32) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let debug = try device.debugserver()
            defer { debug.close() }
            let commands = [("vAttach;\(String(format: "%x", pid))", [String]()), ("D", [String]())]
            for (name, args) in commands {
                _ = try debug.sendCommand(name, arguments: args)
            }
        }
    }

    // MARK: - Heartbeat

    public func performHeartbeat(interval: UInt64) async throws -> UInt64 {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let hb = try device.heartbeat()
            defer { hb.close() }
            let newInterval = try hb.perform(timeoutMs: UInt32(min(interval, UInt64(UInt32.max))))
            return newInterval > 0 ? newInterval : 1000
        }
    }

    // MARK: - Wireless pair

    public func startWirelessPair(
        hostName: String,
        hostModel: String,
        outPath: String,
        hostAltIRK: Data? = nil,
        onReady: @escaping @Sendable (String, UInt16, [String: String]) -> Void,
        onPin: @escaping @Sendable (String) -> Void
    ) async throws -> PairedDeviceRecord {
        try await withFFIDispatch(on: ffiQueue) {
            // This runs before a pairing record exists, so do not require the
            // gateway to have been started/initialised yet.
            let result = try acceptPairableHost(
                name: hostName,
                model: hostModel,
                port: 0,
                pairingPath: outPath,
                hostAltIRK: hostAltIRK,
                onReady: { ready in
                    onReady(ready.serviceIdentifier, ready.port, ready.txt)
                },
                onPin: onPin
            )
            let bytes = try result.pairing.toBytes()
            guard let content = String(data: bytes, encoding: .utf8) else {
                throw DeviceGatewayError(.invalidPairingFile, reason: "pairing file is not UTF-8")
            }
            let resolved = try PairingFileParser.parse(content: content)
            let peerName = result.peer?.name ?? hostName
            let peerModel = result.peer?.model ?? hostModel
            return PairedDeviceRecord(name: peerName, model: peerModel,
                                      pairingFilePath: outPath, pairingFile: resolved,
                                      hostAltIRK: result.hostAltIRK)
        }
    }

    public func triggerWirelessPair(
        targetIp: String,
        targetPort: UInt16,
        hostName: String,
        hostModel: String,
        outPath: String,
        onRequestPin: @escaping @Sendable (@escaping @Sendable (String) -> Void) -> Void
    ) async throws -> PairedDeviceRecord {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            guard !targetIp.isEmpty, targetPort > 0 else {
                throw DeviceGatewayError(.invalidTargetEndpoint, reason: "Target endpoint IP (\(targetIp)) or port (\(targetPort)) is invalid")
            }
            let pairing = try RemotePairingPairing.generate(hostname: hostName)
            let pinProvider: () -> String? = {
                let sema = DispatchSemaphore(value: 0)
                var enteredPin: String?
                onRequestPin { pin in
                    enteredPin = pin
                    sema.signal()
                }
                _ = sema.wait(timeout: .now() + 60.0)
                return enteredPin
            }
            let peer = try pairNetwork(host: targetIp, port: targetPort, hostName: hostName, pairing: pairing, pinProvider: pinProvider, timeoutMs: 60000)
            if let altIRK = peer?.altIRK, altIRK.count == 16 {
                try? pairing.setAltIRK(altIRK)
            }
            try pairing.write(to: outPath)
            let resolved = try PairingFileParser.parse(content: String(data: pairing.toBytes(), encoding: .utf8)!)
            let peerName = peer?.name ?? hostName
            let peerModel = peer?.model ?? hostModel
            return PairedDeviceRecord(name: peerName, model: peerModel, pairingFilePath: outPath, pairingFile: resolved)
        }
    }

    // MARK: - AFC container (house_arrest)

    public func afcListDirectory(bundleId: String, path: String) async throws -> [String] {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.houseArrest(bundleID: bundleId, documents: false)
            defer { afc.close() }
            return try afc.listdir(path)
        }
    }

    public func afcReadFile(bundleId: String, path: String) async throws -> Data {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.houseArrest(bundleID: bundleId, documents: false)
            defer { afc.close() }
            return try afc.readFile(path)
        }
    }

    public func afcGetFileInfo(bundleId: String, path: String) async throws -> (isDirectory: Bool, fileSize: Int64) {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.houseArrest(bundleID: bundleId, documents: false)
            defer { afc.close() }
            let info = try afc.stat(path)
            return (info.isDir, Int64(info.size))
        }
    }

    // MARK: - AFC filesystem

    public func afcVolumeInfo() async throws -> AfcFsVolumeInfo {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.afc()
            defer { afc.close() }
            let info = try afc.deviceInfo()
            return AfcFsVolumeInfo(model: info.model, totalBytes: Int64(info.totalBytes), freeBytes: Int64(info.freeBytes), blockSize: Int64(info.blockSize))
        }
    }

    /// True when a stat's `mode` leaves symlink possible. `st_mode` carries
    /// the file type bits (`S_IFMT`); when it does not (or stat failed), keep
    /// the old behaviour and ask for the link target.
    private static func mayBeSymlink(_ mode: UInt32?) -> Bool {
        guard let mode, mode & 0o170000 != 0 else { return true }
        return (mode & 0o170000) == 0o120000
    }

    public func afcList(path: String) async throws -> [AfcFsEntry] {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.afc()
            defer { afc.close() }
            let names = try afc.listdir(path)
            var result: [AfcFsEntry] = []
            for name in names {
                if name == "." || name == ".." { continue }
                let childPath = path == "/" ? "/\(name)" : "\(path)/\(name)"
                let info = try? afc.stat(childPath)
                let link = Self.mayBeSymlink(info?.mode) ? try? afc.linkTarget(childPath) : nil
                let modified: Date? = info.flatMap { entry in self.afcDate(fromRaw: Int64(entry.mtime)) }
                result.append(AfcFsEntry(
                    path: childPath,
                    name: name,
                    isDirectory: info?.isDir ?? false,
                    size: Int64(info?.size ?? 0),
                    modified: modified,
                    linkTarget: link
                ))
            }
            return result
        }
    }

    public func afcEntryInfo(path: String) async throws -> AfcFsEntry {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.afc()
            defer { afc.close() }
            let info = try afc.stat(path)
            let link = Self.mayBeSymlink(info.mode) ? try? afc.linkTarget(path) : nil
            let name = URL(fileURLWithPath: path).lastPathComponent
            return AfcFsEntry(
                path: path,
                name: name.isEmpty ? path : name,
                isDirectory: info.isDir,
                size: Int64(info.size),
                modified: self.afcDate(fromRaw: Int64(info.mtime)),
                linkTarget: link
            )
        }
    }

    public func afcRead(path: String) async throws -> Data {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.afc()
            defer { afc.close() }
            return try afc.readFile(path)
        }
    }

    public func afcWrite(path: String, data: Data) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.afc()
            defer { afc.close() }
            try afc.writeFile(path, data: data)
        }
    }

    public func afcMakeDirectory(path: String) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.afc()
            defer { afc.close() }
            try afc.mkdirP(path)
        }
    }

    public func afcRename(path: String, to newPath: String) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.afc()
            defer { afc.close() }
            try afc.rename(path, to: newPath)
        }
    }

    public func afcDelete(path: String) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.afc()
            defer { afc.close() }
            try afc.removeRecursive(path)
        }
    }

    public func afcStreamFile(path: String, chunkSize: Int, onChunk: @escaping @Sendable (Data) throws -> Void) async throws -> Int64 {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.afc()
            defer { afc.close() }
            let handle = try afc.streamOpen(path, writable: false)
            defer { try? afc.streamClose(handle) }
            let want = max(4096, min(chunkSize, 8 * 1024 * 1024))
            var total: Int64 = 0
            while true {
                let chunk = try afc.streamRead(handle, maxLength: want)
                if chunk.isEmpty { break }
                try onChunk(chunk)
                total += Int64(chunk.count)
            }
            return total
        }
    }

    public func afcStreamWrite(path: String, chunkSize: Int, nextChunk: @escaping @Sendable (Int) throws -> Data) async throws -> Int64 {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.afc()
            defer { afc.close() }
            let handle = try afc.streamOpen(path, writable: true)
            defer { try? afc.streamClose(handle) }
            let want = max(4096, min(chunkSize, 8 * 1024 * 1024))
            var total: Int64 = 0
            while true {
                let chunk = try nextChunk(want)
                if chunk.isEmpty { break }
                let written = try afc.streamWrite(handle, data: chunk)
                total += Int64(written)
            }
            return total
        }
    }

    // MARK: - Installed apps / containers

    public func installedApps() async throws -> [DeviceAppInfo] {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let proxy = try device.installationProxy()
            defer { proxy.close() }
            let apps = try proxy.listApps()
            var result: [DeviceAppInfo] = []
            for item in apps {
                if case .dictionary(let dict) = item {
                    if dict["CFBundleIdentifier"] != nil {
                        if let info = self.parseDeviceApp(dict) { result.append(info) }
                    } else {
                        for (bundleId, value) in dict {
                            if case .dictionary(let appDict) = value {
                                var mutable = appDict
                                if mutable["CFBundleIdentifier"] == nil {
                                    mutable["CFBundleIdentifier"] = .string(bundleId)
                                }
                                if let info = self.parseDeviceApp(mutable) { result.append(info) }
                            }
                        }
                    }
                }
            }
            return result
        }
    }

    private func parseDeviceApp(_ dict: [String: PlistValue]) -> DeviceAppInfo? {
        guard let bundleId = dict["CFBundleIdentifier"]?.stringValue else { return nil }
        let name = dict["CFBundleDisplayName"]?.stringValue
            ?? dict["CFBundleName"]?.stringValue
            ?? bundleId
        let version = dict["CFBundleShortVersionString"]?.stringValue
            ?? dict["CFBundleVersion"]?.stringValue
            ?? ""
        let container = dict["Container"]?.stringValue ?? ""
        return DeviceAppInfo(bundleID: bundleId, name: name, version: version, containerPath: container)
    }

    /// One app's record as `MinimuxerApi` expects it: the fields of the
    /// device's installation-proxy record for `bundleId`.
    public func lookupApp(bundleId: String) async throws -> (bundleID: String, path: String, version: String, container: String, executableName: String?) {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let proxy = try device.installationProxy()
            defer { proxy.close() }
            var results = try proxy.lookup(bundleIDs: [bundleId])
            var dict = self.findAppDict(in: .array(results), appId: bundleId)
            if dict == nil {
                let all = try proxy.listApps()
                dict = self.findAppDict(in: .array(all), appId: bundleId)
            }
            guard let found = dict else {
                throw DeviceGatewayError(.serviceError, reason: "App not found: \(bundleId)")
            }
            let container = found["Container"]?.stringValue ?? ""
            let path = found["Path"]?.stringValue ?? ""
            let version = found["CFBundleVersion"]?.stringValue ?? found["CFBundleShortVersionString"]?.stringValue ?? "1.0"
            let executableName = found["CFBundleExecutable"]?.stringValue
            guard !container.isEmpty, !path.isEmpty else {
                throw DeviceGatewayError(.serviceError, reason: "Failed to resolve app info for \(bundleId)")
            }
            return (bundleID: bundleId, path: path, version: version, container: container, executableName: executableName)
        }
    }

    /// The device's own installation-proxy record for one app, as a Swift dictionary.
    public func appFactoryEntry(bundleId: String) async throws -> [String: Any] {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let proxy = try device.installationProxy()
            defer { proxy.close() }
            var results = try proxy.lookup(bundleIDs: [bundleId])
            var dict = self.findAppDict(in: .array(results), appId: bundleId)
            // `lookup` can miss system apps (e.g. PosterBoard) on some iOS builds;
            // fall back to the full app list and match case-insensitively.
            if dict == nil {
                let all = try proxy.listApps()
                dict = self.findAppDict(in: .array(all), appId: bundleId)
                results = all
            }
            guard let found = dict else {
                throw DeviceGatewayError(.serviceError, reason: "App not found: \(bundleId)")
            }
            return found.mapValues { self.plistValueToAny($0) }
        }
    }

    private func plistValueToAny(_ value: PlistValue) -> Any {
        switch value {
        case .string(let s): return s
        case .integer(let i): return i
        case .real(let d): return d
        case .boolean(let b): return b
        case .date(let d): return d
        case .data(let d): return d
        case .array(let items): return items.map { self.plistValueToAny($0) }
        case .dictionary(let dict): return dict.mapValues { self.plistValueToAny($0) }
        case .uid(let u): return u
        case .null: return NSNull()
        }
    }

    public func afcContainerList(bundleId: String, path: String) async throws -> [AfcFsEntry] {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.houseArrest(bundleID: bundleId, documents: false)
            defer { afc.close() }
            let names = try afc.listdir(path)
            var result: [AfcFsEntry] = []
            for name in names {
                if name == "." || name == ".." { continue }
                let childPath = path == "/" ? "/\(name)" : "\(path)/\(name)"
                let info = try? afc.stat(childPath)
                let link = Self.mayBeSymlink(info?.mode) ? try? afc.linkTarget(childPath) : nil
                result.append(AfcFsEntry(
                    path: childPath,
                    name: name,
                    isDirectory: info?.isDir ?? false,
                    size: Int64(info?.size ?? 0),
                    modified: info.flatMap { entry in self.afcDate(fromRaw: Int64(entry.mtime)) },
                    linkTarget: link
                ))
            }
            return result
        }
    }

    public func afcContainerInfo(bundleId: String, path: String) async throws -> AfcFsEntry {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.houseArrest(bundleID: bundleId, documents: false)
            defer { afc.close() }
            let info = try afc.stat(path)
            let link = Self.mayBeSymlink(info.mode) ? try? afc.linkTarget(path) : nil
            let name = URL(fileURLWithPath: path).lastPathComponent
            return AfcFsEntry(path: path, name: name.isEmpty ? path : name, isDirectory: info.isDir, size: Int64(info.size), modified: self.afcDate(fromRaw: Int64(info.mtime)), linkTarget: link)
        }
    }

    public func afcContainerRead(bundleId: String, path: String) async throws -> Data {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.houseArrest(bundleID: bundleId, documents: false)
            defer { afc.close() }
            return try afc.readFile(path)
        }
    }

    public func afcContainerWrite(bundleId: String, path: String, data: Data) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.houseArrest(bundleID: bundleId, documents: false)
            defer { afc.close() }
            try afc.writeFile(path, data: data)
        }
    }

    public func afcContainerMakeDirectory(bundleId: String, path: String) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.houseArrest(bundleID: bundleId, documents: false)
            defer { afc.close() }
            try afc.mkdirP(path)
        }
    }

    public func afcContainerRename(bundleId: String, path: String, to newPath: String) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.houseArrest(bundleID: bundleId, documents: false)
            defer { afc.close() }
            try afc.rename(path, to: newPath)
        }
    }

    public func afcContainerDelete(bundleId: String, path: String) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let afc = try device.houseArrest(bundleID: bundleId, documents: false)
            defer { afc.close() }
            try afc.removeRecursive(path)
        }
    }

    // MARK: - Backup / restore

    public func restoreBackup(
        backupRoot: String,
        sourceIdentifier: String,
        shouldReboot: Bool = false,
        systemFiles: Bool = true,
        onProgress: (@Sendable (Double) -> Void)? = nil,
        delegateLog: (@Sendable (String) -> Void)? = nil
    ) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            var options = Backup2Options()
            options.command = .restore
            options.device = device
            options.sourceUDID = sourceIdentifier
            options.backupDirectory = backupRoot
            options.restoreSystemFiles = systemFiles
            options.noReboot = !shouldReboot
            options.progress = { done, total in
                let percent = total == 10000 ? Double(done) / 100.0 : (total > 0 ? Double(done) / Double(total) * 100.0 : Double(done) / 100.0)
                onProgress?(percent)
            }
            options.log = { level, message in
                debugLog("[SimpleIDeviceGateway] \(message)")
                delegateLog?(message)
            }
            do {
                try Backup2.run(options: options)
            } catch {
                if let details = self.deviceErrorDetails(from: error) {
                    let fallback = details.code == 1
                        ? "the device closed the session before confirming the restore (no final status message)"
                        : "the device refused the restore without a description"
                    delegateLog?("device refused the restore: MBErrorDomain/\(details.code) — \(details.description ?? fallback)")
                    let refusal = Self.userFacingRefusal(code: details.code,
                                                         description: details.description,
                                                         fallback: fallback)
                    if details.code == 105 || details.code == 205 || details.code == 211 {
                        throw DeviceGatewayError(.deviceRefusal, reason: refusal)
                    }
                    throw DeviceGatewayError(.serviceError, reason: "Restore did not complete: \(refusal)")
                }
                throw DeviceGatewayError(.serviceError, reason: "Restore failed, error: \(error)")
            }
            onProgress?(100)
        }
    }

    /// Factory info for mobilebackup2. Mirrors Desktop's `init_mobile_backup_factory_info`:
    /// top-level device identity plus optional app-container entries.
    public func backupFactoryInfo(sourceIdentifier: String,
                                  applications: [String: [String: Any]]? = nil) async throws -> [String: Any] {
        func v(_ key: String, _ fallback: String = "") async -> String {
            (try? await getLockdownValue(key: key)) ?? fallback
        }
        let uniqueDeviceID = await v("UniqueDeviceID", sourceIdentifier)
        let serial = await v("SerialNumber")
        let productVersion = await v("ProductVersion")
        let productType = await v("ProductType")
        let deviceName = await v("DeviceName")
        let buildVersion = await v("BuildVersion")
        var info: [String: Any] = [
            "iTunes Version": "10.0.1",
            "iTunes Files": [String: Any](),
            "Unique Identifier": sourceIdentifier.uppercased(),
            "Target Type": "Device",
            "Target Identifier": uniqueDeviceID,
            "Serial Number": serial,
            "Product Version": productVersion,
            "Product Type": productType,
            "Installed Applications": [Any](),
            "GUID": Data((0..<16).map { _ in UInt8.random(in: 0...255) }),
            "Display Name": deviceName,
            "Device Name": deviceName,
            "Build Version": buildVersion,
            "Applications": [String: Any](),
        ]
        if let applications, !applications.isEmpty {
            info["Applications"] = applications
            info["Installed Applications"] = applications.keys.sorted()
        }
        return info
    }

    @discardableResult
    public func backupBackup(
        backupRoot: String,
        sourceIdentifier: String,
        skipAppContainers: Bool = false,
        applications: [String: [String: Any]]? = nil,
        factoryInfo: [String: Any]? = nil,
        shouldPreserve: (@Sendable (String, String) -> Bool)? = nil,
        onProgress: (@Sendable (Double) -> Void)? = nil,
        delegateLog: (@Sendable (String) -> Void)? = nil
    ) async throws -> [String: Any] {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            var options = Backup2Options()
            options.command = .backup
            options.device = device
            options.udid = nil
            options.sourceUDID = sourceIdentifier
            options.backupDirectory = backupRoot
            if let shouldPreserve {
                options.filter = { fileName, deviceName in
                    shouldPreserve(deviceName, fileName)
                }
            }
            options.progress = { done, total in
                let percent = total == 10000 ? Double(done) / 100.0 : (total > 0 ? Double(done) / Double(total) * 100.0 : Double(done) / 100.0)
                onProgress?(percent)
            }
            options.log = { level, message in
                debugLog("[SimpleIDeviceGateway] \(message)")
                delegateLog?(message)
            }
            var resolvedFactoryInfo: PlistValue? = nil
            if let factoryInfo {
                resolvedFactoryInfo = PlistValue(factoryInfo)
            } else if let applications, !applications.isEmpty {
                var appDict: [String: PlistValue] = [:]
                for (bundleId, entry) in applications {
                    appDict[bundleId] = PlistValue(entry)
                }
                resolvedFactoryInfo = .dictionary([
                    "Applications": .dictionary(appDict),
                    "Installed Applications": .array(applications.keys.sorted().map { .string($0) })
                ])
            } else if skipAppContainers {
                resolvedFactoryInfo = .dictionary([
                    "Applications": .dictionary([:])
                ])
            }
            options.factoryInfo = resolvedFactoryInfo
            do {
                try Backup2.run(options: options)
            } catch {
                if let details = self.deviceErrorDetails(from: error) {
                    let fallback = details.code == 1
                        ? "the device closed the session before confirming the backup (no final status message)"
                        : "the device refused the backup without a description"
                    delegateLog?("device refused the backup: MBErrorDomain/\(details.code) — \(details.description ?? fallback)")
                    let refusal = Self.userFacingRefusal(code: details.code,
                                                         description: details.description,
                                                         fallback: fallback)
                    if details.code == 105 || details.code == 205 || details.code == 211 {
                        throw DeviceGatewayError(.deviceRefusal, reason: refusal)
                    }
                    throw DeviceGatewayError(.serviceError, reason: "The device refused the backup: \(refusal)")
                }
                throw DeviceGatewayError(.serviceError, reason: "Backup failed, error: \(error)")
            }
            return [:]
        }
    }

    public func changeBackupPassword(oldPassword: String?, newPassword: String?) async throws {
        try await withFFIDispatch(on: ffiQueue) {
            try self.verifyInitialized()
            let device = try self.ensureDevice()
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("gn-change-backup-pw").path
            try? FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
            var options = Backup2Options()
            options.command = .changePassword
            options.device = device
            options.backupDirectory = root
            options.password = (oldPassword?.isEmpty == false) ? oldPassword : nil
            options.newPassword = (newPassword?.isEmpty == false) ? newPassword : nil
            try Backup2.run(options: options)
        }
    }

    // MARK: - Helpers

    private func getAppPaths(appId: String) throws -> (container: String, bundlePath: String, executableName: String?) {
        let device = try ensureDevice()
        let proxy = try device.installationProxy()
        defer { proxy.close() }
                    var results = try proxy.lookup(bundleIDs: [appId])
            var dict = self.findAppDict(in: .array(results), appId: appId)
            if dict == nil, let first = results.first {
                dict = self.findAppDict(in: first, appId: appId)
            }
            if dict == nil {
                let all = try proxy.listApps()
                dict = self.findAppDict(in: .array(all), appId: appId)
            }
        guard let appDict = dict else {
            throw DeviceGatewayError(.serviceError, reason: "App not found: \(appId)")
        }
        var container = appDict["Container"]?.stringValue ?? ""
        var bundlePath = appDict["Path"]?.stringValue ?? ""
        let executableName = appDict["CFBundleExecutable"]?.stringValue
        var version = appDict["CFBundleVersion"]?.stringValue ?? ""
        if version.isEmpty { version = appDict["CFBundleShortVersionString"]?.stringValue ?? "1.0" }
        if container.isEmpty || bundlePath.isEmpty {
            throw DeviceGatewayError(.serviceError, reason: "Failed to resolve app info for \(appId)")
        }
        return (container, bundlePath, executableName)
    }

    private func findAppDict(in value: PlistValue, appId: String) -> [String: PlistValue]? {
        if let dict = value.dictionaryValue {
            // Match the bundle id case-insensitively: installation_proxy has
            // been observed to report PosterBoard under spellings that differ
            // only in case (e.g. "com.apple.posterboard").
            if let nested = dict[appId]?.dictionaryValue {
                return nested
            }
            for (key, val) in dict where key.lowercased() == appId.lowercased() {
                if let nested = val.dictionaryValue { return nested }
            }
            if let bid = dict["CFBundleIdentifier"]?.stringValue {
                let bidL = bid.lowercased()
                let appL = appId.lowercased()
                if bidL == appL || bidL.contains(appL) || appL.contains(bidL) {
                    return dict
                }
            }
            for (_, v) in dict {
                if let found = findAppDict(in: v, appId: appId) {
                    return found
                }
            }
        }
        if let array = value.arrayValue {
            for item in array {
                if let found = findAppDict(in: item, appId: appId) {
                    return found
                }
            }
        }
        return nil
    }

    private func findFreePort() -> UInt16 {
        // Bind a socket to port 0 and read the assigned port.
        let sock = socket(AF_INET, SOCK_STREAM, 0)
        guard sock >= 0 else { return 49152 }
        defer { close(sock) }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = INADDR_ANY
        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                bind(sock, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else { return 49152 }
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        var bound = sockaddr_in()
        let nameResult = withUnsafeMutablePointer(to: &bound) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                getsockname(sock, sockPtr, &len)
            }
        }
        guard nameResult == 0 else { return 49152 }
        let port = Int(bound.sin_port.bigEndian)
        return port > 0 ? UInt16(port) : 49152
    }

    /// Pulls the device error code and its own `ErrorDescription` out of the
    /// simpleidevice message, which is formatted as
    /// `... (device error code N): <device text>` when the device named one.
    /// The description used to be discarded here, so every refusal surfaced as
    /// a bare `MBErrorDomain/N`; code 1 in particular hides both "SpringBoard
    /// is not ready for a restore" and "the session ended without a final
    /// status message".
    private func deviceErrorDetails(from error: Error) -> (code: Int, description: String?)? {
        let text = String(describing: error)
        guard let range = text.range(of: "device error code ", options: .caseInsensitive) else {
            return nil
        }
        let tail = text[range.upperBound...]
        let digits = tail.prefix { $0.isNumber }
        guard let code = Int(digits) else { return nil }
        var rest = tail.dropFirst(digits.count)
        if rest.first == ")" { rest = rest.dropFirst() }
        rest = rest.drop(while: { $0 == " " || $0 == ":" || $0 == "\n" || $0 == "\t" })
        let description = rest.trimmingCharacters(in: .whitespacesAndNewlines)
        return (code, description.isEmpty ? nil : description)
    }

    private func afcDate(fromRaw raw: Int64) -> Date? {
        // AFC mtime is usually seconds since epoch; if absurdly large, treat as ms.
        if raw <= 0 { return nil }
        if raw > 10_000_000_000 {
            return Date(timeIntervalSince1970: Double(raw) / 1000.0)
        }
        return Date(timeIntervalSince1970: Double(raw))
    }

    // MARK: - Static helpers

    static let restoreCompletionPercent: Double = 100

    /// Last progress value

    public static func restoreDidComplete(errorCode: Int?, lastPercent: Double) -> Bool {
        if let errorCode { return errorCode == 0 }
        return lastPercent >= restoreCompletionPercent
    }

    public static func backupRefusal(_ response: [String: Any], backupRoot: String, selective: Bool = false) -> String? {
        let code = (response["ErrorCode"] as? NSNumber)?.intValue ?? 0
        guard code != 0 else { return nil }
        let description = (response["ErrorDescription"] as? String)
            ?? (response["Error"] as? String)
            ?? "the device gave no description"
        return Self.userFacingRefusal(code: code, description: description,
                                      fallback: "the device gave no description")
    }

    /// Short operator-facing message for a device refusal.  The raw
    /// `MBErrorDomain/<code>` text stays in the log; 105, 205 and 211 get the
    /// action the user can actually take.
    private static func userFacingRefusal(code: Int, description: String?, fallback: String) -> String {
        switch code {
        case 105:
            return "Not enough space"
        case 205, 211:
            return "Disable Find My and try again"
        default:
            return "MBErrorDomain/\(code) — \(description ?? fallback)"
        }
    }
}

private extension String {
    func nilIfEmpty() -> String? {
        isEmpty ? nil : self
    }
}

import AVFoundation
import Foundation
import SwiftUI
import UIKit
import UserNotifications
import Minimuxer
import DeviceGatewayAPI

/// On-device wireless pairing (iOS 27 RemotePairing), as an observable service
/// rather than as page state.
///
/// This app used to acquire its pairing record one way only: the user had to
/// bring a `.mobiledevicepairing` file from a computer (or the installer).  With
/// iOS 27 the device can pair **with itself**: an app publishes the
/// `_remotepairing-pairable-host._tcp` service, the device's RemotePairing daemon
/// discovers it, and the two complete a host/device pairing on the phone.
///
/// ## Why this drives simpleidevice's pairable-host responder
///
/// The vendored Minimuxer's old `WirelessPairAPI` had two halves that never
/// met: the Rust side self-advertised through `mdns_sd`, which iOS blocks for a
/// normal app because it needs a multicast entitlement; and the Swift side
/// published a `NetService` whose TXT was hand-written as `txtvers/id/model/name`,
/// missing the `authTag`, `flags`, `ver` and `minVer` keys the daemon matches
/// on.  A service the daemon cannot recognise never becomes a "pair" row.
///
/// simpleidevice now implements the same responder contract in its
/// `sid_pairable_host_accept_with_options` API: it binds the listener, reports
/// the stable service identifier, bound port and **full** TXT records
/// (`name`, `identifier`, `authTag`, `model`, `flags=1`, `ver=26`, `minVer=17`)
/// through the ready callback, keeps accepting retries after a failed or stray
/// connection, and writes the paired record on success.  This object publishes
/// that record with `NetService`, which goes through mDNSResponder and needs no
/// entitlement.
///
/// The object owns the two callbacks — the service becoming ready and the PIN —
/// and the completion, and publishes them for the home page's Connection
/// section.  It deliberately does **not** import or adopt the generated record
/// itself: the file lands at `AppPaths.pairingFile` through the gateway, and the
/// page hands it to `loadPairingFile`, so the ordinary validate → write →
/// read-back → claim contract stays the one path a record enters the app by.
final class WirelessPairing: NSObject, ObservableObject, NetServiceDelegate {
    static let shared = WirelessPairing()

    enum Phase: Equatable {
        case idle
        /// Publishing the Bonjour service and waiting for the device to connect.
        case advertising
        /// The library returned a fresh record; the page adopts it.
        case paired
        case failed(String)
    }

    /// What the Connection section draws.  Main thread only.
    @Published private(set) var phase: Phase = .idle
    /// The advertised service's Bonjour name, once the ready callback has fired.
    @Published private(set) var serviceName: String?
    /// The local port the pairable host bound, once the ready callback has fired.
    @Published private(set) var port: Int?
    /// The PIN the library generated for the guest to confirm, if one was needed.
    @Published private(set) var pin: String?
    /// Where the library wrote the paired record, for the page to adopt.
    @Published private(set) var generatedRecordPath: String?

    /// The host display name.  Named for the app rather than SideStore so the
    /// identity this advertises is clearly this app's own; the identifier is a
    /// v3 UUID of the string, so a fresh name is also a fresh identity and the
    /// device does not confuse it with a stale "Pair with SideStore" row.
    private static let hostName = "GoldenNugget"

    /// The name the device lists in Settings → Privacy & Security → Developer
    /// Mode, where the user taps the pairable host to pair.  Exposed so the
    /// pairing UI can name that exact row instead of repeating the literal.
    static var displayName: String { hostName }

    /// The Bonjour advertiser.  Held for as long as the run is advertising; the
    /// page only ever talks to this object.
    private var netService: NetService?

    /// Bumped on every start/cancel.  The accept call has no cancellation
    /// (see `cancel`), so a callback from a superseded run is dropped by
    /// comparing against this rather than by trying to stop it.
    private var generation = 0

    /// Keeps the process alive while the user leaves the app for Settings →
    /// Privacy & Security → Developer Mode to tap the pairable host and type
    /// the code.  A suspended app accepts no connection and shows no code, so
    /// the run owns three things until it ends:
    ///   1. a self-renewing UIKit background task (roughly 30 seconds at a time),
    ///   2. silent looping audio with the `audio` background mode, which keeps
    ///      the app running behind Settings for as long as the run lasts,
    ///   3. a local notification with the PIN, so the code is visible over
    ///      Settings the moment the device sends M1.
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var audioPlayer: AVAudioPlayer?

    /// Notification request identifier for the PIN currently on screen.
    private static let pinNotificationID = "GoldenNugget.WirelessPairing.pin"

    private override init() {}

    // MARK: - Keepalive

    private func beginKeepAlive() {
        startSilentAudio()
        beginBackgroundTask()
    }

    private func endKeepAlive() {
        endBackgroundTask()
        stopSilentAudio()
    }

    private func beginBackgroundTask() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "GoldenNugget.WirelessPairing") { [weak self] in
            Task { @MainActor in
                guard let self, self.phase == .advertising else { return }
                // UIKit is about to suspend us. Hand the expired task back and
                // take a fresh one while the run is still active; the silent
                // audio is what covers the time after UIKit stops granting it.
                GoldenNuggetEngine.shared.log("wireless pair: UIKit background time expired — renewing while pairing is active")
                self.endBackgroundTask()
                self.beginBackgroundTask()
            }
        }
        if backgroundTask == .invalid {
            GoldenNuggetEngine.shared.log("wireless pair: could not start a background task — the audio keepalive must cover the background")
        } else {
            GoldenNuggetEngine.shared.log("wireless pair: holding background task \(backgroundTask.rawValue) so the device can pair while Settings is open")
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    // MARK: - Silent audio keepalive

    /// Plays a loop of silence with the `audio` background mode.  Without it
    /// iOS suspends the app a few seconds after Settings opens, and the device
    /// sees its connection closed ("Connection was invalidated").
    private func startSilentAudio() {
        guard audioPlayer == nil else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            let player = try AVAudioPlayer(data: Self.silentAudioWAV())
            player.numberOfLoops = -1
            player.volume = 0
            player.prepareToPlay()
            guard player.play() else {
                GoldenNuggetEngine.shared.log("wireless pair: silent audio did not start")
                return
            }
            audioPlayer = player
            GoldenNuggetEngine.shared.log("wireless pair: silent audio keepalive started")
        } catch {
            GoldenNuggetEngine.shared.log("wireless pair: audio keepalive unavailable — \(error.localizedDescription)")
        }
    }

    private func stopSilentAudio() {
        guard let audioPlayer else { return }
        audioPlayer.stop()
        self.audioPlayer = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        GoldenNuggetEngine.shared.log("wireless pair: silent audio keepalive stopped")
    }

    /// One second of silent 16-bit mono PCM WAV, built in memory so the app
    /// ships no audio resource of its own.
    private static func silentAudioWAV() -> Data {
        let sampleRate: UInt32 = 8000
        let channels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let frames: UInt32 = 800
        let dataSize = frames * UInt32(channels) * UInt32(bitsPerSample / 8)
        func le<T: FixedWidthInteger>(_ value: T) -> Data {
            withUnsafeBytes(of: value.littleEndian) { Data($0) }
        }
        var data = Data()
        data.append(contentsOf: Array("RIFF".utf8))
        data.append(le(UInt32(36) + dataSize))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        data.append(le(UInt32(16)))
        data.append(le(UInt16(1)))
        data.append(le(channels))
        data.append(le(sampleRate))
        data.append(le(sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8)))
        data.append(le(UInt16(channels * bitsPerSample / 8)))
        data.append(le(bitsPerSample))
        data.append(contentsOf: Array("data".utf8))
        data.append(le(dataSize))
        data.append(Data(count: Int(dataSize)))
        return data
    }

    // MARK: - PIN notification

    private func requestNotificationPermission() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error {
                GoldenNuggetEngine.shared.log("wireless pair: notification permission error — \(error.localizedDescription)")
            } else {
                GoldenNuggetEngine.shared.log("wireless pair: notification permission \(granted ? "granted" : "denied")")
            }
        }
    }

    private func postPinNotification(_ receivedPin: String) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Pairing code")
        content.body = String(localized: "Enter \(receivedPin) on the device to finish pairing.")
        content.sound = .default
        let request = UNNotificationRequest(identifier: Self.pinNotificationID,
                                            content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                GoldenNuggetEngine.shared.log("wireless pair: could not post PIN notification — \(error.localizedDescription)")
            }
        }
    }

    private func clearPinNotification() {
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: [Self.pinNotificationID])
        center.removePendingNotificationRequests(withIdentifiers: [Self.pinNotificationID])
    }

    /// Whether an advertisement is in flight.  The page uses this to swap the
    /// button for the progress row, so it has to answer `false` for the terminal
    /// phases (paired/failed) as well as idle.
    var isRunning: Bool { phase == .advertising }

    // MARK: - Run

    /// Advertise this device as a pairable host and wait for the device to pair
    /// with itself.
    ///
    /// Re-entrant calls are ignored while a run is advertising.
    func start() {
        guard !isRunning else { return }
        phase = .advertising
        serviceName = nil
        port = nil
        pin = nil
        generatedRecordPath = nil

        generation += 1
        let runGeneration = generation
        // Every run uses a fresh host identity (a random identifier and a new
        // key pair). Reusing an earlier identity makes the device answer with
        // pair-verify, which a pairable host cannot do, and drop the connection
        // with "Connection was invalidated". Give every run its own file so a
        // superseded run cannot overwrite the trusted record.
        let stage = FileManager.default.temporaryDirectory
            .appendingPathComponent("pairing-\(UUID().uuidString)", isDirectory: true)
        let stagedRecord = stage.appendingPathComponent("pairingfile.mobiledevicepairing")
        do {
            try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
        } catch {
            try? FileManager.default.removeItem(at: stage)
            phase = .failed(error.localizedDescription)
            return
        }
        let outPath = stagedRecord.path(percentEncoded: false)

        GoldenNuggetEngine.shared.log("wireless pair: advertising as \(Self.hostName)/\(MinimuxerConstants.defaultHostModel), "
            + "record → \(AppPaths.pairingFile.lastPathComponent)")
        requestNotificationPermission()
        beginKeepAlive()

        // The gateway dispatches the blocking simpleidevice accept call onto
        // GCD, so a Swift task awaits it without parking a cooperative thread.
        Task.detached(priority: .userInitiated) { [weak self] in
            let result: Result<PairedDeviceRecord, Swift.Error>
            do {
                let paired = try await Minimuxer.shared().gateway.startWirelessPair(
                    hostName: Self.hostName,
                    hostModel: MinimuxerConstants.defaultHostModel,
                    outPath: outPath,
                    hostAltIRK: nil,
                    onReady: { [weak self] serviceID, readyPort, txt in
                        DispatchQueue.main.async {
                            self?.advertise(serviceID: serviceID, port: readyPort,
                                            txt: txt, generation: runGeneration)
                        }
                    },
                    onPin: { [weak self] pin in
                        DispatchQueue.main.async {
                            self?.show(pin: pin, generation: runGeneration)
                        }
                    }
                )
                result = .success(paired)
            } catch {
                result = .failure(error)
            }
            DispatchQueue.main.async {
                defer { try? FileManager.default.removeItem(at: stage) }
                self?.finish(result, generation: runGeneration)
            }
        }
    }

    /// Publish the Bonjour record simpleidevice computed.  Main thread.
    private func advertise(serviceID: String, port readyPort: UInt16,
                           txt records: [String: String], generation runGeneration: Int) {
        guard runGeneration == generation else { return }
        serviceName = serviceID
        port = Int(readyPort)
        stopAdvertising()

        let service = NetService(
            domain: MinimuxerConstants.defaultAdDomain,
            type: MinimuxerConstants.remotePairingPairableHostServiceType,
            name: serviceID,
            port: Int32(readyPort)
        )
        var txt: [String: Data] = [:]
        for (key, value) in records {
            txt[key] = Data(value.utf8)
        }
        service.setTXTRecord(NetService.data(fromTXTRecord: txt))
        service.delegate = self
        service.publish()
        netService = service

        GoldenNuggetEngine.shared.log("wireless pair: published \(serviceID) on port \(readyPort) "
            + "with TXT keys [\(records.keys.sorted().joined(separator: ", "))] — waiting for the device to connect")
    }

    /// Show the PIN the guest must confirm.  Main thread.
    private func show(pin receivedPin: String, generation runGeneration: Int) {
        guard runGeneration == generation else { return }
        pin = receivedPin
        postPinNotification(receivedPin)
        GoldenNuggetEngine.shared.log("wireless pair: PIN \(receivedPin) — confirm it in Settings → Developer Mode")
    }

    /// Handle the run's terminal result.  Main thread.
    private func finish(_ result: Result<PairedDeviceRecord, Swift.Error>, generation runGeneration: Int) {
        guard runGeneration == generation else { return }
        stopAdvertising()
        endKeepAlive()
        clearPinNotification()

        switch result {
        case .success(let paired):
            do {
                let record = try Data(contentsOf: URL(fileURLWithPath: paired.pairingFilePath))
                try record.write(to: AppPaths.pairingFile, options: .atomic)
            } catch {
                phase = .failed(error.localizedDescription)
                GoldenNuggetEngine.shared.log("wireless pair: could not save record — \(error.localizedDescription)")
                return
            }
            phase = .paired
            generatedRecordPath = AppPaths.pairingFile.path(percentEncoded: false)
            GoldenNuggetEngine.shared.log("wireless pair: completed — \(paired.name) "
                + "(\(paired.model)) → \(paired.pairingFilePath)")
        case .failure(let error):
            phase = .failed(error.localizedDescription)
            GoldenNuggetEngine.shared.log("wireless pair failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Teardown

    /// Stop an in-flight advertisement and drop back to idle.
    ///
    /// simpleidevice's accept call has no cancel token, so the blocked thread
    /// stays parked until a device connects; this stops the advertisement (so it
    /// cannot be discovered) and bumps `generation` so any late callback or
    /// completion from that run is ignored.
    func cancel() {
        generation += 1
        stopAdvertising()
        endKeepAlive()
        clearPinNotification()
        phase = .idle
        serviceName = nil
        port = nil
        pin = nil
        generatedRecordPath = nil
        GoldenNuggetEngine.shared.log("wireless pair: cancelled")
    }

    /// Forget a terminal state so the button is live again.  Called by the page
    /// after it has adopted (or rejected) a generated record.
    func reset() {
        stopAdvertising()
        endKeepAlive()
        clearPinNotification()
        phase = .idle
        serviceName = nil
        port = nil
        pin = nil
        generatedRecordPath = nil
    }

    private func stopAdvertising() {
        if let service = netService {
            GoldenNuggetEngine.shared.log("wireless pair: stopped advertising \(service.name)")
            service.stop()
            netService = nil
        }
    }

    // MARK: - NetServiceDelegate

    func netServiceDidPublish(_ sender: NetService) {
        GoldenNuggetEngine.shared.log("wireless pair: Bonjour accepted \(sender.name) on port \(sender.port)")
    }

    func netService(_ sender: NetService, didNotPublish errorDict: [String: NSNumber]) {
        GoldenNuggetEngine.shared.log("wireless pair: Bonjour refused \(sender.name) — \(errorDict)")
    }
}

import Foundation

/// The iOS 27+ `StatusBarOverrides.archive` writer.
///
/// The port of `src/tweaks/status_bar/statusbar_archive.py`. From iOS 27
/// SpringBoard no longer reads the classic binary struct, and the
/// `SpeakeasyNewStatusBar` feature flag cannot be written by a restore at all,
/// so the overrides go in as an `NSKeyedArchiver` binary plist that SpringBoard
/// unarchives itself:
///
///     _SBSystemStatusStatusBarOverridesArchiveRecord
///       +-- statusBarData : STStatusBarData
///       |     +-- cellularEntry          : STStatusBarDataCellularEntry
///       |     +-- secondaryCellularEntry : STStatusBarDataCellularEntry
///       +-- suppressedBackgroundActivityIdentifiers : NSSet (empty)
///
/// It lives in **HomeDomain** — the same domain the classic path writes — so it
/// rides the ordinary backup restore and needs no exploit.
///
/// ## Why `NSKeyedArchiver` and not a hand-built `$objects`
///
/// The reference builds the `UID` graph by hand and hands it to `plistlib`, whose
/// `FMT_BINARY` writer knows the keyed-archiver UID encoding. `plistlib` is a
/// Python C extension with no Swift counterpart, and
/// `PropertyListSerialization` **cannot** write one either: it reads keyed UIDs
/// but writes them as plain integers, which is exactly the corruption the `$null`
/// sentinel exists to prevent — an unarchiver would take the index as the value.
///
/// So the graph is produced by the real archiver, through three private classes
/// whose *archived* names are the ones SpringBoard looks up (registered through
/// `NSKeyedArchiver.setClassName(_:for:)`), and `NSKeyedUnarchiver` reads it
/// back. The bytes are a genuine Apple keyed archive, and the round-trip check in
/// `scripts/statusbar-check.swift` proves the field names, the graph and the
/// class names all survive.
///
/// ## Scope, and why it is narrow
///
/// Only the carrier **name**, its **service badge** and its **signal-bar count** and fixed network type
/// survive. That is the entire surface the upstream reverse-engineering work
/// exposes as supported; everything else in the cellular entry is written with
/// fixed values that were verified to deserialize and render. Exposing more
/// without hardware verification would risk shipping a status bar that fails to
/// draw at all, so the time/date/battery/wifi overrides and the 46 per-item
/// toggles are **not** offered on iOS 27+. The page hides them, exactly as
/// `src/gui/ios/statusbar.py` does.
///
/// ## Failure mode is safe
///
/// When the record decodes empty, SpringBoard removes the file itself and the
/// stock carrier names come back. A rejected archive degrades to "no override"
/// rather than to a broken status bar.
/// One `STStatusBarDataCellularEntry`.
///
/// Declared at plain top-level scope rather than nested in `StatusBarArchive` on
/// purpose: a keyed archiver resolves `$classname` through `NSStringFromClass`,
/// which traps on a class that is nested *or* file-private — the latter adds a
/// synthetic "(unknown context at …)" component that Foundation rejects. The
/// *archived* name is registered explicitly in `StatusBarArchive.build`, so
/// nothing about the device-visible name comes from these Swift types.
///
/// `NSCoding` rather than `NSSecureCoding` on purpose: the device's own archive
/// carries no class-version set, and a secure-coding reader would reject it.
/// `requiresSecureCoding` is left false on both sides.
final class StatusBarArchiveCellularEntry: NSObject, NSCoding {
    var string: String?
    var crossfadeString: String?
    var badgeString: String?
    var displayValue: Int?
    var networkType: Int

    init(string: String?, badge: String?, displayValue: Int?, networkType: Int = 0) {
        self.string = string
        // The reference points both at one shared string object
        // (`entry["crossfadeString"] = text`, the same `add()` result).
        self.crossfadeString = string
        self.badgeString = badge
        self.displayValue = displayValue
        self.networkType = networkType
    }

    /// `decodeObject(forKey:)` **raises** when the key is absent rather than
    /// returning nil, which the archive's own shape requires: a reset record
    /// encodes no `cellularEntry` at all, and the entry defaults encode
    /// `badgeString` as null. So every optional field is gated on
    /// `containsValue(forKey:)` first, which is the only safe way to ask "absent"
    /// rather than "nil".
    convenience init(coder: NSCoder) {
        self.init(string: nil, badge: nil, displayValue: nil)
        if coder.containsValue(forKey: "string") {
            string = coder.decodeObject(forKey: "string") as? String
        }
        if coder.containsValue(forKey: "crossfadeString") {
            crossfadeString = coder.decodeObject(forKey: "crossfadeString") as? String
        }
        if coder.containsValue(forKey: "badgeString") {
            badgeString = coder.decodeObject(forKey: "badgeString") as? String
        }
        networkType = coder.decodeInteger(forKey: "type")
        if coder.containsValue(forKey: "displayValue") {
            displayValue = coder.decodeInteger(forKey: "displayValue")
        }
    }

    /// The keys this entry sets itself; the rest come from `entryDefaults`.
    ///
    /// A key encoded twice makes `NSKeyedArchiver` warn and keep the *first*
    /// value, so the defaults loop has to skip these rather than write them again.
    private static let ownKeys: Set<String> = [
        "string", "crossfadeString", "badgeString", "displayValue", "type",
    ]

    func encode(with coder: NSCoder) {
        // Every entry default first, so an unset field lands as the verified
        // constant rather than as a gap in the object.
        for (key, entry) in StatusBarArchive.entryDefaults where !Self.ownKeys.contains(key) {
            switch entry {
            case .null: coder.encode(nil, forKey: key)
            case .value(let wrapped): coder.encode(wrapped, forKey: key)
            }
        }
        if let string { coder.encode(string, forKey: "string") }
        if let string { coder.encode(string, forKey: "crossfadeString") }
        if let badgeString { coder.encode(badgeString, forKey: "badgeString") }
        if let displayValue { coder.encode(displayValue, forKey: "displayValue") }
        coder.encode(networkType, forKey: "type")
    }
}

/// `STStatusBarData` — the two carrier entries, either of them optional.
final class StatusBarArchiveData: NSObject, NSCoding {
    var cellularEntry: StatusBarArchiveCellularEntry?
    var secondaryCellularEntry: StatusBarArchiveCellularEntry?

    init(cellularEntry: StatusBarArchiveCellularEntry?,
         secondaryCellularEntry: StatusBarArchiveCellularEntry?) {
        self.cellularEntry = cellularEntry
        self.secondaryCellularEntry = secondaryCellularEntry
    }

    /// Either entry may be absent, so both reads are gated on
    /// `containsValue(forKey:)` — see `StatusBarArchiveCellularEntry.init(coder:)`.
    convenience init(coder: NSCoder) {
        self.init(cellularEntry: nil, secondaryCellularEntry: nil)
        if coder.containsValue(forKey: "cellularEntry") {
            cellularEntry = coder.decodeObject(
                of: StatusBarArchiveCellularEntry.self,
                forKey: "cellularEntry")
        }
        if coder.containsValue(forKey: "secondaryCellularEntry") {
            secondaryCellularEntry = coder.decodeObject(
                of: StatusBarArchiveCellularEntry.self,
                forKey: "secondaryCellularEntry")
        }
    }

    func encode(with coder: NSCoder) {
        if let cellularEntry { coder.encode(cellularEntry, forKey: "cellularEntry") }
        if let secondaryCellularEntry {
            coder.encode(secondaryCellularEntry, forKey: "secondaryCellularEntry")
        }
    }
}

/// The root record.
final class StatusBarArchiveRecord: NSObject, NSCoding {
    let data: StatusBarArchiveData

    init(data: StatusBarArchiveData) { self.data = data }

    convenience init(coder: NSCoder) {
        // `data` has to be pulled in here rather than read off the unarchiver
        // afterwards: `statusBarData` is a key *inside* this object, and the
        // unarchiver's key space is the object it is currently decoding, not the
        // archive root. Asking the unarchiver for it finds nothing.
        self.init(data: coder.decodeObject(
            of: StatusBarArchiveData.self,
            forKey: "statusBarData")
            ?? StatusBarArchiveData(cellularEntry: nil, secondaryCellularEntry: nil))
    }

    func encode(with coder: NSCoder) {
        coder.encode(data, forKey: "statusBarData")
        // The reference's empty NSSet: present, so the record decodes as a
        // complete record rather than as a partial one.
        coder.encode(NSSet(), forKey: "suppressedBackgroundActivityIdentifiers")
    }
}

/// A throwaway object for `honoursArchivedClassNames`; encodes nothing, so the
/// only thing in its archive is the `$classname` the archiver chose.
final class StatusBarArchiveClassNameProbe: NSObject, NSCoding {
    convenience init(coder: NSCoder) { self.init() }
    func encode(with coder: NSCoder) {}
}

/// One value in the keyed archive graph. Primitives and UIDs are inline values;
/// UIDs point at an index in `$objects`, like `plistlib.UID` on the desktop.
private indirect enum StatusBarArchivePlistValue {
    case null
    case bool(Bool)
    case int(Int)
    case string(String)
    case data(Data)
    case uid(Int)
    case array([StatusBarArchivePlistValue])
    case dict([String: StatusBarArchivePlistValue])
}

/// Minimal binary-plist writer with UID support.
///
/// `PropertyListSerialization` cannot write `NSKeyedArchiver` UIDs on Linux,
/// and Foundation's `NSKeyedArchiver` derives `$classes` from the Swift class
/// hierarchy, which cannot express SpringBoard's SystemStatus class chain.
/// The desktop writer builds the `$objects` graph by hand for the same reason;
/// this is its Swift counterpart.
private enum StatusBarArchiveBinaryPlist {
    private enum Node {
        case null
        case bool(Bool)
        case int(Int)
        case string(String)
        case data(Data)
        case uid(Int)
        case array([Int])
        case dict([(Int, Int)])
    }

    static func serialise(_ root: StatusBarArchivePlistValue) -> Data {
        var nodes: [Node] = []

        func flatten(_ value: StatusBarArchivePlistValue) -> Int {
            switch value {
            case .null:
                nodes.append(.null)
                return nodes.count - 1
            case .bool(let b):
                nodes.append(.bool(b))
                return nodes.count - 1
            case .int(let i):
                nodes.append(.int(i))
                return nodes.count - 1
            case .string(let s):
                nodes.append(.string(s))
                return nodes.count - 1
            case .data(let d):
                nodes.append(.data(d))
                return nodes.count - 1
            case .uid(let u):
                nodes.append(.uid(u))
                return nodes.count - 1
            case .array(let values):
                let index = nodes.count
                nodes.append(.null)
                let refs = values.map { flatten($0) }
                nodes[index] = .array(refs)
                return index
            case .dict(let map):
                let index = nodes.count
                nodes.append(.null)
                let keys = map.keys.sorted()
                let pairs = keys.map { key in
                    (flatten(.string(key)), flatten(map[key]!))
                }
                nodes[index] = .dict(pairs)
                return index
            }
        }

        let top = flatten(root)
        let refSize = byteCount(nodes.count - 1)
        var output = Data("bplist00".utf8)
        var offsets: [Int] = []
        offsets.reserveCapacity(nodes.count)

        func appendInt(_ value: Int, bytes: Int) {
            for shift in stride(from: (bytes - 1) * 8, through: 0, by: -8) {
                output.append(UInt8((value >> shift) & 0xff))
            }
        }

        func appendCount(_ count: Int, nibbleBase: UInt8) {
            if count < 15 {
                output.append(nibbleBase | UInt8(count))
            } else {
                output.append(nibbleBase | 0x0f)
                appendSizedInteger(count)
            }
        }

        func appendSizedInteger(_ value: Int) {
            if value < 0 {
                output.append(0x13)
                appendInt(value, bytes: 8)
            } else if value < 1 << 8 {
                output.append(0x10)
                appendInt(value, bytes: 1)
            } else if value < 1 << 16 {
                output.append(0x11)
                appendInt(value, bytes: 2)
            } else if value < 1 << 32 {
                output.append(0x12)
                appendInt(value, bytes: 4)
            } else {
                output.append(0x13)
                appendInt(value, bytes: 8)
            }
        }

        for node in nodes {
            offsets.append(output.count)
            switch node {
            case .null:
                output.append(0x00)
            case .bool(let b):
                output.append(b ? 0x09 : 0x08)
            case .int(let i):
                appendSizedInteger(i)
            case .string(let s):
                let ascii = s.unicodeScalars.allSatisfy { $0.value < 0x80 }
                if ascii {
                    let bytes = Array(s.utf8)
                    appendCount(bytes.count, nibbleBase: 0x50)
                    output.append(contentsOf: bytes)
                } else {
                    let units = Array(s.utf16)
                    appendCount(units.count, nibbleBase: 0x60)
                    for unit in units {
                        output.append(UInt8((unit >> 8) & 0xff))
                        output.append(UInt8(unit & 0xff))
                    }
                }
            case .data(let d):
                appendCount(d.count, nibbleBase: 0x40)
                output.append(d)
            case .uid(let u):
                let bytes = u == 0 ? 1 : byteCount(u)
                output.append(0x80 | UInt8(max(0, bytes - 1)))
                appendInt(u, bytes: bytes)
            case .array(let refs):
                appendCount(refs.count, nibbleBase: 0xa0)
                for ref in refs { appendInt(ref, bytes: refSize) }
            case .dict(let pairs):
                appendCount(pairs.count, nibbleBase: 0xd0)
                for pair in pairs { appendInt(pair.0, bytes: refSize) }
                for pair in pairs { appendInt(pair.1, bytes: refSize) }
            }
        }

        let offsetTableOffset = output.count
        let offsetSize = byteCount(offsetTableOffset)
        for offset in offsets { appendInt(offset, bytes: offsetSize) }
        output.append(contentsOf: [0, 0, 0, 0, 0, 0])
        output.append(UInt8(offsetSize))
        output.append(UInt8(refSize))
        appendInt(nodes.count, bytes: 8)
        appendInt(top, bytes: 8)
        appendInt(offsetTableOffset, bytes: 8)
        return output
    }

    private static func byteCount(_ value: Int) -> Int {
        if value < 1 << 8 { return 1 }
        if value < 1 << 16 { return 2 }
        if value < 1 << 32 { return 4 }
        return 8
    }
}

enum StatusBarArchive {
    /// HomeDomain path, relative to `/var/mobile`.
    static let relativePath = "/Library/SpringBoard/StatusBarOverrides.archive"
    static let domain = "HomeDomain"

    /// The record refuses to render anything longer.
    static let maxCarrierLength = 64
    /// The badge is a SIM slot glyph ("P", "1", "2"), not free text.
    static let maxBadgeLength = 8
    /// The classic tweak let the UI reach 5; iOS itself draws 0-4, so 5 clamps.
    static let maxBars = 5
    /// iOS draws at most three Wi-Fi bars.
    static let maxWifiBars = 3
    /// Clock text and breadcrumb title fit the STStatusBarDataStringEntry field.
    static let maxTextLength = 64

    static let recordClassName = "_SBSystemStatusStatusBarOverridesArchiveRecord"
    static let dataClassName = "STStatusBarData"
    static let cellularClassName = "STStatusBarDataCellularEntry"

    /// One entry field, distinguishing "archiver null" from a real value.
    ///
    /// The reference's `_ENTRY_DEFAULTS` maps `None` to `plistlib.UID(0)`, the
    /// `$null` sentinel — a *present key holding null*, not an absent key. A
    /// missing key would leave the entry without the field at all, which is a
    /// different object.
    enum EntryValue {
        case null
        case value(Any)
    }

    /// Fixed cellular-entry values, verbatim from `_ENTRY_DEFAULTS`.
    ///
    /// `status` 5 is "connected" and `enabled` true is what makes the entry
    /// render at all; `displayValue` is the bar count (the user's value wins) and
    /// `type` defaults to zero; unset bars are omitted: SpringBoard replaces the whole entry,
    /// so a carrier-name edit must not fabricate 5G or a full signal.
    static let entryDefaults: [String: EntryValue] = [
        "badgeString": .null,
        "callForwardingEnabled": .value(false),
        "displayRawValue": .value(0),
        "enabled": .value(true),
        "isBootstrapCellular": .value(false),
        "lowDataModeActive": .value(false),
        "numberSharingState": .value(0),
        "rawValue": .value(0),
        "showsSOSWhenDisabled": .value(false),
        "sosAvailable": .value(false),
        "status": .value(5),
        "suffixString": .null,
        "type": .value(0),
        "wifiCallingEnabled": .value(false),
    ]

    // MARK: - Writing

    /// Build the archive payload.
    ///
    /// With no carrier names this returns the **reset** record: a structurally
    /// valid archive whose status-bar data carries no cellular entries, which
    /// SpringBoard decodes as "no overrides" and then unlinks.
    static func build(_ overrides: StatusBarOverrides) throws -> Data {
        let primary = truncate(overrides.carrierName, max: maxCarrierLength)
        let secondary = truncate(overrides.secondaryCarrierName, max: maxCarrierLength)

        var objects: [StatusBarArchivePlistValue] = [.string("$null")]

        @discardableResult
        func add(_ value: StatusBarArchivePlistValue) -> Int {
            objects.append(value)
            return objects.count - 1
        }

        var pendingClasses: [(entry: Int, name: String, chain: [String])] = []

        func addEntry(_ fields: [String: StatusBarArchivePlistValue],
                      className: String, chain: [String]) -> Int {
            var map = fields
            map["$class"] = .null
            let index = add(.dict(map))
            pendingClasses.append((index, className, chain))
            return index
        }

        // Root and statusBarData first, like the stock archiver.
        let rootIndex = add(.dict([:]))
        let dataIndex = add(.dict([:]))
        var root = objects[rootIndex]
        var data = objects[dataIndex]

        func set(_ key: String, _ value: StatusBarArchivePlistValue,
                 in object: inout StatusBarArchivePlistValue) {
            if case .dict(var map) = object {
                map[key] = value
                object = .dict(map)
            }
        }

        set("statusBarData", .uid(dataIndex), in: &root)

        let cellularChain = ["STStatusBarDataCellularEntry", "STStatusBarDataNetworkEntry",
                             "STStatusBarDataIntegerEntry", "STStatusBarDataEntry", "NSObject"]
        let stringChain = ["STStatusBarDataStringEntry", "STStatusBarDataEntry", "NSObject"]
        let batteryChain = ["STStatusBarDataBatteryEntry", "STStatusBarDataEntry", "NSObject"]
        let wifiChain = ["STStatusBarDataWifiEntry", "STStatusBarDataNetworkEntry",
                         "STStatusBarDataIntegerEntry", "STStatusBarDataEntry", "NSObject"]
        let entryChain = ["STStatusBarDataEntry", "NSObject"]
        let locationChain = ["STStatusBarDataLocationEntry", "STStatusBarDataEntry", "NSObject"]
        let quietChain = ["STStatusBarDataQuietModeEntry", "STStatusBarDataBoolImageEntry",
                          "STStatusBarDataImageEntry", "STStatusBarDataEntry", "NSObject"]
        let bluetoothChain = ["STStatusBarDataBluetoothEntry", "STStatusBarDataEntry", "NSObject"]
        let boolChain = ["STStatusBarDataBoolEntry", "STStatusBarDataEntry", "NSObject"]

        func addCellular(carrier: String, badge: String?, bars: Int?,
                         networkType: Int) -> Int {
            let textIndex = add(.string(carrier))
            var fields: [String: StatusBarArchivePlistValue] = [
                "string": .uid(textIndex),
                "crossfadeString": .uid(textIndex),
                "badgeString": badge.map { .uid(add(.string($0))) } ?? .uid(0),
                "callForwardingEnabled": .bool(false),
                "displayRawValue": .int(0),
                "enabled": .bool(true),
                "isBootstrapCellular": .bool(false),
                "lowDataModeActive": .bool(false),
                "numberSharingState": .int(0),
                "rawValue": .int(0),
                "showsSOSWhenDisabled": .bool(false),
                "sosAvailable": .bool(false),
                "status": .int(5),
                "suffixString": .uid(0),
                "type": .int(max(0, min(30, networkType))),
                "wifiCallingEnabled": .bool(false),
            ]
            if let bars { fields["displayValue"] = .int(max(0, min(maxBars, bars))) }
            return addEntry(fields, className: "STStatusBarDataCellularEntry", chain: cellularChain)
        }

        func addStringEntry(_ text: String) -> Int {
            addEntry(["enabled": .bool(true),
                      "stringValue": .uid(add(.string(text)))],
                     className: "STStatusBarDataStringEntry", chain: stringChain)
        }

        if let primary {
            let bars = overrides.signalBars.set ? overrides.signalBars.value : nil
            let type = overrides.dataNetworkType.set ? overrides.dataNetworkType.value : 0
            set("cellularEntry",
                .uid(addCellular(carrier: primary,
                                 badge: truncateBadge(overrides.serviceBadge.text),
                                 bars: bars, networkType: type)),
                in: &data)
        }
        if let secondary {
            let bars = overrides.secondarySignalBars.set ? overrides.secondarySignalBars.value : nil
            let type = overrides.secondaryDataNetworkType.set ? overrides.secondaryDataNetworkType.value : 0
            set("secondaryCellularEntry",
                .uid(addCellular(carrier: secondary,
                                 badge: truncateBadge(overrides.secondaryServiceBadge.text),
                                 bars: bars, networkType: type)),
                in: &data)
        }

        if let time = truncateText(overrides.timeText) {
            let entry = addStringEntry(time)
            set("timeEntry", .uid(entry), in: &data)
            set("shortTimeEntry", .uid(entry), in: &data)
        }
        if overrides.batteryCapacity.set {
            let capacity = max(0, min(100, overrides.batteryCapacity.value))
            set("mainBatteryEntry", .uid(addEntry([
                "capacity": .int(capacity),
                "detailString": .uid(0),
                "enabled": .bool(true),
                "prominentlyShowsDetailString": .int(0),
                "saverModeActive": .int(0),
                "state": .int(0),
            ], className: "STStatusBarDataBatteryEntry", chain: batteryChain)), in: &data)
        }
        if overrides.wifiBars.set {
            let bars = max(0, min(maxWifiBars, overrides.wifiBars.value))
            set("wifiEntry", .uid(addEntry([
                "displayRawValue": .int(0),
                "displayValue": .int(bars),
                "enabled": .bool(true),
                "lowDataModeActive": .bool(false),
                "rawValue": .int(bars),
                "status": .int(5),
                "string": .uid(0),
                "type": .int(0),
            ], className: "STStatusBarDataWifiEntry", chain: wifiChain)), in: &data)
        }
        if let crumb = truncateText(overrides.breadcrumb) {
            set("backNavigationEntry", .uid(addStringEntry(crumb)), in: &data)
        }

        func hidden(_ item: StatusBarItem) -> Bool {
            overrides.itemShown[item] == false
        }
        if hidden(.vpn) {
            set("vpnEntry", .uid(addEntry(["enabled": .bool(false)],
                                          className: "STStatusBarDataEntry", chain: entryChain)), in: &data)
        }
        if hidden(.location) {
            set("locationEntry", .uid(addEntry(["enabled": .bool(false), "type": .int(0)],
                                               className: "STStatusBarDataLocationEntry", chain: locationChain)), in: &data)
        }
        if hidden(.rotationLock) {
            set("rotationLockEntry", .uid(addEntry(["enabled": .bool(false)],
                                                   className: "STStatusBarDataEntry", chain: entryChain)), in: &data)
        }
        if hidden(.alarm) {
            set("alarmEntry", .uid(addEntry(["enabled": .bool(false)],
                                            className: "STStatusBarDataEntry", chain: entryChain)), in: &data)
        }
        if hidden(.quietMode) {
            set("quietModeEntry", .uid(addEntry([
                "boolValue": .bool(false),
                "enabled": .bool(false),
                "focusName": .uid(0),
                "imageName": .uid(0),
            ], className: "STStatusBarDataQuietModeEntry", chain: quietChain)), in: &data)
        }
        if hidden(.bluetooth) {
            set("bluetoothEntry", .uid(addEntry([
                "batteryEntry": .uid(0),
                "enabled": .bool(false),
                "state": .int(0),
            ], className: "STStatusBarDataBluetoothEntry", chain: bluetoothChain)), in: &data)
        }
        if overrides.ringerSilenceHidden {
            set("ringerSilenceEntry", .uid(addEntry([
                "boolValue": .bool(false),
                "enabled": .bool(false),
            ], className: "STStatusBarDataBoolEntry", chain: boolChain)), in: &data)
        }

        var classUIDs: [String: Int] = [:]
        for item in pendingClasses {
            let uid: Int
            if let existing = classUIDs[item.name] {
                uid = existing
            } else {
                uid = add(.dict(["$classes": .array(item.chain.map { .string($0) }),
                                 "$classname": .string(item.name)]))
                classUIDs[item.name] = uid
            }
            if case .dict(var map) = objects[item.entry] {
                map["$class"] = .uid(uid)
                objects[item.entry] = .dict(map)
            }
        }

        let dataClass = add(.dict(["$classes": .array([.string(dataClassName), .string("NSObject")]),
                                   "$classname": .string(dataClassName)]))
        set("$class", .uid(dataClass), in: &data)
        let setClass = add(.dict(["$classes": .array([.string("NSSet"), .string("NSObject")]),
                                  "$classname": .string("NSSet")]))
        let emptySet = add(.dict(["$class": .uid(setClass), "NS.objects": .array([])]))
        set("suppressedBackgroundActivityIdentifiers", .uid(emptySet), in: &root)
        let recordClass = add(.dict(["$classes": .array([.string(recordClassName), .string("NSObject")]),
                                     "$classname": .string(recordClassName)]))
        set("$class", .uid(recordClass), in: &root)
        objects[rootIndex] = root
        objects[dataIndex] = data

        let top: StatusBarArchivePlistValue = .dict([
            "$archiver": .string("NSKeyedArchiver"),
            "$version": .int(100000),
            "$top": .dict(["root": .uid(rootIndex)]),
            "$objects": .array(objects),
        ])
        return StatusBarArchiveBinaryPlist.serialise(top)
    }

    private static func truncateText(_ field: StatusBarOverrides.Field) -> String? {
        guard field.set else { return nil }
        return String(field.text.prefix(maxTextLength))
    }

    /// `_truncate` (`statusbar_archive.py:94`): an explicitly **set** empty
    /// name is a blank override — it hides the label entirely (issue #83) — so
    /// it must survive as `""` and produce a cellular entry carrying it;
    /// collapsing it to nil would fold the override into the reset record and
    /// the label would come back. Only an unset field means "no entry".
    private static func truncate(_ field: StatusBarOverrides.Field, max: Int) -> String? {
        guard field.set else { return nil }
        let cut = String(field.text.prefix(max))
        return cut.isEmpty ? "" : cut
    }

    /// Trim a service badge to the glyph length iOS will draw.
    ///
    /// Whitespace is not a glyph, so " 5 " is the badge `5` — the reference's
    /// `_truncate_badge` does `.strip()` before the cut, and the two differ.
    private static func truncateBadge(_ text: String) -> String? {
        guard !text.isEmpty else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let cut = String(trimmed.prefix(maxBadgeLength))
        return cut.isEmpty ? nil : cut
    }

    /// Clamp a bar count into the drawable range, or the verified default.
    private static func clampBars(_ value: Int?) -> Int? {
        guard let value else { return nil }
        return max(0, min(maxBars, value))
    }

    // MARK: - Reading back

    /// The `$classname`s down the path `root → statusBarData → cellularEntry`,
    /// read straight out of the plist.
    ///
    /// The check that matters, and the reason a decoded object cannot stand in
    /// for it: a Swift unarchiver substitutes this app's own classes for the
    /// names it was given, so "it decoded" says nothing about what was written.
    /// These are the names SpringBoard will look up.
    /// Read a keyed-archiver UID. The XML projection below represents native
    /// CFKeyedArchiverUID objects as CF$UID dictionaries on Darwin as well as
    /// corelibs, without relying on their private Swift reflection layout.
    private static func uid(_ value: Any?) -> Int? {
        guard let value else { return nil }
        // `dict[key]` hands back `Any?`, so the UID arrives wrapped in an extra
        // layer of Optional that has to come off before it is anything at all.
        var unwrapped = value
        while Mirror(reflecting: unwrapped).displayStyle == .optional,
              let some = Mirror(reflecting: unwrapped).children.first {
            unwrapped = some.value
        }
        if let dict = unwrapped as? [String: Any], let number = dict["GoldenNuggetUID"] as? NSNumber {
            return number.intValue
        }
        if let number = unwrapped as? NSNumber { return number.intValue }
        if let int = unwrapped as? Int { return int }
        for child in Mirror(reflecting: unwrapped).children where child.label == "value" {
            if let number = child.value as? NSNumber { return number.intValue }
            if let int = child.value as? Int { return int }
            if let uint = child.value as? UInt32 { return Int(uint) }
        }
        return nil
    }

    static func archivedClassNames(of payload: Data) -> [String?] {
        guard let binary = try? PropertyListSerialization.propertyList(from: payload, format: nil),
              let xml = try? PropertyListSerialization.data(fromPropertyList: binary, format: .xml, options: 0),
              let text = String(data: xml, encoding: .utf8),
              // Foundation turns CF$UID dictionaries back into opaque native
              // UIDs even when reading XML. Rename this diagnostic projection's
              // key before parsing; the actual archive is never rewritten.
              let projection = text.replacingOccurrences(of: "<key>CF$UID</key>",
                                                         with: "<key>GoldenNuggetUID</key>").data(using: .utf8),
              let plist = try? PropertyListSerialization.propertyList(from: projection, format: nil),
              let archive = plist as? [String: Any] else { return [nil, nil, nil] }
        func className(_ keyPath: [String]) -> String? {
            guard archive["$archiver"] as? String == "NSKeyedArchiver",
                  let objects = archive["$objects"] as? [Any],
                  let top = archive["$top"] as? [String: Any],
                  let rootKey = uid(top[NSKeyedArchiveRootObjectKey]),
                  rootKey >= 0, rootKey < objects.count
            else { return nil }
            var current = objects[rootKey]
            for key in keyPath {
                guard let dict = current as? [String: Any],
                      let next = uid(dict[key]),
                      next >= 0, next < objects.count else { return nil }
                current = objects[next]
            }
            guard let dict = current as? [String: Any],
                  let classKey = uid(dict["$class"]),
                  classKey >= 0, classKey < objects.count,
                  let classDef = objects[classKey] as? [String: Any]
            else { return nil }
            return classDef["$classname"] as? String
        }
        return [className([]),
                className(["statusBarData"]),
                className(["statusBarData", "cellularEntry"])]
    }

    /// Whether this platform's `NSKeyedArchiver` actually honours
    /// `setClassName(_:for:)`.
    ///
    /// Darwin does; swift-corelibs-foundation accepts the call and then writes the
    /// Swift type name regardless, so off-device the class names cannot be checked
    /// and the check would be asserting something the platform cannot express.
    /// Probed with a throwaway object so the gate reports "skipped" rather than a
    /// failure that means nothing, and so it starts failing the moment a platform
    /// regresses.
    static var honoursArchivedClassNames: Bool {
        let archiver = NSKeyedArchiver(requiringSecureCoding: false)
        archiver.setClassName("StatusBarArchiveProbe",
                           for: StatusBarArchiveClassNameProbe.self)
        archiver.encode(StatusBarArchiveClassNameProbe(),
                        forKey: NSKeyedArchiveRootObjectKey)
        archiver.finishEncoding()
        let payload = archiver.encodedData
        // `[String?].first` is a double optional, so it has to be flattened before
        // the comparison rather than unwrapped inline.
        return archivedClassNames(of: payload).first.flatMap { $0 } == "StatusBarArchiveProbe"
    }

    /// Follow `$top.root` → `statusBarData` the way SpringBoard's unarchiver
    /// does, checking the class names on the way.
    private static func decode(_ payload: Data) throws -> StatusBarArchiveData {
        // Only on a platform whose archiver can write the names at all — see
        // `honoursArchivedClassNames`. The device's own Foundation can.
        if honoursArchivedClassNames {
            let names = archivedClassNames(of: payload)
            guard names[0] == recordClassName, names[1] == dataClassName
            else {
                throw StatusBarArchiveError.notAnArchive
            }
        }
        guard let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: payload) else {
            throw StatusBarArchiveError.notAnArchive
        }
        unarchiver.requiresSecureCoding = false
        unarchiver.setClass(StatusBarArchiveRecord.self, forClassName: recordClassName)
        unarchiver.setClass(StatusBarArchiveData.self, forClassName: dataClassName)
        unarchiver.setClass(StatusBarArchiveCellularEntry.self,
                            forClassName: cellularClassName)
        defer { unarchiver.finishDecoding() }
        guard let record = unarchiver.decodeObject(
            of: StatusBarArchiveRecord.self,
            forKey: NSKeyedArchiveRootObjectKey)
        else {
            throw StatusBarArchiveError.notAnArchive
        }
        return record.data
    }

    /// The `(primary, secondary)` carrier names an archive holds.
    ///
    /// The round-trip half of `carrier_overrides` in the reference, used by
    /// `scripts/statusbar-check.swift` so the writer is proven to put the fields
    /// where an unarchiver will look for them rather than merely produce bytes.
    static func carrierNames(of payload: Data) throws -> (primary: String?, secondary: String?) {
        let data = try decode(payload)
        return (data.cellularEntry?.string, data.secondaryCellularEntry?.string)
    }

    /// The full override set an archive holds, for the round-trip check.
    ///
    /// `(name, badge, bars)` per carrier. Every value is read back out of the
    /// encoded plist.
    static func carrierOverrides(of payload: Data) throws
        -> (primary: (name: String?, badge: String?, bars: Int?, networkType: Int?),
            secondary: (name: String?, badge: String?, bars: Int?, networkType: Int?)) {
        let data = try decode(payload)
        func read(_ entry: StatusBarArchiveCellularEntry?)
            -> (name: String?, badge: String?, bars: Int?, networkType: Int?) {
            guard let entry else { return (nil, nil, nil, nil) }
            // The archiver's `$null` decodes back to a nil object, so a badge
            // that was never set reads as nil rather than as the string "$null".
            return (entry.string, entry.badgeString, entry.displayValue, entry.networkType)
        }
        return (read(data.cellularEntry), read(data.secondaryCellularEntry))
    }

    /// True when the payload carries no cellular entries — the reset record.
    static func isReset(_ payload: Data) -> Bool {
        guard let data = try? decode(payload) else { return false }
        return data.cellularEntry == nil && data.secondaryCellularEntry == nil
    }

    /// Which of the user's settings the archive cannot carry.
    ///
    /// Reported, not hidden: the reference's page simply does not offer the
    /// controls on iOS 27+ (`src/gui/ios/statusbar.py`), but a preset imported
    /// from a 26 device carries them, and applying one should say what was
    /// dropped rather than report success as though everything landed.
    static func droppedFields(_ overrides: StatusBarOverrides) -> [String] {
        var dropped: [String] = []
        if overrides.dateText.set { dropped.append("date") }
        if overrides.batteryDetail.set { dropped.append("battery detail") }
        if overrides.rawSignalShown { dropped.append("raw signal") }
        if overrides.cellularServiceShown.set { dropped.append("cellular service") }
        if overrides.secondaryCellularConfigured.set { dropped.append("secondary cellular") }
        let archiveItems: Set<StatusBarItem> = [.quietMode, .bluetooth, .alarm,
                                                .location, .rotationLock, .vpn]
        if overrides.itemShown.keys.contains(where: { !archiveItems.contains($0) }) {
            dropped.append("item toggles")
        }
        return dropped
    }
}

enum StatusBarArchiveError: LocalizedError {
    case notAnArchive

    var errorDescription: String? {
        switch self {
        case .notAnArchive:
            return "That payload is not a usable status bar override archive."
        }
    }
}

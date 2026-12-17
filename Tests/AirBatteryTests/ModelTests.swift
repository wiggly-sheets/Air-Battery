import Foundation
import Testing
@testable import AirBatteryCore

private func makeDevice(
    name: String = "Device", id: String = "id", type: String = "general_bt",
    level: Int = 50, charging: Int = 0, hidden: Bool = false,
    parent: String = "", lastUpdate: Double = Date().timeIntervalSince1970
) -> Device {
    Device(deviceID: id, deviceType: type, deviceName: name, batteryLevel: level,
           isCharging: charging, isHidden: hidden, parentName: parent, lastUpdate: lastUpdate)
}

@Suite("Device value type")
struct DeviceTests {
    @Test("defaults match the documented Device defaults")
    func defaults() {
        let device = makeDevice()
        #expect(device.hasBattery)
        #expect(!device.isCharged)
        #expect(!device.isPaused)
        #expect(!device.acPowered)
        #expect(!device.isHidden)
        #expect(!device.lowPower)
        #expect(device.parentName == "")
        #expect(device.realUpdate == 0.0)
        #expect(device.deviceModel == nil)
    }

    @Test("Codable round-trip preserves every field")
    func codable() throws {
        var device = makeDevice(name: "AirPods", id: "aa", level: 15, charging: 1,
                                hidden: true, parent: "Mac")
        device.deviceModel = "Airpods Pro"
        device.isCharged = true
        device.isPaused = true
        device.acPowered = true
        device.lowPower = true
        device.realUpdate = 12.5
        let data = try JSONEncoder().encode(device)
        #expect(try JSONDecoder().decode(Device.self, from: data) == device)
    }

    @Test("Hashable groups equal devices and separates different ones")
    func hashable() {
        let a = makeDevice(name: "A", level: 10, lastUpdate: 0)
        let b = makeDevice(name: "A", level: 10, lastUpdate: 0)
        let c = makeDevice(name: "A", level: 11, lastUpdate: 0)
        #expect(a == b)
        #expect(a.hashValue == b.hashValue)
        #expect(a != c)
        #expect(Set([a, b, c]).count == 2)
    }

    @Test("btdDevice Codable round-trip")
    func btdCodable() throws {
        let device = btdDevice(time: Date(timeIntervalSince1970: 1000), vid: "05ac",
                               pid: "2002", type: "Airpods", mac: "aa-bb",
                               name: "AirPods", level: 80)
        let decoded = try JSONDecoder().decode(btdDevice.self, from: JSONEncoder().encode(device))
        #expect(decoded == device)
    }
}

@Suite("AirBatteryModel", .serialized)
struct AirBatteryModelTests {
    private var devices: [Device] { AirBatteryModel.Devices }

    private func setDevices(_ list: [Device]) { AirBatteryModel.Devices = list }

    private func withDefaults(_ values: [String: Any], removing keys: [String] = [], _ body: () -> Void) {
        let defaults = UserDefaults.standard
        let allKeys = Array(values.keys) + keys
        var saved: [String: Any] = [:]
        for key in allKeys {
            if let old = defaults.object(forKey: key) { saved[key] = old }
            defaults.removeObject(forKey: key)
        }
        for (key, value) in values { defaults.set(value, forKey: key) }
        defer {
            for key in allKeys { defaults.removeObject(forKey: key) }
            for (key, value) in saved { defaults.set(value, forKey: key) }
        }
        body()
    }

    @Test("widget container key stays in sync with the widget bundle id")
    func widgetKey() {
        #expect(AirBatteryModel.key == "com.callieskye.AirBattery.widget")
    }

    @Test("updateDevice appends new names and replaces existing ones")
    func updateDevice() {
        setDevices([])
        defer { setDevices([]) }
        withDefaults(["lowBatteryAlert": false]) {
            AirBatteryModel.updateDevice(makeDevice(name: "A", id: "1", level: 10))
            AirBatteryModel.updateDevice(makeDevice(name: "A", id: "1", level: 80))
            AirBatteryModel.updateDevice(makeDevice(name: "B", id: "2"))
        }
        #expect(devices.count == 2)
        #expect(devices.first { $0.deviceName == "A" }?.batteryLevel == 80)
        #expect(devices.contains { $0.deviceName == "B" })
    }

    @Test("network identity and charging outrank recent BLE updates")
    func sourcePriority() {
        setDevices([])
        defer { setDevices([]) }
        withDefaults(["lowBatteryAlert": false, "disappearTime": -1]) {
            let t = 10_000.0
            AirBatteryModel.updateDevice(makeDevice(name: "iPhone", id: "BLE-uuid", level: 80, lastUpdate: t), source: .ble)
            AirBatteryModel.updateDevice(makeDevice(name: "iPhone", id: "UDID", level: 81, charging: 1, lastUpdate: t + 1), source: .network)
            #expect(AirBatteryModel.getByName("iPhone")?.deviceID == "UDID")
            AirBatteryModel.updateDevice(makeDevice(name: "iPhone", id: "BLE-uuid", level: 82, lastUpdate: t + 60), source: .ble)
            let fresh = AirBatteryModel.getByName("iPhone")
            #expect(fresh?.deviceID == "UDID")
            #expect(fresh?.batteryLevel == 82)
            #expect(fresh?.isCharging == 1)
            AirBatteryModel.updateDevice(makeDevice(name: "iPhone", id: "BLE-uuid", level: 83, lastUpdate: t + 700), source: .ble)
            #expect(AirBatteryModel.getByName("iPhone")?.isCharging == 0)
        }
    }

    @Test("updateDevice matches by ID before name")
    func matchByID() {
        setDevices([makeDevice(name: "BLE name", id: "UDID")])
        defer { setDevices([]) }
        withDefaults(["lowBatteryAlert": false]) {
            AirBatteryModel.updateDevice(makeDevice(name: "Renamed", id: "UDID"), source: .network)
            #expect(devices.count == 1)
            #expect(devices.first?.deviceName == "Renamed")
        }
    }

    @Test("hideDevice and unhideDevice only touch the named device")
    func hideUnhide() {
        setDevices([makeDevice(name: "A", id: "1"), makeDevice(name: "B", id: "2")])
        defer { setDevices([]) }
        AirBatteryModel.hideDevice("A")
        #expect(devices.first { $0.deviceName == "A" }?.isHidden == true)
        #expect(devices.first { $0.deviceName == "B" }?.isHidden == false)
        AirBatteryModel.unhideDevice("A")
        #expect(devices.first { $0.deviceName == "A" }?.isHidden == false)
    }

    @Test("getByName and getByID find devices")
    func lookup() {
        setDevices([makeDevice(name: "A", id: "1"), makeDevice(name: "B", id: "2")])
        defer { setDevices([]) }
        withDefaults(["disappearTime": 20, "blackList": [String](), "whitelistMode": false]) {
            #expect(AirBatteryModel.getByName("A")?.deviceID == "1")
            #expect(AirBatteryModel.getByID("2")?.deviceName == "B")
            #expect(AirBatteryModel.getByName("missing") == nil)
            #expect(AirBatteryModel.getByID("missing") == nil)
        }
    }

    @Test("getAll filters hidden and blacklisted devices unless noFilter")
    func getAllFilters() {
        setDevices([makeDevice(name: "Hidden", id: "1", hidden: true),
                    makeDevice(name: "Blocked", id: "2"),
                    makeDevice(name: "Visible", id: "3")])
        defer { setDevices([]) }
        withDefaults(["disappearTime": 20, "blackList": ["Blocked"], "deviceName": "Mac",
                      "deviceSortOrder": "default", "whitelistMode": false]) {
            #expect(AirBatteryModel.getAll().map { $0.deviceName } == ["Visible"])
            #expect(Set(AirBatteryModel.getAll(noFilter: true).map { $0.deviceName })
                    == ["Hidden", "Blocked", "Visible"])
        }
    }

    @Test("getAll honors disappearTime including the -1 sentinel")
    func getAllDisappearTime() {
        let old = Date().timeIntervalSince1970 - 3600
        setDevices([makeDevice(name: "Old", id: "1", lastUpdate: old),
                    makeDevice(name: "New", id: "2")])
        defer { setDevices([]) }
        withDefaults(["disappearTime": 20, "blackList": [String](), "deviceSortOrder": "default",
                      "whitelistMode": false]) {
            #expect(AirBatteryModel.getAll().map { $0.deviceName } == ["New"])
        }
        withDefaults(["disappearTime": -1, "blackList": [String](), "deviceSortOrder": "default",
                      "whitelistMode": false]) {
            #expect(AirBatteryModel.getAll().map { $0.deviceName } == ["Old", "New"])
        }
    }

    @Test("getAll keeps only the most recently updated entry per name")
    func getAllDedupes() {
        let now = Date().timeIntervalSince1970
        setDevices([makeDevice(name: "A", id: "old", level: 10, lastUpdate: now - 100),
                    makeDevice(name: "A", id: "new", level: 90, lastUpdate: now),
                    makeDevice(name: "B", id: "b")])
        defer { setDevices([]) }
        withDefaults(["disappearTime": 20, "blackList": [String](), "deviceSortOrder": "default",
                      "whitelistMode": false]) {
            let list = AirBatteryModel.getAll()
            #expect(list.count == 2)
            #expect(list.first { $0.deviceName == "A" }?.batteryLevel == 90)
        }
    }

    @Test("getAll sorts by level and name")
    func getAllSorts() {
        setDevices([makeDevice(name: "Mid", id: "1", level: 50),
                    makeDevice(name: "Low", id: "2", level: 10),
                    makeDevice(name: "High", id: "3", level: 90)])
        defer { setDevices([]) }
        withDefaults(["disappearTime": 20, "blackList": [String](), "deviceSortOrder": "level_asc",
                      "whitelistMode": false]) {
            #expect(AirBatteryModel.getAll().map { $0.batteryLevel } == [10, 50, 90])
        }
        withDefaults(["disappearTime": 20, "blackList": [String](), "deviceSortOrder": "level_desc",
                      "whitelistMode": false]) {
            #expect(AirBatteryModel.getAll().map { $0.batteryLevel } == [90, 50, 10])
        }
        withDefaults(["disappearTime": 20, "blackList": [String](), "deviceSortOrder": "name",
                      "whitelistMode": false]) {
            #expect(AirBatteryModel.getAll().map { $0.deviceName } == ["High", "Low", "Mid"])
        }
    }

    @Test("getAll honors manual device order")
    func getAllManualOrder() {
        setDevices([makeDevice(name: "A", id: "1"), makeDevice(name: "B", id: "2"),
                    makeDevice(name: "C", id: "3")])
        defer { setDevices([]) }
        withDefaults(["disappearTime": 20, "blackList": [String](), "deviceSortOrder": "manual",
                      "manualDeviceOrder": ["C", "A"], "whitelistMode": false]) {
            #expect(AirBatteryModel.getAll().map { $0.deviceName } == ["C", "A", "B"])
        }
    }

    @Test("getBlackList returns devices whose name is in blackList")
    func blackList() {
        setDevices([makeDevice(name: "A", id: "1"), makeDevice(name: "B", id: "2")])
        defer { setDevices([]) }
        withDefaults(["blackList": ["A"], "disappearTime": 20, "deviceName": "Mac",
                      "deviceSortOrder": "default", "whitelistMode": false]) {
            #expect(AirBatteryModel.getBlackList().map { $0.deviceName } == ["A"])
        }
    }

    @Test("getAll places this Mac's children first and groups children under their parent")
    func getAllGrouping() {
        let macChild = makeDevice(name: "MacChild", id: "1", parent: "MacBook")
        let phone = makeDevice(name: "Phone", id: "2")
        let watch = makeDevice(name: "Watch", id: "3", parent: "Phone")
        let orphan = makeDevice(name: "Orphan", id: "4", parent: "Ghost")
        setDevices([phone, macChild, watch, orphan])
        defer { setDevices([]) }
        withDefaults(["disappearTime": 20, "blackList": [String](), "deviceSortOrder": "default",
                      "whitelistMode": false, "deviceName": "MacBook"]) {
            #expect(AirBatteryModel.getAll().map { $0.deviceName } == ["MacChild", "Phone", "Watch", "Orphan"])
        }
    }

    @Test("getAll reverse flips the stored order")
    func getAllReverse() {
        setDevices([makeDevice(name: "A", id: "1"), makeDevice(name: "B", id: "2")])
        defer { setDevices([]) }
        withDefaults(["disappearTime": 20, "blackList": [String](), "deviceSortOrder": "default",
                      "whitelistMode": false, "deviceName": "Mac"]) {
            #expect(AirBatteryModel.getAll(reverse: true).map { $0.deviceName } == ["B", "A"])
        }
    }

    @Test("level sort keeps AirPods parts with their parent but sorts other children independently")
    func getAllSortGrouping() {
        setDevices([
            makeDevice(name: "AirPods", id: "a", type: "ap_pod_all", level: 50),
            makeDevice(name: "Right", id: "r", type: "ap_pod_right", level: 90, parent: "AirPods"),
            makeDevice(name: "iPhone", id: "i", type: "iPhone", level: 80),
            makeDevice(name: "Watch", id: "w", type: "Watch", level: 1, parent: "iPhone"),
        ])
        defer { setDevices([]) }
        withDefaults(["disappearTime": 20, "blackList": [String](), "deviceSortOrder": "level_asc",
                      "whitelistMode": false]) {
            #expect(AirBatteryModel.getAll().map { $0.deviceName } == ["Watch", "AirPods", "Right", "iPhone"])
        }
    }
    @Test("baseDeviceName strips known AirPods suffixes", arguments: [
        ("AirPods Pro", "AirPods Pro"),
        ("AirPods Pro (Case)", "AirPods Pro"),
        ("AirPods Pro 🄻🅁", "AirPods Pro"),
        ("AirPods Pro 🄻", "AirPods Pro"),
        ("AirPods Pro 🅁", "AirPods Pro"),
    ])
    func baseNames(_ input: String, _ expected: String) {
        #expect(AirBatteryModel.baseDeviceName(input) == expected)
    }

    @Test("checkIfBlocked follows blacklist and whitelist modes")
    func blocked() {
        withDefaults(["whitelistMode": false, "blockedDevices": ["Foo"]]) {
            #expect(AirBatteryModel.checkIfBlocked(name: "Foo"))
            #expect(AirBatteryModel.checkIfBlocked(name: "Foo (Case)"))
            #expect(!AirBatteryModel.checkIfBlocked(name: "Bar"))
        }
        withDefaults(["whitelistMode": true, "blockedDevices": ["Foo"]]) {
            #expect(!AirBatteryModel.checkIfBlocked(name: "Foo"))
            #expect(AirBatteryModel.checkIfBlocked(name: "Bar"))
        }
    }

    @Test("readData decodes JSON and returns [] on bad input")
    func readData() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        let list = [makeDevice(name: "A", id: "1"), makeDevice(name: "B", id: "2", level: 5)]
        try JSONEncoder().encode(list).write(to: url)
        #expect(AirBatteryModel.readData(url: url) == list)
        try Data("not json".utf8).write(to: url)
        #expect(AirBatteryModel.readData(url: url).isEmpty)
        #expect(AirBatteryModel.readData(url: url.appendingPathExtension("missing")).isEmpty)
    }

    @Test("ncGetAll applies disappear time and manual order")
    func ncGetAllFilters() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        let now = Date().timeIntervalSince1970
        let list = [makeDevice(name: "A", id: "1", lastUpdate: now),
                    makeDevice(name: "Old", id: "2", lastUpdate: now - 3600),
                    makeDevice(name: "C", id: "3", lastUpdate: now)]
        try JSONEncoder().encode(list).write(to: url)
        setDevices([])
        defer { setDevices([]) }
        withDefaults(["disappearTime": 20, "deviceSortOrder": "default", "manualDeviceOrder": [String](),
                      "whitelistMode": false, "blackList": [String](), "deviceName": "Mac"]) {
            #expect(AirBatteryModel.ncGetAll(url: url).map { $0.deviceName } == ["A", "C"])
        }
        withDefaults(["disappearTime": -1, "deviceSortOrder": "manual", "manualDeviceOrder": ["C", "A"],
                      "whitelistMode": false, "blackList": [String](), "deviceName": "Mac"]) {
            #expect(AirBatteryModel.ncGetAll(url: url).map { $0.deviceName } == ["C", "A", "Old"])
        }
    }

    @Test("ncGetAll drops devices that are local to this Mac")
    func ncGetAllLocalExclusion() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        let now = Date().timeIntervalSince1970
        let list = [makeDevice(name: "Old", id: "2", lastUpdate: now - 3600),
                    makeDevice(name: "Local", id: "local", lastUpdate: now)]
        try JSONEncoder().encode(list).write(to: url)
        setDevices([makeDevice(name: "Local", id: "local")])
        defer { setDevices([]) }
        withDefaults(["disappearTime": -1, "deviceSortOrder": "default", "manualDeviceOrder": [String](),
                      "whitelistMode": false, "blackList": [String](), "deviceName": "Mac"]) {
            #expect(AirBatteryModel.ncGetAll(url: url).map { $0.deviceName } == ["Old"])
        }
    }

    @Test("ncGetAll keeps the first device and drops a lone battery-less device")
    func ncGetAllEdges() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        let now = Date().timeIntervalSince1970
        let staleFirst = [makeDevice(name: "First", id: "1", lastUpdate: now - 3600),
                          makeDevice(name: "Second", id: "2", lastUpdate: now)]
        try JSONEncoder().encode(staleFirst).write(to: url)
        setDevices([])
        defer { setDevices([]) }
        withDefaults(["disappearTime": 20, "deviceSortOrder": "default", "manualDeviceOrder": [String](),
                      "whitelistMode": false, "blackList": [String](), "deviceName": "Mac"]) {
            #expect(AirBatteryModel.ncGetAll(url: url).map { $0.deviceName } == ["First", "Second"])
        }
        let loneNoBattery = [Device(hasBattery: false, deviceID: "x", deviceType: "blank",
                                    deviceName: "Empty", batteryLevel: 0, isCharging: 0, lastUpdate: now)]
        try JSONEncoder().encode(loneNoBattery).write(to: url)
        withDefaults(["disappearTime": 20, "deviceSortOrder": "default", "manualDeviceOrder": [String](),
                      "whitelistMode": false, "blackList": [String](), "deviceName": "Mac"]) {
            #expect(AirBatteryModel.ncGetAll(url: url).isEmpty)
        }
    }
}

@Suite("InternalBattery", .serialized)
struct InternalBatteryTests {
    @Test("status round-trips through the lock")
    func statusRoundTrip() {
        let original = InternalBattery.status
        defer { InternalBattery.status = original }
        InternalBattery.status = iBattery(hasBattery: true, isCharging: true, isCharged: false,
                                         acPowered: true, timeLeft: "1:00", batteryLevel: 77,
                                         lowPower: true)
        let read = InternalBattery.status
        #expect(read.hasBattery)
        #expect(read.isCharging)
        #expect(!read.isCharged)
        #expect(read.acPowered)
        #expect(read.timeLeft == "1:00")
        #expect(read.batteryLevel == 77)
        #expect(read.lowPower)
    }

    @Test("charge and health ratios need both values")
    func chargeAndHealth() {
        let battery = InternalBattery()
        #expect(battery.charge == nil)
        #expect(battery.health == nil)
        battery.currentCapacity = 50
        battery.maxCapacity = 200
        battery.rawMaxCapacity = 4500
        battery.designCapacity = 5000
        #expect(battery.charge == 25)
        #expect(battery.health == 90)
        battery.maxCapacity = nil
        #expect(battery.charge == nil)
    }

    @Test("timeLeft formats the remaining minutes", arguments: [
        (nil, false, nil, nil, "…"),
        (true, true, nil, nil, "∞"),
        (true, false, 90, nil, "01:30"),
        (false, false, nil, 5, "00:05"),
        (true, false, 0, nil, "…"),
        (false, false, nil, nil, "…"),
    ])
    func timeLeft(_ charging: Bool?, _ charged: Bool?, _ toFull: Int?, _ toEmpty: Int?, _ expected: String) {
        let battery = InternalBattery()
        battery.isCharging = charging
        battery.isCharged = charged
        battery.timeToFull = toFull
        battery.timeToEmpty = toEmpty
        #expect(battery.timeLeft == expected)
    }

    @Test("timeRemaining picks the charging or draining figure")
    func timeRemaining() {
        let battery = InternalBattery()
        #expect(battery.timeRemaining == nil)
        battery.isCharging = true
        battery.timeToFull = 30
        battery.timeToEmpty = 5
        #expect(battery.timeRemaining == 30)
        battery.isCharging = false
        #expect(battery.timeRemaining == 5)
    }}

@Suite("Battery history store")
struct BatteryHistoryTests {
    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("airbattery-history-\(UUID().uuidString).json")
    }

    private func sample(_ t: Double, _ level: Int, charging: Bool = false, ac: Bool = false, watts: Double? = nil) -> HistorySample {
        HistorySample(t: t, level: level, charging: charging, acPowered: ac, watts: watts)
    }

    @Test("records first sample and dedupes unchanged readings")
    func dedupe() {
        let store = BatteryHistoryStore(url: tempURL())
        store.record(deviceName: "Mac", level: 90, charging: false, acPowered: false, at: 1000)
        store.record(deviceName: "Mac", level: 90, charging: false, acPowered: false, at: 1100)
        #expect(store.samples(for: "Mac").count == 1)
        store.record(deviceName: "Mac", level: 89, charging: false, acPowered: false, at: 1200)
        #expect(store.samples(for: "Mac").count == 2)
        store.record(deviceName: "Mac", level: 89, charging: true, acPowered: false, at: 1300)
        #expect(store.samples(for: "Mac").count == 3)
    }

    @Test("records again after 15 minutes of unchanged readings")
    func periodic() {
        let store = BatteryHistoryStore(url: tempURL())
        store.record(deviceName: "Mac", level: 90, charging: false, acPowered: false, at: 0)
        store.record(deviceName: "Mac", level: 90, charging: false, acPowered: false, at: 899)
        #expect(store.samples(for: "Mac").count == 1)
        store.record(deviceName: "Mac", level: 90, charging: false, acPowered: false, at: 900)
        #expect(store.samples(for: "Mac").count == 2)
    }

    @Test("records when watts move more than 2W")
    func wattsDelta() {
        let store = BatteryHistoryStore(url: tempURL())
        store.record(deviceName: "Mac", level: 90, charging: true, acPowered: true, watts: 10, at: 0)
        store.record(deviceName: "Mac", level: 90, charging: true, acPowered: true, watts: 11, at: 60)
        #expect(store.samples(for: "Mac").count == 1)
        store.record(deviceName: "Mac", level: 90, charging: true, acPowered: true, watts: 13, at: 120)
        #expect(store.samples(for: "Mac").count == 2)
    }

    @Test("flush persists samples that a fresh store reloads")
    func roundTrip() {
        let url = tempURL()
        let store = BatteryHistoryStore(url: url)
        let now = Date().timeIntervalSince1970
        store.record(deviceName: "Mac", level: 90, charging: false, acPowered: false, at: now - 3600)
        store.record(deviceName: "Mac", level: 100, charging: true, acPowered: true, at: now)
        store.flush()
        let reloaded = BatteryHistoryStore(url: url)
        #expect(reloaded.samples(for: "Mac") == store.samples(for: "Mac"))
    }

    @Test("prunes samples older than 30 days on load")
    func prune() {
        let url = tempURL()
        let store = BatteryHistoryStore(url: url)
        let now = Date().timeIntervalSince1970
        store.record(deviceName: "Mac", level: 90, charging: false, acPowered: false, at: now - 31 * 24 * 3600)
        store.record(deviceName: "Mac", level: 89, charging: false, acPowered: false, at: now - 3600)
        store.flush()
        let reloaded = BatteryHistoryStore(url: url)
        #expect(reloaded.samples(for: "Mac").map(\.level) == [89])
    }

    @Test("corrupt history file is backed aside and starts empty")
    func corrupt() throws {
        let url = tempURL()
        try Data("not json".utf8).write(to: url)
        let store = BatteryHistoryStore(url: url)
        #expect(store.samples(for: "Mac").isEmpty)
        let dir = url.deletingLastPathComponent()
        let backups = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasPrefix(url.lastPathComponent + ".bak-") }
        #expect(!backups.isEmpty)
    }

    @Test("unknown history version is backed aside and starts empty")
    func unknownVersion() throws {
        let url = tempURL()
        try Data(#"{"version":99,"devices":{}}"#.utf8).write(to: url)
        let store = BatteryHistoryStore(url: url)
        #expect(store.samples(for: "Mac").isEmpty)
        #expect(FileManager.default.fileExists(atPath: url.path) == false)
    }

    @Test("derived values read charge events and rate from the trailing run")
    func derived() {
        let samples = [
            sample(0, 80), sample(3600, 70),
            sample(7200, 70, charging: true), sample(10800, 85, charging: true),
            sample(14400, 100, charging: true),
        ]
        #expect(BatteryHistoryStore.lastFullAt(samples) == 14400)
        #expect(BatteryHistoryStore.lastChargeStart(samples) == 7200)
        #expect(BatteryHistoryStore.lastChargeEnd(samples) == nil)
        #expect(BatteryHistoryStore.ratePercentPerHour(samples) == 15.0)
        #expect(BatteryHistoryStore.averageWatts([sample(0, 50, watts: 10), sample(60, 50, watts: 20)]) == 15)
        #expect(BatteryHistoryStore.averageWatts(samples) == nil)
    }

    @Test("downsample keeps endpoints and caps count")
    func downsample() {
        let samples = (0..<1000).map { sample(Double($0), $0 % 101) }
        let out = downsampledHistory(samples, maxCount: 500)
        #expect(out.count == 500)
        #expect(out.first == samples.first)
        #expect(out.last == samples.last)
        #expect(downsampledHistory(samples, maxCount: 2000).count == 1000)
    }

    @Test("caps samples per device at 10000")
    func cap() {
        let store = BatteryHistoryStore(url: tempURL())
        for i in 0..<(BatteryHistoryStore.maxSamples + 5) {
            store.record(deviceName: "Mac", level: i % 2, charging: false, acPowered: false, at: Double(i) * 10)
        }
        #expect(store.samples(for: "Mac").count == BatteryHistoryStore.maxSamples)
    }
}
